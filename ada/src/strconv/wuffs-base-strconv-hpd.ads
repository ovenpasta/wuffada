--  The high-precision decimal ("HPD") of Wuffs' C base library
--  (floatconv-submodule-code.c, wuffs_private_impl__high_prec_dec and its
--  operations): an 800-digit decimal used by parse_number_f64's fallback
--  path and by render_number_f64.
--
--  Each operation keeps the C's name and follows its code step by step.
--  This unit has the type and the small operations; the children Parsing,
--  Shifts, Just_Enough and Rendering have the others.  (They are separate
--  units so that each proof obligation carries only its own unit's
--  context: in one unit the provers ran out of steps on trivial goals.)
--  The C states its preconditions in comments ("h->decimal_point is not
--  extreme", "shift is a small shift"); here they are Pre aspects, and
--  every caller (in Float_Conv) is proved to establish them.  Two C
--  loops in Small_Rshift terminate for a mathematical reason (a value that
--  must reach zero, a count that must stay below a bound); their Ada
--  loops have an explicit iteration bound and loop invariants with which
--  GNATprove proves that the C loop's own exit is always taken first (an
--  assertion after each loop), so both loops do the same thing on every
--  input.  parse_number_f64's scaling loops (F64_Slow) have no bound:
--  their termination is proved with loop variants.

private package Wuffs.Base.Strconv.HPD with Pure, SPARK_Mode is

   pragma Assertion_Policy (Post => Ignore);

   use type Interfaces.Unsigned_64;

   --  C: WUFFS_PRIVATE_IMPL__HPD__DECIMAL_POINT__RANGE,
   --  WUFFS_PRIVATE_IMPL__HPD__DIGITS_PRECISION and
   --  WUFFS_PRIVATE_IMPL__HPD__SHIFT__MAX_INCL.
   Decimal_Point_Range : constant := 2047;
   Digits_Precision    : constant := 800;
   Shift_Max_Incl      : constant := 60;

   --  C: uint32_t num_digits, at most Digits_Precision.
   subtype Digit_Count is Integer range 0 .. Digits_Precision;

   --  C: int32_t decimal_point.  The C keeps it within about
   --  +-(Decimal_Point_Range + 820) at every step (beyond +-2047 it means
   --  infinity or zero); this range has room for that.
   subtype Decimal_Point_Type is Integer range -4096 .. 4096;

   --  C: uint8_t digits[800], each 0 .. 9 (not ASCII).  Entries at and
   --  above Num_Digits are never read.  The C keeps every digit in 0 .. 9
   --  by construction; here the subtype says so, and every write is
   --  proved to respect it.
   subtype Decimal_Digit is U8 range 0 .. 9;
   type Digit_Array is array (Integer range 0 .. Digits_Precision - 1) of Decimal_Digit;

   --  C: wuffs_private_impl__high_prec_dec.  The value is
   --  0.Digit (0 .. Num_Digits - 1) * 10 ** Decimal_Point, negated if
   --  Negative; Truncated says that non-zero digits beyond the 800 were
   --  dropped.  The default value is +0 (as C's all-zero struct).
   --
   --  Digit (0) is NOT always non-zero.  The C's parser keeps leading zero
   --  digits in one case (with both Parse_Number_XXX_Allow_Underscores and
   --  _Allow_Multiple_Leading_Zeroes, "0_0..." stores the zeroes after the
   --  underscore as digits): an upstream bug that the port reproduces
   --  (tests_strconv/doc/UPSTREAM-BUGS.md).  No contract or proof here
   --  relies on a non-zero leading digit.
   type Decimal is record
      Num_Digits    : Digit_Count        := 0;
      Decimal_Point : Decimal_Point_Type := 0;
      Negative      : Boolean            := False;
      Truncated     : Boolean            := False;
      Digit         : Digit_Array        := [others => 0];
   end record;

   --  H's number is not zero, as its last digit shows (Trim leaves a
   --  non-zero last digit or no digits).  For the proof that the C's
   --  scaling loops terminate.
   function Nonzero (H : Decimal) return Boolean is
     (H.Num_Digits > 0 and then H.Digit (H.Num_Digits - 1) /= 0)
   with Ghost;

   --  C: wuffs_private_impl__high_prec_dec__trim.  Drops trailing zero
   --  digits.
   procedure Trim (H : in out Decimal) with
     Always_Terminates,
     Post => H.Num_Digits <= H.Num_Digits'Old
       and then H.Decimal_Point = H.Decimal_Point'Old
       and then H.Negative = H.Negative'Old
       and then H.Truncated = H.Truncated'Old
       and then H.Digit = H.Digit'Old
       and then (H.Num_Digits = 0 or else Nonzero (H))
       and then (for all J in H.Num_Digits .. H.Num_Digits'Old - 1 => H.Digit (J) = 0);

   --  C: wuffs_private_impl__high_prec_dec__assign.  H := X (negated if
   --  Negative).
   procedure Assign (H : in out Decimal; X : U64; Negative : Boolean) with
     Always_Terminates,
     Post => H.Num_Digits <= 20
       and then H.Decimal_Point in 0 .. 20
       and then H.Negative = Negative
       and then (if X = 0 then H.Num_Digits = 0 and then H.Decimal_Point = 0);

   --  C: wuffs_private_impl__high_prec_dec__rounded_integer.
   function Rounded_Integer (H : Decimal) return U64;

   --  C: wuffs_private_impl__high_prec_dec__round_down / round_up /
   --  round_nearest: round H to at most N digits.  Nothing happens if N
   --  is negative or at least Num_Digits.
   procedure Round_Down (H : in out Decimal; N : Integer) with
     Always_Terminates,
     Post => H.Decimal_Point = H.Decimal_Point'Old
       and then H.Negative = H.Negative'Old;

   procedure Round_Up (H : in out Decimal; N : Integer) with
     Always_Terminates,
     Pre  => H.Decimal_Point < Decimal_Point_Type'Last,
     Post => H.Decimal_Point in H.Decimal_Point'Old .. H.Decimal_Point'Old + 1
       and then H.Negative = H.Negative'Old;

   procedure Round_Nearest (H : in out Decimal; N : Integer) with
     Always_Terminates,
     Pre  => H.Decimal_Point < Decimal_Point_Type'Last,
     Post => H.Decimal_Point in H.Decimal_Point'Old .. H.Decimal_Point'Old + 1
       and then H.Negative = H.Negative'Old;

end Wuffs.Base.Strconv.HPD;
