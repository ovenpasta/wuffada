--  Multiplying and dividing a high-precision decimal by powers of 2 (see
--  Wuffs.Base.Strconv.HPD).

package Wuffs.Base.Strconv.HPD.Shifts with Pure, SPARK_Mode is

   pragma Assertion_Policy (Post => Ignore);

   --  C: wuffs_private_impl__high_prec_dec__lshift_num_new_digits.  The
   --  number of extra decimal digits a left shift by Shift makes.
   function Lshift_Num_New_Digits (H : Decimal; Shift : Natural) return Integer with
     Pre  => Shift in 1 .. Shift_Max_Incl,
     Post => Lshift_Num_New_Digits'Result in 0 .. 19
       and then (if Shift >= 4 then Lshift_Num_New_Digits'Result >= 1);

   --  C: wuffs_private_impl__high_prec_dec__small_lshift: H := H * 2 ** Shift.
   --  A shift by 4 or more moves the decimal point right by at least one
   --  (the table gives such a shift at least 2 - 1 new digits), which is
   --  what makes parse_number_f64's left-scaling loop terminate.
   procedure Small_Lshift (H : in out Decimal; Shift : Natural) with
     Always_Terminates,
     Pre  => Shift in 1 .. Shift_Max_Incl
       and then H.Decimal_Point in -4000 .. 4000,
     Post => H.Decimal_Point in H.Decimal_Point'Old .. H.Decimal_Point'Old + 19
       and then H.Negative = H.Negative'Old
       and then (if Shift >= 4 and then H.Num_Digits'Old > 0
                 then H.Decimal_Point > H.Decimal_Point'Old);

   --  C: wuffs_private_impl__high_prec_dec__small_rshift: H := H / 2 ** Shift.
   --  A non-zero H stays non-zero (or becomes the C's "effectively zero",
   --  no digits and decimal point 0); a shift by 4 or more moves its
   --  decimal point left by at least one, which is what makes
   --  parse_number_f64's right-scaling loop terminate.
   procedure Small_Rshift (H : in out Decimal; Shift : Natural) with
     Always_Terminates,
     Pre  => Shift in 1 .. Shift_Max_Incl
       and then H.Decimal_Point in -3000 .. 4096,
     Post => H.Decimal_Point <= Integer'Max (H.Decimal_Point'Old, 0)
       and then H.Decimal_Point >= Integer'Min (H.Decimal_Point'Old, -Decimal_Point_Range)
       and then H.Negative = H.Negative'Old
       and then (if Nonzero (H'Old)
                 then (Nonzero (H)
                       and then (if Shift >= 4 then H.Decimal_Point < H.Decimal_Point'Old))
                   or else (H.Num_Digits = 0 and then H.Decimal_Point = 0));

   --  C: wuffs_private_impl__high_prec_dec__lshift: H := H * 2 ** Shift
   --  (a right shift if Shift < 0).  The bounds cover every call: the
   --  render functions shift an assigned 53- or 54-bit mantissa by its
   --  binary exponent.
   procedure Lshift (H : in out Decimal; Shift : Integer) with
     Always_Terminates,
     Pre  => Shift in -1100 .. 1100
       and then H.Decimal_Point in 0 .. 20,
     Post => H.Decimal_Point in -Decimal_Point_Range .. 400
       and then H.Negative = H.Negative'Old;

end Wuffs.Base.Strconv.HPD.Shifts;
