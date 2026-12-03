--  Shared by the strconv tests: pass/fail accounting, and the digest,
--  checkpoints and random number generator that the sweeps have in common
--  with oracle/oracle.c (begin, mix, mark, rnd, pick there).

with Wuffs;
with Strconv_Oracle_Data;

package Strconv_Test_Support is

   use Wuffs;

   Passed : Natural := 0;
   Failed : Natural := 0;

   --  Counts one check; prints Name (and Detail) if it failed.
   procedure Check (Condition : Boolean; Name : String);
   procedure Check (Condition : Boolean; Name : String; Detail : String);

   --  Starts a sweep: resets the digest, the checkpoints and the case
   --  count, and seeds the generator.
   procedure Start (Seed : U64);

   procedure Mix (V : U64);
   procedure Mix (B : Boolean);
   procedure Mix_Bytes (Data : Bytes);

   --  C's oracle numbers statuses: 0 ok, 1 bad argument, 2 out of bounds,
   --  3 bad argument (length too long), 4 bad data, 5 short read, 6 short
   --  write, 99 anything else.
   function Status_Id (S : Status) return U64;
   procedure Mix_Status (S : Status);

   function Rnd return U64;

   --  A random number in 0 .. N - 1 (N > 0).
   function Pick (N : U64) return U64;

   --  A checkpoint (the oracle's mark): one check that the digest so far
   --  equals the next element of Marks.  Only the first differing
   --  checkpoint of a sweep is reported, with Label and the case number.
   procedure Mark (Marks : Strconv_Oracle_Data.Mark_Array; Label : String);

   --  Counts one case of the current sweep (for the case-count check and
   --  for Mark's report).
   procedure Count_Case;
   function Cases return Long_Long_Integer;

   --  Ends a sweep: checks the digest and the number of cases.
   procedure Finish (Name : String; Expected : U64; Expected_Cases : Long_Long_Integer);

   --  Prints the current digest as 16 hexadecimal digits (C's "%016"
   --  PRIX64) and a new line.
   procedure Put_Digest;

   --  Prints Text and Value on a line.
   procedure Note (Text : String; Value : Natural);

   --  Text helpers.
   --  Dst (Dst'First + K) := Character'Pos (S (S'First + K)), for every K
   --  in S (Dst'Length = S'Length).
   procedure Set (Dst : out Bytes; S : String);

end Strconv_Test_Support;
