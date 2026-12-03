with Wuffs.Base.Strconv.Float_Tables;
with Wuffs.Base.Strconv.Int_Conv;

package body Wuffs.Base.Strconv.HPD.Shifts with SPARK_Mode is

   use type Interfaces.Unsigned_16;

   pragma Assertion_Policy (Ignore);

   function Shl (X : U64; N : Natural) return U64 renames Interfaces.Shift_Left;
   function Shr (X : U64; N : Natural) return U64 renames Interfaces.Shift_Right;

   -------------------------
   -- Lemma_Length_Div_10 --
   -------------------------

   --  Int_Conv.Decimal_Length (V) = Int_Conv.Decimal_Length (V / 10) + 1
   --  for V >= 10.
   procedure Lemma_Length_Div_10 (V : U64) with
     Ghost,
     Pre  => V >= 10,
     Post => Int_Conv.Decimal_Length (V) = Int_Conv.Decimal_Length (V / 10) + 1;

   procedure Lemma_Length_Div_10 (V : U64) is null;

   --  Facts about N in Small_Rshift, each proved on its own (the provers
   --  find them quickly in a small context and slowly, or not at all, in
   --  Small_Rshift's).

   --  N >> S = 0 means N < 2 ** S.
   procedure Lemma_Shr_Zero (X : U64; S : Natural) with
     Ghost,
     Pre  => S in 1 .. Shift_Max_Incl and then Shr (X, S) = 0,
     Post => X < Shl (1, S) and then X < 2 ** 60;

   procedure Lemma_Shr_Zero (X : U64; S : Natural) is null;

   --  Appending a digit to X < 2 ** S gives a number whose S-bit shift
   --  is a decimal digit (C: the next new_digit), and zero only if both
   --  were zero.  No wrap-around: X < 2 ** 60.
   procedure Lemma_Append (X, D : U64; S : Natural) with
     Ghost,
     Pre  => S in 1 .. Shift_Max_Incl and then X < Shl (1, S) and then D <= 9,
     Post => Shr (10 * X + D, S) <= 9
       and then (if 10 * X + D = 0 then X = 0)
       and then 10 * X + D >= 10 * X;

   procedure Lemma_Append (X, D : U64; S : Natural) is null;

   --  The bits below S.
   procedure Lemma_Mask (X : U64; S : Natural) with
     Ghost,
     Pre  => S in 1 .. Shift_Max_Incl,
     Post => (X and (Shl (1, S) - 1)) < Shl (1, S);

   procedure Lemma_Mask (X : U64; S : Natural) is null;

   --  If X's low K bits are zero, those of 10 * (X and (2 ** S - 1)) up
   --  to bit K are, and for K = S all of it is.
   procedure Lemma_Trailing (X : U64; K, S : Natural) with
     Ghost,
     Pre  => S in 1 .. Shift_Max_Incl and then K <= S
       and then (X and (Shl (1, K) - 1)) = 0,
     Post => (if K < S then ((10 * (X and (Shl (1, S) - 1))) and (Shl (1, K + 1) - 1)) = 0
              else 10 * (X and (Shl (1, S) - 1)) = 0);

   procedure Lemma_Trailing (X : U64; K, S : Natural) is null;

   --  A number below 10 has nothing above bit 3.
   procedure Lemma_Small (X : U64; S : Natural) with
     Ghost,
     Pre  => S in 4 .. Shift_Max_Incl and then X <= 9,
     Post => Shr (X, S) = 0;

   procedure Lemma_Small (X : U64; S : Natural) is null;

   --  10 ** K for K in 0 .. 19 (10 ** 18 < 2 ** 60 < 10 ** 19).
   type Pow10_Table is array (Natural range 0 .. 19) of U64;
   Pow10 : constant Pow10_Table :=
     [1, 10, 100, 1_000, 10_000, 100_000, 1_000_000, 10_000_000, 100_000_000,
      1_000_000_000, 10_000_000_000, 100_000_000_000, 1_000_000_000_000,
      10_000_000_000_000, 100_000_000_000_000, 1_000_000_000_000_000,
      10_000_000_000_000_000, 100_000_000_000_000_000, 1_000_000_000_000_000_000,
      10_000_000_000_000_000_000]
   with Ghost;

   ---------------------------
   -- Lshift_Num_New_Digits --
   ---------------------------

   function Lshift_Num_New_Digits (H : Decimal; Shift : Natural) return Integer is
      --  Masking with 0x3F should be unnecessary (assuming the
      --  preconditions) but it's cheap (C's comment; kept).
      S      : constant U32 := U32 (Shift) and 63;
      X_A    : constant Float_Tables.Left_Shift_Code := Float_Tables.Hpd_Left_Shift (S);
      X_B    : constant Float_Tables.Left_Shift_Code := Float_Tables.Hpd_Left_Shift (S + 1);
      Num_New_Digits : constant Integer := Integer (X_A / 2048);
      Pow5_A : constant Integer := Integer (X_A mod 2048);
      Pow5_B : constant Integer := Integer (X_B mod 2048);
   begin
      --  C: n = pow5_b - pow5_a, as uint32_t.  Every entry's offset is at
      --  least the previous one's, so this is never negative.
      for I in 0 .. Pow5_B - Pow5_A - 1 loop
         if I >= H.Num_Digits then
            return Num_New_Digits - 1;
         elsif H.Digit (I) = Float_Tables.Powers_Of_5 (Pow5_A + I) then
            null;
         elsif H.Digit (I) < Float_Tables.Powers_Of_5 (Pow5_A + I) then
            return Num_New_Digits - 1;
         else
            return Num_New_Digits;
         end if;
      end loop;
      return Num_New_Digits;
   end Lshift_Num_New_Digits;

   ------------------
   -- Small_Lshift --
   ------------------

   procedure Small_Lshift (H : in out Decimal; Shift : Natural) is
      Num_New_Digits : Integer range 0 .. 19;
      Rx  : Integer;  --  Read index.
      Wx  : Integer;  --  Write index.
      N   : U64 := 0;
      Quo, Rem_10 : U64;
   begin
      if H.Num_Digits = 0 then
         return;
      end if;
      Num_New_Digits := Lshift_Num_New_Digits (H, Shift);
      Rx := H.Num_Digits - 1;
      Wx := H.Num_Digits - 1 + Num_New_Digits;

      --  Repeat: pick up a digit, put down a digit, right to left.  C's
      --  uint32_t "wx < 800" is false for a "negative" (wrapped) wx: that
      --  is Wx in 0 .. 799 here.
      while Rx >= 0 loop
         pragma Loop_Invariant (Rx in 0 .. H.Num_Digits - 1);
         pragma Loop_Invariant (Wx = Rx + Num_New_Digits);
         pragma Loop_Invariant (H.Num_Digits = H.Num_Digits'Loop_Entry
                                and then H.Decimal_Point = H.Decimal_Point'Loop_Entry
                                and then H.Negative = H.Negative'Loop_Entry);
         pragma Loop_Variant (Decreases => Rx);
         N := N + Shl (U64 (H.Digit (Rx)), Shift);
         Quo := N / 10;
         Rem_10 := N mod 10;  --  C: rem = n - (10 * quo).
         if Wx in 0 .. Digits_Precision - 1 then
            H.Digit (Wx) := U8 (Rem_10);
         elsif Rem_10 > 0 then
            H.Truncated := True;
         end if;
         N := Quo;
         Wx := Wx - 1;
         Rx := Rx - 1;
      end loop;

      --  Put down leading digits, right to left.  (N < 2 ** 64 has at most
      --  20 decimal digits, so Wx stays above -22.)
      while N > 0 loop
         pragma Loop_Invariant
           (Wx >= -2 - 20 + Integer (Int_Conv.Decimal_Length (N))
            and then Wx <= Digits_Precision + 19);
         pragma Loop_Invariant (H.Num_Digits = H.Num_Digits'Loop_Entry
                                and then H.Decimal_Point = H.Decimal_Point'Loop_Entry
                                and then H.Negative = H.Negative'Loop_Entry);
         pragma Loop_Variant (Decreases => N);
         if N >= 10 then
            Lemma_Length_Div_10 (N);
         end if;
         Quo := N / 10;
         Rem_10 := N mod 10;  --  C: rem = n - (10 * quo).
         if Wx in 0 .. Digits_Precision - 1 then
            H.Digit (Wx) := U8 (Rem_10);
         elsif Rem_10 > 0 then
            H.Truncated := True;
         end if;
         N := Quo;
         Wx := Wx - 1;
      end loop;

      --  Finish.
      H.Num_Digits := Integer'Min (H.Num_Digits + Num_New_Digits, Digits_Precision);
      H.Decimal_Point := H.Decimal_Point + Num_New_Digits;
      Trim (H);
   end Small_Lshift;

   ------------------
   -- Small_Rshift --
   ------------------

   procedure Small_Rshift (H : in out Decimal; Shift : Natural) is
      DP_Old : constant Integer := H.Decimal_Point with Ghost;
      Rx : Integer range 0 .. Digits_Precision + 64 := 0;  --  Read index.
      Wx : Integer range 0 .. Digits_Precision := 0;       --  Write index.
      N  : U64 := 0;
      Mask : U64;
      New_Digit : Decimal_Digit;
   begin
      --  Pick up enough leading digits to cover the first shift.  N stays
      --  below 10 * 2 ** Shift (so N >> Shift, the first new digit, is a
      --  decimal digit), and N is zero only while the digits read so far
      --  are.
      loop
         pragma Loop_Invariant (Rx <= H.Num_Digits and then (if N /= 0 then Rx >= 1));
         pragma Loop_Invariant (Shr (N, Shift) <= 9 and then (if Rx <= 1 then N <= 9));
         pragma Loop_Invariant (if N = 0 then (for all J in 0 .. Rx - 1 => H.Digit (J) = 0));
         pragma Loop_Variant (Increases => Rx);
         exit when Shr (N, Shift) /= 0;
         Lemma_Shr_Zero (N, Shift);
         if Rx < H.Num_Digits then
            --  Read a digit.
            Lemma_Append (N, U64 (H.Digit (Rx)), Shift);
            N := 10 * N + U64 (H.Digit (Rx));
            Rx := Rx + 1;
         elsif N = 0 then
            --  H's number used to be zero and remains zero.
            return;
         else
            --  Read sufficient implicit trailing zeroes.  N is in
            --  1 .. 2 ** Shift - 1, and 10 ** 19 > 2 ** 60 >= 2 ** Shift, so
            --  the C loop (while ((n >> shift) == 0)) ends within 19
            --  iterations.  The invariant N >= 10 ** (K - 1) proves it: the
            --  assertion after the loop says that the bound 64 is never
            --  reached.
            for K in 1 .. 64 loop
               pragma Loop_Invariant (Rx = H.Num_Digits + K - 1 and then N /= 0);
               pragma Loop_Invariant (K <= 20 and then N >= Pow10 (K - 1));
               pragma Loop_Invariant (Shr (N, Shift) <= 9 and then (if Rx <= 1 then N <= 9));
               exit when Shr (N, Shift) /= 0;
               Lemma_Shr_Zero (N, Shift);
               Lemma_Append (N, 0, Shift);
               N := 10 * N;
               Rx := Rx + 1;
            end loop;
            pragma Assert (Shr (N, Shift) /= 0);
            exit;
         end if;
      end loop;
      pragma Assert (Rx >= 1 and then Shr (N, Shift) in 1 .. 9);
      if Shift >= 4 and then Rx <= 1 then
         Lemma_Small (N, Shift);
      end if;
      pragma Assert (if Shift >= 4 then Rx >= 2);

      H.Decimal_Point := H.Decimal_Point - (Rx - 1);
      if H.Decimal_Point < -Decimal_Point_Range then
         --  After the shift, H's number is effectively zero.
         H.Num_Digits := 0;
         H.Decimal_Point := 0;
         H.Truncated := False;
         return;
      end if;
      pragma Assert (H.Decimal_Point in -Decimal_Point_Range .. DP_Old);

      --  Repeat: pick up a digit, put down a digit, left to right.  The
      --  first digit put down, at Wx = 0, is N >> Shift as the loop above
      --  left it: in 1 .. 9.
      Mask := Shl (1, Shift) - 1;
      declare
         Rx_0 : constant Integer := Rx;
      begin
         while Rx < H.Num_Digits loop
            pragma Loop_Invariant (Rx in Rx_0 .. H.Num_Digits - 1 and then Wx = Rx - Rx_0);
            pragma Loop_Invariant (H.Num_Digits = H.Num_Digits'Loop_Entry
                                   and then H.Decimal_Point = H.Decimal_Point'Loop_Entry
                                   and then H.Negative = H.Negative'Loop_Entry);
            pragma Loop_Invariant (Shr (N, Shift) <= 9);
            pragma Loop_Invariant (if Wx = 0 then Shr (N, Shift) /= 0 else H.Digit (0) /= 0);
            pragma Loop_Variant (Increases => Rx);
            New_Digit := U8 (Shr (N, Shift) and 16#FF#);  --  C: (uint8_t)(n >> shift)
            Lemma_Mask (N, Shift);
            Lemma_Append (N and Mask, U64 (H.Digit (Rx)), Shift);
            N := 10 * (N and Mask) + U64 (H.Digit (Rx));
            Rx := Rx + 1;
            H.Digit (Wx) := New_Digit;
            Wx := Wx + 1;
         end loop;
      end;

      --  Put down trailing digits, left to right.  Each iteration makes N
      --  a multiple of one more power of 2 (N := 10 * (N and Mask)), so
      --  after Shift iterations N and Mask is 0 and the next makes N zero:
      --  the C loop (while (n > 0)) runs at most Shift + 1 times, as this
      --  one does.  The invariant on N's low K bits proves it: the
      --  assertion after the loop says that N is zero there.
      for K in 0 .. Shift loop
         pragma Loop_Invariant (H.Num_Digits = H.Num_Digits'Loop_Entry
                                and then H.Decimal_Point = H.Decimal_Point'Loop_Entry
                                and then H.Negative = H.Negative'Loop_Entry
                                and then (N and (Shl (1, K) - 1)) = 0
                                and then Shr (N, Shift) <= 9
                                and then (if Wx = 0 then Shr (N, Shift) /= 0
                                          else H.Digit (0) /= 0));
         exit when N = 0;
         New_Digit := U8 (Shr (N, Shift) and 16#FF#);
         Lemma_Mask (N, Shift);
         Lemma_Append (N and Mask, 0, Shift);
         Lemma_Trailing (N, K, Shift);
         N := 10 * (N and Mask);
         if Wx < Digits_Precision then
            H.Digit (Wx) := New_Digit;
            Wx := Wx + 1;
         elsif New_Digit > 0 then
            H.Truncated := True;
         end if;
      end loop;
      pragma Assert (N = 0);
      pragma Assert (Wx >= 1 and then H.Digit (0) /= 0);

      --  Finish.
      H.Num_Digits := Wx;
      Trim (H);
   end Small_Rshift;

   ------------
   -- Lshift --
   ------------

   procedure Lshift (H : in out Decimal; Shift : Integer) is
      S : Integer := Shift;
   begin
      if Shift > 0 then
         while S > Shift_Max_Incl loop
            pragma Loop_Invariant (S in Shift_Max_Incl + 1 .. Shift);
            pragma Loop_Invariant
              (H.Decimal_Point <= H.Decimal_Point'Loop_Entry + 19 * ((Shift - S) / 60)
               and then H.Decimal_Point >= H.Decimal_Point'Loop_Entry
               and then (Shift - S) mod 60 = 0
               and then H.Negative = H.Negative'Loop_Entry);
            pragma Loop_Variant (Decreases => S);
            Small_Lshift (H, Shift_Max_Incl);
            S := S - Shift_Max_Incl;
         end loop;
         Small_Lshift (H, S);
      elsif Shift < 0 then
         while S < -Shift_Max_Incl loop
            pragma Loop_Invariant (S in Shift .. -Shift_Max_Incl - 1);
            pragma Loop_Invariant
              (H.Decimal_Point in -Decimal_Point_Range .. 20
               and then H.Negative = H.Negative'Loop_Entry);
            pragma Loop_Variant (Increases => S);
            Small_Rshift (H, Shift_Max_Incl);
            S := S + Shift_Max_Incl;
         end loop;
         Small_Rshift (H, -S);
      end if;
   end Lshift;

end Wuffs.Base.Strconv.HPD.Shifts;
