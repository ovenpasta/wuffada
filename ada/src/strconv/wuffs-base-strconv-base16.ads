--  Base-16: the four wuffs_base__base_16__* transforms of Wuffs' C base
--  library (intconv-submodule.c).
--
--  Each is a transform in Wuffs' sense: it converts as much of Src as fits
--  in Dst, in whole units (one Dst byte per 2 or 4 Src bytes for decoding,
--  2 or 4 Dst bytes per Src byte for encoding), writes at the start of Dst
--  and returns how many bytes it wrote (Num_Dst) and consumed (Num_Src).
--  The status says why it stopped:
--
--    Suspension_Short_Write  Dst is too short for all of Src's whole units
--    Suspension_Short_Read   all whole units were converted, but Src_Closed
--                            is False (more source may follow)
--    Error_Bad_Data          (decoding only) Src_Closed is True and Src's
--                            length is not a whole number of units
--    Ok_Status               all of Src was converted
--
--  As the C documents, the decoders do not validate their input: a byte
--  that is not a hexadecimal digit counts as 0, and decode4 ignores the
--  first two bytes of each unit ("\x" in "\x6A") whatever they are.
--  Options is accepted for symmetry with C and ignored (C defines no
--  base-16 option).
--
--  Dst and Src must not overlap (SPARK's rule for distinct parameters;
--  GNATprove checks it at a SPARK caller).

package Wuffs.Base.Strconv.Base16 with Pure, SPARK_Mode is

   pragma Assertion_Policy (Post => Ignore);


   --  C: wuffs_base__base_16__decode2.  "6A6b" to "jk": two hexadecimal
   --  digits per byte.
   procedure Decode2
     (Dst        : in out Bytes;
      Src        : Bytes;
      Src_Closed : Boolean;
      Options    : U32;
      Result     : out Transform_Output)
   with
     Always_Terminates,
     Post => Is_Transform_Status (Result.Status)
       and then Result.Num_Src = 2 * Result.Num_Dst
       and then Result.Num_Dst <= Dst'Length
       and then Result.Num_Src <= Src'Length
       and then (if Dst'Length < Src'Length / 2
                 then Result.Status = Suspension_Short_Write
                   and then Result.Num_Dst = Dst'Length
                 else Result.Num_Dst = Src'Length / 2
                   and then Result.Status =
                     (if not Src_Closed then Suspension_Short_Read
                      elsif Src'Length mod 2 /= 0 then Error_Bad_Data
                      else Ok_Status))
       and then Unchanged_After (Dst, Dst'Old, Result.Num_Dst);

   --  C: wuffs_base__base_16__decode4.  "\x6A\x6b" (or "??6a??6B") to
   --  "jk": two ignored bytes and two hexadecimal digits per byte.
   procedure Decode4
     (Dst        : in out Bytes;
      Src        : Bytes;
      Src_Closed : Boolean;
      Options    : U32;
      Result     : out Transform_Output)
   with
     Always_Terminates,
     Post => Is_Transform_Status (Result.Status)
       and then Result.Num_Src = 4 * Result.Num_Dst
       and then Result.Num_Dst <= Dst'Length
       and then Result.Num_Src <= Src'Length
       and then (if Dst'Length < Src'Length / 4
                 then Result.Status = Suspension_Short_Write
                   and then Result.Num_Dst = Dst'Length
                 else Result.Num_Dst = Src'Length / 4
                   and then Result.Status =
                     (if not Src_Closed then Suspension_Short_Read
                      elsif Src'Length mod 4 /= 0 then Error_Bad_Data
                      else Ok_Status))
       and then Unchanged_After (Dst, Dst'Old, Result.Num_Dst);

   --  C: wuffs_base__base_16__encode2.  "jk" to "6A6B" (upper case).
   procedure Encode2
     (Dst        : in out Bytes;
      Src        : Bytes;
      Src_Closed : Boolean;
      Options    : U32;
      Result     : out Transform_Output)
   with
     Always_Terminates,
     Post => Is_Transform_Status (Result.Status)
       and then Result.Status /= Error_Bad_Data
       and then Result.Num_Dst = 2 * Result.Num_Src
       and then Result.Num_Dst <= Dst'Length
       and then Result.Num_Src <= Src'Length
       and then (if Dst'Length / 2 < Src'Length
                 then Result.Status = Suspension_Short_Write
                   and then Result.Num_Src = Dst'Length / 2
                 else Result.Num_Src = Src'Length
                   and then Result.Status =
                     (if Src_Closed then Ok_Status else Suspension_Short_Read))
       and then Unchanged_After (Dst, Dst'Old, Result.Num_Dst);

   --  C: wuffs_base__base_16__encode4.  "jk" to "\x6A\x6B" (upper case).
   procedure Encode4
     (Dst        : in out Bytes;
      Src        : Bytes;
      Src_Closed : Boolean;
      Options    : U32;
      Result     : out Transform_Output)
   with
     Always_Terminates,
     Post => Is_Transform_Status (Result.Status)
       and then Result.Status /= Error_Bad_Data
       and then Result.Num_Dst = 4 * Result.Num_Src
       and then Result.Num_Dst <= Dst'Length
       and then Result.Num_Src <= Src'Length
       and then (if Dst'Length / 4 < Src'Length
                 then Result.Status = Suspension_Short_Write
                   and then Result.Num_Src = Dst'Length / 4
                 else Result.Num_Src = Src'Length
                   and then Result.Status =
                     (if Src_Closed then Ok_Status else Suspension_Short_Read))
       and then Unchanged_After (Dst, Dst'Old, Result.Num_Dst);

end Wuffs.Base.Strconv.Base16;
