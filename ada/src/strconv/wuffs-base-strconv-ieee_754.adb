with Wuffs.Base.Strconv.U64_Math;

package body Wuffs.Base.Strconv.IEEE_754 with SPARK_Mode is

   pragma Assertion_Policy (Ignore);

   use type Interfaces.Unsigned_16;
   use type Interfaces.Unsigned_64;

   function Shl (X : U64; N : Natural) return U64 renames Interfaces.Shift_Left;
   function Shr (X : U64; N : Natural) return U64 renames Interfaces.Shift_Right;

   ------------------------------
   -- From_F64_To_U16_Truncate --
   ------------------------------

   function From_F64_To_U16_Truncate (F : U64) return Lossy_Value_U16 is
      Neg   : constant U16 := Interfaces.Shift_Left (U16 (Shr (F, 63)), 15);
      U     : constant U64 := F and 16#7FFF_FFFF_FFFF_FFFF#;
      Exp   : constant U64 := Shr (U, 52);
      Man   : constant U64 := U and 16#000F_FFFF_FFFF_FFFF#;
      Shift : Natural;
      Shifted_Man : U64;
   begin
      if Exp = 16#7FF# then
         if Man = 0 then  --  Infinity.
            return (Value => Neg or 16#7C00#, Lossy => False);
         end if;
         --  NaN.  Shift the 52 mantissa bits to 10 mantissa bits, keeping
         --  the most significant one (quiet vs signaling), and set the low
         --  9 bits so that the 10-bit mantissa is non-zero.
         return (Value => Neg or 16#7DFF# or U16 (Shr (Man, 42)), Lossy => False);

      elsif Exp > 16#40E# then  --  Truncate to the largest finite f16.
         return (Value => Neg or 16#7BFF#, Lossy => True);

      elsif Exp <= 16#3E6# then  --  Truncate to zero.
         return (Value => Neg, Lossy => U /= 0);

      elsif Exp <= 16#3F0# then  --  Normal f64, subnormal f16.
         Shift := 1051 - Natural (Exp);  --  1051 = 0x3F0 + 53 - 10.
         Shifted_Man := Shr (Man or 16#0010_0000_0000_0000#, Shift);
         return (Value => Neg or U16 (Shifted_Man),
                 Lossy => Shl (Shifted_Man, Shift) /= (Man or 16#0010_0000_0000_0000#));
      end if;

      --  Normal f64, normal f16: re-bias from 1023 to 15 and shift above
      --  f16's 10 mantissa bits; keep the top 10 of the 52 mantissa bits.
      return (Value => Neg or U16 (Shl (Exp - 1008, 10)) or U16 (Shr (Man, 42)),
              Lossy => Shl (Man, 22) /= 0);
   end From_F64_To_U16_Truncate;

   ------------------------------
   -- From_F64_To_U32_Truncate --
   ------------------------------

   function From_F64_To_U32_Truncate (F : U64) return Lossy_Value_U32 is
      Neg   : constant U32 := Interfaces.Shift_Left (U32 (Shr (F, 63)), 31);
      U     : constant U64 := F and 16#7FFF_FFFF_FFFF_FFFF#;
      Exp   : constant U64 := Shr (U, 52);
      Man   : constant U64 := U and 16#000F_FFFF_FFFF_FFFF#;
      Shift : Natural;
      Shifted_Man : U64;
   begin
      if Exp = 16#7FF# then
         if Man = 0 then  --  Infinity.
            return (Value => Neg or 16#7F80_0000#, Lossy => False);
         end if;
         --  NaN, as in From_F64_To_U16_Truncate (23 mantissa bits).
         return (Value => Neg or 16#7FBF_FFFF# or U32 (Shr (Man, 29)), Lossy => False);

      elsif Exp > 16#47E# then  --  Truncate to the largest finite f32.
         return (Value => Neg or 16#7F7F_FFFF#, Lossy => True);

      elsif Exp <= 16#369# then  --  Truncate to zero.
         return (Value => Neg, Lossy => U /= 0);

      elsif Exp <= 16#380# then  --  Normal f64, subnormal f32.
         Shift := 926 - Natural (Exp);  --  926 = 0x380 + 53 - 23.
         Shifted_Man := Shr (Man or 16#0010_0000_0000_0000#, Shift);
         return (Value => Neg or U32 (Shifted_Man),
                 Lossy => Shl (Shifted_Man, Shift) /= (Man or 16#0010_0000_0000_0000#));
      end if;

      --  Normal f64, normal f32: re-bias from 1023 to 127.
      return (Value => Neg or U32 (Shl (Exp - 896, 23)) or U32 (Shr (Man, 29)),
              Lossy => Shl (Man, 35) /= 0);
   end From_F64_To_U32_Truncate;

   ---------------------
   -- From_U16_To_F64 --
   ---------------------

   function From_U16_To_F64 (U : U16) return U64 is
      V   : constant U64 := Shl (U64 (U and 16#8000#), 48);
      Exp : U64 := U64 (Interfaces.Shift_Right (U, 10) and 16#1F#);
      Man : U64 := U64 (U and 16#3FF#);
      CLZ : U64_Math.Bit_Count;
   begin
      if Exp = 16#1F# then  --  Infinity or NaN.
         Exp := 2047;
      elsif Exp /= 0 then  --  Normal.
         Exp := Exp + 1008;  --  1008 = 1023 - 15, the difference in biases.
      elsif Man /= 0 then  --  Subnormal but non-zero.
         CLZ := U64_Math.Count_Leading_Zeroes (Man);
         pragma Assert (CLZ >= 54);
         Exp := 1062 - U64 (CLZ);  --  1062 = 1008 + 64 - 10.
         Man := 16#3FF# and Shl (Man, CLZ - 53);
      else  --  Zero.
         return V;
      end if;
      return V or Shl (Exp, 52) or Shl (Man, 42);
   end From_U16_To_F64;

   ---------------------
   -- From_U32_To_F64 --
   ---------------------

   --  C's (double)f, done on the bits: the value is exact (binary64 holds
   --  every binary32 value), a subnormal binary32 becomes a normal
   --  binary64, and a NaN is made quiet as the x86-64 and AArch64
   --  conversion instructions make it.
   function From_U32_To_F64 (U : U32) return U64 is
      Sign : constant U64 := Shl (U64 (Interfaces.Shift_Right (U, 31)), 63);
      Exp  : constant U64 := U64 (Interfaces.Shift_Right (U, 23) and 16#FF#);
      Man  : constant U64 := U64 (U and 16#7F_FFFF#);
      CLZ  : U64_Math.Bit_Count;
      P    : Natural;
   begin
      if Exp = 16#FF# then
         if Man = 0 then  --  Infinity.
            return Sign or 16#7FF0_0000_0000_0000#;
         end if;
         --  NaN: the payload moves to the top of the 52 mantissa bits and
         --  the quiet bit is set.
         return Sign or 16#7FF8_0000_0000_0000# or Shl (Man, 29);
      elsif Exp /= 0 then  --  Normal: re-bias from 127 to 1023.
         return Sign or Shl (Exp + 896, 52) or Shl (Man, 29);
      elsif Man /= 0 then  --  Subnormal: Man * 2 ** -149, normalised.
         CLZ := U64_Math.Count_Leading_Zeroes (Man);
         pragma Assert (CLZ >= 41);
         P := 63 - CLZ;  --  The position of Man's top bit, 0 .. 22.
         return Sign or Shl (U64 (P + 874), 52)  --  874 = 1023 - 149.
           or (Shl (Man, 52 - P) and 16#000F_FFFF_FFFF_FFFF#);
      end if;
      return Sign;  --  Zero.
   end From_U32_To_F64;

end Wuffs.Base.Strconv.IEEE_754;
