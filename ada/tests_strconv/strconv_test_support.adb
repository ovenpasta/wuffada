with Ada.Text_IO;
with Interfaces;
with Wuffs.Base;

package body Strconv_Test_Support is

   use type Interfaces.Unsigned_64;

   Digest : U64 := 0;
   State  : U64 := 0;
   Count  : Long_Long_Integer := 0;

   Next_Mark     : Natural := 0;
   Mark_Mismatch : Boolean := False;

   procedure Check (Condition : Boolean; Name : String) is
   begin
      if Condition then
         Passed := Passed + 1;
      else
         Failed := Failed + 1;
         Ada.Text_IO.Put ("FAIL: ");
         Ada.Text_IO.Put_Line (Name);
      end if;
   end Check;

   procedure Check (Condition : Boolean; Name : String; Detail : String) is
   begin
      if Condition then
         Passed := Passed + 1;
      else
         Failed := Failed + 1;
         Ada.Text_IO.Put ("FAIL: ");
         Ada.Text_IO.Put (Name);
         Ada.Text_IO.Put (" ");
         Ada.Text_IO.Put_Line (Detail);
      end if;
   end Check;

   procedure Start (Seed : U64) is
   begin
      Digest := 16#CBF2_9CE4_8422_2325#;
      State := Seed;
      Next_Mark := 0;
      Mark_Mismatch := False;
      Count := 0;
   end Start;

   procedure Mix (V : U64) is
   begin
      Digest := (Digest xor V) * 16#100_0000_01B3#;
   end Mix;

   procedure Mix (B : Boolean) is
   begin
      Mix (U64'(if B then 1 else 0));
   end Mix;

   procedure Mix_Bytes (Data : Bytes) is
   begin
      for B of Data loop
         Mix (U64 (B));
      end loop;
   end Mix_Bytes;

   function Status_Id (S : Status) return U64 is
     (if    S = Ok_Status then 0
      elsif S = Wuffs.Base.Error_Bad_Argument then 1
      elsif S = Wuffs.Base.Error_Out_Of_Bounds then 2
      elsif S = Wuffs.Base.Error_Bad_Argument_Length_Too_Long then 3
      elsif S = Wuffs.Base.Error_Bad_Data then 4
      elsif S = Wuffs.Base.Suspension_Short_Read then 5
      elsif S = Wuffs.Base.Suspension_Short_Write then 6
      else 99);

   procedure Mix_Status (S : Status) is
   begin
      Mix (Status_Id (S));
   end Mix_Status;

   function Rnd return U64 is
   begin
      State := State * 6364136223846793005 + 1442695040888963407;
      return State xor Interfaces.Shift_Right (State, 31);
   end Rnd;

   function Pick (N : U64) return U64 is (Interfaces.Shift_Right (Rnd, 33) mod N);

   procedure Mark (Marks : Strconv_Oracle_Data.Mark_Array; Label : String) is
      Same : constant Boolean :=
        Next_Mark in Marks'Range and then Marks (Next_Mark) = Digest;
   begin
      if Same or else Mark_Mismatch then
         Passed := Passed + 1;
      else
         Mark_Mismatch := True;
         Failed := Failed + 1;
         Ada.Text_IO.Put ("FAIL: ");
         Ada.Text_IO.Put (Label);
         Ada.Text_IO.Put (" (first difference from the oracle: checkpoint");
         Ada.Text_IO.Put (Next_Mark'Image);
         Ada.Text_IO.Put (", before case");
         Ada.Text_IO.Put (Count'Image);
         Ada.Text_IO.Put_Line (")");
      end if;
      Next_Mark := Next_Mark + 1;
   end Mark;

   procedure Count_Case is
   begin
      Count := Count + 1;
   end Count_Case;

   function Cases return Long_Long_Integer is (Count);

   procedure Finish (Name : String; Expected : U64; Expected_Cases : Long_Long_Integer) is
   begin
      Check (Digest = Expected, Name);
      if Count /= Expected_Cases then
         Ada.Text_IO.Put ("number of cases differs: ");
      end if;
      Check (Count = Expected_Cases, Name);
      Ada.Text_IO.Put ("  ");
      Ada.Text_IO.Put (Name);
      Ada.Text_IO.Put (":");
      Ada.Text_IO.Put (Count'Image);
      Ada.Text_IO.Put_Line (" cases");
   end Finish;

   procedure Put_Digest is
      Hex : constant String := "0123456789ABCDEF";
      R   : String (1 .. 16);
      V   : U64 := Digest;
   begin
      for I in reverse R'Range loop
         R (I) := Hex (Hex'First + Natural (V mod 16));
         V := V / 16;
      end loop;
      Ada.Text_IO.Put_Line (R);
   end Put_Digest;

   procedure Note (Text : String; Value : Natural) is
   begin
      Ada.Text_IO.Put (Text);
      Ada.Text_IO.Put_Line (Value'Image);
   end Note;

   procedure Set (Dst : out Bytes; S : String) is
   begin
      for I in S'Range loop
         Dst (Dst'First + Index (I - S'First)) := Character'Pos (S (I));
      end loop;
   end Set;

end Strconv_Test_Support;
