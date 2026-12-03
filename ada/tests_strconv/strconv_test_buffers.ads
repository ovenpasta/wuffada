--  Library-level buffers for the strconv tests (too large for a frame),
--  and the placement of the arrays that the library sees: at index 0, at
--  1000, or ending at Index'Last, chosen by the case number.

with Wuffs;

package Strconv_Test_Buffers is

   use Wuffs;

   Src_Lo  : Bytes (0 .. 4095);
   Src_Mid : Bytes (1000 .. 5095);
   Src_Hi  : Bytes (Index'Last - 4095 .. Index'Last);
   Dst_Lo  : Bytes (0 .. 8191);
   Dst_Mid : Bytes (1000 .. 9191);
   Dst_Hi  : Bytes (Index'Last - 8191 .. Index'Last);

   --  For inputs of a mebibyte and more.
   Big : Bytes (0 .. 16#10_0001# - 1);

   --  The float sweeps' decimal big number (oracle.c: g_big), text
   --  (g_text) and rendered text (g_render_buf).
   Big_Digits : Bytes (0 .. 1399);
   Text       : Bytes (0 .. 1999);
   Render_Buf : Bytes (0 .. 4999);

   --  Lines of text (strconv_corpus).
   Line_Buffer : String (1 .. 1_000_000);

   --  C: new_dst: D (D'First + I) = 16#A5# xor I.
   procedure Init_Dst (D : out Bytes);

   --  Copies Src (at most 4096 bytes) into place, sets up a destination of
   --  Dst_Len (at most 8192) bytes with Init_Dst, and calls Action with
   --  both.  The placement depends on Strconv_Test_Support.Cases mod 3.
   procedure Placed
     (Src     : Bytes;
      Dst_Len : Index;
      Action  : not null access procedure (S : Bytes; D : in out Bytes));

end Strconv_Test_Buffers;
