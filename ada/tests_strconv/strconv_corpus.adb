--  Optional check (not part of strconv_tests): runs Parse_Number_F64 over
--  the files of https://github.com/nigeltao/parse-number-fxx-test-data
--  (lines "F16 F32 F64 TEXT", hexadecimal bit patterns), compares each
--  result with the line's F64 and prints, per file, the number of lines,
--  of mismatches and a digest of every (status, bits) result, the same
--  digest that corpus/corpus.c prints for upstream's C.
--
--    ls *.txt | bin/strconv_corpus        (see corpus/run_corpus.sh)
--
--  (File names come from standard input, one per line: the command-line
--  arguments would need the secondary stack, which gnat.adc forbids.)

with Ada.Command_Line;
with Ada.Text_IO;
with Interfaces;
with Wuffs;
with Wuffs.Base.Strconv;            use Wuffs.Base.Strconv;
with Wuffs.Base.Strconv.Float_Conv;
with Strconv_Test_Buffers;
with Strconv_Test_Support;

procedure Strconv_Corpus is

   use Wuffs;
   use type Interfaces.Unsigned_64;

   Line : String renames Strconv_Test_Buffers.Line_Buffer;
   Last : Natural;
   Buf  : Bytes renames Strconv_Test_Buffers.Big;
   Bad_Total : Natural := 0;

   function Hex_Value (S : String) return U64;
   function Hex_Value (S : String) return U64 is
      V : U64 := 0;
   begin
      for C of S loop
         V := V * 16 + (case C is
                           when '0' .. '9' => Character'Pos (C) - Character'Pos ('0'),
                           when 'A' .. 'F' => Character'Pos (C) - Character'Pos ('A') + 10,
                           when others => Character'Pos (C) - Character'Pos ('a') + 10);
      end loop;
      return V;
   end Hex_Value;

begin
   while not Ada.Text_IO.End_Of_File loop
      declare
         Name : String (1 .. 4096);
         Name_Last : Natural;
         F : Ada.Text_IO.File_Type;
         Lines, Bad : Natural := 0;
         S1, S2, S3 : Natural;
         Want : U64;
         R : Result_F64;
      begin
         Ada.Text_IO.Get_Line (Name, Name_Last);
         Ada.Text_IO.Open (F, Ada.Text_IO.In_File, Name (1 .. Name_Last));
         Strconv_Test_Support.Start (0);
         while not Ada.Text_IO.End_Of_File (F) loop
            Ada.Text_IO.Get_Line (F, Line, Last);
            S1 := 5;
            S2 := 14;
            S3 := 31;
            if Last > S3 and then Line (S1) = ' ' and then Line (S2) = ' '
              and then Line (S3) = ' '
            then
               Want := Hex_Value (Line (S2 + 1 .. S3 - 1));
               for I in S3 + 1 .. Last loop
                  Buf (Index (I - S3 - 1)) := Character'Pos (Line (I));
               end loop;
               R := Float_Conv.Parse_Number_F64 (Buf (0 .. Index (Last - S3) - 1), 0);
               Strconv_Test_Support.Mix_Status (R.Status);
               Strconv_Test_Support.Mix (R.Bits);
               Lines := Lines + 1;
               if R.Status /= Ok_Status or else R.Bits /= Want then
                  Bad := Bad + 1;
               end if;
            end if;
         end loop;
         Ada.Text_IO.Close (F);
         Bad_Total := Bad_Total + Bad;
         Ada.Text_IO.Put (Name (1 .. Name_Last));
         Ada.Text_IO.Put (Lines'Image);
         Ada.Text_IO.Put (Bad'Image);
         Ada.Text_IO.Put (" ");
         Strconv_Test_Support.Put_Digest;
      end;
   end loop;
   if Bad_Total /= 0 then
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end if;
end Strconv_Corpus;
