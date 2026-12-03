--  The one conversion of the strconv library that is not SPARK: from a
--  U64 bit pattern to Interfaces.IEEE_Float_64 (C:
--  wuffs_base__ieee_754_bit_representation__from_u64_to_f64, a memcpy).
--
--  GNATprove rejects an Unchecked_Conversion to a floating-point type
--  ("type is unsuitable as a target for unchecked conversion": SPARK RM
--  13.9), because SPARK assumes that a floating-point object never holds
--  an infinity or a NaN, and a bit pattern can be either.  So this unit
--  is outside the proof (SPARK_Mode Off) and SPARK code cannot call it.
--  What it relies on, and what callers must know:
--
--    * Interfaces.IEEE_Float_64 is IEEE 754 binary64 with the same byte
--      order as Wuffs.U64 (true for GNAT on every target it supports);
--    * the result may be an infinity or a NaN (Parse_Number_F64 returns
--      them for "inf", "nan" and overflow), which Ada code must not
--      assume away ('Valid is False for them); with validity checking of
--      floating-point values (-gnatVf, part of -gnatVa, so the checked
--      profile) storing or passing such a result raises Constraint_Error
--      ("invalid data"): test the bit pattern first
--      (Float_Conv.Is_Inf_Or_NaN) when it may be one.

with Ada.Unchecked_Conversion;

package Wuffs.Base.Strconv.Float_Values.Unchecked with SPARK_Mode => Off is

   function To_IEEE_Float_64 is new Ada.Unchecked_Conversion (U64, Interfaces.IEEE_Float_64);

   --  The value of a parse result (its Bits as an IEEE_Float_64).
   function Value (R : Result_F64) return Interfaces.IEEE_Float_64 is (To_IEEE_Float_64 (R.Bits));

end Wuffs.Base.Strconv.Float_Values.Unchecked;
