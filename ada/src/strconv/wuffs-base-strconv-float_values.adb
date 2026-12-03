with Ada.Unchecked_Conversion;

package body Wuffs.Base.Strconv.Float_Values with SPARK_Mode is

   function Convert is new Ada.Unchecked_Conversion (Interfaces.IEEE_Float_64, U64);

   function To_Bits (X : Interfaces.IEEE_Float_64) return U64 is (Convert (X));

end Wuffs.Base.Strconv.Float_Values;
