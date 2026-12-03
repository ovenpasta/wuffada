
package body Wuffs.Base.Strconv.HPD.Rendering with SPARK_Mode is

   pragma Assertion_Policy (Ignore);


   ----------------------------
   -- Render_Exponent_Absent --
   ----------------------------

   --  Both render functions write the text's bytes in order through Put,
   --  from Base (a count from Dst'First: 0, or Dst'Length - Len with
   --  Align_Right) to Base + Len - 1, where Len is the sum of the lengths
   --  of the text's parts, computed first as in the C.

   procedure Render_Exponent_Absent
     (Dst : in out Bytes; H : Decimal; Precision : Natural; Options : U32;
      N : out Byte_Count)
   is
      subtype Text_Length is Offset range 0 .. 16_000;
      subtype Position is Offset range 0 .. 2 ** 62 + 16_000;
      Sign_Len : constant Text_Length :=
        (if H.Negative or else Has (Options, Render_Number_XXX_Leading_Plus_Sign) then 1 else 0);
      Int_Len  : constant Text_Length :=
        (if H.Decimal_Point <= 0 then 1 else Offset (H.Decimal_Point));
      Frac_Len : constant Text_Length := (if Precision > 0 then Offset (Precision) + 1 else 0);
      Len      : constant Text_Length := Sign_Len + Int_Len + Frac_Len;
      Old_Dst  : constant Bytes (Dst'Range) := Dst with Ghost;
      Base     : Position;
      Ptr      : Position;

      procedure Put (B : U8) with
        Pre  => Base in 0 .. Dst'Length - Len and then Ptr in Base .. Base + Len - 1,
        Post => Ptr = Ptr'Old + 1
          and then (for all J in Dst'Range =>
                      (if J /= Dst'First + Ptr'Old then Dst (J) = Dst'Old (J)));

      procedure Put (B : U8) is
      begin
         Dst (Dst'First + Ptr) := B;
         Ptr := Ptr + 1;
      end Put;

      M : Integer;
      J : Integer;
   begin
      --  Don't modify dst if the formatted number won't fit.
      if Len > Dst'Length then
         N := 0;
         return;
      end if;

      --  Align-left or align-right.
      Base := (if Has (Options, Render_Number_XXX_Align_Right) then Dst'Length - Len else 0);
      Ptr := Base;
      pragma Assert (Base in 0 .. Dst'Length - Len);

      --  Leading "+-".
      if H.Negative then
         Put (Character'Pos ('-'));
      elsif Has (Options, Render_Number_XXX_Leading_Plus_Sign) then
         Put (Character'Pos ('+'));
      end if;
      pragma Assert (Ptr = Base + Sign_Len);
      pragma Assert
        (for all K in Dst'Range =>
           (if K - Dst'First < Base or else K - Dst'First >= Ptr then Dst (K) = Old_Dst (K)));

      --  Integral digits.
      if H.Decimal_Point <= 0 then
         Put (Character'Pos ('0'));
      else
         M := Integer'Min (H.Num_Digits, H.Decimal_Point);
         for I in 0 .. H.Decimal_Point - 1 loop
            pragma Loop_Invariant (Ptr = Base + Sign_Len + Offset (I));
            pragma Loop_Invariant
              (for all K in Dst'Range =>
                 (if K - Dst'First < Base or else K - Dst'First >= Ptr
                  then Dst (K) = Old_Dst (K)));
            Put (if I < M then 16#30# or H.Digit (I) else Character'Pos ('0'));
         end loop;
      end if;
      pragma Assert (Ptr = Base + Sign_Len + Int_Len);
      pragma Assert
        (for all K in Dst'Range =>
           (if K - Dst'First < Base or else K - Dst'First >= Ptr then Dst (K) = Old_Dst (K)));

      --  Separator and then fractional digits.
      if Precision > 0 then
         Put (if Has (Options, Render_Number_FXX_Decimal_Separator_Is_A_Comma)
              then Character'Pos (',') else Character'Pos ('.'));
         for I in 0 .. Precision - 1 loop
            pragma Loop_Invariant (Ptr = Base + Sign_Len + Int_Len + 1 + Offset (I));
            pragma Loop_Invariant
              (for all K in Dst'Range =>
                 (if K - Dst'First < Base or else K - Dst'First >= Ptr
                  then Dst (K) = Old_Dst (K)));
            --  C: uint32_t j = decimal_point + i, where a "negative" j is
            --  never below num_digits.
            J := H.Decimal_Point + I;
            Put (16#30# or (if J in 0 .. H.Num_Digits - 1 then H.Digit (J) else 0));
         end loop;
      end if;

      pragma Assert (Ptr = Base + Len);
      N := Len;
   end Render_Exponent_Absent;

   -----------------------------
   -- Render_Exponent_Present --
   -----------------------------

   procedure Render_Exponent_Present
     (Dst : in out Bytes; H : Decimal; Precision : Natural; Options : U32;
      N : out Byte_Count)
   is
      Exp0         : constant Integer := (if H.Num_Digits > 0 then H.Decimal_Point - 1 else 0);
      Negative_Exp : constant Boolean := Exp0 < 0;
      Exp          : Integer range 0 .. 4097 := abs Exp0;
      subtype Text_Length is Offset range 0 .. 16_000;
      subtype Position is Offset range 0 .. 2 ** 62 + 16_000;
      --  Minimum 3 bytes: first digit and then "e+-".
      Sign_Len : constant Text_Length :=
        (if H.Negative or else Has (Options, Render_Number_XXX_Leading_Plus_Sign) then 1 else 0);
      Frac_Len : constant Text_Length := (if Precision > 0 then Offset (Precision) + 1 else 0);
      Exp_Len  : constant Text_Length := (if Exp < 100 then 2 else 3);
      Len      : constant Text_Length := Sign_Len + 1 + Frac_Len + 2 + Exp_Len;
      Old_Dst  : constant Bytes (Dst'Range) := Dst with Ghost;
      Base     : Position;
      Ptr      : Position;

      procedure Put (B : U8) with
        Pre  => Base in 0 .. Dst'Length - Len and then Ptr in Base .. Base + Len - 1,
        Post => Ptr = Ptr'Old + 1
          and then (for all J in Dst'Range =>
                      (if J /= Dst'First + Ptr'Old then Dst (J) = Dst'Old (J)));

      procedure Put (B : U8) is
      begin
         Dst (Dst'First + Ptr) := B;
         Ptr := Ptr + 1;
      end Put;

      E : Integer;
      J : Integer;
   begin
      --  Don't modify dst if the formatted number won't fit.
      if Len > Dst'Length then
         N := 0;
         return;
      end if;

      --  Align-left or align-right.
      Base := (if Has (Options, Render_Number_XXX_Align_Right) then Dst'Length - Len else 0);
      Ptr := Base;
      pragma Assert (Base in 0 .. Dst'Length - Len);

      --  Leading "+-".
      if H.Negative then
         Put (Character'Pos ('-'));
      elsif Has (Options, Render_Number_XXX_Leading_Plus_Sign) then
         Put (Character'Pos ('+'));
      end if;

      --  Integral digit.
      if H.Num_Digits > 0 then
         Put (16#30# or H.Digit (0));
      else
         Put (Character'Pos ('0'));
      end if;
      pragma Assert (Ptr = Base + Sign_Len + 1);
      pragma Assert
        (for all K in Dst'Range =>
           (if K - Dst'First < Base or else K - Dst'First >= Ptr then Dst (K) = Old_Dst (K)));

      --  Separator and then fractional digits.
      if Precision > 0 then
         Put (if Has (Options, Render_Number_FXX_Decimal_Separator_Is_A_Comma)
              then Character'Pos (',') else Character'Pos ('.'));
         J := Integer'Min (H.Num_Digits, Precision + 1);
         for I in 1 .. Precision loop
            pragma Loop_Invariant (Ptr = Base + Sign_Len + 1 + Offset (I));
            pragma Loop_Invariant
              (for all K in Dst'Range =>
                 (if K - Dst'First < Base or else K - Dst'First >= Ptr
                  then Dst (K) = Old_Dst (K)));
            Put (if I < J then 16#30# or H.Digit (I) else Character'Pos ('0'));
         end loop;
      end if;
      pragma Assert (Ptr = Base + Sign_Len + 1 + Frac_Len);
      pragma Assert
        (for all K in Dst'Range =>
           (if K - Dst'First < Base or else K - Dst'First >= Ptr then Dst (K) = Old_Dst (K)));

      --  Exponent: "e+-" and then 2 or 3 digits.
      Put (Character'Pos ('e'));
      Put (if Negative_Exp then Character'Pos ('-') else Character'Pos ('+'));
      if Exp < 10 then
         Put (Character'Pos ('0'));
         Put (16#30# or U8 (Exp));
      elsif Exp < 100 then
         Put (16#30# or U8 (Exp / 10));
         Put (16#30# or U8 (Exp mod 10));
      else
         E := Exp / 100;
         Exp := Exp - E * 100;
         Put (16#30# or U8 (E));
         Put (16#30# or U8 (Exp / 10));
         Put (16#30# or U8 (Exp mod 10));
      end if;

      pragma Assert (Ptr = Base + Len);
      N := Len;
   end Render_Exponent_Present;

end Wuffs.Base.Strconv.HPD.Rendering;
