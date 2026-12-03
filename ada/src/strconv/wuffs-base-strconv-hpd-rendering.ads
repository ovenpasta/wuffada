--  Rendering a high-precision decimal as "%f" or "%e" text (see
--  Wuffs.Base.Strconv.HPD).

package Wuffs.Base.Strconv.HPD.Rendering with Pure, SPARK_Mode is

   pragma Assertion_Policy (Post => Ignore);

   --  C: wuffs_private_impl__high_prec_dec__render_exponent_absent and
   --  __render_exponent_present: H as "%f" or "%e" text with Precision
   --  digits after the separator, written at the left or (with
   --  Render_Number_XXX_Align_Right) right end of Dst; N bytes, or 0 (and
   --  nothing written) if Dst is too short.
   procedure Render_Exponent_Absent
     (Dst : in out Bytes; H : Decimal; Precision : Natural; Options : U32;
      N : out Byte_Count)
   with
     Always_Terminates,
     Pre  => Precision <= 10_000 and then H.Decimal_Point in -4095 .. 4095,
     Post => N <= Dst'Length
       and then Unchanged_Outside_Rendered (Dst, Dst'Old, N, Options);

   procedure Render_Exponent_Present
     (Dst : in out Bytes; H : Decimal; Precision : Natural; Options : U32;
      N : out Byte_Count)
   with
     Always_Terminates,
     Pre  => Precision <= 10_000 and then H.Decimal_Point in -4095 .. 4095,
     Post => N <= Dst'Length
       and then Unchanged_Outside_Rendered (Dst, Dst'Old, N, Options);

end Wuffs.Base.Strconv.HPD.Rendering;
