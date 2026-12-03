--  64-bit helpers that Wuffs' C base library has in fundamental-public.h
--  and that the strconv code needs: wuffs_base__count_leading_zeroes_u64
--  and wuffs_base__multiply_u64 (the full 128-bit product).  They would
--  belong in Wuffs.Base.Ints, which is frozen; they live here until then.

private package Wuffs.Base.Strconv.U64_Math with Pure, SPARK_Mode is

   pragma Assertion_Policy (Post => Ignore);

   use type Interfaces.Unsigned_64;

   subtype Bit_Count is Natural range 0 .. 64;

   --  C: wuffs_base__count_leading_zeroes_u64.  64 for 0.
   function Count_Leading_Zeroes (U : U64) return Bit_Count with
     Post => (if U = 0 then Count_Leading_Zeroes'Result = 64
              else Count_Leading_Zeroes'Result <= 63
                and then Interfaces.Shift_Right (U, 63 - Count_Leading_Zeroes'Result) = 1);

   --  C: wuffs_base__multiply_u64__output.
   type U128 is record
      Hi : U64 := 0;
      Lo : U64 := 0;
   end record;

   --  C: wuffs_base__multiply_u64: X * Y as 128 bits.
   function Multiply (X, Y : U64) return U128;

end Wuffs.Base.Strconv.U64_Math;
