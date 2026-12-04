--  The base-16, base-64 and integer sweeps: twins of sweep_base16,
--  sweep_base64, sweep_parse_int and sweep_render_int in oracle/oracle.c
--  (same cases, same random numbers, same digest).
--
--  The arrays passed to the library start at varying indices (0, 1000 or
--  2**62 - 200 - length), which the C cannot vary, to exercise the Ada's
--  index arithmetic; the digest does not depend on them.

with Interfaces;
with Wuffs;
with Wuffs.Base.Strconv;           use Wuffs.Base.Strconv;
with Wuffs.Base.Strconv.Base16;
with Wuffs.Base.Strconv.Base64;
with Wuffs.Base.Strconv.Int_Conv;
with Strconv_Oracle_Data;
with Strconv_Test_Support;         use Strconv_Test_Support;
with Strconv_Test_Buffers;         use Strconv_Test_Buffers;

procedure Test_Int_Sweeps is

   use Wuffs;
   package OD renames Strconv_Oracle_Data;
   use type Interfaces.Unsigned_8;
   use type Interfaces.Unsigned_32;
   use type Interfaces.Unsigned_64;

   type Transform is not null access procedure
     (Dst : in out Bytes; Src : Bytes; Src_Closed : Boolean; Options : U32;
      Result : out Transform_Output);

   --  C: run_transform.
   procedure Run_Transform
     (F : Transform; Src : Bytes; Dst_Len : Index; Closed : Boolean; Options : U32);

   procedure Run_Transform
     (F : Transform; Src : Bytes; Dst_Len : Index; Closed : Boolean; Options : U32)
   is
      procedure Act (S : Bytes; D : in out Bytes);
      procedure Act (S : Bytes; D : in out Bytes) is
         O : Transform_Output;
      begin
         F (D, S, Closed, Options, O);
         Mix_Status (O.Status);
         Mix (U64 (O.Num_Dst));
         Mix (U64 (O.Num_Src));
         Mix_Bytes (D);
      end Act;
   begin
      Placed (Src, Dst_Len, Act'Access);
      Count_Case;
   end Run_Transform;

   ------------
   -- Base16 --
   ------------

   Bad_Hex : constant array (Index range 0 .. 9) of U8 :=
     [Character'Pos ('g'), Character'Pos ('G'), Character'Pos (':'), Character'Pos ('/'),
      Character'Pos ('@'), Character'Pos ('`'), 16#00#, 16#FF#, Character'Pos (' '),
      Character'Pos ('x')];
   Hex : constant String := "0123456789abcdefABCDEF";

   procedure Fill_Base16 (Src : out Bytes; Fn : Natural; Valid : Boolean);

   procedure Fill_Base16 (Src : out Bytes; Fn : Natural; Valid : Boolean) is
      R : U8;
      I : Index;
   begin
      for K in Src'Range loop
         I := K - Src'First;
         R := U8 (Interfaces.Shift_Right (Rnd, 56));
         if not Valid or else Fn >= 2 then
            Src (K) := R;
         elsif Fn = 1 and then I mod 4 = 0 then
            Src (K) := Character'Pos ('\');
         elsif Fn = 1 and then I mod 4 = 1 then
            Src (K) := Character'Pos ('x');
         else
            Src (K) := Character'Pos (Hex (Hex'First + Integer (R mod 22)));
         end if;
      end loop;
   end Fill_Base16;

   procedure Sweep_Base16;

   procedure Sweep_Base16 is
      Fs : constant array (0 .. 3) of Transform :=
        [Base16.Decode2'Access, Base16.Decode4'Access,
         Base16.Encode2'Access, Base16.Encode4'Access];
      Opts : constant array (Index range 0 .. 1) of U32 := [16#0000_0000#, 16#FFFF_FFFF#];
      Max_Dst, Num_Modes : Index;
   begin
      Start (1);
      for Fn in 0 .. 3 loop
         for Len in Index range 0 .. 64 loop
            Max_Dst := (case Fn is
                           when 0 => Len / 2 + 2,
                           when 1 => Len / 4 + 2,
                           when 2 => 2 * Len + 3,
                           when others => 4 * Len + 3);
            Num_Modes := 2 + (if Fn < 2 then Len else 0);
            for Mode in 0 .. Num_Modes - 1 loop
               declare
                  Store : Bytes (0 .. 63);
                  Src   : Bytes renames Store (0 .. Len - 1);
               begin
                  Fill_Base16 (Src, Fn, Mode /= 0);
                  if Mode >= 2 then
                     Src (Mode - 2) := Bad_Hex ((Mode - 2) mod 10);
                  end if;
                  for Dst_Len in 0 .. Max_Dst loop
                     for Closed in Boolean loop
                        Run_Transform (Fs (Fn), Src, Dst_Len, Closed,
                                       Opts ((Dst_Len + Mode) mod 2));
                     end loop;
                  end loop;
               end;
            end loop;
            Mark (OD.Base16_Marks, "Base16");
         end loop;
      end loop;
      Finish ("Base16", OD.Base16, OD.Base16_Cases);
   end Sweep_Base16;

   ------------
   -- Base64 --
   ------------

   B64_Std : constant String :=
     "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
   B64_URL : constant String :=
     "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
   Bad_B64 : constant array (Index range 0 .. 9) of U8 :=
     [Character'Pos ('='), Character'Pos ('*'), Character'Pos (' '), 10, 16#00#,
      16#80#, Character'Pos ('-'), Character'Pos ('+'), Character'Pos ('_'),
      Character'Pos ('/')];
   B64_Opts : constant array (0 .. 9) of U32 :=
     [16#0000_0000#, 16#0000_0001#, 16#0000_0002#, 16#0000_0003#, 16#0000_0100#,
      16#0000_0101#, 16#0000_0102#, 16#0000_0103#, 16#FFFF_FFFF#, 16#8000_0000#];

   procedure Fill_Base64 (Src : out Bytes; Options : U32; Mode : Natural);

   procedure Fill_Base64 (Src : out Bytes; Options : U32; Mode : Natural) is
      URL : constant Boolean := (Options and 16#100#) /= 0;
      function Own (K : U64) return U8 is
        (Character'Pos (if URL then B64_URL (1 + Integer (K)) else B64_Std (1 + Integer (K))));
      function Other (K : U64) return U8 is
        (Character'Pos (if URL then B64_Std (1 + Integer (K)) else B64_URL (1 + Integer (K))));
      R   : U64;
      N   : constant Index := Src'Length;
      F   : constant Index := Src'First;
   begin
      for K in Src'Range loop
         R := Interfaces.Shift_Right (Rnd, 56);
         Src (K) := (case Mode is
                        when 0 => U8 (R),
                        when 2 => Other (R mod 64),
                        when others => Own (R mod 64));
      end loop;
      if Mode = 3 and then N > 0 then
         case N mod 4 is
            when 2 =>
               Src (F + N - 1) := Own (Interfaces.Shift_Right (Rnd, 56) mod 4 * 16);
            when 3 =>
               Src (F + N - 1) := Own (Interfaces.Shift_Right (Rnd, 56) mod 16 * 4);
            when 0 =>
               R := Interfaces.Shift_Right (Rnd, 56);
               if (R and 1) /= 0 then
                  Src (F + N - 1) := Character'Pos ('=');
                  Src (F + N - 2) := Own (Interfaces.Shift_Right (R, 1) mod 16 * 4);
               elsif (R and 2) /= 0 then
                  Src (F + N - 1) := Character'Pos ('=');
                  Src (F + N - 2) := Character'Pos ('=');
                  Src (F + N - 3) := Own (Interfaces.Shift_Right (R, 2) mod 4 * 16);
               end if;
            when others =>
               null;
         end case;
      end if;
   end Fill_Base64;

   procedure Sweep_Base64;

   procedure Sweep_Base64 is
      Options : U32;
      Max_Dst : Index;
   begin
      Start (2);
      for O in B64_Opts'Range loop
         Options := B64_Opts (O);
         for Len in Index range 0 .. 64 loop
            declare
               Store : Bytes (0 .. 63);
               Src   : Bytes renames Store (0 .. Len - 1);
            begin
               for K in Src'Range loop
                  Src (K) := U8 (Interfaces.Shift_Right (Rnd, 56));
               end loop;
               Max_Dst := (Len + 2) / 3 * 4 + 3;
               for Dst_Len in 0 .. Max_Dst loop
                  for Closed in Boolean loop
                     Run_Transform (Base64.Encode'Access, Src, Dst_Len, Closed, Options);
                  end loop;
               end loop;
            end;
         end loop;
         Mark (OD.Base64_Marks, "Base64 encode");
         for Len in Index range 0 .. 64 loop
            Max_Dst := Len / 4 * 3 + 3;
            for Mode in 0 .. 4 + Len - 1 loop
               declare
                  Store : Bytes (0 .. 63);
                  Src   : Bytes renames Store (0 .. Len - 1);
               begin
                  Fill_Base64 (Src, Options, (if Mode < 4 then Natural (Mode) else 3));
                  if Mode >= 4 then
                     Src (Mode - 4) := Bad_B64 ((Mode - 4) mod 10);
                  end if;
                  for Dst_Len in 0 .. Max_Dst loop
                     for Closed in Boolean loop
                        Run_Transform (Base64.Decode'Access, Src, Dst_Len, Closed, Options);
                     end loop;
                  end loop;
               end;
            end loop;
            Mark (OD.Base64_Marks, "Base64 decode");
         end loop;
      end loop;
      Finish ("Base64", OD.Base64, OD.Base64_Cases);
   end Sweep_Base64;

   ---------------
   -- Parse_Int --
   ---------------

   --  C: g_parse_opts.  Every combination of ALLOW_MULTIPLE_LEADING_ZEROES,
   --  ALLOW_UNDERSCORES, ALLOW_0D_PREFIX and ALLOW_0X_PREFIX; then the
   --  reserved 0b and 0o bits alone, every bit but the two prefix bits,
   --  every bit but those of the first two options, and every bit.
   Parse_Opts : constant array (0 .. 19) of U32 :=
     [16#0000_0000#, 16#0000_0001#, 16#0000_0002#, 16#0000_0003#, 16#0000_0200#,
      16#0000_0201#, 16#0000_0202#, 16#0000_0203#, 16#0000_0800#, 16#0000_0801#,
      16#0000_0802#, 16#0000_0803#, 16#0000_0A00#, 16#0000_0A01#, 16#0000_0A02#,
      16#0000_0A03#, 16#0000_0500#, 16#FFFF_F5FF#, 16#FFFF_FFFC#, 16#FFFF_FFFF#];

   --  C's (uint64_t) of an int64_t.
   function From_I64 (V : Interfaces.Integer_64) return U64 is
     (if Interfaces."<" (V, 0) then 0 - Int_Conv.Magnitude (V) else U64 (V));

   procedure Parse_Ints (P : Bytes);

   procedure Parse_Ints (P : Bytes) is
      procedure Act (S : Bytes; D : in out Bytes);
      procedure Act (S : Bytes; D : in out Bytes) is
         pragma Unreferenced (D);
         U : Result_U64;
         I : Result_I64;
      begin
         for O of Parse_Opts loop
            U := Int_Conv.Parse_Number_U64 (S, O);
            Mix_Status (U.Status);
            Mix (U.Value);
            I := Int_Conv.Parse_Number_I64 (S, O);
            Mix_Status (I.Status);
            Mix (From_I64 (I.Value));
            Count_Case;
         end loop;
      end Act;
   begin
      if P'Length > Src_Lo'Length then
         declare
            D : Bytes (1 .. 0);
         begin
            Act (P, D);
         end;
      else
         Placed (P, 0, Act'Access);
      end if;
   end Parse_Ints;

   Int_Alphabet : constant String := "0123456789aAfFgxXdD_+- .,";

   function Int_Char (K : U64) return U8 is
     (if K < 25 then Character'Pos (Int_Alphabet (1 + Integer (K)))
      elsif K = 25 then 16#80# else 16#FF#);

   --  C: g_int_boundaries and the prefixes of sweep_parse_int, each
   --  followed by a '|'.
   Boundaries : constant String :=
     "0|1|7|9|10|99|100|4294967295|4294967296|"
     & "9223372036854775806|9223372036854775807|9223372036854775808|"
     & "9223372036854775809|9223372036854775810|1844674407370955161|"
     & "1844674407370955162|18446744073709551605|18446744073709551609|"
     & "18446744073709551610|18446744073709551614|18446744073709551615|"
     & "18446744073709551616|18446744073709551619|18446744073709551620|"
     & "18446744073709551625|19999999999999999999|99999999999999999999|"
     & "184467440737095516150|184467440737095516159|0x0|0x7FFFFFFFFFFFFFFF|"
     & "0x8000000000000000|0x8000000000000001|0xFFFFFFFFFFFFFFFF|"
     & "0x0FFFFFFFFFFFFFFFF|0x10000000000000000|0x1000000000000000|"
     & "0xfedcba9876543210|0Xabcdef|0d0|0d18446744073709551615|"
     & "0D18446744073709551616|0d9223372036854775808|";
   Prefixes : constant String := "|+|-|_|0|-_0_|";

   --  The I'th '|'-terminated field of List (from 0): its bounds.
   procedure Field (List : String; I : Natural; First, Last : out Natural);

   procedure Field (List : String; I : Natural; First, Last : out Natural) is
      K : Natural := 0;
   begin
      First := List'First;
      for J in List'Range loop
         if List (J) = '|' then
            if K = I then
               Last := J - 1;
               return;
            end if;
            K := K + 1;
            First := J + 1;
         end if;
      end loop;
      raise Program_Error;
   end Field;


   procedure Sweep_Parse_Int;

   procedure Sweep_Parse_Int is
      Buf   : Bytes (0 .. 127);
      Tmp   : Bytes (0 .. 127);
      Total : U64;
      X     : U64;
      N     : Index;
      R     : U64;
      TF, TL, PF, PL : Natural;
   begin
      Start (3);

      for Len in Index range 0 .. 3 loop
         Total := 27 ** Natural (Len);
         for K in 0 .. Total - 1 loop
            X := K;
            for I in 0 .. Len - 1 loop
               Buf (I) := Int_Char (X mod 27);
               X := X / 27;
            end loop;
            Parse_Ints (Buf (0 .. Len - 1));
         end loop;
         Mark (OD.Parse_Int_Marks, "Parse_Int short strings");
      end loop;

      for B in 0 .. 42 loop
         for P in 0 .. 5 loop
            Field (Boundaries, B, TF, TL);
            Field (Prefixes, P, PF, PL);
            N := Index (PL + 1 - PF) + Index (TL + 1 - TF);
            Set (Buf (0 .. Index (PL + 1 - PF) - 1), Prefixes (PF .. PL));
            Set (Buf (Index (PL + 1 - PF) .. N - 1), Boundaries (TF .. TL));
            for Cut in 0 .. N loop
               Parse_Ints (Buf (0 .. Cut - 1));
            end loop;
            for At_Pos in 0 .. N loop
               for U in Index range 1 .. 2 loop
                  Tmp (0 .. At_Pos - 1) := Buf (0 .. At_Pos - 1);
                  Tmp (At_Pos .. At_Pos + U - 1) := [others => Character'Pos ('_')];
                  Tmp (At_Pos + U .. N + U - 1) := Buf (At_Pos .. N - 1);
                  Parse_Ints (Tmp (0 .. N + U - 1));
               end loop;
            end loop;
         end loop;
         Mark (OD.Parse_Int_Marks, "Parse_Int boundaries");
      end loop;

      for K in 0 .. 99_999 loop
         N := Index (Pick (41));
         for I in 0 .. N - 1 loop
            R := Pick (64);
            Buf (I) := (if R < 30 then Character'Pos ('0') + U8 (R mod 10)
                        else Int_Char (Pick (27)));
         end loop;
         Parse_Ints (Buf (0 .. N - 1));
         if K mod 5000 = 4999 then
            Mark (OD.Parse_Int_Marks, "Parse_Int random strings");
         end if;
      end loop;

      for K in 0 .. 19_999 loop
         N := Index (Pick (41));
         for I in 0 .. N - 1 loop
            Buf (I) := U8 (Interfaces.Shift_Right (Rnd, 56));
         end loop;
         Parse_Ints (Buf (0 .. N - 1));
      end loop;
      Mark (OD.Parse_Int_Marks, "Parse_Int random bytes");

      begin
         for Len in Index range 16#F_FFFE# .. 16#10_0001# loop
            Big (0 .. Len - 1) := [others => Character'Pos ('0')];
            Big (Len - 1) := Character'Pos ('1');
            Parse_Ints (Big (0 .. Len - 1));
            Big (0 .. Len - 1) := [others => Character'Pos ('_')];
            Big (0) := Character'Pos ('1');
            Parse_Ints (Big (0 .. Len - 1));
         end loop;
      end;
      Mark (OD.Parse_Int_Marks, "Parse_Int long strings");

      Finish ("Parse_Int", OD.Parse_Int, OD.Parse_Int_Cases);
   end Sweep_Parse_Int;

   ----------------
   -- Render_Int --
   ----------------

   Render_Opts : constant array (0 .. 5) of U32 :=
     [16#0000_0000#, 16#0000_0100#, 16#0000_0200#, 16#0000_0300#,
      16#FFFF_FFFF#, 16#FFFF_FCFF#];

   function To_I64 (X : U64) return Interfaces.Integer_64 is
     (if X < 2 ** 63 then Interfaces.Integer_64 (X)
      else Interfaces."+" (Interfaces.Integer_64'First, Interfaces.Integer_64 (X - 2 ** 63)));

   procedure Render_Ints (X : U64);

   procedure Render_Ints (X : U64) is
      Empty : constant Bytes (1 .. 0) := [others => 0];
      Opt   : U32;

      procedure Act_U64 (S : Bytes; D : in out Bytes);
      procedure Act_U64 (S : Bytes; D : in out Bytes) is
         pragma Unreferenced (S);
         N : Index;
      begin
         Int_Conv.Render_Number_U64 (D, X, Opt, N);
         Mix (U64 (N));
         Mix_Bytes (D);
      end Act_U64;

      procedure Act_I64 (S : Bytes; D : in out Bytes);
      procedure Act_I64 (S : Bytes; D : in out Bytes) is
         pragma Unreferenced (S);
         N : Index;
      begin
         Int_Conv.Render_Number_I64 (D, To_I64 (X), Opt, N);
         Mix (U64 (N));
         Mix_Bytes (D);
      end Act_I64;
   begin
      for O of Render_Opts loop
         Opt := O;
         for Dst_Len in Index range 0 .. 24 loop
            Placed (Empty, Dst_Len, Act_U64'Access);
            Placed (Empty, Dst_Len, Act_I64'Access);
            Count_Case;
         end loop;
      end loop;
   end Render_Ints;

   procedure Sweep_Render_Int;

   procedure Sweep_Render_Int is
      P10 : U64 := 1;
      P2  : U64;
      R   : U64;
      Amount : Natural;
   begin
      Start (4);
      for I in 0 .. 19 loop
         for D in U64'(0) .. 2 loop
            Render_Ints (P10 + D - 1);
            Render_Ints (0 - (P10 + D - 1));
         end loop;
         P10 := P10 * 10;
      end loop;
      for I in 0 .. 63 loop
         P2 := Interfaces.Shift_Left (1, I);
         for D in U64'(0) .. 2 loop
            Render_Ints (P2 + D - 1);
            Render_Ints (0 - (P2 + D - 1));
         end loop;
      end loop;
      Mark (OD.Render_Int_Marks, "Render_Int boundaries");
      for K in 0 .. 19_999 loop
         R := Rnd;
         --  (Not Shift_Right (R, Natural (Pick (64))): with -gnatp, GNAT 16
         --  evaluates a shift amount with side effects twice.)
         Amount := Natural (Pick (64));
         Render_Ints (Interfaces.Shift_Right (R, Amount));
         if K mod 2000 = 1999 then
            Mark (OD.Render_Int_Marks, "Render_Int random");
         end if;
      end loop;
      Finish ("Render_Int", OD.Render_Int, OD.Render_Int_Cases);
   end Sweep_Render_Int;

begin
   Sweep_Base16;
   Sweep_Base64;
   Sweep_Parse_Int;
   Sweep_Render_Int;
end Test_Int_Sweeps;
