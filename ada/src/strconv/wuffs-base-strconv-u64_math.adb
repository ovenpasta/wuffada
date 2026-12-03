package body Wuffs.Base.Strconv.U64_Math with SPARK_Mode is

   pragma Assertion_Policy (Ignore);

   --------------------------
   -- Count_Leading_Zeroes --
   --------------------------

   --  A binary search (C uses __builtin_clzll where it can, and the same
   --  search otherwise).
   function Count_Leading_Zeroes (U : U64) return Bit_Count is
      X : U64 := U;
      N : Bit_Count := 0;
   begin
      if U = 0 then
         return 64;
      end if;
      if Interfaces.Shift_Right (X, 32) = 0 then
         N := N + 32;
         X := Interfaces.Shift_Left (X, 32);
      end if;
      pragma Assert_And_Cut (N <= 32 and then Interfaces.Shift_Right (X, 32) /= 0
                             and then Interfaces.Shift_Left (U, N) = X
                             and then Interfaces.Shift_Right (X, N) = U);
      if Interfaces.Shift_Right (X, 48) = 0 then
         N := N + 16;
         X := Interfaces.Shift_Left (X, 16);
      end if;
      pragma Assert_And_Cut (N <= 48 and then Interfaces.Shift_Right (X, 48) /= 0
                             and then Interfaces.Shift_Left (U, N) = X
                             and then Interfaces.Shift_Right (X, N) = U);
      if Interfaces.Shift_Right (X, 56) = 0 then
         N := N + 8;
         X := Interfaces.Shift_Left (X, 8);
      end if;
      pragma Assert_And_Cut (N <= 56 and then Interfaces.Shift_Right (X, 56) /= 0
                             and then Interfaces.Shift_Left (U, N) = X
                             and then Interfaces.Shift_Right (X, N) = U);
      if Interfaces.Shift_Right (X, 60) = 0 then
         N := N + 4;
         X := Interfaces.Shift_Left (X, 4);
      end if;
      pragma Assert_And_Cut (N <= 60 and then Interfaces.Shift_Right (X, 60) /= 0
                             and then Interfaces.Shift_Left (U, N) = X
                             and then Interfaces.Shift_Right (X, N) = U);
      if Interfaces.Shift_Right (X, 62) = 0 then
         N := N + 2;
         X := Interfaces.Shift_Left (X, 2);
      end if;
      pragma Assert_And_Cut (N <= 62 and then Interfaces.Shift_Right (X, 62) /= 0
                             and then Interfaces.Shift_Left (U, N) = X
                             and then Interfaces.Shift_Right (X, N) = U);
      if Interfaces.Shift_Right (X, 63) = 0 then
         N := N + 1;
         X := Interfaces.Shift_Left (X, 1);
      end if;
      --  X is U shifted left by N with no bit lost (Shift_Right (X, N) =
      --  U), so U's top bit is bit 63 - N, X's bit 63.
      pragma Assert_And_Cut (N <= 63 and then Interfaces.Shift_Right (X, 63) = 1
                             and then Interfaces.Shift_Right (X, N) = U);
      pragma Assert (Interfaces.Shift_Right (U, 63 - N)
                     = Interfaces.Shift_Right (Interfaces.Shift_Right (X, N), 63 - N));
      pragma Assert (Interfaces.Shift_Right (U, 63 - N) = Interfaces.Shift_Right (X, 63));
      return N;
   end Count_Leading_Zeroes;

   --------------
   -- Multiply --
   --------------

   --  The portable form of C's wuffs_base__multiply_u64 (C uses
   --  __uint128_t where it can): four 32 x 32 bit products.
   function Multiply (X, Y : U64) return U128 is
      X0 : constant U64 := X and 16#FFFF_FFFF#;
      X1 : constant U64 := Interfaces.Shift_Right (X, 32);
      Y0 : constant U64 := Y and 16#FFFF_FFFF#;
      Y1 : constant U64 := Interfaces.Shift_Right (Y, 32);
      W0 : constant U64 := X0 * Y0;
      T  : constant U64 := X1 * Y0 + Interfaces.Shift_Right (W0, 32);
      W1 : U64 := T and 16#FFFF_FFFF#;
      W2 : constant U64 := Interfaces.Shift_Right (T, 32);
   begin
      W1 := W1 + X0 * Y1;
      return (Hi => X1 * Y1 + W2 + Interfaces.Shift_Right (W1, 32),
              Lo => X * Y);
   end Multiply;

end Wuffs.Base.Strconv.U64_Math;
