--  From Interfaces.IEEE_Float_64 to the IEEE 754 binary64 bit patterns
--  that Wuffs.Base.Strconv works on.
--
--  C: wuffs_base__ieee_754_bit_representation__from_f64_to_u64 (here
--  To_Bits).  The other direction, __from_u64_to_f64, is
--  Float_Values.Unchecked.To_IEEE_Float_64, in a child unit that is not
--  SPARK (see there).
--
--  Only finite values.  In Ada an infinity or a NaN is not a valid value
--  of IEEE_Float_64: SPARK assumes that every IEEE_Float_64 object holds a
--  valid value, and with validity checking of floating-point values
--  (-gnatVf, part of -gnatVa, so the checked profile) creating such an
--  object or passing it as a parameter raises Constraint_Error ("invalid
--  data").  So the strconv API takes and returns bit patterns
--  (Float_Conv.Parse_Number_F64, Float_Conv.Render_Number_F64), which
--  cover infinities and NaNs; To_Bits is for a value the caller knows to
--  be valid, which in SPARK is every value (Float_Conv.Render_Number_F64
--  (Dst, To_Bits (X), ...) renders a valid X).  There is deliberately no
--  float-typed Render_Number_F64: its contract could only be stated for
--  finite X, and GNATprove cannot relate X to the bits of an unchecked
--  conversion to prove it.

package Wuffs.Base.Strconv.Float_Values with SPARK_Mode is

   --  C: wuffs_base__ieee_754_bit_representation__from_f64_to_u64: the bit
   --  pattern of X, a valid (finite) value (an Unchecked_Conversion, which
   --  GNATprove accepts: every U64 value is valid).
   function To_Bits (X : Interfaces.IEEE_Float_64) return U64 with Inline;

end Wuffs.Base.Strconv.Float_Values;
