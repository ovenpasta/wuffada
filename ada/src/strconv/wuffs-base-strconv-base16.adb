with Wuffs.Base.Strconv.Tables;

package body Wuffs.Base.Strconv.Base16 with SPARK_Mode is

   pragma Assertion_Policy (Ignore);

   use Tables;

   --  C's (hexadecimal_digits[hi] << 4) | (hexadecimal_digits[lo] & 0x0F),
   --  cast to uint8_t.
   function Hex_Pair (Hi, Lo : U8) return U8 is
     (Interfaces.Shift_Left (Hexadecimal_Digits (Hi), 4)
      or (Hexadecimal_Digits (Lo) and 16#0F#));

   -------------
   -- Decode2 --
   -------------

   procedure Decode2
     (Dst        : in out Bytes;
      Src        : Bytes;
      Src_Closed : Boolean;
      Options    : U32;
      Result     : out Transform_Output)
   is
      pragma Unreferenced (Options);
      Src_Len2 : constant Offset := Src'Length / 2;
      Len      : Offset;
      Status   : Wuffs.Status;
   begin
      if Dst'Length < Src_Len2 then
         Len := Dst'Length;
         Status := Suspension_Short_Write;
      else
         Len := Src_Len2;
         if not Src_Closed then
            Status := Suspension_Short_Read;
         elsif Src'Length mod 2 /= 0 then
            Status := Error_Bad_Data;
         else
            Status := Ok_Status;
         end if;
      end if;

      for I in 0 .. Len - 1 loop
         Dst (Dst'First + I) :=
           Hex_Pair (Src (Src'First + 2 * I), Src (Src'First + 2 * I + 1));
         pragma Loop_Invariant
           (for all J in Dst'Range =>
              (if J - Dst'First > I then Dst (J) = Dst'Loop_Entry (J)));
      end loop;

      Result := (Status => Status, Num_Dst => Len, Num_Src => Len * 2);
   end Decode2;

   -------------
   -- Decode4 --
   -------------

   procedure Decode4
     (Dst        : in out Bytes;
      Src        : Bytes;
      Src_Closed : Boolean;
      Options    : U32;
      Result     : out Transform_Output)
   is
      pragma Unreferenced (Options);
      Src_Len4 : constant Offset := Src'Length / 4;
      Len      : Offset;
      Status   : Wuffs.Status;
   begin
      if Dst'Length < Src_Len4 then
         Len := Dst'Length;
         Status := Suspension_Short_Write;
      else
         Len := Src_Len4;
         if not Src_Closed then
            Status := Suspension_Short_Read;
         elsif Src'Length mod 4 /= 0 then
            Status := Error_Bad_Data;
         else
            Status := Ok_Status;
         end if;
      end if;

      for I in 0 .. Len - 1 loop
         Dst (Dst'First + I) :=
           Hex_Pair (Src (Src'First + 4 * I + 2), Src (Src'First + 4 * I + 3));
         pragma Loop_Invariant
           (for all J in Dst'Range =>
              (if J - Dst'First > I then Dst (J) = Dst'Loop_Entry (J)));
      end loop;

      Result := (Status => Status, Num_Dst => Len, Num_Src => Len * 4);
   end Decode4;

   -------------
   -- Encode2 --
   -------------

   procedure Encode2
     (Dst        : in out Bytes;
      Src        : Bytes;
      Src_Closed : Boolean;
      Options    : U32;
      Result     : out Transform_Output)
   is
      pragma Unreferenced (Options);
      Dst_Len2 : constant Offset := Dst'Length / 2;
      Len      : Offset;
      Status   : Wuffs.Status;
      C        : U8;
   begin
      if Dst_Len2 < Src'Length then
         Len := Dst_Len2;
         Status := Suspension_Short_Write;
      else
         Len := Src'Length;
         Status := (if Src_Closed then Ok_Status else Suspension_Short_Read);
      end if;

      pragma Assert (Len <= Src'Length and then 2 * Len <= Dst'Length);
      for I in 0 .. Len - 1 loop
         pragma Assert (Src'First + I <= Src'Last and then Dst'First + 2 * I + 1 <= Dst'Last);
         C := Src (Src'First + I);
         Dst (Dst'First + 2 * I) := Encode_Base16 (Interfaces.Shift_Right (C, 4));
         Dst (Dst'First + 2 * I + 1) := Encode_Base16 (C and 16#0F#);
         pragma Loop_Invariant
           (for all J in Dst'Range =>
              (if J > Dst'First + 2 * I + 1 then Dst (J) = Dst'Loop_Entry (J)));
      end loop;

      Result := (Status => Status, Num_Dst => Len * 2, Num_Src => Len);
   end Encode2;

   -------------
   -- Encode4 --
   -------------

   procedure Encode4
     (Dst        : in out Bytes;
      Src        : Bytes;
      Src_Closed : Boolean;
      Options    : U32;
      Result     : out Transform_Output)
   is
      pragma Unreferenced (Options);
      Dst_Len4 : constant Offset := Dst'Length / 4;
      Len      : Offset;
      Status   : Wuffs.Status;
      C        : U8;
   begin
      if Dst_Len4 < Src'Length then
         Len := Dst_Len4;
         Status := Suspension_Short_Write;
      else
         Len := Src'Length;
         Status := (if Src_Closed then Ok_Status else Suspension_Short_Read);
      end if;

      pragma Assert (Len <= Src'Length and then Len <= Dst'Length / 4);
      pragma Assert (4 * Len <= Dst'Length);
      for I in 0 .. Len - 1 loop
         pragma Assert (4 * I + 4 <= Dst'Length);
         pragma Assert (Src'First + I <= Src'Last and then Dst'First + 4 * I + 3 <= Dst'Last);
         C := Src (Src'First + I);
         Dst (Dst'First + 4 * I) := Character'Pos ('\');
         Dst (Dst'First + 4 * I + 1) := Character'Pos ('x');
         Dst (Dst'First + 4 * I + 2) := Encode_Base16 (Interfaces.Shift_Right (C, 4));
         Dst (Dst'First + 4 * I + 3) := Encode_Base16 (C and 16#0F#);
         pragma Loop_Invariant
           (for all J in Dst'Range =>
              (if J > Dst'First + 4 * I + 3 then Dst (J) = Dst'Loop_Entry (J)));
      end loop;

      Result := (Status => Status, Num_Dst => Len * 4, Num_Src => Len);
   end Encode4;

end Wuffs.Base.Strconv.Base16;
