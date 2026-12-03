with Wuffs.Base.Strconv.F64_Fast;
with Wuffs.Base.Strconv.HPD;
with Wuffs.Base.Strconv.HPD.Parsing;
with Wuffs.Base.Strconv.HPD.Shifts;

package body Wuffs.Base.Strconv.F64_Slow with SPARK_Mode is

   pragma Assertion_Policy (Ignore);

   use F64_Fast;
   use HPD;
   use HPD.Parsing;
   use HPD.Shifts;

   function Shl (X : U64; N : Natural) return U64 renames Interfaces.Shift_Left;
   function Shr (X : U64; N : Natural) return U64 renames Interfaces.Shift_Right;

   function Is_Byte (B : U8; C : Character) return Boolean is (B = Character'Pos (C));

   function Bad_Argument return Result_F64 is (Status => Error_Bad_Argument, Bits => 0);

   -------------
   -- Special --
   -------------

   function Special (S : Bytes; Options : U32) return Result_F64 is
      Allow_Underscores : constant Boolean :=
        Has (Options, Parse_Number_XXX_Allow_Underscores);
      Q   : constant Offset := S'Length;
      P   : Offset := 0;
      Negative : Boolean := False;
      NaN : Boolean := False;

      function At_P (K : Offset) return U8 is (S (S'First + P + K))
      with Pre => P in 0 .. Q - 1 and then K in 0 .. Q - 1 - P;

      function Is_Either (B : U8; Upper : Character) return Boolean is
        (B = Character'Pos (Upper) or else B = Character'Pos (Upper) + 16#20#);

      procedure Skip_Underscores with
        Pre  => P in 0 .. Q,
        Post => P in P'Old .. Q;

      procedure Skip_Underscores is
      begin
         while Allow_Underscores and then P < Q and then Is_Byte (At_P (0), '_') loop
            pragma Loop_Invariant (P in P'Loop_Entry .. Q - 1);
            pragma Loop_Variant (Increases => P);
            P := P + 1;
         end loop;
      end Skip_Underscores;

   begin
      if Has (Options, Parse_Number_FXX_Reject_Inf_And_Nan) then
         return Bad_Argument;
      end if;

      Skip_Underscores;
      if P >= Q then
         return Bad_Argument;
      end if;

      --  Parse sign.
      if Is_Byte (At_P (0), '+') or else Is_Byte (At_P (0), '-') then
         Negative := Is_Byte (At_P (0), '-');
         P := P + 1;
         Skip_Underscores;
      end if;
      if P >= Q then
         return Bad_Argument;
      end if;

      if Is_Either (At_P (0), 'I') then
         if Q - P < 3
           or else not Is_Either (At_P (1), 'N')
           or else not Is_Either (At_P (2), 'F')
         then
            return Bad_Argument;
         end if;
         P := P + 3;

         if P >= Q or else Is_Byte (At_P (0), '_') then
            null;
         elsif Q - P < 5
           or else not Is_Either (At_P (0), 'I')
           or else not Is_Either (At_P (1), 'N')
           or else not Is_Either (At_P (2), 'I')
           or else not Is_Either (At_P (3), 'T')
           or else not Is_Either (At_P (4), 'Y')
         then
            return Bad_Argument;
         else
            P := P + 5;
            if P < Q and then not Is_Byte (At_P (0), '_') then
               return Bad_Argument;
            end if;
         end if;

      elsif Is_Either (At_P (0), 'N') then
         if Q - P < 3
           or else not Is_Either (At_P (1), 'A')
           or else not Is_Either (At_P (2), 'N')
         then
            return Bad_Argument;
         end if;
         P := P + 3;
         if P < Q and then not Is_Byte (At_P (0), '_') then
            return Bad_Argument;
         end if;
         NaN := True;

      else
         return Bad_Argument;
      end if;

      --  Finish.
      Skip_Underscores;
      if P /= Q then
         return Bad_Argument;
      end if;
      return (Status => Ok_Status,
              Bits   => (if NaN then 16#7FFF_FFFF_FFFF_FFFF# else 16#7FF0_0000_0000_0000#)
                          or (if Negative then Sign_Bit else 0));
   end Special;

   --------------
   -- Fallback --
   --------------

   procedure Fallback (S : Bytes; Options : U32; Result : out Result_F64) is
      H : Decimal;
      Status : Wuffs.Status;

      --  powers converts decimal powers of 10 to binary powers of 2: (10 **
      --  N) >> Powers (N) is 1.  See the C for how the two shift loops use
      --  it.
      Num_Powers : constant := 19;
      type Powers_Table is array (Natural range 0 .. Num_Powers - 1) of Natural range 0 .. 59;
      Powers : constant Powers_Table :=
        [0,  3,  6,  9,  13, 16, 19, 23, 26, 29,
         33, 36, 39, 43, 46, 49, 53, 56, 59];

      F64_Bias : constant := -1023;

      procedure Zero with Post => Result.Status = Ok_Status;
      procedure Zero is
      begin
         Result := (Status => Ok_Status, Bits => (if H.Negative then Sign_Bit else 0));
      end Zero;

      procedure Infinity with
        Post => Result.Status = Ok_Status
          or else (Result.Status = Error_Bad_Argument and then Result.Bits = 0);
      procedure Infinity is
      begin
         if Has (Options, Parse_Number_FXX_Reject_Inf_And_Nan) then
            Result := Bad_Argument;
         else
            Result := (Status => Ok_Status,
                       Bits   => (if H.Negative then 16#FFF0_0000_0000_0000#
                                  else 16#7FF0_0000_0000_0000#));
         end if;
      end Infinity;

      I_Max : Integer;
      Exp10 : Integer;
      Man   : U64;
      R0, R1 : EL_Result;
      Exp2  : Integer := 0;
      N     : Natural;
      Shift : Natural;
      Man3  : Integer;
      Additional_Lshift : Integer;
      Final_Lshift : Natural;
      Man2  : U64;
      Exp2_Bits : U64;
   begin
      Parse (H, S, Options, Status);
      if Status /= Ok_Status then
         Result := Special (S, Options);
         return;
      end if;

      --  Handle zero and obvious extremes.
      if H.Num_Digits = 0 or else H.Decimal_Point < -326 then
         Zero;
         return;
      elsif H.Decimal_Point > 310 then
         Infinity;
         return;
      end if;

      --  Try the fast Eisel-Lemire algorithm again: once with 19 or fewer
      --  digits, twice (for lower and upper bounds) with more.
      I_Max := Integer'Min (H.Num_Digits, 19);
      Exp10 := H.Decimal_Point - I_Max;
      if Exp10 in -307 .. 288 then
         Man := 0;
         for I in 0 .. I_Max - 1 loop
            Man := 10 * Man + U64 (H.Digit (I));
         end loop;
         --  C: while (man != 0) { ... }, a "break"-able if.
         if Man /= 0 then
            R0 := Eisel_Lemire (Man, Exp10);
            if R0.Ok then
               if H.Num_Digits > 19 then
                  --  Man has 19 digits, so Man + 1 /= 0 (the test is for
                  --  the prover: digits are 0 .. 9).
                  if Man + 1 = 0 then
                     R1 := (Ok => False, Bits => 0);
                  else
                     R1 := Eisel_Lemire (Man + 1, Exp10);
                  end if;
               else
                  R1 := R0;
               end if;
               if R1 = R0 then
                  Result := (Status => Ok_Status,
                             Bits   => R0.Bits or (if H.Negative then Sign_Bit else 0));
                  return;
               end if;
            end if;
         end if;
      end if;

      pragma Assert (H.Decimal_Point in -326 .. 310 and then Nonzero (H) and then Exp2 = 0);

      --  When Eisel-Lemire fails, fall back to Simple Decimal Conversion.
      --  Scale by powers of 2 until H is in 0.1 .. 10, that is
      --  Decimal_Point is 0 or 1.  First we shift right while at or above
      --  10...
      --
      --  The C loops have no bound; these neither.  They terminate because
      --  every shift is by at least 4 (N >= 1 gives Powers (N) + 1 >= 4 on
      --  the left, N >= 2 gives Powers (N) >= 6 on the right), which moves
      --  the decimal point by at least one (Small_Rshift's and
      --  Small_Lshift's postconditions).  For Small_Rshift that needs a
      --  non-zero H, which Parse's trimming gives and Small_Rshift keeps.
      while H.Decimal_Point > 1 loop
         pragma Loop_Invariant (H.Decimal_Point in 2 .. 310 and then Nonzero (H));
         pragma Loop_Invariant (Exp2 >= 0 and then Exp2 + 60 * H.Decimal_Point <= 60 * 310);
         pragma Loop_Variant (Decreases => H.Decimal_Point);
         N := H.Decimal_Point;
         Shift := (if N < Num_Powers then Powers (N) else Shift_Max_Incl);
         pragma Assert (Shift >= 6);
         Small_Rshift (H, Shift);
         if H.Decimal_Point < -Decimal_Point_Range then
            Zero;
            return;
         end if;
         Exp2 := Exp2 + Shift;
      end loop;

      --  Small_Rshift's "effectively zero" (no digits, decimal point 0) is
      --  the only way out of that loop with an H that is not Nonzero.
      pragma Assert (H.Decimal_Point in -Decimal_Point_Range .. 1
                     and then (Nonzero (H) or else H.Decimal_Point = 0)
                     and then Exp2 in 0 .. 60 * (310 + Decimal_Point_Range));

      --  ...then we shift left while below 0.1.
      while H.Decimal_Point < 0 loop
         pragma Loop_Invariant (H.Decimal_Point in -Decimal_Point_Range .. -1);
         pragma Loop_Invariant (Exp2 <= 60 * (310 + Decimal_Point_Range)
                                and then Exp2 + 60 * H.Decimal_Point >= -60 * Decimal_Point_Range);
         pragma Loop_Variant (Increases => H.Decimal_Point);
         --  An H without digits here would make the C loop forever
         --  (small_lshift does nothing to it).  It cannot happen: H is
         --  non-zero when the loop starts (proved: the assertion above),
         --  and multiplying a non-zero number by 2 ** Shift leaves a
         --  non-zero digit among the first 800 (argued, not proved: it
         --  needs the value that the digits represent, which these
         --  contracts do not state).  The C has no such exit; if the
         --  argument were wrong, the Ada would return the value that H
         --  then holds, +-0, rather than loop forever.
         if H.Num_Digits = 0 then
            Zero;
            return;
         end if;
         N := -H.Decimal_Point;
         --  The +1 is per "when targeting h->decimal_point being +0 or +1
         --  ... when left shifting" in the C's powers comment.
         Shift := (if N < Num_Powers then Powers (N) + 1 else Shift_Max_Incl);
         pragma Assert (Shift >= 4);
         Small_Lshift (H, Shift);
         if H.Decimal_Point > Decimal_Point_Range then
            Infinity;
            return;
         end if;
         Exp2 := Exp2 - Shift;
      end loop;

      pragma Assert (H.Decimal_Point in 0 .. Decimal_Point_Range
                     and then Exp2 in -60 * Decimal_Point_Range
                                      .. 60 * (310 + Decimal_Point_Range));

      --  To get from "in the range [0.1 .. 10]" to "in the range [1 ..
      --  2]", the mantissa's first 3 digits determine the final left
      --  shift: 52 (the number of explicit f64 bits) plus an adjustment.
      Man3 := 100 * Integer (H.Digit (0))
        + (if H.Num_Digits > 1 then 10 * Integer (H.Digit (1)) else 0)
        + (if H.Num_Digits > 2 then Integer (H.Digit (2)) else 0);
      if H.Decimal_Point = 0 then  --  The value is in [0.1 .. 1].
         Additional_Lshift := (if    Man3 < 125 then 4
                               elsif Man3 < 250 then 3
                               elsif Man3 < 500 then 2
                               else 1);
      else  --  The value is in [1 .. 10].
         Additional_Lshift := (if    Man3 < 200 then 0
                               elsif Man3 < 400 then -1
                               elsif Man3 < 800 then -2
                               else -3);
      end if;
      Exp2 := Exp2 - Additional_Lshift;
      Final_Lshift := 52 + Additional_Lshift;

      --  The minimum normal exponent is (f64_bias + 1).
      while F64_Bias + 1 > Exp2 loop
         pragma Loop_Invariant (H.Decimal_Point in -Decimal_Point_Range .. Decimal_Point_Range);
         pragma Loop_Invariant (Exp2 in -60 * Decimal_Point_Range - 4 .. F64_Bias);
         pragma Loop_Variant (Increases => Exp2);
         N := Integer'Min ((F64_Bias + 1) - Exp2, Shift_Max_Incl);
         Small_Rshift (H, N);
         Exp2 := Exp2 + N;
      end loop;

      --  Check for overflow.
      if Exp2 - F64_Bias >= 16#7FF# then
         Infinity;
         return;
      end if;

      --  Extract 53 bits for the mantissa (in base-2).
      Small_Lshift (H, Final_Lshift);
      Man2 := Rounded_Integer (H);

      --  Rounding might have added one bit.  If so, shift and re-check
      --  overflow.
      if Shr (Man2, 53) /= 0 then
         Man2 := Shr (Man2, 1);
         Exp2 := Exp2 + 1;
         if Exp2 - F64_Bias >= 16#7FF# then
            Infinity;
            return;
         end if;
      end if;

      --  Handle subnormal numbers.
      if Shr (Man2, 52) = 0 then
         Exp2 := F64_Bias;
      end if;

      --  Pack the bits.  (C: (exp2 - f64_bias) & 0x7FF, of a value in 0 ..
      --  0x7FE.)
      Exp2_Bits := U64 ((Exp2 - F64_Bias) mod 16#800#);
      Result := (Status => Ok_Status,
                 Bits   => (Man2 and 16#000F_FFFF_FFFF_FFFF#)
                           or Shl (Exp2_Bits, 52)
                           or (if H.Negative then Sign_Bit else 0));
   end Fallback;

end Wuffs.Base.Strconv.F64_Slow;
