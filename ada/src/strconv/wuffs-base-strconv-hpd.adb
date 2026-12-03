with Wuffs.Base.Strconv.Int_Conv;

package body Wuffs.Base.Strconv.HPD with SPARK_Mode is

   pragma Assertion_Policy (Ignore);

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

   ----------
   -- Trim --
   ----------

   procedure Trim (H : in out Decimal) is
   begin
      while H.Num_Digits > 0 and then H.Digit (H.Num_Digits - 1) = 0 loop
         pragma Loop_Invariant (H.Num_Digits <= H.Num_Digits'Loop_Entry
                                and then H.Decimal_Point = H.Decimal_Point'Loop_Entry
                                and then H.Negative = H.Negative'Loop_Entry
                                and then H.Truncated = H.Truncated'Loop_Entry);
         pragma Loop_Invariant
           (for all J in H.Num_Digits .. H.Num_Digits'Loop_Entry - 1 => H.Digit (J) = 0);
         pragma Loop_Variant (Decreases => H.Num_Digits);
         H.Num_Digits := H.Num_Digits - 1;
      end loop;
   end Trim;

   ------------
   -- Assign --
   ------------

   procedure Assign (H : in out Decimal; X : U64; Negative : Boolean) is
      N : Integer range 0 .. 20 := 0;
   begin
      --  Set H's digits.  Like the C, work right to left in a 40-byte
      --  buffer from its middle, then copy 20 bytes from where the digits
      --  start: Digit (N .. 19) become zero.
      if X > 0 then
         declare
            Buf       : array (Integer range 0 .. 39) of Decimal_Digit := [others => 0];
            Ptr       : Integer range 0 .. 20 := 20;
            V         : U64 := X;
            Remaining : U64;
         begin
            loop
               pragma Loop_Invariant
                 (V > 0 and then N = 20 - Ptr
                  and then N + Integer (Int_Conv.Decimal_Length (V))
                             = Integer (Int_Conv.Decimal_Length (X)));
               pragma Loop_Variant (Decreases => V);
               if V >= 10 then
                  Lemma_Length_Div_10 (V);
               end if;
               Remaining := V / 10;
               V := V mod 10;  --  C: x -= remaining * 10.
               Ptr := Ptr - 1;
               Buf (Ptr) := U8 (V);
               N := N + 1;
               V := Remaining;
               exit when V = 0;
            end loop;
            --  (The invariant also keeps GNATprove from unrolling the
            --  loop: unrolled, the postcondition's proof obligation grew
            --  large enough for the provers to give up or, for alt-ergo,
            --  not to stop.)
            for I in 0 .. 19 loop
               H.Digit (I) := Buf (Ptr + I);
               pragma Loop_Invariant (for all J in 0 .. I => H.Digit (J) = Buf (Ptr + J));
            end loop;
         end;
      end if;

      --  Set H's other fields.
      H.Num_Digits := N;
      H.Decimal_Point := N;
      H.Negative := Negative;
      H.Truncated := False;
      Trim (H);
   end Assign;

   ---------------------
   -- Rounded_Integer --
   ---------------------

   function Rounded_Integer (H : Decimal) return U64 is
      N        : U64 := 0;
      Round_Up : Boolean := False;
      DP       : Integer;
   begin
      if H.Num_Digits = 0 or else H.Decimal_Point < 0 then
         return 0;
      elsif H.Decimal_Point > 18 then
         return U64'Last;
      end if;

      DP := H.Decimal_Point;
      for I in 0 .. DP - 1 loop
         N := 10 * N + (if I < H.Num_Digits then U64 (H.Digit (I)) else 0);
      end loop;

      if DP < H.Num_Digits then
         Round_Up := H.Digit (DP) >= 5;
         if H.Digit (DP) = 5 and then DP + 1 = H.Num_Digits then
            --  We are exactly halfway.  If we're truncated, round up,
            --  otherwise round to even.
            Round_Up := H.Truncated or else (DP > 0 and then (H.Digit (DP - 1) and 1) /= 0);
         end if;
      end if;
      if Round_Up then
         N := N + 1;
      end if;
      return N;
   end Rounded_Integer;

   ----------------
   -- Round_Down --
   ----------------

   procedure Round_Down (H : in out Decimal; N : Integer) is
   begin
      if N < 0 or else H.Num_Digits <= N then
         return;
      end if;
      H.Num_Digits := N;
      Trim (H);
   end Round_Down;

   --------------
   -- Round_Up --
   --------------

   procedure Round_Up (H : in out Decimal; N : Integer) is
   begin
      if N < 0 or else H.Num_Digits <= N then
         return;
      end if;

      for I in reverse 0 .. N - 1 loop
         pragma Loop_Invariant (H.Num_Digits = H.Num_Digits'Loop_Entry
                                and then H.Decimal_Point = H.Decimal_Point'Loop_Entry
                                and then H.Negative = H.Negative'Loop_Entry);
         if H.Digit (I) < 9 then
            H.Digit (I) := H.Digit (I) + 1;
            H.Num_Digits := I + 1;
            return;
         end if;
      end loop;

      --  The number is all 9s.  Change to a single 1 and adjust the
      --  decimal point.
      H.Digit (0) := 1;
      H.Num_Digits := 1;
      H.Decimal_Point := H.Decimal_Point + 1;
   end Round_Up;

   -------------------
   -- Round_Nearest --
   -------------------

   procedure Round_Nearest (H : in out Decimal; N : Integer) is
      Up : Boolean;
   begin
      if N < 0 or else H.Num_Digits <= N then
         return;
      end if;
      Up := H.Digit (N) >= 5;
      if H.Digit (N) = 5 and then N + 1 = H.Num_Digits then
         Up := H.Truncated or else (N > 0 and then (H.Digit (N - 1) and 1) /= 0);
      end if;

      if Up then
         Round_Up (H, N);
      else
         Round_Down (H, N);
      end if;
   end Round_Nearest;

end Wuffs.Base.Strconv.HPD;
