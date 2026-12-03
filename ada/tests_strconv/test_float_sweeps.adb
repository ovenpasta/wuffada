--  The floating-point sweeps: twins of sweep_ieee, sweep_parse_f64_strings,
--  sweep_parse_f64_boundaries, sweep_parse_f64_random,
--  sweep_parse_f64_long, sweep_parse_f64_halfway,
--  sweep_parse_f64_leading_zeroes and sweep_render_f64 in oracle/oracle.c (same
--  cases, same random numbers, same digest).

with Interfaces;
with Wuffs;
with Wuffs.Base.Strconv;            use Wuffs.Base.Strconv;
with Wuffs.Base.Strconv.Float_Conv;
with Wuffs.Base.Strconv.IEEE_754;
with Strconv_Inputs;
with Strconv_Oracle_Data;
with Strconv_Test_Buffers;          use Strconv_Test_Buffers;
with Strconv_Test_Support;          use Strconv_Test_Support;

procedure Test_Float_Sweeps is

   use Wuffs;
   use type Interfaces.Unsigned_8;
   use type Interfaces.Unsigned_32;
   use type Interfaces.Unsigned_64;

   package OD renames Strconv_Oracle_Data;

   function Shl (X : U64; N : Natural) return U64 renames Interfaces.Shift_Left;
   function Shr (X : U64; N : Natural) return U64 renames Interfaces.Shift_Right;

   function Byte (C : Character) return U8 is (Character'Pos (C));

   --  Appends the decimal text of V (C's "%d") to Buf at N.
   procedure Put_Int (Buf : in out Bytes; N : in out Index; V : Long_Long_Integer);

   procedure Put_Int (Buf : in out Bytes; N : in out Index; V : Long_Long_Integer) is
      T : Bytes (0 .. 23);
      K : Index := 0;
      X : Long_Long_Integer := abs V;
   begin
      if V < 0 then
         Buf (N) := Byte ('-');
         N := N + 1;
      end if;
      loop
         T (K) := Byte ('0') + U8 (X mod 10);
         K := K + 1;
         X := X / 10;
         exit when X = 0;
      end loop;
      for I in reverse 0 .. K - 1 loop
         Buf (N) := T (I);
         N := N + 1;
      end loop;
   end Put_Int;

   procedure Put_Text (Buf : in out Bytes; N : in out Index; S : String);

   procedure Put_Text (Buf : in out Bytes; N : in out Index; S : String) is
   begin
      for C of S loop
         Buf (N) := Byte (C);
         N := N + 1;
      end loop;
   end Put_Text;

   ----------
   -- IEEE --
   ----------

   procedure IEEE_F64 (U : U64);

   procedure IEEE_F64 (U : U64) is
      A : constant IEEE_754.Lossy_Value_U16 := IEEE_754.From_F64_To_U16_Truncate (U);
      B : constant IEEE_754.Lossy_Value_U32 := IEEE_754.From_F64_To_U32_Truncate (U);
   begin
      Mix (U64 (A.Value));
      Mix (A.Lossy);
      Mix (U64 (B.Value));
      Mix (B.Lossy);
      Count_Case;
   end IEEE_F64;

   procedure Sweep_IEEE;

   procedure Sweep_IEEE is
      Mans : array (0 .. 6) of U64;
      R, Exp, Man : U64;
      Amount : Natural;
   begin
      Start (5);
      for Sign in U64'(0) .. 1 loop
         for E in U64'(0) .. 2047 loop
            Mans (0 .. 5) := [0, 1, 2, 16#0008_0000_0000_0000#, 16#000F_FFFF_FFFF_FFFF#,
                              Rnd and 16#000F_FFFF_FFFF_FFFF#];
            for I in 0 .. 5 loop
               IEEE_F64 (Shl (Sign, 63) or Shl (E, 52) or Mans (I));
            end loop;
         end loop;
      end loop;
      Mark (OD.IEEE_Marks, "IEEE every exponent");
      for K in 1 .. 200_000 loop
         R := Rnd;
         Exp := 16#360# + Pick (16#130#);
         Amount := Natural (Pick (53));
         Man := R and (Shl (1, Amount) - 1);
         IEEE_F64 ((R and 16#8000_0000_0000_0000#) or Shl (Exp, 52) or Man);
      end loop;
      Mark (OD.IEEE_Marks, "IEEE thresholds");
      for K in 1 .. 200_000 loop
         IEEE_F64 (Rnd);
      end loop;
      Mark (OD.IEEE_Marks, "IEEE random");
      for U in U16'Range loop
         Mix (IEEE_754.From_U16_To_F64 (U));
         Count_Case;
      end loop;
      Mark (OD.IEEE_Marks, "IEEE from u16");
      for Sign in U32'(0) .. 1 loop
         for E in U32'(0) .. 255 loop
            Mans := [0, 1, 2, 16#40_0000#, 16#3F_FFFF#, 16#7F_FFFF#, Shr (Rnd, 41)];
            for I in 0 .. 6 loop
               Mix (IEEE_754.From_U32_To_F64
                      (Interfaces.Shift_Left (Sign, 31) or Interfaces.Shift_Left (E, 23)
                       or U32 (Mans (I))));
               Count_Case;
            end loop;
         end loop;
      end loop;
      for K in 1 .. 200_000 loop
         Mix (IEEE_754.From_U32_To_F64 (U32 (Shr (Rnd, 32))));
         Count_Case;
      end loop;
      Mark (OD.IEEE_Marks, "IEEE from u32");
      Finish ("IEEE", OD.IEEE, OD.IEEE_Cases);
   end Sweep_IEEE;

   -------------------
   -- Parsing, base --
   -------------------

   F64_Parse_Opts : constant array (0 .. 7) of U32 :=
     [16#0000_0000#, 16#0000_0001#, 16#0000_0002#, 16#0000_0010#,
      16#0000_0020#, 16#0000_0033#, 16#FFFF_FFFF#, 16#FFFF_FFCC#];

   --  C: parse_f64_opts.
   procedure Parse_F64_Opts (P : Bytes; Options : U32);

   procedure Parse_F64_Opts (P : Bytes; Options : U32) is
      procedure Act (S : Bytes; D : in out Bytes);

      procedure Act (S : Bytes; D : in out Bytes) is
         pragma Unreferenced (D);
         R : constant Result_F64 := Float_Conv.Parse_Number_F64 (S, Options);
      begin
         Mix_Status (R.Status);
         Mix (R.Bits);
         Count_Case;
      end Act;
      Empty : Bytes (1 .. 0);
   begin
      if P'Length > Src_Lo'Length then
         Act (P, Empty);
      else
         Placed (P, 0, Act'Access);
      end if;
   end Parse_F64_Opts;

   --  C: parse_f64.
   procedure Parse_F64 (P : Bytes);

   procedure Parse_F64 (P : Bytes) is
   begin
      for O of F64_Parse_Opts loop
         Parse_F64_Opts (P, O);
      end loop;
   end Parse_F64;

   -----------------------
   -- Parse_F64_Strings --
   -----------------------

   procedure Sweep_Parse_F64_Strings;

   procedure Sweep_Parse_F64_Strings is
      use Strconv_Inputs;
      Buf : Bytes (0 .. 2047);
      N   : Index;
      Prefixes : constant String := "|+|-|_|+_|_-_|";
      Suffixes : constant String := "|_|__|x|inf|";

      procedure Field (List : String; I : Natural; First, Last : out Natural);

      procedure Field (List : String; I : Natural; First, Last : out Natural) is
         K : Natural := 0;
      begin
         First := List'First;
         Last := List'First - 1;
         for J in List'Range loop
            if List (J) = '|' then
               if K = I then
                  Last := J - 1;
                  return;
               end if;
               K := K + 1;
               First := J + 1;
            end if;
         end loop;
      end Field;

      procedure Word_Case (W : String);
      procedure Word_Case (W : String) is
         PF, PL, SF, SL : Natural;
         Ch : U8;
      begin
         for C in U32'(0) .. Interfaces.Shift_Left (1, W'Length) - 1 loop
            for P in 0 .. 5 loop
               for S in 0 .. 4 loop
                  N := 0;
                  Field (Prefixes, P, PF, PL);
                  Put_Text (Buf, N, Prefixes (PF .. PL));
                  for I in W'Range loop
                     Ch := Byte (W (I));
                     if (Interfaces.Shift_Right (C, I - W'First) and 1) /= 0 then
                        Ch := Ch - 16#20#;
                     end if;
                     Buf (N) := Ch;
                     N := N + 1;
                  end loop;
                  Field (Suffixes, S, SF, SL);
                  Put_Text (Buf, N, Suffixes (SF .. SL));
                  Parse_F64 (Buf (0 .. N - 1));
               end loop;
            end loop;
         end loop;
      end Word_Case;

   begin
      Start (6);
      for I in 1 .. F64_String_Count loop
         declare
            First : constant Positive := F64_String_End (I - 1) + 1;
            Last  : constant Natural := F64_String_End (I);
         begin
            N := 0;
            Put_Text (Buf, N, F64_String_Data (First .. Last));
            for Cut in 0 .. N loop
               Parse_F64 (Buf (0 .. N - Cut - 1));
            end loop;
         end;
         if I mod 50 = 0 then
            Mark (OD.Parse_F64_Strings_Marks, "Parse_F64_Strings strings");
         end if;
      end loop;
      Mark (OD.Parse_F64_Strings_Marks, "Parse_F64_Strings strings");
      Word_Case ("inf");
      Mark (OD.Parse_F64_Strings_Marks, "Parse_F64_Strings inf");
      Word_Case ("infinity");
      Mark (OD.Parse_F64_Strings_Marks, "Parse_F64_Strings infinity");
      Word_Case ("nan");
      Mark (OD.Parse_F64_Strings_Marks, "Parse_F64_Strings nan");
      Finish ("Parse_F64_Strings", OD.Parse_F64_Strings, OD.Parse_F64_Strings_Cases);
   end Sweep_Parse_F64_Strings;

   --------------------------
   -- Parse_F64_Boundaries --
   --------------------------

   --  C: g_big, a decimal big number, little-endian digits.
   Big_Len    : Index := 0;

   procedure Big_Set (V0 : U64);
   procedure Big_Set (V0 : U64) is
      V : U64 := V0;
   begin
      Big_Len := 0;
      loop
         Big_Digits (Big_Len) := U8 (V mod 10);
         Big_Len := Big_Len + 1;
         V := V / 10;
         exit when V = 0;
      end loop;
   end Big_Set;

   procedure Big_Mul (K : U32);
   procedure Big_Mul (K : U32) is
      Carry : U32 := 0;
      X     : U32;
   begin
      for I in 0 .. Big_Len - 1 loop
         X := U32 (Big_Digits (I)) * K + Carry;
         Big_Digits (I) := U8 (X mod 10);
         Carry := X / 10;
      end loop;
      while Carry /= 0 loop
         Big_Digits (Big_Len) := U8 (Carry mod 10);
         Big_Len := Big_Len + 1;
         Carry := Carry / 10;
      end loop;
   end Big_Mul;

   procedure Big_Dec;
   procedure Big_Dec is
      I : Index := 0;
   begin
      while Big_Digits (I) = 0 loop
         Big_Digits (I) := 9;
         I := I + 1;
      end loop;
      Big_Digits (I) := Big_Digits (I) - 1;
      while Big_Len > 1 and then Big_Digits (Big_Len - 1) = 0 loop
         Big_Len := Big_Len - 1;
      end loop;
   end Big_Dec;

   function Big_Exact (V : U64; E2 : Integer) return Integer;

   function Big_Exact (V : U64; E2 : Integer) return Integer is
   begin
      Big_Set (V);
      if E2 >= 0 then
         for I in 1 .. E2 loop
            Big_Mul (2);
         end loop;
         return 0;
      end if;
      for I in 1 .. -E2 loop
         Big_Mul (5);
      end loop;
      return E2;
   end Big_Exact;


   --  C: big_text.
   function Big_Text (Exp10 : Integer; Nines : Natural) return Index;

   function Big_Text (Exp10 : Integer; Nines : Natural) return Index is
      N : Index := 0;
   begin
      for I in reverse 0 .. Big_Len - 1 loop
         Text (N) := Byte ('0') + Big_Digits (I);
         N := N + 1;
      end loop;
      for I in 1 .. Nines loop
         Text (N) := Byte ('9');
         N := N + 1;
      end loop;
      Text (N) := Byte ('e');
      N := N + 1;
      Put_Int (Text, N, Long_Long_Integer (Exp10 - Nines));
      return N;
   end Big_Text;

   --  C: parse_around.
   procedure Parse_Around (M : U64; E : Integer; Options : U32);

   procedure Parse_Around (M : U64; E : Integer; Options : U32) is
      Tails : constant array (0 .. 2) of Natural := [1, 5, 40];
      X : Integer;
      N, K : Index;
      H : U64;
   begin
      X := Big_Exact (M, E);
      N := Big_Text (X, 0);
      Parse_F64_Opts (Text (0 .. N - 1), Options);
      for Side in 0 .. 1 loop
         H := (if Side = 1 then 2 * M + 1 else 2 * M - 1);
         X := Big_Exact (H, E - 1);
         N := Big_Text (X, 0);
         Parse_F64_Opts (Text (0 .. N - 1), Options);
         --  Just above: one more digit 1.
         K := 0;
         while Text (K) /= Byte ('e') loop
            K := K + 1;
         end loop;
         Text (K) := Byte ('1');
         N := K + 1;
         Text (N) := Byte ('e');
         N := N + 1;
         Put_Int (Text, N, Long_Long_Integer (X - 1));
         Parse_F64_Opts (Text (0 .. N - 1), Options);
         --  Just below: minus one in the last digit, then nines.
         Big_Dec;
         N := Big_Text (X, Tails (Side + Integer (M and 1)));
         Parse_F64_Opts (Text (0 .. N - 1), Options);
      end loop;
   end Parse_Around;

   procedure Sweep_Parse_F64_Boundaries;

   procedure Sweep_Parse_F64_Boundaries is
      Buf : Bytes (0 .. 63);
      N   : Index;
      M, R : U64;
      EE  : Integer;
   begin
      Start (7);
      for K in -345 .. 330 loop
         N := 0;
         Put_Text (Buf, N, "1e");
         Put_Int (Buf, N, Long_Long_Integer (K));
         Parse_F64 (Buf (0 .. N - 1));
         N := 0;
         Put_Text (Buf, N, "9.9999999999999999e");
         Put_Int (Buf, N, Long_Long_Integer (K - 1));
         Parse_F64 (Buf (0 .. N - 1));
         N := 0;
         Put_Text (Buf, N, "1.0000000000000001e");
         Put_Int (Buf, N, Long_Long_Integer (K));
         Parse_F64 (Buf (0 .. N - 1));
         N := 0;
         Put_Text (Buf, N, "-0.00000000000000000000001e");
         Put_Int (Buf, N, Long_Long_Integer (K + 23));
         Parse_F64 (Buf (0 .. N - 1));
      end loop;
      Mark (OD.Parse_F64_Boundaries_Marks, "Parse_F64_Boundaries powers of 10");
      for E in -1074 .. 1023 loop
         M := 1;
         EE := E;
         if E > -1022 then
            M := Shl (1, 52);
            EE := E - 52;
         end if;
         Parse_Around (M, EE, 16#20# * U32 (E mod 2));
         if E rem 100 = 99 then
            Mark (OD.Parse_F64_Boundaries_Marks, "Parse_F64_Boundaries powers of 2");
         end if;
      end loop;
      Mark (OD.Parse_F64_Boundaries_Marks, "Parse_F64_Boundaries powers of 2");
      Parse_Around (16#1F_FFFF_FFFF_FFFF#, 971, 0);
      Parse_Around (16#1F_FFFF_FFFF_FFFF#, 971, 16#20#);
      Parse_Around (16#F_FFFF_FFFF_FFFF#, -1074, 0);
      Parse_Around (Shl (1, 52), -1074, 0);
      Mark (OD.Parse_F64_Boundaries_Marks, "Parse_F64_Boundaries extremes");
      for K in 0 .. 3999 loop
         R := Rnd;
         M := Shr (R, 11) or Shl (1, 52);
         EE := Integer (Pick (2046)) - 1074;
         if (R and 7) = 0 then
            M := Shr (R, 12) or 1;
            EE := -1074;
         end if;
         Parse_Around (M, EE, 0);
         if K mod 500 = 499 then
            Mark (OD.Parse_F64_Boundaries_Marks, "Parse_F64_Boundaries random");
         end if;
      end loop;
      Finish ("Parse_F64_Boundaries", OD.Parse_F64_Boundaries, OD.Parse_F64_Boundaries_Cases);
   end Sweep_Parse_F64_Boundaries;

   ----------------------
   -- Parse_F64_Random --
   ----------------------

   F64_Junk : constant String := "_,.xeE+-i n0d";

   --  C: random_f64_text.
   procedure Random_F64_Text (Buf : in out Bytes; N : out Index);

   procedure Random_F64_Text (Buf : in out Bytes; N : out Index) is
      Shape : constant U64 := Rnd;
      Int_Digits, Frac, ED, At_Pos : Index;
      Zeros, S, J : U64;
      Ch : U8;
   begin
      N := 0;
      if (Shape and 1) /= 0 then
         Buf (N) := (if (Shape and 2) /= 0 then Byte ('-') else Byte ('+'));
         N := N + 1;
      end if;
      Int_Digits := Index (Pick (if (Shr (Shape, 2) and 3) = 0 then 30 else 20));
      Zeros := Pick (4);
      for I in 0 .. Int_Digits - 1 loop
         Buf (N) := Byte ('0') + (if U64 (I) < Zeros then 0 else U8 (Pick (10)));
         N := N + 1;
      end loop;
      if (Shr (Shape, 4) and 1) /= 0 then
         Buf (N) := (if (Shr (Shape, 5) and 7) = 0 then Byte (',') else Byte ('.'));
         N := N + 1;
         Frac := Index (Pick (if (Shr (Shape, 8) and 3) = 0 then 40 else 20));
         for I in 1 .. Frac loop
            Buf (N) := Byte ('0') + U8 (Pick (10));
            N := N + 1;
         end loop;
      end if;
      if (Shr (Shape, 10) and 1) /= 0 then
         Buf (N) := (if (Shr (Shape, 11) and 1) /= 0 then Byte ('e') else Byte ('E'));
         N := N + 1;
         S := Shr (Shape, 12) and 3;
         if S = 1 then
            Buf (N) := Byte ('-');
            N := N + 1;
         elsif S = 2 then
            Buf (N) := Byte ('+');
            N := N + 1;
         end if;
         ED := 1 + Index (Pick (if (Shr (Shape, 14) and 7) = 0 then 12 else 3));
         for I in 1 .. ED loop
            Buf (N) := Byte ('0') + U8 (Pick (10));
            N := N + 1;
         end loop;
      end if;
      J := Shr (Shape, 17) and 15;
      for I in U64'(0) .. 2 loop
         exit when I >= J or else N = 0;
         At_Pos := Index (Pick (U64 (N) + 1));
         Ch := Byte (F64_Junk (1 + Integer (Pick (13))));
         if (Shr (Shape, 21 + Natural (I)) and 1) /= 0 then
            Buf (At_Pos + 1 .. N) := Buf (At_Pos .. N - 1);
            Buf (At_Pos) := Ch;
            N := N + 1;
         elsif At_Pos < N then
            Buf (At_Pos) := Ch;
         end if;
      end loop;
   end Random_F64_Text;

   procedure Sweep_Parse_F64_Random;

   procedure Sweep_Parse_F64_Random is
      Buf : Bytes (0 .. 255);
      N   : Index;
      O   : U32;
   begin
      Start (8);
      for K in 0 .. 2_999_999 loop
         Random_F64_Text (Buf, N);
         O := U32 (Pick (64));
         O := (O and 3) or Interfaces.Shift_Left (O and 16#C#, 2)
           or (if (O and 16#30#) /= 0
               then Interfaces.Shift_Left (16#100#, Natural (Interfaces.Shift_Right (O, 4)))
               else 0);
         Parse_F64_Opts (Buf (0 .. N - 1), O);
         if K mod 100_000 = 99_999 then
            Mark (OD.Parse_F64_Random_Marks, "Parse_F64_Random");
         end if;
      end loop;
      Finish ("Parse_F64_Random", OD.Parse_F64_Random, OD.Parse_F64_Random_Cases);
   end Sweep_Parse_F64_Random;

   --------------------
   -- Parse_F64_Long --
   --------------------

   procedure Sweep_Parse_F64_Long;

   procedure Sweep_Parse_F64_Long is
      N : Index;
      Z : constant Index := 30000;
   begin
      Start (9);
      for Len in Index range 790 .. 812 loop
         for Form in 0 .. 5 loop
            N := 0;
            case Form is
               when 0 =>
                  Big (N) := Byte ('1');
                  N := N + 1;
                  for I in 1 .. Len - 1 loop
                     Big (N) := Byte ('2');
                     N := N + 1;
                  end loop;
                  Put_Text (Big, N, "e-");
                  Put_Int (Big, N, Long_Long_Integer (Len - 1));
               when 1 =>
                  Put_Text (Big, N, "0.");
                  for I in 1 .. Len loop
                     Big (N) := Byte ('0');
                     N := N + 1;
                  end loop;
                  Put_Text (Big, N, "1e");
                  Put_Int (Big, N, Long_Long_Integer (Len + 1));
               when 2 =>
                  Put_Text (Big, N, "4.9406564584124654");
                  for I in 1 .. Len loop
                     Big (N) := Byte ('0');
                     N := N + 1;
                  end loop;
                  Put_Text (Big, N, "1e-324");
               when 3 =>
                  for I in 0 .. Len - 1 loop
                     Big (N) := Byte ('0') + U8 (if I = 0 then 1 + Pick (9) else Pick (10));
                     N := N + 1;
                  end loop;
                  Put_Text (Big, N, ".");
                  for I in 1 .. 10 loop
                     Big (N) := Byte ('0') + U8 (Pick (10));
                     N := N + 1;
                  end loop;
               when 4 =>
                  for I in 1 .. Len loop
                     Big (N) := Byte ('9');
                     N := N + 1;
                  end loop;
                  Put_Text (Big, N, "e-");
                  Put_Int (Big, N, Long_Long_Integer (Len - 300));
               when others =>
                  Put_Text (Big, N, "9007199254740993");
                  for I in 1 .. Len loop
                     Big (N) := Byte ('0');
                     N := N + 1;
                  end loop;
                  Big (N) := (if Len mod 2 = 1 then Byte ('1') else Byte ('0'));
                  N := N + 1;
            end case;
            Parse_F64 (Big (0 .. N - 1));
         end loop;
      end loop;
      Mark (OD.Parse_F64_Long_Marks, "Parse_F64_Long 800 digits");
      for Form in 0 .. 7 loop
         N := 0;
         case Form is
            when 0 =>
               Put_Text (Big, N, "0.");
               Big (N .. N + Z - 1) := [others => Byte ('0')];
               N := N + Z;
               Put_Text (Big, N, "1e30001");
            when 1 =>
               Put_Text (Big, N, "1");
               Big (N .. N + Z - 1) := [others => Byte ('0')];
               N := N + Z;
               Put_Text (Big, N, "e-30000");
            when 2 =>
               Put_Text (Big, N, "1e");
               Big (N .. N + Z - 1) := [others => Byte ('0')];
               N := N + Z;
               Put_Text (Big, N, "308");
            when 3 =>
               Put_Text (Big, N, "1e-");
               Big (N .. N + Z - 1) := [others => Byte ('0')];
               N := N + Z;
               Put_Text (Big, N, "324");
            when 4 =>
               Put_Text (Big, N, "1e");
               Big (N .. N + Z - 1) := [others => Byte ('9')];
               N := N + Z;
            when 5 =>
               Put_Text (Big, N, "0.");
               Big (N .. N + Z - 1) := [others => Byte ('0')];
               N := N + Z;
               Put_Text (Big, N, "1e99999999999999999999");
            when 6 =>
               Big (N .. N + Z - 1) := [others => Byte ('1')];
               N := N + Z;
               Put_Text (Big, N, "e-16777216");
            when others =>
               Put_Text (Big, N, "1e-");
               Big (N .. N + Z - 1) := [others => Byte ('9')];
               N := N + Z;
         end case;
         Parse_F64 (Big (0 .. N - 1));
      end loop;
      Mark (OD.Parse_F64_Long_Marks, "Parse_F64_Long 30000 digits");
      for Len in Index range 16#F_FFFE# .. 16#10_0001# loop
         Big (0 .. Len - 1) := [others => Byte ('0')];
         Big (0) := Byte ('1');
         Big (1) := Byte ('.');
         Parse_F64 (Big (0 .. Len - 1));
         Big (0 .. Len - 1) := [others => Byte ('_')];
         Big (0) := Byte ('5');
         Parse_F64 (Big (0 .. Len - 1));
      end loop;
      Mark (OD.Parse_F64_Long_Marks, "Parse_F64_Long length limit");
      declare
         --  C: halfway.
         type Text is access constant String;
         H1 : aliased constant String := "9007199254740993";
         H2 : aliased constant String := "9007199254740997";
         H3 : aliased constant String := "9007199254790373";
         H4 : aliased constant String := "18014398509481986";
         H5 : aliased constant String := "1152921504606847104";
         H6 : aliased constant String := "27021597764222977";
         Halfway : constant array (1 .. 6) of Text :=
           [H1'Access, H2'Access, H3'Access, H4'Access, H5'Access, H6'Access];
      begin
         for H of Halfway loop
            for Idx in Index range 785 .. 805 loop
               N := 0;
               Put_Text (Big, N, H.all);
               Put_Text (Big, N, ".");
               Big (N .. N + Idx - H'Length - 1) := [others => Byte ('0')];
               N := N + Idx - H'Length;
               Put_Text (Big, N, "1");
               Parse_F64 (Big (0 .. N - 1));
            end loop;
         end loop;
      end;
      Mark (OD.Parse_F64_Long_Marks, "Parse_F64_Long truncated halfway");
      Finish ("Parse_F64_Long", OD.Parse_F64_Long, OD.Parse_F64_Long_Cases);
   end Sweep_Parse_F64_Long;

   -----------------------
   -- Parse_F64_Halfway --
   -----------------------

   procedure Sweep_Parse_F64_Halfway;

   procedure Sweep_Parse_F64_Halfway is
      use Strconv_Inputs;
      Buf : Bytes (0 .. 63);
      N   : Index;
   begin
      Start (11);
      for I in 1 .. F64_Halfway_Count loop
         N := 0;
         Put_Text (Buf, N, F64_Halfway_Data (F64_Halfway_End (I - 1) + 1 .. F64_Halfway_End (I)));
         Parse_F64 (Buf (0 .. N - 1));
         if I mod 2000 = 0 then
            Mark (OD.Parse_F64_Halfway_Marks, "Parse_F64_Halfway");
         end if;
      end loop;
      Mark (OD.Parse_F64_Halfway_Marks, "Parse_F64_Halfway");
      Finish ("Parse_F64_Halfway", OD.Parse_F64_Halfway, OD.Parse_F64_Halfway_Cases);
   end Sweep_Parse_F64_Halfway;

   ------------------------------
   -- Parse_F64_Leading_Zeroes --
   ------------------------------

   --  C: random_leading_zero_text.
   procedure Random_Leading_Zero_Text (Buf : in out Bytes; N : out Index);

   procedure Random_Leading_Zero_Text (Buf : in out Bytes; N : out Index) is
      Zeros, ND, Sep : Index;
   begin
      N := 0;
      Put_Text (Buf, N, "0_");
      Zeros := 1 + Index (Pick (4));
      for I in 1 .. Zeros loop
         Buf (N) := Byte ('0');
         N := N + 1;
      end loop;
      ND := 1 + Index (Pick (26));
      Sep := (if Pick (4) = 0 then Index (Pick (U64 (ND) + 1)) else ND + 1);
      for I in 0 .. ND - 1 loop
         if I = Sep then
            Buf (N) := Byte ('.');
            N := N + 1;
         end if;
         Buf (N) := Byte ('0') + U8 (Pick (10));
         N := N + 1;
      end loop;
      Buf (N) := Byte ('e');
      N := N + 1;
      if Pick (2) /= 0 then
         Buf (N) := Byte ('-');
         N := N + 1;
      end if;
      Put_Int (Buf, N, Long_Long_Integer (Pick (345)));
   end Random_Leading_Zero_Text;

   procedure Sweep_Parse_F64_Leading_Zeroes;

   procedure Sweep_Parse_F64_Leading_Zeroes is
      Buf : Bytes (0 .. 999);
      N   : Index;
   begin
      Start (12);
      for K in 0 .. 499_999 loop
         Random_Leading_Zero_Text (Buf, N);
         Parse_F64_Opts (Buf (0 .. N - 1), 3);
         if K mod 50_000 = 49_999 then
            Mark (OD.Parse_F64_Leading_Zeroes_Marks, "Parse_F64_Leading_Zeroes random");
         end if;
      end loop;
      declare
         P5, Lim, Cap, Mul : U64 := 1;
      begin
         for K5 in 1 .. 27 loop
            P5 := P5 * 5;
            for J in 1 .. 20 loop
               Lim := 1_000_000_000_000_000_000 / P5;
               Cap := (if Lim > 1 then Lim - 1 else 1);
               Mul := 1 + Pick (if J <= 10 and then Cap > 40 then 40 else Cap);
               N := 0;
               Put_Text (Buf, N, "0_0");
               Put_Int (Buf, N, Long_Long_Integer (P5 * Mul));
               Put_Text (Buf, N, "e-");
               Put_Int (Buf, N, Long_Long_Integer (K5));
               Parse_F64_Opts (Buf (0 .. N - 1), 3);
            end loop;
         end loop;
      end;
      Mark (OD.Parse_F64_Leading_Zeroes_Marks, "Parse_F64_Leading_Zeroes exact");
      for Z in Index range 760 .. 805 loop
         for Form in 0 .. 2 loop
            N := 0;
            Put_Text (Buf, N, "0_");
            Buf (N .. N + Z - 1) := [others => Byte ('0')];
            N := N + Z;
            Buf (N) := Byte ('.');
            N := N + 1;
            for I in 0 .. 29 loop
               Buf (N) := Byte ('0') + (if I mod 7 = 3 then 0 else 1 + U8 (Pick (9)));
               N := N + 1;
            end loop;
            if Form = 1 then
               Put_Text (Buf, N, "e-");
               Put_Int (Buf, N, Long_Long_Integer (Pick (330)));
            elsif Form = 2 then
               Put_Text (Buf, N, "e");
               Put_Int (Buf, N, Long_Long_Integer (Pick (330)));
            end if;
            Parse_F64_Opts (Buf (0 .. N - 1), 3);
            Parse_F64_Opts (Buf (0 .. N - 1), 16#23#);
         end loop;
      end loop;
      Mark (OD.Parse_F64_Leading_Zeroes_Marks, "Parse_F64_Leading_Zeroes long");
      Finish ("Parse_F64_Leading_Zeroes", OD.Parse_F64_Leading_Zeroes,
              OD.Parse_F64_Leading_Zeroes_Cases);
   end Sweep_Parse_F64_Leading_Zeroes;

   ----------------
   -- Render_F64 --
   ----------------

   F64_Precisions : constant array (0 .. 16) of U32 :=
     [0, 1, 2, 3, 6, 10, 16, 17, 20, 50, 100, 400, 1000, 4095, 4096, 5000, 16#FFFF_FFFF#];


   --  C: render_f64.
   procedure Render_F64 (X : U64; Precision : U32; Options : U32);

   procedure Render_F64 (X : U64; Precision : U32; Options : U32) is
      N : Byte_Count := 0;
      Empty : constant Bytes (1 .. 0) := [others => 0];

      procedure Full (S : Bytes; D : in out Bytes);

      procedure Full (S : Bytes; D : in out Bytes) is
         pragma Unreferenced (S);
         First : Index;
      begin
         Float_Conv.Render_Number_F64 (D, X, Precision, Options, N);
         Mix (U64 (N));
         --  C: first = (options & 0x100) ? 5000 - n : 0 (for Inf and NaN,
         --  which are written at the left whatever the options, that
         --  mixes bytes of the initial pattern, in both).
         First := (if (Options and 16#100#) /= 0 then D'Last + 1 - N else D'First);
         Mix_Bytes (D (First .. First + N - 1));
         Render_Buf (0 .. N - 1) := D (First .. First + N - 1);
      end Full;

      procedure Short (S : Bytes; D : in out Bytes);

      procedure Short (S : Bytes; D : in out Bytes) is
         pragma Unreferenced (S);
         M : Byte_Count;
      begin
         Float_Conv.Render_Number_F64 (D, X, Precision, Options, M);
         Mix (U64 (M));
         Mix_Bytes (D);
      end Short;
   begin
      Placed (Empty, 5000, Full'Access);
      for Len in 0 .. N + 1 loop
         if N <= 30 or else Len = 0 or else Len + 1 = N or else Len = N or else Len = N + 1 then
            Placed (Empty, Len, Short'Access);
         end if;
      end loop;
      Parse_F64_Opts (Render_Buf (0 .. N - 1), (if (Options and 16#1000#) /= 0 then 16#10# else 0));
      Count_Case;
   end Render_F64;

   Special_F64 : constant array (0 .. 29) of U64 :=
     [16#0000000000000000#, 16#8000000000000000#, 16#7FF0000000000000#,
      16#FFF0000000000000#, 16#7FF8000000000000#, 16#FFF8000000000000#,
      16#7FF0000000000001#, 16#7FFFFFFFFFFFFFFF#, 16#0000000000000001#,
      16#000FFFFFFFFFFFFF#, 16#0010000000000000#, 16#7FEFFFFFFFFFFFFF#,
      16#3FF0000000000000#, 16#3FB999999999999A#, 16#3FD3333333333333#,
      16#3FD3333333333334#, 16#4415AF1D78B58C40#, 16#44B52D02C7E14AF6#,
      16#3E70000000000000#, 16#0031FA182C40C60D#, 16#4340000000000000#,
      16#433FFFFFFFFFFFFF#, 16#408F400000000000#, 16#3F50624DD2F1A9FC#,
      16#40F86A0000000000#, 16#40F869F000000000#, 16#412E848000000000#,
      16#3EB0C6F7A0B5ED8D#, 16#3EE4F8B588E368F1#, 16#C00921FB54442D18#];

   function Render_Options (O : U32) return U32 is
     (Interfaces.Shift_Left (O and 3, 8) or Interfaces.Shift_Left (O and 16#3C#, 10));

   procedure Sweep_Render_F64;

   procedure Sweep_Render_F64 is
      --  C: upper_delta_f64.
      Upper_Delta_F64 : constant array (1 .. 36) of U64 :=
        [16#43914B0ADDE584FD#, 16#4393AF71323E36DB#, 16#43973590A8BB2951#,
         16#4397E9352CD508B7#, 16#439B01D05577BBA5#, 16#439B483EA981F0A3#,
         16#439C02ED035C7215#, 16#439CED49FE47BAA3#, 16#439D95B49AC91BF7#,
         16#439DFE3DFEB0B1F1#, 16#439F893D95F43629#, 16#439FE2A751D79ED1#,
         16#43B115631053A9E3#, 16#43BD60ACE02C3CB1#, 16#43BE5A7B6AD6808D#,
         16#43E793FAD98B8C3D#, 16#C39089407AC7F3A1#, 16#C393E63B5A32CD9F#,
         16#C394E80E223F3BAF#, 16#C394EE3079A11765#, 16#C397B25D5D9EDDF1#,
         16#C397CB937DDC6C8D#, 16#C39803ED6493F65F#, 16#C39A788AA9FDDD7D#,
         16#C39BE0AAE34D9C5B#, 16#C39BF35BE4DAF2DF#, 16#C39C1EF270162CD1#,
         16#C39E8A09FBCF35DB#, 16#C39E97BCBF3348D1#, 16#C39F05E8FE16FDE1#,
         16#C39F1D0A457061DB#, 16#C39F657A58F88CED#, 16#C39F88CFA19F5FAD#,
         16#C3B32A8CBA4C9A69#, 16#C3B538DAAE1E10A7#, 16#C3FBAEEBFF04A4B7#];
      X : U64;
      A, B : Long_Long_Integer;
      Buf : Bytes (0 .. 63);
      N : Index;
      P : U32;
   begin
      Start (10);
      for S of Special_F64 loop
         for O in U32'(0) .. 63 loop
            for Pr of F64_Precisions loop
               Render_F64 (S, Pr, Render_Options (O));
            end loop;
         end loop;
         Mark (OD.Render_F64_Marks, "Render_F64 specials");
      end loop;
      for K in 0 .. 5999 loop
         X := Rnd;
         if K mod 2 = 1 then
            A := Long_Long_Integer (Pick (100000));
            B := Long_Long_Integer (Pick (80)) - 40;
            N := 0;
            Put_Int (Buf, N, A);
            Put_Text (Buf, N, "e");
            Put_Int (Buf, N, B);
            X := Float_Conv.Parse_Number_F64 (Buf (0 .. N - 1), 0).Bits;
         end if;
         for O in U32'(0) .. 63 loop
            P := F64_Precisions (Integer (Pick (17)));
            Render_F64 (X, P, Render_Options (O));
         end loop;
         if K mod 500 = 499 then
            Mark (OD.Render_F64_Marks, "Render_F64 random");
         end if;
      end loop;
      for U of Upper_Delta_F64 loop
         for O in U32'(0) .. 63 loop
            Render_F64 (U, 0, Render_Options (O));
         end loop;
      end loop;
      Mark (OD.Render_F64_Marks, "Render_F64 upper_delta");
      Finish ("Render_F64", OD.Render_F64, OD.Render_F64_Cases);
   end Sweep_Render_F64;

begin
   Sweep_IEEE;
   Sweep_Parse_F64_Strings;
   Sweep_Parse_F64_Boundaries;
   Sweep_Parse_F64_Random;
   Sweep_Parse_F64_Long;
   Sweep_Parse_F64_Halfway;
   Sweep_Parse_F64_Leading_Zeroes;
   Sweep_Render_F64;
end Test_Float_Sweeps;
