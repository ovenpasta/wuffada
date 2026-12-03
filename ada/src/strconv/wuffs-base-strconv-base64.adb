with Wuffs.Base.Strconv.Tables;

package body Wuffs.Base.Strconv.Base64 with SPARK_Mode is

   pragma Assertion_Policy (Ignore);

   use Tables;

   --  The C's goto targets after the 4-byte loop of Decode: none (done),
   --  "src2" or "src3".
   type Decode_Tail is (None, Src2, Src3);

   ------------
   -- Decode --
   ------------

   procedure Decode
     (Dst        : in out Bytes;
      Src        : Bytes;
      Src_Closed : Boolean;
      Options    : U32;
      Result     : out Transform_Output)
   is
      URL    : constant Boolean := Has (Options, Base_64_URL_Alphabet);
      D      : Offset := 0;  --  C: d_ptr - dst.ptr
      S      : Offset := 0;  --  C: s_ptr - src.ptr
      Pad    : Boolean := False;
      Tail   : Decode_Tail := None;
      Status : Wuffs.Status := Ok_Status;
      S0, S1, S2, S3, V : U32;

      function Alphabet (B : U8) return U32 is
        (U32 (if URL then Base_64_Decode_URL (B) else Base_64_Decode_Std (B)));

      procedure Put (B : U32) with
        Pre  => D in 0 .. Dst'Length - 1,
        Post => D = D'Old + 1
          and then (for all J in Dst'Range =>
                      (if J /= Dst'First + D'Old then Dst (J) = Dst'Old (J)));

      procedure Put (B : U32) is
      begin
         Dst (Dst'First + D) := U8 (B and 16#FF#);
         D := D + 1;
      end Put;

   begin
      Outer : loop
         pragma Loop_Invariant (S mod 4 = 0 and then 0 <= S and then S <= Src'Length);
         pragma Loop_Invariant (D = 3 * (S / 4) and then D <= Dst'Length);
         pragma Loop_Invariant (not Pad and then Tail = None);
         pragma Loop_Invariant
           (for all J in Dst'Range =>
              (if J - Dst'First >= D then Dst (J) = Dst'Loop_Entry (J)));
         pragma Loop_Variant (Increases => S);

         exit Outer when Src'Length - S < 4;

         S0 := Alphabet (Src (Src'First + S));
         S1 := Alphabet (Src (Src'First + S + 1));
         S2 := Alphabet (Src (Src'First + S + 2));
         S3 := Alphabet (Src (Src'First + S + 3));

         if ((S0 or S1 or S2 or S3) and 16#C0#) /= 0 then
            if Src'Length - S > 4 then
               Status := Error_Bad_Data;
            elsif not Src_Closed then
               Status := Suspension_Short_Read;
            elsif Has (Options, Base_64_Decode_Allow_Padding)
              and then Src (Src'First + S + 3) = Character'Pos ('=')
            then
               Pad := True;
               Tail := (if Src (Src'First + S + 2) = Character'Pos ('=') then Src2 else Src3);
            else
               Status := Error_Bad_Data;
            end if;
            exit Outer;
         end if;

         if Dst'Length - D < 3 then
            Status := Suspension_Short_Write;
            exit Outer;
         end if;

         S := S + 4;
         V := Interfaces.Shift_Left (S0, 18) or Interfaces.Shift_Left (S1, 12)
           or Interfaces.Shift_Left (S2, 6) or S3;
         Put (Interfaces.Shift_Right (V, 16));
         Put (Interfaces.Shift_Right (V, 8));
         Put (V);
      end loop Outer;

      --  Here S is a multiple of 4 and, unless Pad, Status was set by the
      --  loop or Src'Length - S < 4.  With Pad, 4 bytes remain.
      if Status = Ok_Status and then not Pad then
         if not Src_Closed then
            Status := Suspension_Short_Read;
         elsif Src'Length - S = 0 then
            null;
         elsif Src'Length - S = 1 then
            Status := Error_Bad_Data;
         elsif Src'Length - S = 2 then
            Tail := Src2;
         else
            Tail := Src3;
         end if;
      end if;

      case Tail is
         when None =>
            null;

         when Src3 =>
            S0 := Alphabet (Src (Src'First + S));
            S1 := Alphabet (Src (Src'First + S + 1));
            S2 := Alphabet (Src (Src'First + S + 2));
            if (S0 and 16#C0#) /= 0 or else (S1 and 16#C0#) /= 0 or else (S2 and 16#C3#) /= 0 then
               Status := Error_Bad_Data;
            elsif Dst'Length - D < 2 then
               Status := Suspension_Short_Write;
            else
               S := S + (if Pad then 4 else 3);
               V := Interfaces.Shift_Left (S0, 18) or Interfaces.Shift_Left (S1, 12)
                 or Interfaces.Shift_Left (S2, 6);
               Put (Interfaces.Shift_Right (V, 16));
               Put (Interfaces.Shift_Right (V, 8));
               Status := Ok_Status;
            end if;

         when Src2 =>
            S0 := Alphabet (Src (Src'First + S));
            S1 := Alphabet (Src (Src'First + S + 1));
            if (S0 and 16#C0#) /= 0 or else (S1 and 16#CF#) /= 0 then
               Status := Error_Bad_Data;
            elsif Dst'Length - D < 1 then
               Status := Suspension_Short_Write;
            else
               S := S + (if Pad then 4 else 2);
               V := Interfaces.Shift_Left (S0, 18) or Interfaces.Shift_Left (S1, 12);
               Put (Interfaces.Shift_Right (V, 16));
               Status := Ok_Status;
            end if;
      end case;

      Result := (Status => Status, Num_Dst => D, Num_Src => S);
   end Decode;

   ------------
   -- Encode --
   ------------

   procedure Encode
     (Dst        : in out Bytes;
      Src        : Bytes;
      Src_Closed : Boolean;
      Options    : U32;
      Result     : out Transform_Output)
   is
      URL     : constant Boolean := Has (Options, Base_64_URL_Alphabet);
      Padding : constant Boolean := Has (Options, Base_64_Encode_Emit_Padding);
      D       : Offset := 0;  --  C: d_ptr - dst.ptr
      S       : Offset := 0;  --  C: s_ptr - src.ptr
      Status  : Wuffs.Status := Ok_Status;
      V       : U32;

      function Alphabet (I : U32) return U8 is
        (if URL then Base_64_Encode_URL (U8 (I and 16#3F#))
         else Base_64_Encode_Std (U8 (I and 16#3F#)));

      procedure Put (B : U8) with
        Pre  => D in 0 .. Dst'Length - 1,
        Post => D = D'Old + 1
          and then (for all J in Dst'Range =>
                      (if J /= Dst'First + D'Old then Dst (J) = Dst'Old (J)));

      procedure Put (B : U8) is
      begin
         Dst (Dst'First + D) := B;
         D := D + 1;
      end Put;

      function Src_U32 (K : Offset) return U32 is (U32 (Src (Src'First + S + K)))
      with Pre => K in 0 .. 2 and then S in 0 .. Src'Length - 1 - K;

   begin
      Outer : loop
         pragma Loop_Invariant (S mod 3 = 0 and then 0 <= S and then S <= Src'Length);
         pragma Loop_Invariant (D = 4 * (S / 3) and then D <= Dst'Length);
         pragma Loop_Invariant
           (for all J in Dst'Range =>
              (if J - Dst'First >= D then Dst (J) = Dst'Loop_Entry (J)));
         pragma Loop_Variant (Increases => S);

         exit Outer when Src'Length - S < 3;

         if Dst'Length - D < 4 then
            Status := Suspension_Short_Write;
            exit Outer;
         end if;
         V := Interfaces.Shift_Left (Src_U32 (0), 16) or Interfaces.Shift_Left (Src_U32 (1), 8)
           or Src_U32 (2);
         S := S + 3;
         Put (Alphabet (Interfaces.Shift_Right (V, 18)));
         Put (Alphabet (Interfaces.Shift_Right (V, 12)));
         Put (Alphabet (Interfaces.Shift_Right (V, 6)));
         Put (Alphabet (V));
      end loop Outer;

      if Status = Ok_Status then
         if not Src_Closed then
            Status := Suspension_Short_Read;

         elsif Src'Length - S = 2 then
            if Dst'Length - D < (if Padding then 4 else 3) then
               Status := Suspension_Short_Write;
            else
               V := Interfaces.Shift_Left (Src_U32 (0), 16)
                 or Interfaces.Shift_Left (Src_U32 (1), 8);
               S := S + 2;
               Put (Alphabet (Interfaces.Shift_Right (V, 18)));
               Put (Alphabet (Interfaces.Shift_Right (V, 12)));
               Put (Alphabet (Interfaces.Shift_Right (V, 6)));
               if Padding then
                  Put (Character'Pos ('='));
               end if;
            end if;

         elsif Src'Length - S = 1 then
            if Dst'Length - D < (if Padding then 4 else 2) then
               Status := Suspension_Short_Write;
            else
               V := Interfaces.Shift_Left (Src_U32 (0), 16);
               S := S + 1;
               Put (Alphabet (Interfaces.Shift_Right (V, 18)));
               Put (Alphabet (Interfaces.Shift_Right (V, 12)));
               if Padding then
                  Put (Character'Pos ('='));
                  Put (Character'Pos ('='));
               end if;
            end if;
         end if;
      end if;

      Result := (Status => Status, Num_Dst => D, Num_Src => S);
   end Encode;

end Wuffs.Base.Strconv.Base64;
