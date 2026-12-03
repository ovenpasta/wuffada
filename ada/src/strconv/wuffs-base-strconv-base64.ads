--  Base-64: wuffs_base__base_64__decode and __encode of Wuffs' C base
--  library (intconv-submodule.c), RFC 4648 with the standard alphabet or,
--  with Base_64_URL_Alphabet, the URL and file name one.
--
--  Both are transforms (see Wuffs.Base.Strconv.Base16 for the status
--  conventions): they write at the start of Dst, consume from the start of
--  Src, and report Num_Dst and Num_Src.  Neither allows whitespace.
--
--  Decoding works in units of 4 source bytes (3 destination bytes).  The
--  last unit of a closed source may be 2 or 3 bytes long (1 or 2
--  destination bytes), or, with Base_64_Decode_Allow_Padding, 4 bytes
--  ending in "=" or "==", which count in Num_Src.  The bits that a short
--  last unit does not use must be zero, as in C.  A bad byte, a 1-byte
--  last unit or excess padding is Error_Bad_Data.
--
--  Encoding works in units of 3 source bytes (4 destination bytes); the
--  last 1 or 2 bytes of a closed source give 2 or 3 bytes, padded with
--  "=" to 4 with Base_64_Encode_Emit_Padding.  A unit is written whole or
--  not at all.
--
--  Dst and Src must not overlap.

package Wuffs.Base.Strconv.Base64 with Pure, SPARK_Mode is

   pragma Assertion_Policy (Post => Ignore);

   --  C: wuffs_base__base_64__decode.
   procedure Decode
     (Dst        : in out Bytes;
      Src        : Bytes;
      Src_Closed : Boolean;
      Options    : U32;
      Result     : out Transform_Output)
   with
     Always_Terminates,
     Post => Is_Transform_Status (Result.Status)
       and then Result.Num_Dst <= Dst'Length
       and then Result.Num_Src <= Src'Length
       and then Result.Num_Dst <= 3 * ((Result.Num_Src + 3) / 4)
       and then (if Result.Status = Ok_Status
                 then Src_Closed and then Result.Num_Src = Src'Length)
       and then (if Result.Status = Suspension_Short_Read then not Src_Closed)
       and then Unchanged_After (Dst, Dst'Old, Result.Num_Dst);

   --  C: wuffs_base__base_64__encode.
   procedure Encode
     (Dst        : in out Bytes;
      Src        : Bytes;
      Src_Closed : Boolean;
      Options    : U32;
      Result     : out Transform_Output)
   with
     Always_Terminates,
     Post => Is_Transform_Status (Result.Status)
       and then Result.Status /= Error_Bad_Data
       and then Result.Num_Dst <= Dst'Length
       and then Result.Num_Src <= Src'Length
       and then Result.Num_Dst <= 4 * ((Result.Num_Src + 2) / 3)
       and then (if Result.Status = Ok_Status
                 then Src_Closed and then Result.Num_Src = Src'Length)
       and then (if Result.Status = Suspension_Short_Read then not Src_Closed)
       and then Unchanged_After (Dst, Dst'Old, Result.Num_Dst);

end Wuffs.Base.Strconv.Base64;
