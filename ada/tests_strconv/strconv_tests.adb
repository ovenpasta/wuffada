--  Runs every test of the SPARK strconv library (Wuffs.Base.Strconv.*,
--  ada/src/strconv).
--
--  Three kinds of check:
--    * sweeps, whose expected digests were computed by upstream Wuffs' own C
--      (oracle/oracle.c, results in strconv_oracle_data.ads);
--    * explicit cases, with expected values from upstream's tests
--      (wuffs/test/c/std/json.c) or worked out by hand;
--    * Ada-only properties (parse of render is the identity).
--
--  Prints a summary and exits with a failure status if any check failed.

with Ada.Command_Line;
with Ada.Text_IO;
with Strconv_Test_Support;
with Test_Float_Sweeps;
with Test_Int_Sweeps;
with Test_Round_Trip;
with Test_Strconv_Cases;

procedure Strconv_Tests is
   package Natural_IO is new Ada.Text_IO.Integer_IO (Natural);
begin
   Test_Strconv_Cases;
   Test_Int_Sweeps;
   Test_Float_Sweeps;
   Test_Round_Trip;

   Ada.Text_IO.Put ("strconv_tests: ");
   Natural_IO.Put (Strconv_Test_Support.Passed, Width => 1);
   Ada.Text_IO.Put (" passed, ");
   Natural_IO.Put (Strconv_Test_Support.Failed, Width => 1);
   Ada.Text_IO.Put_Line (" failed");
   if Strconv_Test_Support.Failed /= 0 or else Strconv_Test_Support.Passed = 0 then
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end if;
end Strconv_Tests;
