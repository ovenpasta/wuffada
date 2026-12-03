with Wuffs.Base.Strconv.F64_Fast;
with Wuffs.Base.Strconv.F64_Slow;
with Wuffs.Base.Strconv.HPD;
with Wuffs.Base.Strconv.HPD.Just_Enough;
with Wuffs.Base.Strconv.HPD.Rendering;
with Wuffs.Base.Strconv.HPD.Shifts;

package body Wuffs.Base.Strconv.Float_Conv with SPARK_Mode is

   pragma Assertion_Policy (Ignore);

   use F64_Fast;
   use F64_Slow;
   use HPD;
   use HPD.Just_Enough;
   use HPD.Rendering;
   use HPD.Shifts;

   function Shr (X : U64; N : Natural) return U64 renames Interfaces.Shift_Right;

   function Is_Byte (B : U8; C : Character) return Boolean is (B = Character'Pos (C));

   --  C: wuffs_private_impl__is_decimal_digit.
   function Is_Decimal_Digit (B : U8) return Boolean is
     (B in Character'Pos ('0') .. Character'Pos ('9'));

   Sign_Bit : constant U64 := 16#8000_0000_0000_0000#;

   Render_Number_FXX_Exponent_Absent_Or_Present : constant U32 :=
     Render_Number_FXX_Exponent_Absent or Render_Number_FXX_Exponent_Present;

   ----------------------
   -- Parse_Number_F64 --
   ----------------------

   --  C's fast path works on z, a NUL-terminated copy of S (when S is
   --  shorter than 256 bytes), so that "*p is a digit" needs no bounds
   --  test.  Here Peek (K) is z[K]: S (S'First + K) for K < S'Length and 0
   --  for K = S'Length.  Every position the C reaches is at most
   --  S'Length (the walk stops at the NUL), and so is every K here.
   procedure Fast_Path (S : Bytes; Options : U32; Result : out Result_F64; Done : out Boolean)
   with
     Pre  => S'Length < 256,
     Post => (if Done then Result.Status = Ok_Status)
       and then (if S'Length = 0 then not Done);

   procedure Fast_Path (S : Bytes; Options : U32; Result : out Result_F64; Done : out Boolean) is
      Len : constant Offset := S'Length;

      function Peek (K : Offset) return U8 is (if K < Len then S (S'First + K) else 0)
      with Pre => K in 0 .. Len;

      function Digit_At (K : Offset) return U64 is (U64 (Peek (K) - Character'Pos ('0')))
      with Pre  => K in 0 .. Len and then Is_Decimal_Digit (Peek (K)),
           Post => Digit_At'Result <= 9;

      --  The same digit as an Integer, for the exponent (C: int32_t).
      function Exp_Digit_At (K : Offset) return Integer is
        (Integer (Peek (K)) - Character'Pos ('0'))
      with Pre  => K in 0 .. Len and then Is_Decimal_Digit (Peek (K)),
           Post => Exp_Digit_At'Result in 0 .. 9;

      Sep : constant U8 :=
        (if Has (Options, Parse_Number_FXX_Decimal_Separator_Is_A_Comma)
         then Character'Pos (',') else Character'Pos ('.'));

      P        : Offset := 0;
      Negative : Boolean;
      Start    : Offset;
      Man      : U64;
      Exp10    : Integer := 0;
      First_After_Separator : Offset;
      Digit_Count : Offset;
      Exp_Sign : Integer range -1 .. 1;
      Exp_Num  : Integer;
      Q        : Offset;
      R        : EL_Result;
   begin
      Result := (Status => Ok_Status, Bits => 0);
      Done := False;

      --  Look for a leading minus sign.  (A plus sign is left to the
      --  fallback, as in the C.)
      Negative := Is_Byte (Peek (P), '-');
      if Negative then
         P := P + 1;
      end if;
      Start := P;

      --  Walk the "d"s before a '.', 'E', NUL byte, etc.  If it starts
      --  with '0', it must be a single '0'.  Man may overflow (wrap); that
      --  is detected below, as in the C.
      if Is_Byte (Peek (P), '0') then
         Man := 0;
         P := P + 1;
         if Is_Decimal_Digit (Peek (P)) then
            return;  --  goto fallback
         end if;
      elsif Is_Decimal_Digit (Peek (P)) then
         Man := Digit_At (P);
         P := P + 1;
         while Is_Decimal_Digit (Peek (P)) loop
            pragma Loop_Invariant (P in Start + 1 .. Len - 1);
            pragma Loop_Variant (Increases => P);
            Man := 10 * Man + Digit_At (P);
            P := P + 1;
         end loop;
      else
         return;  --  goto fallback
      end if;

      --  Walk the "d"s after the optional decimal separator.
      if Peek (P) = Sep then
         P := P + 1;
         First_After_Separator := P;
         if not Is_Decimal_Digit (Peek (P)) then
            return;  --  goto fallback
         end if;
         Man := 10 * Man + Digit_At (P);
         P := P + 1;
         while Is_Decimal_Digit (Peek (P)) loop
            pragma Loop_Invariant (P in First_After_Separator + 1 .. Len - 1);
            pragma Loop_Variant (Increases => P);
            Man := 10 * Man + Digit_At (P);
            P := P + 1;
         end loop;
         Exp10 := Integer (First_After_Separator - P);
      end if;

      --  Count the "d"s and the '.' (off by one with a separator, as in
      --  the C).
      Digit_Count := P - Start;

      --  Update exp10 for the optional exponent, starting with 'E' or 'e'.
      if (Peek (P) or 16#20#) = Character'Pos ('e') then
         P := P + 1;
         Exp_Sign := +1;
         if Is_Byte (Peek (P), '-') then
            P := P + 1;
            Exp_Sign := -1;
         elsif Is_Byte (Peek (P), '+') then
            P := P + 1;
         end if;
         if not Is_Decimal_Digit (Peek (P)) then
            return;  --  goto fallback
         end if;
         Exp_Num := Exp_Digit_At (P);
         P := P + 1;
         if Is_Decimal_Digit (Peek (P)) then
            Exp_Num := 10 * Exp_Num + Exp_Digit_At (P);
            P := P + 1;
         end if;
         if Is_Decimal_Digit (Peek (P)) then
            Exp_Num := 10 * Exp_Num + Exp_Digit_At (P);
            P := P + 1;
         end if;
         while Is_Decimal_Digit (Peek (P)) loop
            pragma Loop_Invariant
              (P in 1 .. Len - 1 and then Exp_Num in 0 .. 999 + 10 * 16#100_0000#);
            pragma Loop_Variant (Increases => P);
            if Exp_Num > 16#100_0000# then
               return;  --  goto fallback
            end if;
            Exp_Num := 10 * Exp_Num + Exp_Digit_At (P);
            P := P + 1;
         end loop;
         Exp10 := Exp10 + Exp_Sign * Exp_Num;
      end if;

      --  The Wuffs API is that the original slice has no trailing data.
      if P /= Len then
         return;  --  goto fallback
      end if;

      --  Check that Man has not overflowed, based on Digit_Count, after
      --  discounting leading '0's and '.'s (C: uint32_t arithmetic, so a
      --  "negative" count would compare as huge).
      if Digit_Count > 19 then
         Q := Start;
         while Is_Byte (Peek (Q), '0') or else Is_Byte (Peek (Q), '.') loop
            pragma Loop_Invariant (Q in Start .. Len - 1);
            pragma Loop_Variant (Increases => Q);
            Q := Q + 1;
         end loop;
         Digit_Count := Digit_Count - (Q - Start);
         if Digit_Count < 0 or else Digit_Count > 19 then
            return;  --  goto fallback
         end if;
      end if;

      --  The Eisel-Lemire preconditions include that exp10 is in the
      --  range [-307 ..= 288].
      if Exp10 < -307 or else 288 < Exp10 then
         return;  --  goto fallback
      end if;

      --  If both man and (10 ** exp10) are exactly representable by a
      --  double, we don't need to run the Eisel-Lemire algorithm.
      if Exp10 in -22 .. 22 and then Shr (Man, 53) = 0 then
         Result := (Status => Ok_Status, Bits => Exact_Shortcut (Man, Exp10, Negative));
         Done := True;
         return;
      end if;

      --  The Eisel-Lemire preconditions include that man is non-zero.
      if Man = 0 then
         return;  --  goto fallback
      end if;

      R := Eisel_Lemire (Man, Exp10);
      if not R.Ok then
         return;  --  goto fallback
      end if;
      Result := (Status => Ok_Status, Bits => R.Bits or (if Negative then Sign_Bit else 0));
      Done := True;
   end Fast_Path;

   function Parse_Number_F64 (S : Bytes; Options : U32) return Result_F64 is
      Result : Result_F64;
      Done   : Boolean;
   begin
      if S'Length >= 256 then
         if S'Length > Parse_Number_Slice_Len_Max_Incl then
            return (Status => Error_Bad_Argument_Length_Too_Long, Bits => 0);
         end if;
      else
         Fast_Path (S, Options, Result, Done);
         if Done then
            return Result;
         end if;
      end if;

      Fallback (S, Options, Result);
      return Result;
   end Parse_Number_F64;

   -----------------------
   -- Render_Number_F64 --
   -----------------------

   --  C: wuffs_private_impl__render_inf and __render_nan.  They write at
   --  the start of Dst whatever the options say.
   procedure Put_Text (Dst : in out Bytes; Text : String; N : out Byte_Count) with
     Pre  => Text'Length in 3 .. 4 and then Text'First = 1,
     Post => N <= Dst'Length and then N <= 4
       and then Unchanged_Outside_Rendered (Dst, Dst'Old, N, 0);

   procedure Put_Text (Dst : in out Bytes; Text : String; N : out Byte_Count) is
   begin
      if Dst'Length < Text'Length then
         N := 0;
         return;
      end if;
      for I in Text'Range loop
         pragma Loop_Invariant
           (for all J in Dst'Range =>
              (if J - Dst'First >= Offset (Text'Length) then Dst (J) = Dst'Loop_Entry (J)));
         Dst (Dst'First + Offset (I - 1)) := Character'Pos (Text (I));
      end loop;
      N := Text'Length;
   end Put_Text;

   procedure Render_Number_F64
     (Dst       : in out Bytes;
      X         : U64;
      Precision : U32;
      Options   : U32;
      N         : out Byte_Count)
   is
      Neg  : constant Boolean := Shr (X, 63) /= 0;
      Exp2 : Integer := Integer (Shr (X, 52) and 16#7FF#);
      Man  : U64 := X and 16#000F_FFFF_FFFF_FFFF#;
      Prec : Natural;
      H    : Decimal;
      P    : Integer;
      E_Threshold : Integer;
      E    : Integer;
      ND   : Integer;
      Just_Enough : constant Boolean :=
        Has (Options, Render_Number_FXX_Just_Enough_Precision);
   begin
      --  Apply the exponent bias and set the implicit top bit of the
      --  mantissa, unless x is subnormal.  Also take care of Inf and NaN.
      if Exp2 = 16#7FF# then
         if Man /= 0 then
            Put_Text (Dst, "NaN", N);
         elsif Neg then
            Put_Text (Dst, "-Inf", N);
         elsif Has (Options, Render_Number_XXX_Leading_Plus_Sign) then
            Put_Text (Dst, "+Inf", N);
         else
            Put_Text (Dst, "Inf", N);
         end if;
         return;
      elsif Exp2 = 0 then
         Exp2 := -1022;
      else
         Exp2 := Exp2 - 1023;
         Man := Man or 16#0010_0000_0000_0000#;
      end if;

      --  Ensure that precision isn't too large.
      Prec := (if Precision > 4095 then 4095 else Natural (Precision));

      --  Convert from the (neg, exp2, man) tuple to an HPD.
      Assign (H, Man, Neg);
      if H.Num_Digits > 0 then
         Lshift (H, Exp2 - 52);  --  52 mantissa bits.
      end if;

      --  Handle the "%e" and "%f" formats.
      case Options and Render_Number_FXX_Exponent_Absent_Or_Present is
         when Render_Number_FXX_Exponent_Absent =>  --  The "%f" format.
            if Just_Enough then
               Round_Just_Enough (H, Exp2, Man);
               P := H.Num_Digits - H.Decimal_Point;
               Prec := Integer'Max (0, P);
            else
               Round_Nearest (H, Prec + H.Decimal_Point);
            end if;
            Render_Exponent_Absent (Dst, H, Prec, Options, N);
            return;

         when Render_Number_FXX_Exponent_Present =>  --  The "%e" format.
            if Just_Enough then
               Round_Just_Enough (H, Exp2, Man);
               Prec := (if H.Num_Digits > 0 then H.Num_Digits - 1 else 0);
            else
               Round_Nearest (H, Prec + 1);
            end if;
            Render_Exponent_Present (Dst, H, Prec, Options, N);
            return;

         when others =>
            null;
      end case;

      --  We have the "%g" format and so precision means the number of
      --  significant digits, not the number of digits after the decimal
      --  separator.  Perform rounding and determine whether to use "%e" or
      --  "%f".
      if Just_Enough then
         Round_Just_Enough (H, Exp2, Man);
         Prec := H.Num_Digits;
         E_Threshold := 6;
      else
         if Prec = 0 then
            Prec := 1;
         end if;
         Round_Nearest (H, Prec);
         E_Threshold := Prec;
         ND := H.Num_Digits;
         if E_Threshold > ND and then ND >= H.Decimal_Point then
            E_Threshold := ND;
         end if;
      end if;

      --  Use the "%e" format if the exponent is large.
      E := H.Decimal_Point - 1;
      if E < -4 or else E_Threshold <= E then
         P := Integer'Min (Prec, H.Num_Digits);
         Render_Exponent_Present (Dst, H, (if P > 0 then P - 1 else 0), Options, N);
         return;
      end if;

      --  Use the "%f" format otherwise.
      P := Prec;
      if P > H.Decimal_Point then
         P := H.Num_Digits;
      end if;
      Prec := Integer'Max (0, P - H.Decimal_Point);
      Render_Exponent_Absent (Dst, H, Prec, Options, N);
   end Render_Number_F64;

end Wuffs.Base.Strconv.Float_Conv;
