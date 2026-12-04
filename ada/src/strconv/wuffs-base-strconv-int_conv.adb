with Wuffs.Base.Strconv.Tables;

package body Wuffs.Base.Strconv.Int_Conv with SPARK_Mode is

   pragma Assertion_Policy (Ignore);

   use Tables;

   function Bad_Argument return Result_U64 is (Status => Error_Bad_Argument, Value => 0);
   function Out_Of_Bounds return Result_U64 is (Status => Error_Out_Of_Bounds, Value => 0);

   function Is_Byte (B : U8; C : Character) return Boolean is (B = Character'Pos (C));

   ----------------------
   -- Parse_Number_U64 --
   ----------------------

   --  The C's labels "decimal" and "hexadecimal" are the local functions
   --  Decimal and Hexadecimal, each called with the position of the first
   --  digit, which (unlike before upstream commit 9d41525a) is always
   --  inside S: their precondition.  Positions P are counts from S'First,
   --  as C's p - s.ptr; Q is S'Length, as C's q - s.ptr.

   function Parse_Number_U64 (S : Bytes; Options : U32) return Result_U64 is
      Underscores : constant Boolean := Has (Options, Parse_Number_XXX_Allow_Underscores);
      Leading_Zeroes : constant Boolean :=
        Has (Options, Parse_Number_XXX_Allow_Multiple_Leading_Zeroes);
      Q : constant Offset := S'Length;
      P : Offset := 0;

      function At_P (K : Offset) return U8 is (S (S'First + K))
      with Pre => K in 0 .. Q - 1;

      function Decimal (From : Offset) return Result_U64 with
        Pre  => From in 0 .. Q - 1,
        Post => Is_Parse_Status (Decimal'Result.Status)
          and then Decimal'Result.Status /= Error_Bad_Argument_Length_Too_Long
          and then (if Decimal'Result.Status /= Ok_Status then Decimal'Result.Value = 0);

      function Hexadecimal (From : Offset) return Result_U64 with
        Pre  => From in 0 .. Q - 1,
        Post => Is_Parse_Status (Hexadecimal'Result.Status)
          and then Hexadecimal'Result.Status /= Error_Bad_Argument_Length_Too_Long
          and then (if Hexadecimal'Result.Status /= Ok_Status then Hexadecimal'Result.Value = 0);

      function Decimal (From : Offset) return Result_U64 is
         --  UINT64_MAX is 18446744073709551615, which is ((10 * Max10) + Max1).
         Max10 : constant U64 := 1844674407370955161;
         Max1  : constant U8 := 5;
         V     : U64 := U64 (Decimal_Digits (At_P (From)));
         Digit : U8;
      begin
         if V = 0 then
            return Bad_Argument;
         end if;
         V := V and 16#0F#;
         for K in From + 1 .. Q - 1 loop
            if Is_Byte (At_P (K), '_') and then Underscores then
               null;
            else
               Digit := Decimal_Digits (At_P (K));
               if Digit = 0 then
                  return Bad_Argument;
               end if;
               Digit := Digit and 16#0F#;
               if V > Max10 or else (V = Max10 and then Digit > Max1) then
                  return Out_Of_Bounds;
               end if;
               V := 10 * V + U64 (Digit);
            end if;
         end loop;
         return (Status => Ok_Status, Value => V);
      end Decimal;

      function Hexadecimal (From : Offset) return Result_U64 is
         V     : U64 := U64 (Hexadecimal_Digits (At_P (From)));
         Digit : U8;
      begin
         if V = 0 then
            return Bad_Argument;
         end if;
         V := V and 16#0F#;
         for K in From + 1 .. Q - 1 loop
            if Is_Byte (At_P (K), '_') and then Underscores then
               null;
            else
               Digit := Hexadecimal_Digits (At_P (K));
               if Digit = 0 then
                  return Bad_Argument;
               end if;
               Digit := Digit and 16#0F#;
               if Interfaces.Shift_Right (V, 60) /= 0 then
                  return Out_Of_Bounds;
               end if;
               V := Interfaces.Shift_Left (V, 4) or U64 (Digit);
            end if;
         end loop;
         return (Status => Ok_Status, Value => V);
      end Hexadecimal;

      --  Advances P past any underscores (C: the ALLOW_UNDERSCORES loops).
      procedure Skip_Underscores with
        Pre  => P in 0 .. Q,
        Post => P in P'Old .. Q;

      procedure Skip_Underscores is
      begin
         if Underscores then
            while P < Q and then Is_Byte (At_P (P), '_') loop
               pragma Loop_Invariant (P in P'Loop_Entry .. Q - 1);
               pragma Loop_Variant (Increases => P);
               P := P + 1;
            end loop;
         end if;
      end Skip_Underscores;

   begin
      if S'Length > Parse_Number_Slice_Len_Max_Incl then
         return (Status => Error_Bad_Argument_Length_Too_Long, Value => 0);
      end if;

      Skip_Underscores;

      if P >= Q then
         return Bad_Argument;

      elsif Is_Byte (At_P (P), '0') then
         P := P + 1;
         if P >= Q then
            return (Status => Ok_Status, Value => 0);
         end if;

         if Underscores and then Is_Byte (At_P (P), '_') then
            P := P + 1;
            while P < Q loop
               pragma Loop_Invariant (P in 1 .. Q - 1);
               pragma Loop_Variant (Increases => P);
               if not Is_Byte (At_P (P), '_') then
                  if Leading_Zeroes then
                     return Decimal (P);
                  end if;
                  return Bad_Argument;
               end if;
               P := P + 1;
            end loop;
            return (Status => Ok_Status, Value => 0);
         end if;

         if Is_Byte (At_P (P), 'x') or else Is_Byte (At_P (P), 'X') then
            P := P + 1;
            Skip_Underscores;
            if P < Q and then Has (Options, Parse_Number_IXX_Allow_0X_Prefix) then
               return Hexadecimal (P);
            end if;
            return Bad_Argument;

         elsif Is_Byte (At_P (P), 'd') or else Is_Byte (At_P (P), 'D') then
            P := P + 1;
            Skip_Underscores;
            if P < Q and then Has (Options, Parse_Number_IXX_Allow_0D_Prefix) then
               return Decimal (P);
            end if;
            return Bad_Argument;
         end if;

         if Leading_Zeroes then
            return Decimal (P);
         end if;
         return Bad_Argument;
      end if;

      return Decimal (P);
   end Parse_Number_U64;

   ----------------------
   -- Parse_Number_I64 --
   ----------------------

   function Parse_Number_I64 (S : Bytes; Options : U32) return Result_I64 is
      P        : Offset := 0;
      Negative : Boolean := False;
      R        : Result_U64;
   begin
      if Has (Options, Parse_Number_XXX_Allow_Underscores) then
         while P < S'Length and then S (S'First + P) = Character'Pos ('_') loop
            pragma Loop_Invariant (P in 0 .. S'Length - 1);
            pragma Loop_Variant (Increases => P);
            P := P + 1;
         end loop;
      end if;

      if P >= S'Length then
         return (Status => Error_Bad_Argument, Value => 0);
      elsif S (S'First + P) = Character'Pos ('-') then
         P := P + 1;
         Negative := True;
      elsif S (S'First + P) = Character'Pos ('+') then
         P := P + 1;
      end if;

      R := Parse_Number_U64 (S (S'First + P .. S'Last), Options);
      if R.Status /= Ok_Status then
         return (Status => R.Status, Value => 0);
      elsif Negative then
         if R.Value < 16#8000_0000_0000_0000# then
            return (Status => Ok_Status, Value => -Interfaces.Integer_64 (R.Value));
         elsif R.Value = 16#8000_0000_0000_0000# then
            return (Status => Ok_Status, Value => Interfaces.Integer_64'First);
         end if;
         return (Status => Error_Out_Of_Bounds, Value => 0);
      elsif R.Value > 16#7FFF_FFFF_FFFF_FFFF# then
         return (Status => Error_Out_Of_Bounds, Value => 0);
      else
         return (Status => Ok_Status, Value => Interfaces.Integer_64 (R.Value));
      end if;
   end Parse_Number_I64;

   -------------------
   -- Render_Number --
   -------------------

   --  Decimal_Length (V) = Decimal_Length (V / 100) + 2 for V >= 100.
   procedure Lemma_Length_Div_100 (V : U64) with
     Ghost,
     Pre  => V >= 100,
     Post => Decimal_Length (V) = Decimal_Length (V / 100) + 2;

   procedure Lemma_Length_Div_100 (V : U64) is null;

   --  Proved on its own: in Render's context the provers need many steps
   --  for it.
   procedure Lemma_Mod_100 (V : U64) with
     Ghost,
     Post => V mod 100 <= 99;

   procedure Lemma_Mod_100 (V : U64) is null;

   --  C: wuffs_private_impl__render_number_u64: the digits are made right to
   --  left in Buf (C: buf), two at a time from First_Hundred, then copied.
   procedure Render (Dst : in out Bytes; X : U64; Options : U32; Neg : Boolean;
                     N : out Element_Count)
   with
     Always_Terminates,
     Post => N <= U64_Byte_Length_Max_Incl
       and then N <= Dst'Length
       and then N = (if Dst'Length >= Rendered_Length (X, Neg, Options)
                     then Rendered_Length (X, Neg, Options) else 0)
       and then Unchanged_Outside_Rendered (Dst, Dst'Old, N, Options);

   procedure Render (Dst : in out Bytes; X : U64; Options : U32; Neg : Boolean;
                     N : out Element_Count)
   is
      Buf : Bytes (0 .. U64_Byte_Length_Max_Incl - 1) := [others => 0];
      Pos : Index := Buf'Last + 1;  --  C: ptr - &buf[0]
      V   : U64 := X;
      I   : Index;
      Len : Element_Count;
      At_Right : constant Boolean := Has (Options, Render_Number_XXX_Align_Right);
   begin
      while V >= 100 loop
         pragma Loop_Invariant
           (Buf'Last + 1 - Pos + Decimal_Length (V) = Decimal_Length (X)
            and then Pos in 3 .. Buf'Last + 1);
         pragma Loop_Variant (Decreases => V);
         Lemma_Length_Div_100 (V);
         Lemma_Mod_100 (V);
         I := 2 * Index (V mod 100);
         V := V / 100;
         Pos := Pos - 2;
         Buf (Pos) := First_Hundred (I);
         Buf (Pos + 1) := First_Hundred (I + 1);
      end loop;

      if V < 10 then
         Pos := Pos - 1;
         Buf (Pos) := Character'Pos ('0') + U8 (V);
      else
         I := Index (V * 2);
         Pos := Pos - 2;
         Buf (Pos) := First_Hundred (I);
         Buf (Pos + 1) := First_Hundred (I + 1);
      end if;

      if Neg then
         Pos := Pos - 1;
         Buf (Pos) := Character'Pos ('-');
      elsif Has (Options, Render_Number_XXX_Leading_Plus_Sign) then
         Pos := Pos - 1;
         Buf (Pos) := Character'Pos ('+');
      end if;

      Len := Buf'Last + 1 - Pos;
      pragma Assert (Len = Rendered_Length (X, Neg, Options));
      if Len > Dst'Length then
         N := 0;
         return;
      end if;

      declare
         Base : constant Index := (if At_Right then Dst'Last + 1 - Len else Dst'First);
      begin
         for K in 0 .. Len - 1 loop
            Dst (Base + K) := Buf (Pos + K);
            pragma Loop_Invariant
              (for all J in Dst'Range =>
                 (if J < Base or else J > Base + K then Dst (J) = Dst'Loop_Entry (J)));
         end loop;
      end;
      N := Len;
   end Render;

   procedure Render_Number_U64
     (Dst     : in out Bytes;
      X       : U64;
      Options : U32;
      N       : out Element_Count)
   is
   begin
      Render (Dst, X, Options, False, N);
   end Render_Number_U64;

   procedure Render_Number_I64
     (Dst     : in out Bytes;
      X       : Interfaces.Integer_64;
      Options : U32;
      N       : out Element_Count)
   is
   begin
      --  C: u = (uint64_t)x, negated as 1 + ~u if x < 0: that is Magnitude.
      Render (Dst, Magnitude (X), Options, X < 0, N);
   end Render_Number_I64;

end Wuffs.Base.Strconv.Int_Conv;
