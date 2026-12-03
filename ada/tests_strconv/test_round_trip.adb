--  Ada-only property tests, independent of the C oracle: parsing what was
--  rendered gives back the value.
--
--    * every u64 / i64 boundary (0, 1, powers of 2 and 10, each -1, +0 and
--      +1, and their negations) and a million random integers, through
--      Render_Number_U64 / I64 with every sign and alignment option and
--      Parse_Number_U64 / I64;
--    * every power of 2, the extremes, and two million random doubles
--      (bit patterns), through Render_Number_F64 with
--      Just_Enough_Precision in the %e, %f and %g forms, and with 17
--      significant digits (%e, precision 16), with '.' and with ',', and
--      Parse_Number_F64.  Infinities come back as themselves, NaNs as a
--      NaN.

with Interfaces;
with Wuffs;
with Wuffs.Base.Strconv;            use Wuffs.Base.Strconv;
with Wuffs.Base.Strconv.Float_Conv;
with Wuffs.Base.Strconv.Int_Conv;
with Strconv_Test_Support;          use Strconv_Test_Support;

procedure Test_Round_Trip is

   use Wuffs;
   use type Interfaces.Unsigned_32;
   use type Interfaces.Unsigned_64;
   use type Interfaces.Integer_64;

   Bad_Ints   : Natural := 0;
   Bad_Floats : Natural := 0;
   Num_Ints   : Natural := 0;
   Num_Floats : Natural := 0;

   function To_I64 (X : U64) return Interfaces.Integer_64 is
     (if X < 2 ** 63 then Interfaces.Integer_64 (X)
      else -Interfaces.Integer_64 (0 - X - 1) - 1);

   procedure Int_Round_Trip (X : U64);

   procedure Int_Round_Trip (X : U64) is
      Dst : Bytes (0 .. 23);
      N   : Index;
      U   : Result_U64;
      I   : Result_I64;
      Opt : U32;
   begin
      for O in U32'(0) .. 3 loop
         Opt := Interfaces.Shift_Left (O, 8);  --  ALIGN_RIGHT, LEADING_PLUS_SIGN
         Int_Conv.Render_Number_U64 (Dst, X, Opt, N);
         declare
            Text : Bytes renames Dst ((if (Opt and 16#100#) /= 0 then Dst'Last + 1 - N else 0)
                                      .. (if (Opt and 16#100#) /= 0 then Dst'Last else N - 1));
         begin
            if (Opt and 16#200#) = 0 then
               U := Int_Conv.Parse_Number_U64 (Text, 0);
               if U /= (Ok_Status, X) then
                  Bad_Ints := Bad_Ints + 1;
               end if;
            elsif X < 2 ** 63 then
               I := Int_Conv.Parse_Number_I64 (Text, 0);
               if I /= (Ok_Status, To_I64 (X)) then
                  Bad_Ints := Bad_Ints + 1;
               end if;
            end if;
         end;
         Int_Conv.Render_Number_I64 (Dst, To_I64 (X), Opt, N);
         declare
            Text : Bytes renames Dst ((if (Opt and 16#100#) /= 0 then Dst'Last + 1 - N else 0)
                                      .. (if (Opt and 16#100#) /= 0 then Dst'Last else N - 1));
         begin
            I := Int_Conv.Parse_Number_I64 (Text, 0);
            if I /= (Ok_Status, To_I64 (X)) then
               Bad_Ints := Bad_Ints + 1;
            end if;
         end;
         Num_Ints := Num_Ints + 2;
      end loop;
   end Int_Round_Trip;

   Dst : Bytes (0 .. 2047);

   procedure Float_Round_Trip (X : U64; Precision : U32; Options : U32);

   procedure Float_Round_Trip (X : U64; Precision : U32; Options : U32) is
      N : Byte_Count;
      R : Result_F64;
      Is_NaN : constant Boolean :=
        Float_Conv.Is_Inf_Or_NaN (X) and then (X and 16#000F_FFFF_FFFF_FFFF#) /= 0;
   begin
      Float_Conv.Render_Number_F64 (Dst, X, Precision, Options, N);
      R := Float_Conv.Parse_Number_F64
        (Dst (0 .. N - 1),
         (if (Options and Render_Number_FXX_Decimal_Separator_Is_A_Comma) /= 0
          then Parse_Number_FXX_Decimal_Separator_Is_A_Comma else 0));
      if N = 0 or else R.Status /= Ok_Status
        or else (if Is_NaN
                 then not Float_Conv.Is_Inf_Or_NaN (R.Bits)
                   or else (R.Bits and 16#000F_FFFF_FFFF_FFFF#) = 0
                 else R.Bits /= X)
      then
         Bad_Floats := Bad_Floats + 1;
      end if;
      Num_Floats := Num_Floats + 1;
   end Float_Round_Trip;

   Just_Enough : constant U32 := Render_Number_FXX_Just_Enough_Precision;
   Forms : constant array (0 .. 3) of U32 :=
     [Just_Enough,
      Just_Enough or Render_Number_FXX_Exponent_Present,
      Just_Enough or Render_Number_FXX_Exponent_Absent,
      Render_Number_FXX_Exponent_Present];

   procedure All_Forms (X : U64);

   procedure All_Forms (X : U64) is
   begin
      for F in Forms'Range loop
         Float_Round_Trip (X, (if F = 3 then 16 else 0), Forms (F));
         Float_Round_Trip (X, (if F = 3 then 16 else 0),
                           Forms (F) or Render_Number_FXX_Decimal_Separator_Is_A_Comma);
      end loop;
   end All_Forms;

   Specials : constant array (0 .. 3) of U64 :=
     [16#7FF0_0000_0000_0000#, 16#FFF0_0000_0000_0000#,
      16#7FF8_0000_0000_0000#, 16#FFF0_0000_0000_0001#];

   P10    : U64 := 1;
   P2, R  : U64;
   Amount : Natural;
begin
   Start (16#5EED#);

   for I in 0 .. 19 loop
      for D in U64'(0) .. 2 loop
         Int_Round_Trip (P10 + D - 1);
         Int_Round_Trip (0 - (P10 + D - 1));
      end loop;
      P10 := P10 * 10;
   end loop;
   for I in 0 .. 63 loop
      P2 := Interfaces.Shift_Left (1, I);
      for D in U64'(0) .. 2 loop
         Int_Round_Trip (P2 + D - 1);
         Int_Round_Trip (0 - (P2 + D - 1));
      end loop;
   end loop;
   for K in 1 .. 1_000_000 loop
      R := Rnd;
      Amount := Natural (Pick (64));
      Int_Round_Trip (Interfaces.Shift_Right (R, Amount));
   end loop;
   Check (Bad_Ints = 0, "integer round trips");

   --  Every power of 2 and its neighbours, both signs; the extremes.
   for E in U64'(0) .. 2046 loop
      for M in U64'(0) .. 2 loop
         All_Forms (Interfaces.Shift_Left (E, 52) or M);
         All_Forms (Interfaces.Shift_Left (E, 52) or 16#000F_FFFF_FFFF_FFFF# or M);
         All_Forms (Interfaces.Shift_Left (E, 52) or 16#8000_0000_0000_0000# or M);
      end loop;
   end loop;
   for X of Specials loop
      All_Forms (X);
   end loop;
   --  Random doubles: one form each, and 17 digits for every fourth.
   for K in 0 .. 1_999_999 loop
      R := Rnd;
      Float_Round_Trip (R, 0, Forms (K mod 3)
                        or (if K mod 7 = 0 then Render_Number_FXX_Decimal_Separator_Is_A_Comma
                            else 0));
      if K mod 4 = 0 then
         Float_Round_Trip (R, 16, Forms (3));
      end if;
   end loop;
   Check (Bad_Floats = 0, "floating-point round trips");

   Note ("  integer round trips:", Num_Ints);
   Note ("  floating-point round trips:", Num_Floats);
end Test_Round_Trip;
