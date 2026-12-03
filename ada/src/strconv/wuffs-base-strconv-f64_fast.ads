--  The fast paths of parse_number_f64 (floatconv-submodule-code.c): the
--  Eisel-Lemire algorithm and the "exact small mantissa times a power of
--  ten" shortcut.  A separate unit from Float_Conv so that each unit's
--  proof obligations carry only their own context.

private package Wuffs.Base.Strconv.F64_Fast with Pure, SPARK_Mode is

   pragma Assertion_Policy (Post => Ignore);

   use type Interfaces.Unsigned_64;

   Sign_Bit : constant U64 := 16#8000_0000_0000_0000#;

   --  C: wuffs_private_impl__parse_number_f64_eisel_lemire returns an
   --  int64_t: the bits of the double (always below 2 ** 63) or, on
   --  failure, a negative value.  Here: Ok and the bits, where Ok is
   --  exactly the C's "result is non-negative".
   type EL_Result is record
      Ok   : Boolean;
      Bits : U64;
   end record;

   function Eisel_Lemire (Man_In : U64; Exp10 : Integer) return EL_Result with
     Pre  => Man_In /= 0 and then Exp10 in -307 .. 288,
     Post => (if Eisel_Lemire'Result.Ok then Eisel_Lemire'Result.Bits < Sign_Bit);

   --  C (parse_number_f64): "If both man and (10 ** exp10) are exactly
   --  representable by a double, we don't need to run the Eisel-Lemire
   --  algorithm":
   --
   --    double d = (double)man;
   --    if (exp10 >= 0) d *= f64_powers_of_10[+exp10];
   --    else            d /= f64_powers_of_10[-exp10];
   --    ret.value = negative ? -d : +d;
   --
   --  (double)man and 10 ** |exp10| are exact (man < 2 ** 53, |exp10| <=
   --  22), so on an IEEE 754 machine in round-to-nearest mode (the C
   --  default; x86-64 SSE2 has no excess precision) d is the correctly
   --  rounded product or quotient.  This computes that rounding with
   --  integers, as 10 ** K = 5 ** K * 2 ** K:
   --
   --    man * 10 ** K = (man * 5 ** K) * 2 ** K, a 105-bit product;
   --    man / 10 ** K = (man / 5 ** K) * 2 ** -K, with man first shifted
   --    to 53 bits and then by 75 more, so that the quotient has at least
   --    76 bits and its remainder decides only the sticky bit.
   function Exact_Shortcut (Man : U64; Exp10 : Integer; Negative : Boolean) return U64 with
     Pre => Man < 2 ** 53 and then Exp10 in -22 .. 22;

end Wuffs.Base.Strconv.F64_Fast;
