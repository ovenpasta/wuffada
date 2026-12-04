--  Integers: wuffs_base__parse_number_u64 / _i64 and
--  wuffs_base__render_number_u64 / _i64 of Wuffs' C base library
--  (intconv-submodule.c, documented in strconv-public.h).
--
--  Parsing takes the whole of S (no partial parse, no whitespace):
--
--    * decimal ("1234"); with Parse_Number_IXX_Allow_0D_Prefix also
--      "0d1234" / "0D1234", and with Parse_Number_IXX_Allow_0X_Prefix
--      hexadecimal "0x9aBC" / "0X9aBC" (without the option, such an S is
--      rejected: upstream's a698cbde made the prefixes opt-in);
--    * Parse_Number_I64 also takes one leading '+' or '-';
--    * with Parse_Number_XXX_Allow_Underscores, '_' anywhere except inside
--      the two-byte "0x" / "0d" prefix; without it, none;
--    * a leading '0' followed by more digits ("00", "0644") only with
--      Parse_Number_XXX_Allow_Multiple_Leading_Zeroes.
--
--  The status is Ok_Status, Error_Bad_Argument (not such a number),
--  Error_Out_Of_Bounds (a number, but outside the result type) or
--  Error_Bad_Argument_Length_Too_Long (S longer than
--  Parse_Number_Slice_Len_Max_Incl).  Other option bits are ignored.
--
--  Rendering writes decimal ASCII, with a '-' for negative numbers and,
--  with Render_Number_XXX_Leading_Plus_Sign, a '+' for the others.  It
--  writes at the left end of Dst, or with Render_Number_XXX_Align_Right at
--  the right end, and nothing else in Dst changes.  If Dst is too short
--  for the whole text, N is 0 and nothing is written.

package Wuffs.Base.Strconv.Int_Conv with Pure, SPARK_Mode is

   pragma Assertion_Policy (Post => Ignore);

   use type Interfaces.Integer_64;
   use type Interfaces.Unsigned_64;

   --  The number of decimal digits of X (1 .. 20).
   function Decimal_Length (X : U64) return Element_Count is
     (if    X < 10 then 1
      elsif X < 100 then 2
      elsif X < 1_000 then 3
      elsif X < 10_000 then 4
      elsif X < 100_000 then 5
      elsif X < 1_000_000 then 6
      elsif X < 10_000_000 then 7
      elsif X < 100_000_000 then 8
      elsif X < 1_000_000_000 then 9
      elsif X < 10_000_000_000 then 10
      elsif X < 100_000_000_000 then 11
      elsif X < 1_000_000_000_000 then 12
      elsif X < 10_000_000_000_000 then 13
      elsif X < 100_000_000_000_000 then 14
      elsif X < 1_000_000_000_000_000 then 15
      elsif X < 10_000_000_000_000_000 then 16
      elsif X < 100_000_000_000_000_000 then 17
      elsif X < 1_000_000_000_000_000_000 then 18
      elsif X < 10_000_000_000_000_000_000 then 19
      else 20);

   --  The length of the text for X (negated if Negative).
   function Rendered_Length (X : U64; Negative : Boolean; Options : U32) return Element_Count is
     (Decimal_Length (X)
      + (if Negative or else Has (Options, Render_Number_XXX_Leading_Plus_Sign) then 1 else 0));

   --  |X| as a U64 (2 ** 63 for Integer_64'First).
   function Magnitude (X : Interfaces.Integer_64) return U64 is
     (if X >= 0 then U64 (X) else U64 (-(X + 1)) + 1);

   --  C: wuffs_base__parse_number_u64.
   function Parse_Number_U64 (S : Bytes; Options : U32) return Result_U64 with
     Post => Is_Parse_Status (Parse_Number_U64'Result.Status)
       and then (Parse_Number_U64'Result.Status = Error_Bad_Argument_Length_Too_Long)
                  = (S'Length > Parse_Number_Slice_Len_Max_Incl)
       and then (if S'Length = 0 then Parse_Number_U64'Result.Status = Error_Bad_Argument)
       and then (if Parse_Number_U64'Result.Status /= Ok_Status
                 then Parse_Number_U64'Result.Value = 0);

   --  C: wuffs_base__parse_number_i64.
   function Parse_Number_I64 (S : Bytes; Options : U32) return Result_I64 with
     Post => Is_Parse_Status (Parse_Number_I64'Result.Status)
       and then (if S'Length = 0 then Parse_Number_I64'Result.Status = Error_Bad_Argument)
       and then (if Parse_Number_I64'Result.Status /= Ok_Status
                 then Parse_Number_I64'Result.Value = 0);

   --  C: wuffs_base__render_number_u64.  N is the number of bytes written:
   --  the length of the text, or 0 if that is more than Dst'Length.
   procedure Render_Number_U64
     (Dst     : in out Bytes;
      X       : U64;
      Options : U32;
      N       : out Element_Count)
   with
     Always_Terminates,
     Post => N <= U64_Byte_Length_Max_Incl
       and then N <= Dst'Length
       and then N = (if Dst'Length >= Rendered_Length (X, False, Options)
                     then Rendered_Length (X, False, Options) else 0)
       and then Unchanged_Outside_Rendered (Dst, Dst'Old, N, Options);

   --  C: wuffs_base__render_number_i64.  As Render_Number_U64.
   procedure Render_Number_I64
     (Dst     : in out Bytes;
      X       : Interfaces.Integer_64;
      Options : U32;
      N       : out Element_Count)
   with
     Always_Terminates,
     Post => N <= I64_Byte_Length_Max_Incl
       and then N <= Dst'Length
       and then N = (if Dst'Length >= Rendered_Length (Magnitude (X), X < 0, Options)
                     then Rendered_Length (Magnitude (X), X < 0, Options) else 0)
       and then Unchanged_Outside_Rendered (Dst, Dst'Old, N, Options);

end Wuffs.Base.Strconv.Int_Conv;
