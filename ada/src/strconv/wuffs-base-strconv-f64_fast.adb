with Wuffs.Base.Strconv.Float_Tables;
with Wuffs.Base.Strconv.Powers_Of_10;
with Wuffs.Base.Strconv.U64_Math;

package body Wuffs.Base.Strconv.F64_Fast with SPARK_Mode is

   pragma Assertion_Policy (Ignore);

   use U64_Math;

   function Shl (X : U64; N : Natural) return U64 renames Interfaces.Shift_Left;
   function Shr (X : U64; N : Natural) return U64 renames Interfaces.Shift_Right;

   ------------------
   -- Eisel_Lemire --
   ------------------

   function Eisel_Lemire (Man_In : U64; Exp10 : Integer) return EL_Result is
      Row : constant Integer := Exp10 + 307;

      --  Normalize the man argument.  The (man != 0) precondition means
      --  that a non-zero bit exists.
      CLZ : constant Bit_Count := Count_Leading_Zeroes (Man_In);
      Man : constant U64 := Shl (Man_In, CLZ);

      --  C: ((217706 * exp10) >> 16) + 1087 - clz, where the >> of a
      --  negative int is an arithmetic shift in gcc and clang
      --  (implementation-defined in C): floor division.
      Scaled : constant Integer := 217706 * Exp10;
      Ret_Exp2_I : constant Integer := (Scaled - Scaled mod 65536) / 65536 + 1087 - CLZ;
      Ret_Exp2 : U64;

      X : constant U128 := Multiply (Man, Powers_Of_10.Get (Row, 1));
      X_Hi : U64 := X.Hi;
      X_Lo : U64 := X.Lo;
      Y : U128;
      Merged_Hi, Merged_Lo : U64;
      Msb, Ret_Mantissa, Bits : U64;
   begin
      pragma Assert (Ret_Exp2_I >= 0);
      Ret_Exp2 := U64 (Ret_Exp2_I);

      --  The look-up table entry was possibly truncated: if adding Man to
      --  the low limb could carry into bits that matter, refine with the
      --  low 64 bits of the table entry (see the C for the argument).
      if (X_Hi and 16#1FF#) = 16#1FF# and then X_Lo + Man < Man then
         Y := Multiply (Man, Powers_Of_10.Get (Row, 0));
         Merged_Hi := X_Hi;
         Merged_Lo := X_Lo + Y.Hi;
         if Merged_Lo < X_Lo then
            Merged_Hi := Merged_Hi + 1;  --  Carry the overflow bit.
         end if;
         if (Merged_Hi and 16#1FF#) = 16#1FF# and then Merged_Lo + 1 = 0
           and then Y.Lo + Man < Man
         then
            return (Ok => False, Bits => 0);
         end if;
         X_Hi := Merged_Hi;
         X_Lo := Merged_Lo;
      end if;

      --  Shifting X_Hi right by 9 or 10 bits leaves bit 53 the top one.
      Msb := Shr (X_Hi, 63);
      Ret_Mantissa := Shr (X_Hi, Natural (Msb) + 9);
      Ret_Exp2 := Ret_Exp2 - (1 xor Msb);

      --  Halfway between two doubles: give up rather than pick.
      if X_Lo = 0 and then (X_Hi and 16#1FF#) = 0 and then (Ret_Mantissa and 3) = 1 then
         return (Ok => False, Bits => 0);
      end if;

      --  Round to nearest from 54 to 53 bits; renormalise if that carried.
      Ret_Mantissa := Ret_Mantissa + (Ret_Mantissa and 1);
      Ret_Mantissa := Shr (Ret_Mantissa, 1);
      if Shr (Ret_Mantissa, 53) > 0 then
         Ret_Mantissa := Shr (Ret_Mantissa, 1);
         Ret_Exp2 := Ret_Exp2 + 1;
      end if;

      --  Pack the bits (C: (int64_t)(ret_mantissa | (ret_exp2 << 52)),
      --  where a negative value would mean failure).
      Ret_Mantissa := Ret_Mantissa and 16#000F_FFFF_FFFF_FFFF#;
      Bits := Ret_Mantissa or Shl (Ret_Exp2, 52);
      return (Ok => Bits < Sign_Bit, Bits => Bits);
   end Eisel_Lemire;

   ------------------
   -- Round_To_F64 --
   ------------------

   --  The double nearest (ties to even) to (Hi * 2 ** 64 + Lo + F) * 2 ** E2,
   --  where F is 0 if not Sticky and strictly between 0 and 1 if Sticky:
   --  what one IEEE 754 multiplication or division in round-to-nearest
   --  mode gives when its exact result is that value.  For the E2 range
   --  of the callers the result is a normal number.  (0 for 0, which the
   --  callers never pass.)
   function Round_To_F64 (Hi, Lo : U64; Sticky : Boolean; E2 : Integer) return U64 with
     Pre  => E2 in -150 .. 23,
     Post => Round_To_F64'Result < Sign_Bit;

   function Round_To_F64 (Hi, Lo : U64; Sticky : Boolean; E2 : Integer) return U64 is
      L     : Positive range 1 .. 128;  --  The bit length of Hi * 2 ** 64 + Lo.
      Shift : Natural;
      Top   : U64;      --  The top 54 bits.
      Rest  : Boolean;  --  Whether anything below them is non-zero.
      M53   : U64;
      Exp   : Integer;
   begin
      if Hi /= 0 then
         L := 128 - Count_Leading_Zeroes (Hi);
      elsif Lo /= 0 then
         L := 64 - Count_Leading_Zeroes (Lo);
      else
         return 0;
      end if;

      if L <= 54 then
         --  Then Hi = 0.
         Top := Shl (Lo, 54 - L);
         Rest := Sticky;
      else
         Shift := L - 54;
         if Shift < 64 then
            Top := Shr (Lo, Shift) or Shl (Hi, 64 - Shift);
            Rest := (Lo and (Shl (1, Shift) - 1)) /= 0 or else Sticky;
         else
            Top := Shr (Hi, Shift - 64);
            Rest := Lo /= 0 or else (Hi and (Shl (1, Shift - 64) - 1)) /= 0 or else Sticky;
         end if;
      end if;
      Top := Top and (Shl (1, 54) - 1);
      Exp := E2 + L - 54;  --  The value is about Top * 2 ** Exp.

      M53 := Shr (Top, 1);
      if (Top and 1) /= 0 and then (Rest or else (M53 and 1) /= 0) then
         M53 := M53 + 1;
      end if;
      Exp := Exp + 1;
      if Shr (M53, 53) /= 0 then
         M53 := Shr (M53, 1);
         Exp := Exp + 1;
      end if;

      --  The value is M53 * 2 ** Exp, with M53 in 2 ** 52 .. 2 ** 53 - 1.
      return (M53 and 16#000F_FFFF_FFFF_FFFF#) or Shl (U64 (Exp + 52 + 1023), 52);
   end Round_To_F64;

   --------------------
   -- Exact_Shortcut --
   --------------------

   function Exact_Shortcut (Man : U64; Exp10 : Integer; Negative : Boolean) return U64 is
      Sign : constant U64 := (if Negative then Sign_Bit else 0);
   begin
      if Man = 0 then
         return Sign;  --  0.0 * or / a power of ten, then -d or +d.
      end if;

      if Exp10 >= 0 then
         declare
            P : constant U128 := Multiply (Man, Float_Tables.Pow5 (Exp10));
         begin
            return Sign or Round_To_F64 (P.Hi, P.Lo, False, Exp10);
         end;
      end if;

      declare
         K   : constant Integer range 1 .. 22 := -Exp10;
         D   : constant Float_Tables.Pow5_Value := Float_Tables.Pow5 (K);
         CLZ : constant Bit_Count := Count_Leading_Zeroes (Man);
         Z   : constant Natural := CLZ - 11;
         --  The dividend is M * 2 ** 75 = (M * 2 ** 11) * 2 ** 64, with M
         --  = Man * 2 ** Z in 2 ** 52 .. 2 ** 53 - 1.
         Hi64 : constant U64 := Shl (Shl (Man, Z), 11);
         R    : U64 := 0;  --  The remainder, below D.
         QH, QL : U64 := 0;
         QD   : U64;
         Byte : U64;
      begin
         --  Long division of the 16-byte dividend (Hi64, 0) by D, a byte at
         --  a time: R < D < 2 ** 52, so R * 256 + 255 < 2 ** 60 does not wrap.
         for B in 0 .. 15 loop
            --  (Nothing here needs an invariant; this one, trivially true,
            --  only keeps GNATprove from unrolling the loop, which made
            --  large proof obligations.)
            pragma Loop_Invariant (D = Float_Tables.Pow5 (K));
            Byte := (if B < 8 then Shr (Hi64, 8 * (7 - B)) and 16#FF# else 0);
            R := R * 256 + Byte;
            QD := R / D;
            R := R - QD * D;
            QH := Shl (QH, 8) or Shr (QL, 56);
            QL := Shl (QL, 8) or QD;
         end loop;
         --  M >= 2 ** 52 and D < 2 ** 52, so the quotient is at least
         --  2 ** 75.
         return Sign or Round_To_F64 (QH, QL, R /= 0, -75 - Z - K);
      end;
   end Exact_Shortcut;

end Wuffs.Base.Strconv.F64_Fast;
