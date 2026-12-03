--  Parsing a decimal string into a high-precision decimal (see Wuffs.Base.Strconv.HPD).

package Wuffs.Base.Strconv.HPD.Parsing with Pure, SPARK_Mode is

   pragma Assertion_Policy (Post => Ignore);

   --  C: wuffs_private_impl__high_prec_dec__parse.  Ok_Status or
   --  Error_Bad_Argument.  The length bound is
   --  Parse_Number_Slice_Len_Max_Incl, which parse_number_f64 checks
   --  before it calls this: it is what keeps the C's int32_t decimal point
   --  from overflowing.
   procedure Parse (H : in out Decimal; S : Bytes; Options : U32; Status : out Wuffs.Status) with
     Always_Terminates,
     Pre  => S'Length <= Parse_Number_Slice_Len_Max_Incl,
     Post => (Status = Ok_Status or else Status = Error_Bad_Argument)
       and then (if S'Length = 0 then Status = Error_Bad_Argument)
       and then H.Decimal_Point in -(Decimal_Point_Range + 1) .. Decimal_Point_Range + 1
       and then (if Status = Ok_Status then H.Num_Digits = 0 or else Nonzero (H));

end Wuffs.Base.Strconv.HPD.Parsing;
