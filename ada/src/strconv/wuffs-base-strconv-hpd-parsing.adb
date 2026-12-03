
package body Wuffs.Base.Strconv.HPD.Parsing with SPARK_Mode is

   pragma Assertion_Policy (Ignore);


   function Is_Byte (B : U8; C : Character) return Boolean is (B = Character'Pos (C));
   function Is_Digit (B : U8) return Boolean is
     (B in Character'Pos ('0') .. Character'Pos ('9'));

   --  C: *p - '0', for a digit.
   function Digit_Value (B : U8) return Natural is (Natural (B) - Character'Pos ('0'))
   with Pre => Is_Digit (B), Post => Digit_Value'Result in 0 .. 9;

   -----------
   -- Parse --
   -----------

   --  The C's goto labels after_sep, after_exp and after_all are the
   --  phases of one loop over S; C's p is P (a count from S'First) and q
   --  is S'Length.
   procedure Parse (H : in out Decimal; S : Bytes; Options : U32; Status : out Wuffs.Status) is
      type Phase is (After_Sep, After_Exp, After_All);

      Underscores : constant Boolean := Has (Options, Parse_Number_XXX_Allow_Underscores);
      Sep : constant U8 :=
        (if Has (Options, Parse_Number_FXX_Decimal_Separator_Is_A_Comma)
         then Character'Pos (',') else Character'Pos ('.'));
      Q : constant Offset := S'Length;
      P : Offset := 0;

      ND : Digit_Count := 0;  --  C: nd
      DP : Integer := 0;      --  C: dp, |DP| <= P <= 16#F_FFFF#
      No_Digits_Before_Separator : Boolean := False;
      Next : Phase;

      function At_P return U8 is (S (S'First + P))
      with Pre => P in 0 .. Q - 1;

      procedure Skip_Underscores with
        Pre  => P in 0 .. Q,
        Post => P in P'Old .. Q;

      procedure Skip_Underscores is
      begin
         if Underscores then
            while P < Q and then Is_Byte (At_P, '_') loop
               pragma Loop_Invariant (P in P'Loop_Entry .. Q - 1);
               pragma Loop_Variant (Increases => P);
               P := P + 1;
            end loop;
         end if;
      end Skip_Underscores;

      --  (The C leaves h's decimal_point at 0 on failure; its caller then
      --  ignores h.)
      procedure Fail with
        Post => Status = Error_Bad_Argument and then H.Decimal_Point = 0;

      procedure Fail is
      begin
         Status := Error_Bad_Argument;
         H.Decimal_Point := 0;
      end Fail;

   begin
      H.Num_Digits := 0;
      H.Decimal_Point := 0;
      H.Negative := False;
      H.Truncated := False;
      Status := Ok_Status;

      Skip_Underscores;
      if P >= Q then
         Fail;
         return;
      end if;

      --  Parse sign.
      if Is_Byte (At_P, '+') or else Is_Byte (At_P, '-') then
         H.Negative := Is_Byte (At_P, '-');
         P := P + 1;
         Skip_Underscores;
         if P >= Q then
            Fail;
            return;
         end if;
      end if;
      pragma Assert (P in 0 .. Q - 1);

      --  Parse digits, up to (and including) a '.', 'E' or 'e'.
      if Is_Byte (At_P, '0')
        and then not Has (Options, Parse_Number_XXX_Allow_Multiple_Leading_Zeroes)
      then
         P := P + 1;
         loop
            pragma Loop_Invariant (P in 1 .. Q and then ND = 0 and then DP = 0);
            pragma Loop_Variant (Increases => P);
            if P >= Q then
               Next := After_All;
               exit;
            elsif At_P = Sep then
               P := P + 1;
               Next := After_Sep;
               exit;
            elsif Is_Byte (At_P, 'E') or else Is_Byte (At_P, 'e') then
               P := P + 1;
               Next := After_Exp;
               exit;
            elsif not Is_Byte (At_P, '_') or else not Underscores then
               Fail;
               return;
            end if;
            P := P + 1;
         end loop;

      elsif Is_Digit (At_P) then
         if Is_Byte (At_P, '0') then
            while P < Q and then Is_Byte (At_P, '0') loop
               pragma Loop_Invariant (P in 0 .. Q - 1 and then ND = 0 and then DP = 0);
               pragma Loop_Variant (Increases => P);
               P := P + 1;
            end loop;
         else
            H.Digit (ND) := U8 (Digit_Value (At_P));
            ND := ND + 1;
            DP := ND;
            P := P + 1;
         end if;

         pragma Assert (P in 0 .. Q and then ND <= DP and then DP >= 0 and then Offset (DP) <= P);
         loop
            pragma Loop_Invariant
              (P in 0 .. Q and then ND <= DP and then DP >= 0 and then Offset (DP) <= P);
            pragma Loop_Variant (Increases => P);
            if P >= Q then
               Next := After_All;
               exit;
            elsif Is_Digit (At_P) then
               if ND < Digits_Precision then
                  H.Digit (ND) := U8 (Digit_Value (At_P));
                  ND := ND + 1;
                  DP := ND;
               else
                  DP := DP + 1;
                  if not Is_Byte (At_P, '0') then
                     --  Long-tail non-zeroes set the truncated bit.
                     H.Truncated := True;
                  end if;
               end if;
            elsif At_P = Sep then
               P := P + 1;
               Next := After_Sep;
               exit;
            elsif Is_Byte (At_P, 'E') or else Is_Byte (At_P, 'e') then
               P := P + 1;
               Next := After_Exp;
               exit;
            elsif not Is_Byte (At_P, '_') or else not Underscores then
               Fail;
               return;
            end if;
            P := P + 1;
         end loop;

      elsif At_P = Sep then
         P := P + 1;
         No_Digits_Before_Separator := True;
         Next := After_Sep;

      else
         Fail;
         return;
      end if;

      pragma Assert (P in 0 .. Q and then Offset (abs DP) <= P);

      --  after_sep:
      if Next = After_Sep then
         loop
            pragma Loop_Invariant (P in 0 .. Q and then Offset (abs DP) <= P);
            pragma Loop_Invariant (Next = After_Sep);
            pragma Loop_Variant (Increases => P);
            if P >= Q then
               Next := After_All;
               exit;
            elsif Is_Byte (At_P, '0') then
               if ND = 0 then
                  --  Track leading zeroes implicitly.
                  DP := DP - 1;
               elsif ND < Digits_Precision then
                  H.Digit (ND) := U8 (Digit_Value (At_P));
                  ND := ND + 1;
               end if;
            elsif Is_Digit (At_P) then
               if ND < Digits_Precision then
                  H.Digit (ND) := U8 (Digit_Value (At_P));
                  ND := ND + 1;
               else
                  --  Long-tail non-zeroes set the truncated bit.
                  H.Truncated := True;
               end if;
            elsif Is_Byte (At_P, 'E') or else Is_Byte (At_P, 'e') then
               P := P + 1;
               Next := After_Exp;
               exit;
            elsif not Is_Byte (At_P, '_') or else not Underscores then
               Fail;
               return;
            end if;
            P := P + 1;
         end loop;
      end if;

      pragma Assert (P in 0 .. Q and then Offset (abs DP) <= P and then Q <= 16#F_FFFF#);

      --  after_exp:
      if Next = After_Exp then
         pragma Assert (P in 0 .. Q);
         Skip_Underscores;
         if P >= Q then
            Fail;
            return;
         end if;
         pragma Assert (P in 0 .. Q - 1);

         declare
            --  (1 << 24) is both smaller than ((INT32_MAX - 9) / 10) and
            --  larger than ((SLICE_LEN_MAX_INCL * 10) + 9).  DP's magnitude
            --  is at most S'Length, and so at most SLICE_LEN_MAX_INCL.  Any
            --  Exp outside +-Exp_Large gives the same (infinite or zero)
            --  result.
            Exp_Large : constant := 2 ** 24;
            Exp_Sign  : Integer range -1 .. 1 := +1;
            Exp       : Integer range 0 .. 10 * Exp_Large + 9 := 0;
            Saw_Exp_Digits : Boolean := False;
         begin
            if Is_Byte (At_P, '+') then
               P := P + 1;
            elsif Is_Byte (At_P, '-') then
               Exp_Sign := -1;
               P := P + 1;
            end if;

            pragma Assert (P in 0 .. Q);
            while P < Q loop
               pragma Loop_Invariant (P in 0 .. Q - 1 and then Exp in 0 .. 10 * Exp_Large + 9);
               pragma Loop_Variant (Increases => P);
               if Is_Byte (At_P, '_') and then Underscores then
                  null;  --  No-op.
               elsif Is_Digit (At_P) then
                  Saw_Exp_Digits := True;
                  if Exp < Exp_Large then
                     Exp := 10 * Exp + Digit_Value (At_P);
                  end if;
               else
                  exit;
               end if;
               P := P + 1;
            end loop;

            if not Saw_Exp_Digits then
               Fail;
               return;
            end if;
            DP := DP + Exp_Sign * Exp;
         end;
      end if;

      --  after_all:
      if P /= Q then
         Fail;
         return;
      end if;
      H.Num_Digits := ND;
      if ND = 0 then
         if No_Digits_Before_Separator then
            Fail;
            return;
         end if;
         H.Decimal_Point := 0;
      elsif DP < -Decimal_Point_Range then
         H.Decimal_Point := -Decimal_Point_Range - 1;
      elsif DP > +Decimal_Point_Range then
         H.Decimal_Point := +Decimal_Point_Range + 1;
      else
         H.Decimal_Point := DP;
      end if;
      Trim (H);
   end Parse;

end Wuffs.Base.Strconv.HPD.Parsing;
