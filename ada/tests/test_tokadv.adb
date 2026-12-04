--  Part of wuffada (wuffs-ada: Wuffs to Ada).
--  SPDX-License-Identifier: Apache-2.0 OR MIT

--  Runs the test-only package tokadv (internal/adagen/testdata/tokadv.wuffs:
--  adversarial token-writer coroutines) over pseudo-random input, under
--  several schedules (source buffers as short as one byte, token buffers as
--  short as one token, compacted between calls), and prints a trace line
--  per run.  ada/tests/crosscheck/tokadv.c makes the same calls on the C
--  that upstream's wuffs-c generates from the same file; test.sh requires
--  the two traces to be identical.  Keep the two files in step.

with Ada.Text_IO;
with Interfaces;
with Test_Support;
with Tokadv_Support;
with Wuffs.Base.IO;
with Wuffs.Base.Tokens;
with Wuffs.Runtime;
with Wuffs.Std.Tokadv;

procedure Test_Tokadv is

   use type Wuffs.U8;
   use type Wuffs.U32;
   use type Wuffs.U64;
   use type Wuffs.Index;
   use type Wuffs.Status;
   use type Wuffs.Bytes;

   package IO renames Wuffs.Base.IO;
   package Tok renames Wuffs.Base.Tokens;
   package T renames Wuffs.Std.Tokadv;

   Len       : constant := 64;
   Tok_Cap   : constant := 4096;
   Num_Seeds : constant := 64;
   Max_Calls : constant := 3000;

   type Schedule is record
      Src : Wuffs.Index;
      Dst : Wuffs.Index;
   end record;

   Schedules : constant array (1 .. 9) of Schedule :=
     [(0, 0), (1, 0), (0, 1), (1, 1), (2, 3), (3, 2), (12, 1), (13, 2), (5, 7)];

   Input   : Wuffs.Bytes (0 .. Len - 1);
   Src     : Wuffs.Bytes (10 .. 10 + Len - 1);
   Tokens  : Wuffs.U64_Array renames Tokadv_Support.Tokens;
   Workbuf : Wuffs.Bytes (1 .. 8) := [others => 0];
   Thing   : T.Thing renames Tokadv_Support.Thing;

   Runs : Natural := 0;

   function Status_Number (S : Wuffs.Status) return Wuffs.U64 is
     (if S = Wuffs.Ok_Status then 0
      elsif S = Wuffs.Base.Suspension_Short_Read then 1
      elsif S = Wuffs.Base.Suspension_Short_Write then 2
      elsif S = T.Error_Bad_Thing then 3
      elsif S = Wuffs.Base.Error_Interleaved_Coroutine_Calls then 5
      elsif S = Wuffs.Base.Error_Disabled_By_Previous_Error then 6
      else 9);

   procedure Fill (Seed : Wuffs.U32);

   procedure Hash_64 (H : in out Wuffs.U64; X : Wuffs.U64);

   procedure Put_Number (X : Wuffs.U64);

   procedure Put_Hex_64 (X : Wuffs.U64);

   procedure Run (F : Positive; Seed : Wuffs.U32; S : Schedule);

   --  Set_Quirk_Bytes, which reads its argument (a caller-supplied slice):
   --  rejected values, an argument that lies in the object, an empty one,
   --  ones at extreme indexes, the deprecated Set_Quirk/Get_Quirk.  The
   --  expected sums are computed here (FNV-1a steps over the bytes read).
   procedure Check_Set_Quirk_Bytes;

   procedure Fill (Seed : Wuffs.U32) is
      X : Wuffs.U32 := Seed * 2_654_435_761 + 12_345;
      B : Wuffs.U8;
   begin
      for I in Input'Range loop
         X := X * 1_103_515_245 + 12_345;
         B := Wuffs.U8 (Interfaces.Shift_Right (X, 16) and 16#FF#);
         if Seed mod 4 = 1 then
            B := B and 7;
         elsif Seed mod 4 = 2 then
            B := B and 15;
         elsif Seed mod 4 = 3 and then I mod 3 /= 0 then
            B := B and 3;
         end if;
         if Seed mod 8 = 5 and then I mod 5 = 1 then
            B := 16#61# + (B and 1);
         end if;
         Input (I) := B;
      end loop;
   end Fill;

   procedure Hash_64 (H : in out Wuffs.U64; X : Wuffs.U64) is
      V : Wuffs.U64 := X;
   begin
      for I in 1 .. 8 loop
         H := (H xor (V and 16#FF#)) * 16#100_0000_01B3#;
         V := Interfaces.Shift_Right (V, 8);
      end loop;
   end Hash_64;

   procedure Put_Number (X : Wuffs.U64) is
      Text  : String (1 .. 20);
      First : Natural := Text'Last + 1;
      Rest  : Wuffs.U64 := X;
   begin
      loop
         First := First - 1;
         Text (First) := Character'Val (Character'Pos ('0') + Natural (Rest mod 10));
         Rest := Rest / 10;
         exit when Rest = 0;
      end loop;
      Ada.Text_IO.Put (Text (First .. Text'Last));
   end Put_Number;

   procedure Put_Hex_64 (X : Wuffs.U64) is
   begin
      Test_Support.Put_Hex (Wuffs.U32 (Interfaces.Shift_Right (X, 32)));
      Test_Support.Put_Hex (Wuffs.U32 (X and 16#FFFF_FFFF#));
   end Put_Hex_64;

   --  F 1 .. 5: through Decode_Tokens (the Token_Decoder interface), with
   --  K1 .. K5 selected by Set_Quirk_U64 (F 1, 4), by Set_Quirk_Bytes
   --  through the Token_Decoder interface (F 2, 5: the digit, which also
   --  goes into the sum) or by the deprecated Set_Quirk (F 3); F 6 .. 10:
   --  K1 .. K5 called directly.
   procedure Run (F : Positive; Seed : Wuffs.U32; S : Schedule) is
      Src_Cap   : constant Wuffs.Index := (if S.Src = 0 then Len else S.Src);
      Tok_Len   : constant Wuffs.Index := (if S.Dst = 0 then Tok_Cap else S.Dst);
      Src_Meta  : IO.Buffer_Meta := IO.Empty_Meta;
      Dst_Meta  : Tok.Token_Buffer_Meta := Tok.Empty_Meta;
      In_Pos    : Wuffs.Index := 0;
      N         : Wuffs.Index;
      Old_Ri    : Wuffs.Index;
      Written   : Wuffs.Index;
      Calls     : Wuffs.U64 := 0;
      Count     : Wuffs.U64 := 0;
      Tok_Hash  : Wuffs.U64 := 16#CBF2_9CE4_8422_2325#;
      Call_Hash : Wuffs.U64 := 16#CBF2_9CE4_8422_2325#;
      St        : Wuffs.U64 := 0;
      Status    : Wuffs.Status;
      Stalled   : Natural := 0;
      Src_View  : Wuffs.Bytes renames Src (Src'First .. Src'First + Src_Cap - 1);
      Tok_View  : Wuffs.U64_Array renames Tokens (Tokens'First .. Tokens'First + Tok_Len - 1);
   begin
      Runs := Runs + 1;
      Fill (Seed);
      Tokens := [others => 0];
      T.Initialize (Thing);
      case F is
         when 1 | 4 =>
            Test_Support.Check
              (Thing.Set_Quirk_U64 (A_Key => 1, A_Value => Wuffs.U64 (F)) = Wuffs.Ok_Status,
               "set_quirk_u64", F);
         when 2 | 5 =>
            Test_Support.Check
              (Wuffs.Runtime.Token_Decoder'Class (Thing).Set_Quirk_Bytes
                 (A_Key => 1, A_Value => [Wuffs.U8 (Character'Pos ('0') + F)]) = Wuffs.Ok_Status,
               "set_quirk_bytes", F);
         when 3 =>
            Test_Support.Check
              (Thing.Set_Quirk (A_Key => 1, A_Value => Wuffs.U64 (F)) = Wuffs.Ok_Status,
               "set_quirk", F);
         when others =>
            null;
      end case;
      loop
         IO.Compact (Src_View, Src_Meta, N);
         N := Wuffs.Index'Min (Src_Cap - Src_Meta.Wi, Len - In_Pos);
         Src_View (Src_View'First + Src_Meta.Wi .. Src_View'First + Src_Meta.Wi + N - 1) :=
           Input (In_Pos .. In_Pos + N - 1);
         Src_Meta.Wi := Src_Meta.Wi + N;
         In_Pos := In_Pos + N;
         Src_Meta.Closed := In_Pos = Len;
         Old_Ri := Src_Meta.Ri;
         case F is
            when 1 .. 5 =>
               Status := Thing.Decode_Tokens
                 (A_Dst => Tok_View, A_Dst_Meta => Dst_Meta, A_Src => Src_View,
                  A_Src_Meta => Src_Meta, A_Workbuf => Workbuf);
            when 6 =>
               Status := T.K1 (Thing, A_Dst => Tok_View, A_Dst_Meta => Dst_Meta, A_Src => Src_View,
                               A_Src_Meta => Src_Meta, A_Workbuf => Workbuf);
            when 7 =>
               Status := T.K2 (Thing, A_Dst => Tok_View, A_Dst_Meta => Dst_Meta, A_Src => Src_View,
                               A_Src_Meta => Src_Meta, A_Workbuf => Workbuf);
            when 8 =>
               Status := T.K3 (Thing, A_Dst => Tok_View, A_Dst_Meta => Dst_Meta, A_Src => Src_View,
                               A_Src_Meta => Src_Meta, A_Workbuf => Workbuf);
            when 9 =>
               Status := T.K4 (Thing, A_Dst => Tok_View, A_Dst_Meta => Dst_Meta, A_Src => Src_View,
                               A_Src_Meta => Src_Meta, A_Workbuf => Workbuf);
            when others =>
               Status := T.K5 (Thing, A_Dst => Tok_View, A_Dst_Meta => Dst_Meta, A_Src => Src_View,
                               A_Src_Meta => Src_Meta, A_Workbuf => Workbuf);
         end case;
         Calls := Calls + 1;
         St := Status_Number (Status);
         Hash_64 (Call_Hash, St);
         Hash_64 (Call_Hash, Wuffs.U64 (Src_Meta.Ri));
         Hash_64 (Call_Hash, Wuffs.U64 (Dst_Meta.Wi));
         Written := Dst_Meta.Wi - Dst_Meta.Ri;
         for I in Dst_Meta.Ri .. Dst_Meta.Wi - 1 loop
            Hash_64 (Tok_Hash, Tok_View (Tok_View'First + I));
            Count := Count + 1;
         end loop;
         Dst_Meta.Ri := Dst_Meta.Wi;
         Tok.Compact (Tok_View, Dst_Meta, N);
         exit when St /= 1 and then St /= 2;
         if Src_Meta.Ri = Old_Ri and then Written = 0
           and then (In_Pos = Len or else Src_Meta.Wi = Src_Cap)
         then
            Stalled := Stalled + 1;
            exit when Stalled >= 3;
         else
            Stalled := 0;
         end if;
         exit when Calls >= Max_Calls;
      end loop;
      Ada.Text_IO.Put ("= f");
      Put_Number (Wuffs.U64 (F));
      Ada.Text_IO.Put (" seed");
      Put_Number (Wuffs.U64 (Seed));
      Ada.Text_IO.Put (" s");
      Put_Number (Wuffs.U64 (S.Src));
      Ada.Text_IO.Put (" d");
      Put_Number (Wuffs.U64 (S.Dst));
      Ada.Text_IO.Put (" calls=");
      Put_Number (Calls);
      Ada.Text_IO.Put (" status=");
      Put_Number (St);
      Ada.Text_IO.Put (" in=");
      Put_Number (Wuffs.U64 (In_Pos - (Src_Meta.Wi - Src_Meta.Ri)));
      Ada.Text_IO.Put (" tokens=");
      Put_Number (Count);
      Ada.Text_IO.Put (" tokhash=");
      Put_Hex_64 (Tok_Hash);
      Ada.Text_IO.Put (" callhash=");
      Put_Hex_64 (Call_Hash);
      Ada.Text_IO.Put (" sum=");
      Test_Support.Put_Hex (T.Get_Sum (Thing));
      Ada.Text_IO.New_Line;
      Test_Support.Check (True, "ran");
   end Run;

   procedure Check_Set_Quirk_Bytes is
      D : Wuffs.Runtime.Token_Decoder'Class renames Wuffs.Runtime.Token_Decoder'Class (Thing);
      Object : Wuffs.Bytes (0 .. Thing'Size / 8 - 1)
      with Import, Address => Thing'Address;
      Copy : Wuffs.Bytes (Object'Range);
      --  At the largest index that a Wuffs.Bytes can have, and at index 0.
      High : constant Wuffs.Bytes (Wuffs.Index'Last - 1 .. Wuffs.Index'Last) := [49, 52];
      Low  : constant Wuffs.Bytes (0 .. 0) := [52];
      St   : Wuffs.Status;

      function Step (Sum : Wuffs.U32; B : Wuffs.U8) return Wuffs.U32 is
        ((Sum xor Wuffs.U32 (B)) * 16#0100_0193#);

      --  A value that the Wuffs code rejects (not an argument error):
      --  "#bad argument", the object stays enabled, the selection is
      --  unchanged and every byte was read into the sum.
      procedure Bad (V : Wuffs.Bytes; What : String);

      procedure Bad (V : Wuffs.Bytes; What : String) is
         Sum : Wuffs.U32 := 0;
      begin
         T.Initialize (Thing);
         Test_Support.Check
           (D.Set_Quirk_U64 (A_Key => 1, A_Value => 2) = Wuffs.Ok_Status, What);
         for B of V loop
            Sum := Step (Sum, B);
         end loop;
         Test_Support.Check
           (D.Set_Quirk_Bytes (A_Key => 1, A_Value => V) = Wuffs.Base.Error_Bad_Argument,
            What, -1, ": not rejected");
         Test_Support.Check (T.Get_Sum (Thing) = Sum, What, -1, ": wrong sum");
         Test_Support.Check (D.Get_Quirk_U64 (1) = 2, What, -1, ": selection changed");
         Test_Support.Check
           (D.Set_Quirk_U64 (A_Key => 1, A_Value => 1) = Wuffs.Ok_Status,
            What, -1, ": disabled");
      end Bad;
   begin
      Bad ([1 .. 0 => 0], "set_quirk_bytes """"");
      Bad ([54], "set_quirk_bytes ""6""");
      Bad ([47], "set_quirk_bytes ""/""");
      Bad ([49, 50], "set_quirk_bytes ""12""");
      Bad ([48, 48], "set_quirk_bytes ""00""");
      Bad ([51, 32], "set_quirk_bytes ""3 """);
      Bad (High, "set_quirk_bytes at the highest index");

      --  Good values, at index 0 and at the highest index.
      T.Initialize (Thing);
      Test_Support.Check
        (D.Set_Quirk_Bytes (A_Key => 1, A_Value => Low) = Wuffs.Ok_Status
         and then D.Get_Quirk_U64 (1) = 4 and then T.Get_Sum (Thing) = Step (0, 52),
         "set_quirk_bytes ""4"" at index 0");
      Test_Support.Check
        (D.Set_Quirk_Bytes (A_Key => 1, A_Value => High (High'Last .. High'Last))
         = Wuffs.Ok_Status and then D.Get_Quirk (1) = 4,
         "set_quirk_bytes ""4"" at the highest index");
      --  Another key: nothing is read.
      T.Initialize (Thing);
      Test_Support.Check
        (D.Set_Quirk_Bytes (A_Key => 2, A_Value => Low) = Wuffs.Base.Error_Unsupported_Option
         and then T.Get_Sum (Thing) = 0,
         "set_quirk_bytes, key 2");
      --  The deprecated pair.
      Test_Support.Check
        (Thing.Set_Quirk (A_Key => 1, A_Value => 5) = Wuffs.Ok_Status
         and then Thing.Get_Quirk (1) = 5 and then Thing.Get_Quirk_U64 (1) = 5,
         "set_quirk (deprecated)");
      Test_Support.Check
        (Thing.Set_Quirk (A_Key => 1, A_Value => 6) = Wuffs.Base.Error_Unsupported_Option
         and then Thing.Get_Quirk (1) = 5,
         "set_quirk (deprecated) 6");

      --  The value in the object (its last byte, two bytes after the tag
      --  and Magic, all of it), directly and through the interface:
      --  rejected, the object is disabled and otherwise unchanged.
      for Where in 1 .. 3 loop
         for Via_Interface in Boolean loop
            declare
               First : constant Wuffs.Index :=
                 (case Where is when 1 => Object'Last, when 2 => 12, when others => 0);
               Last  : constant Wuffs.Index :=
                 (case Where is when 1 => Object'Last, when 2 => 13, when others => Object'Last);
            begin
               T.Initialize (Thing);
               St := Thing.Set_Quirk_U64 (A_Key => 1, A_Value => 3);
               Copy := Object;
               if Via_Interface then
                  St := D.Set_Quirk_Bytes (A_Key => 1, A_Value => Object (First .. Last));
               else
                  St := Thing.Set_Quirk_Bytes (A_Key => 1, A_Value => Object (First .. Last));
               end if;
               Test_Support.Check
                 (St = Wuffs.Base.Error_Bad_Argument,
                  "set_quirk_bytes in the object", Where, ": not rejected");
               Test_Support.Check
                 (Copy (0 .. 7) = Object (0 .. 7)
                  and then Copy (12 .. Copy'Last) = Object (12 .. Object'Last),
                  "set_quirk_bytes in the object", Where, ": changed");
               Test_Support.Check
                 (Thing.Set_Quirk_U64 (A_Key => 1, A_Value => 1)
                  = Wuffs.Base.Error_Disabled_By_Previous_Error,
                  "set_quirk_bytes in the object", Where, ": not disabled");
            end;
         end loop;
      end loop;
      --  An empty slice "in" the object holds no element of it: not an
      --  argument error (the Wuffs code rejects it, as any empty value).
      T.Initialize (Thing);
      Test_Support.Check
        (Thing.Set_Quirk_Bytes (A_Key => 1, A_Value => Object (20 .. 19))
         = Wuffs.Base.Error_Bad_Argument
         and then Thing.Set_Quirk_U64 (A_Key => 1, A_Value => 1) = Wuffs.Ok_Status,
         "set_quirk_bytes, empty in the object");
      T.Initialize (Thing);
   end Check_Set_Quirk_Bytes;

begin
   Check_Set_Quirk_Bytes;
   for F in 1 .. 10 loop
      for Seed in Wuffs.U32 range 0 .. Num_Seeds - 1 loop
         for S of Schedules loop
            Run (F, Seed, S);
         end loop;
      end loop;
   end loop;
   Ada.Text_IO.Put ("test_tokadv: runs:");
   Ada.Text_IO.Put_Line (Runs'Image);
   Test_Support.Finish ("test_tokadv");
end Test_Tokadv;
