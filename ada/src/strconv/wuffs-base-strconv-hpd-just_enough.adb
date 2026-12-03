with Wuffs.Base.Strconv.HPD.Shifts;

package body Wuffs.Base.Strconv.HPD.Just_Enough with SPARK_Mode is

   use HPD.Shifts;

   pragma Assertion_Policy (Ignore);


   -----------------------
   -- Round_Just_Enough --
   -----------------------

   procedure Round_Just_Enough (H : in out Decimal; Exp2 : Integer; Mantissa : U64) is
      --  The smallest normal f has an exp2 of -1022 and a mantissa of
      --  (1 << 52).  Subnormal numbers have the same exp2 but a smaller
      --  mantissa.
      Min_Incl_Normal_Exp2     : constant := -1022;
      Min_Incl_Normal_Mantissa : constant := 16#0010_0000_0000_0000#;

      L_Exp2     : Integer;
      L_Mantissa : U64;
      Lower, Upper : Decimal;
      Inclusive  : Boolean;
      Upper_Delta : Integer range -1 .. 1 := -1;
      Ui, Hi, Li : Integer;
      Hd, Ld, Ud : U8;
      Can_Round_Down, Can_Round_Up : Boolean;
   begin
      --  If f is zero or a small integer, we can return early.
      if Mantissa = 0
        or else (Exp2 < 53 and then H.Decimal_Point >= H.Num_Digits)
      then
         return;
      end if;

      --  The lower bound: halfway between f and the next lower double.
      L_Exp2 := Exp2;
      L_Mantissa := Mantissa - 1;
      if Exp2 > Min_Incl_Normal_Exp2 and then Mantissa <= Min_Incl_Normal_Mantissa then
         L_Exp2 := Exp2 - 1;
         L_Mantissa := 2 * Mantissa - 1;
      end if;
      Assign (Lower, 2 * L_Mantissa + 1, False);
      Lshift (Lower, L_Exp2 - 53);

      --  The upper bound: halfway between f and the next higher double.
      Assign (Upper, 2 * Mantissa + 1, False);
      Lshift (Upper, Exp2 - 53);

      --  The lower and upper bounds are possible outputs only if the
      --  original mantissa is even, so that IEEE round-to-even would round
      --  to the original mantissa and not its neighbors.
      Inclusive := (Mantissa and 1) = 0;

      --  Walk the digits until H has distinguished itself from Lower or
      --  Upper (see the C for the state machine Upper_Delta).
      pragma Assert (Upper.Decimal_Point in -Decimal_Point_Range .. 400
                     and then Lower.Decimal_Point in -Decimal_Point_Range .. 400
                     and then H.Decimal_Point in -Decimal_Point_Range .. 400);
      Ui := 0;
      loop
         pragma Loop_Invariant (Ui in 0 .. H.Num_Digits + 2 * 2447);
         pragma Loop_Invariant (H = H'Loop_Entry);
         pragma Loop_Variant (Increases => Ui);
         --  Calculate hd, the middle number's digit.
         Hi := Ui - Upper.Decimal_Point + H.Decimal_Point;
         exit when Hi >= H.Num_Digits;
         pragma Assert (Hi + 1 <= H.Num_Digits and then Ui + 1 <= H.Num_Digits + 2 * 2447);
         --  C: (((uint32_t)hi) < h->num_digits): false for a negative hi.
         Hd := (if Hi in 0 .. H.Num_Digits - 1 then H.Digit (Hi) else 0);

         --  Calculate ld, the lower bound's digit.
         Li := Ui - Upper.Decimal_Point + Lower.Decimal_Point;
         Ld := (if Li in 0 .. Lower.Num_Digits - 1 then Lower.Digit (Li) else 0);

         --  We can round down (truncate) if lower has a different digit
         --  than h or if lower is inclusive and is exactly the result of
         --  rounding down (i.e. we have reached the final digit of lower).
         Can_Round_Down := Ld /= Hd or else (Inclusive and then Li + 1 = Lower.Num_Digits);

         --  Calculate ud, the upper bound's digit, and update upper_delta.
         --  (C compares in int: Integer here.)
         Ud := (if Ui < Upper.Num_Digits then Upper.Digit (Ui) else 0);
         if Upper_Delta < 0 then
            if Integer (Hd) + 1 < Integer (Ud) then
               Upper_Delta := +1;
            elsif Hd /= Ud then
               Upper_Delta := +0;
            end if;
         elsif Upper_Delta = 0 then
            if Hd /= 9 or else Ud /= 0 then
               Upper_Delta := +1;
            end if;
         end if;

         --  We can round up if upper has a different digit than h and
         --  either upper is inclusive or upper is bigger than the result of
         --  rounding up.
         Can_Round_Up := Upper_Delta > 0
           or else (Upper_Delta = 0
                    and then (Inclusive or else Ui + 1 < Upper.Num_Digits));

         --  If we can round either way, round to nearest.  If we can round
         --  only one way, do it.  If we can't round, continue the loop.
         if Can_Round_Down then
            if Can_Round_Up then
               Round_Nearest (H, Hi + 1);
            else
               Round_Down (H, Hi + 1);
            end if;
            return;
         elsif Can_Round_Up then
            Round_Up (H, Hi + 1);
            return;
         end if;
         Ui := Ui + 1;
      end loop;
   end Round_Just_Enough;

end Wuffs.Base.Strconv.HPD.Just_Enough;
