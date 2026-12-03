--  The slow paths of parse_number_f64 (floatconv-submodule-code.c): the
--  special values ("inf", "nan") and the high-precision decimal fallback.
--  A separate unit from Float_Conv so that each unit's proof obligations
--  carry only their own context.

private package Wuffs.Base.Strconv.F64_Slow with Pure, SPARK_Mode is

   pragma Assertion_Policy (Post => Ignore);

   use type Interfaces.Unsigned_64;

   --  C: wuffs_private_impl__parse_number_f64_special: "inf", "infinity"
   --  and "nan", any case, with an optional sign (and underscores if
   --  allowed).
   function Special (S : Bytes; Options : U32) return Result_F64 with
     Post => (Special'Result.Status = Ok_Status
              or else (Special'Result.Status = Error_Bad_Argument
                       and then Special'Result.Bits = 0))
       and then (if S'Length = 0 then Special'Result.Status = Error_Bad_Argument);

   --  C, parse_number_f64's "fallback": parse S into a high-precision
   --  decimal (wuffs_private_impl__high_prec_dec__parse), or, if that
   --  fails, as a special value; then convert
   --  (wuffs_private_impl__high_prec_dec__to_f64, the rest of this body).
   procedure Fallback (S : Bytes; Options : U32; Result : out Result_F64) with
     Always_Terminates,
     Pre  => S'Length <= Parse_Number_Slice_Len_Max_Incl,
     Post => (Result.Status = Ok_Status
              or else (Result.Status = Error_Bad_Argument and then Result.Bits = 0))
       and then (if S'Length = 0 then Result.Status = Error_Bad_Argument);

end Wuffs.Base.Strconv.F64_Slow;
