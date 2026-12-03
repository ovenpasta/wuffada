with Interfaces;
with Strconv_Test_Support;

package body Strconv_Test_Buffers is

   use type Interfaces.Unsigned_8;

   procedure Init_Dst (D : out Bytes) is
   begin
      for I in D'Range loop
         D (I) := 16#A5# xor U8 ((I - D'First) mod 256);
      end loop;
   end Init_Dst;

   procedure Placed
     (Src     : Bytes;
      Dst_Len : Index;
      Action  : not null access procedure (S : Bytes; D : in out Bytes))
   is
      L : constant Index := Src'Length;
   begin
      case Strconv_Test_Support.Cases mod 3 is
         when 0 =>
            Src_Lo (0 .. L - 1) := Src;
            Init_Dst (Dst_Lo (0 .. Dst_Len - 1));
            Action (Src_Lo (0 .. L - 1), Dst_Lo (0 .. Dst_Len - 1));
         when 1 =>
            Src_Mid (1000 .. 1000 + L - 1) := Src;
            Init_Dst (Dst_Mid (1000 .. 1000 + Dst_Len - 1));
            Action (Src_Mid (1000 .. 1000 + L - 1), Dst_Mid (1000 .. 1000 + Dst_Len - 1));
         when others =>
            Src_Hi (Index'Last - L + 1 .. Index'Last) := Src;
            Init_Dst (Dst_Hi (Index'Last - Dst_Len + 1 .. Index'Last));
            Action (Src_Hi (Index'Last - L + 1 .. Index'Last),
                    Dst_Hi (Index'Last - Dst_Len + 1 .. Index'Last));
      end case;
   end Placed;

end Strconv_Test_Buffers;
