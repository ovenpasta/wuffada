--  Rounding a high-precision decimal to the fewest digits that identify a
--  double (see Wuffs.Base.Strconv.HPD).

package Wuffs.Base.Strconv.HPD.Just_Enough with Pure, SPARK_Mode is

   pragma Assertion_Policy (Post => Ignore);

   --  C: wuffs_private_impl__high_prec_dec__round_just_enough, for H equal
   --  to Mantissa * 2 ** (Exp2 - 52) (a finite double).
   procedure Round_Just_Enough (H : in out Decimal; Exp2 : Integer; Mantissa : U64) with
     Always_Terminates,
     Pre  => Exp2 in -1022 .. 1023
       and then Mantissa < 2 ** 53
       and then H.Decimal_Point in -Decimal_Point_Range .. 400,
     Post => H.Decimal_Point in H.Decimal_Point'Old .. H.Decimal_Point'Old + 1
       and then H.Negative = H.Negative'Old;

end Wuffs.Base.Strconv.HPD.Just_Enough;
