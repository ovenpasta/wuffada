--  Floating point: wuffs_base__parse_number_f64 and
--  wuffs_base__render_number_f64 of Wuffs' C base library
--  (floatconv-submodule-code.c, documented in strconv-public.h), on IEEE
--  754 binary64 bit patterns.
--
--  Parsing takes the whole of S: an optional sign, decimal digits with an
--  optional '.' (',' with Parse_Number_FXX_Decimal_Separator_Is_A_Comma),
--  an optional exponent ("e" or "E", optional sign, digits), and, by
--  default, "inf", "infinity" and "nan" in any case (not with
--  Parse_Number_FXX_Reject_Inf_And_Nan, which also rejects numbers that
--  overflow to infinity).  Underscores and multiple leading zeroes as for
--  the integers.  No hexadecimal floats, no whitespace.  The result is the
--  nearest double (ties to even), as the C's; "nan" is 16#7FFF_FFFF_FFFF_FFFF#
--  (with its sign bit).  Status: Ok_Status, Error_Bad_Argument or
--  Error_Bad_Argument_Length_Too_Long.  Two upstream bugs are reproduced
--  (tests_strconv/doc/UPSTREAM-BUGS.md): ".0" (no digit before the
--  separator, only zeroes after it) is rejected, and with both
--  Parse_Number_XXX_Allow_Underscores and _Allow_Multiple_Leading_Zeroes
--  a text like "0_0.5" can give a wrong value.
--
--  The C computes "small mantissa times or divided by an exact power of
--  ten" with one double multiplication or division (a correctly rounded
--  result in the default rounding mode); the Ada computes the same
--  correctly rounded result with integers, so it does not depend on the
--  host's floating point (see the body).
--
--  Rendering: X (a bit pattern) as "%f" (Render_Number_FXX_Exponent_Absent),
--  "%e" (_Exponent_Present) or "%g" (neither or both), Precision digits
--  (after the separator for %f and %e, significant for %g; at most 4095),
--  or with Render_Number_FXX_Just_Enough_Precision the shortest text that
--  parses back to X.  N is the number of bytes written, 0 (and nothing
--  written) if Dst is too short.  Inf and NaN render as "Inf", "-Inf",
--  "+Inf" (with Render_Number_XXX_Leading_Plus_Sign) and "NaN"; as in the
--  C, these four are always written at the left end of Dst, even with
--  Render_Number_XXX_Align_Right (UPSTREAM-BUGS.md).

package Wuffs.Base.Strconv.Float_Conv with Pure, SPARK_Mode is

   pragma Assertion_Policy (Post => Ignore);

   use type Interfaces.Unsigned_64;

   --  True for the bit pattern of an infinity or a NaN.
   function Is_Inf_Or_NaN (X : U64) return Boolean is
     ((X and 16#7FF0_0000_0000_0000#) = 16#7FF0_0000_0000_0000#);

   --  C: wuffs_base__parse_number_f64.
   function Parse_Number_F64 (S : Bytes; Options : U32) return Result_F64 with
     Post => (Parse_Number_F64'Result.Status = Ok_Status
              or else Parse_Number_F64'Result.Status = Error_Bad_Argument
              or else Parse_Number_F64'Result.Status = Error_Bad_Argument_Length_Too_Long)
       and then (Parse_Number_F64'Result.Status = Error_Bad_Argument_Length_Too_Long)
                  = (S'Length > Parse_Number_Slice_Len_Max_Incl)
       and then (if S'Length = 0 then Parse_Number_F64'Result.Status = Error_Bad_Argument)
       and then (if Parse_Number_F64'Result.Status /= Ok_Status
                 then Parse_Number_F64'Result.Bits = 0);

   --  C: wuffs_base__render_number_f64, with the double given as its bit
   --  pattern X.
   procedure Render_Number_F64
     (Dst       : in out Bytes;
      X         : U64;
      Precision : U32;
      Options   : U32;
      N         : out Byte_Count)
   with
     Always_Terminates,
     Post => N <= Dst'Length
       and then (if Is_Inf_Or_NaN (X)
                 then N <= 4
                   and then Unchanged_Outside_Rendered (Dst, Dst'Old, N, 0)
                 else Unchanged_Outside_Rendered (Dst, Dst'Old, N, Options));

end Wuffs.Base.Strconv.Float_Conv;
