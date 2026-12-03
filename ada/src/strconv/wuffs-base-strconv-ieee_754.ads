--  IEEE 754: the wuffs_base__ieee_754_bit_representation__* functions of
--  Wuffs' C base library (strconv-public.h, floatconv-submodule-code.c),
--  on bit patterns: binary16 in a U16, binary32 in a U32, binary64 in a
--  U64.  C's from_f64_to_u64 and from_u64_to_f64 (a memcpy between a
--  double and a uint64_t) are the identity here; Float_Values and its child
--  Unchecked convert between a U64 pattern and Interfaces.IEEE_Float_64.
--
--  The _Truncate functions convert towards zero ("truncate") and say
--  whether that lost information.  A finite f64 too large for the shorter
--  format becomes its largest finite value, not infinity.  Infinities and
--  NaNs convert to infinities and NaNs without loss; a NaN keeps its sign
--  and its "quiet" bit (the top mantissa bit) and gets a non-zero
--  mantissa.

package Wuffs.Base.Strconv.IEEE_754 with Pure, SPARK_Mode is

   pragma Assertion_Policy (Post => Ignore);

   --  C: wuffs_base__lossy_value_u16.
   type Lossy_Value_U16 is record
      Value : U16     := 0;
      Lossy : Boolean := False;
   end record;

   --  C: wuffs_base__lossy_value_u32.
   type Lossy_Value_U32 is record
      Value : U32     := 0;
      Lossy : Boolean := False;
   end record;

   --  C: wuffs_base__ieee_754_bit_representation__from_f64_to_u16_truncate,
   --  with the double given as its bit pattern F.
   function From_F64_To_U16_Truncate (F : U64) return Lossy_Value_U16;

   --  C: wuffs_base__ieee_754_bit_representation__from_f64_to_u32_truncate,
   --  with the double given as its bit pattern F.
   function From_F64_To_U32_Truncate (F : U64) return Lossy_Value_U32;

   --  C: wuffs_base__ieee_754_bit_representation__from_u16_to_f64: the
   --  binary64 value equal to the binary16 value U (exact), as bits.  A
   --  NaN keeps its sign, quiet bit and mantissa bits (shifted up).
   function From_U16_To_F64 (U : U16) return U64;

   --  C: wuffs_base__ieee_754_bit_representation__from_u32_to_f64, which
   --  is C's (double)(float) conversion of the float with bits U: exact for
   --  every number.  For a NaN the C result is what the hardware's
   --  conversion gives; on x86-64 (cvtss2sd, also AArch64 fcvt) the NaN
   --  keeps its sign and mantissa bits (shifted up) and is made quiet (the
   --  top mantissa bit is set), which is what this function computes.
   function From_U32_To_F64 (U : U32) return U64;

end Wuffs.Base.Strconv.IEEE_754;
