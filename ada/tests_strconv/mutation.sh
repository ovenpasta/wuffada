#!/bin/sh
# A mutation check for the strconv library's tests (ada/tests_strconv): it
# applies one deliberate fault at a time to a scratch copy of
# ada/src/strconv and reports, for each profile, whether bin/strconv_tests
# notices.  In the release profile (no run-time checks) a fault counts as
# killed only if a check fails (a digest from upstream's C, an upstream
# expected value or a round trip), not if the program raises an exception
# or crashes.
#
# usage: ada/tests_strconv/mutation.sh SCRATCH_DIR
# environment: JOBS (default 4) mutants are built and run at a time.
#
# SCRATCH_DIR must not exist; it is left in place, with a copy and a log
# per mutant and profile (remove it afterwards).  Nothing in this tree is
# changed.
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
ada="$(cd "$here/.." && pwd)"

if [ "${1:-}" = "--one" ]; then
    # Worker: mutate.sh --one SCRATCH_DIR LINE (SCRATCH_DIR/base exists).
    scratch="$2"
    line="$3"
    worker=1
else
    [ $# -eq 1 ] || { echo "usage: $0 SCRATCH_DIR" >&2; exit 2; }
    scratch="$1"
    worker=0
    [ ! -e "$scratch" ] || { echo "$scratch exists" >&2; exit 2; }
    mkdir -p "$scratch"
fi
scratch="$(cd "$scratch" && pwd)"
jobs=${JOBS:-4}
base="$scratch/base"

if [ $worker -eq 0 ]; then
    # One pristine copy; each mutant runs in a copy of it.
    mkdir -p "$base/src"
    cp -r "$ada/src/root" "$ada/src/base" "$ada/src/strconv" "$base/src/"
    cp -r "$ada/tests_strconv" "$base/"
    cp "$ada/wuffs_common.gpr" "$ada/gnat.adc" "$ada/wuffs_strconv_tests.gpr" "$ada/alire.toml" "$base/"
    cp -r "$ada/alire" "$base/" 2>/dev/null || true
    rm -rf "$base/src/strconv/tools"
fi

# NAME|FILE|OLD|NEW: one mutant (OLD must occur exactly once in
# src/strconv/wuffs-base-strconv-FILE; \n in OLD and NEW is a new line).
#
# Equivalent mutants (they survive by design; see the reasons):
#   F07 clamps a huge parsed decimal point to 2047 instead of 2048: the
#       clamped value is only compared with 310 afterwards (above 310 is
#       infinity either way) and never used otherwise.
#   F14 small_rshift's cut-off "< -2047" made "<= -2047": the two differ
#       only for a decimal point of exactly -2047 after the shift, and
#       Small_Rshift is never called with a decimal point anywhere near
#       -2047 (parsing returns zero below -326 before shifting; the
#       scaling loops start at -326 .. 310 and one right shift moves the
#       point by at most 818 (800 digits plus 19 implicit zeroes, minus
#       one); rendering stays above -330).
#   R07b drops a '0' after the separator while 799 digits are stored (so
#       the next non-zero digit becomes the 800th, instead of setting the
#       truncated flag).  Either way the decimal is "the first 799 digits,
#       plus something positive below the 799th" (or exactly them), and no
#       halfway point between doubles (at most 767 significant digits) lies
#       strictly inside that interval, so a correctly rounding conversion
#       gives the same double.  Argued, not proved, and only for inputs
#       without stored leading zero digits (doc/UPSTREAM-BUGS.md (a), where
#       the C does not round correctly); 7,200 inputs built to sit at such
#       halfway points, with and without leading zero digits, gave the
#       same result with the C mutated in the same way.
# R04b (the low word of the 1e-5 row of the powers-of-ten table plus one)
# changes Eisel-Lemire only when the product's low bits are in a narrow
# window, which happens for exact binary fractions N * 10 ** -5 (N a
# multiple of 5 ** 5): the original gives up there, the mutant answers.
# The fallback then gives the same answer, except in the upstream
# leading-zero regime ("0_03125e-5", options 3: C 0008000000000000, the
# mutant 3FA0000000000000), which the Parse_F64_Leading_Zeroes sweep now
# has ("exact" family).
# F06 (a step of the scaling loop, 39 -> 40) used to be listed here as
# equivalent; it is not: it changes results in the upstream leading-zero
# regime (doc/UPSTREAM-BUGS.md, "0_01405012572933855053e-32" with options
# 3), which the Parse_F64_Leading_Zeroes sweep now covers.
mutants() {
cat <<'LIST'
B01-hex-pair-shift|base16.adb|(Interfaces.Shift_Left (Hexadecimal_Digits (Hi), 4)|(Interfaces.Shift_Left (Hexadecimal_Digits (Hi), 3)
B02-decode4-partial-chunk-f0a40ae4|base16.adb|elsif Src'Length mod 4 /= 0 then|elsif Src'Length mod 2 /= 0 then
B03-decode2-wrong-status|base16.adb|         Len := Dst'Length;\n         Status := Suspension_Short_Write;\n      else\n         Len := Src_Len2;|         Len := Dst'Length;\n         Status := Suspension_Short_Read;\n      else\n         Len := Src_Len2;
B04-encode4-backslash|base16.adb|Dst (Dst'First + 4 * I) := Character'Pos ('\');|Dst (Dst'First + 4 * I) := Character'Pos ('/');
B05-base64-unused-bits-check|base64.adb|(S1 and 16#CF#) /= 0 then|(S1 and 16#C0#) /= 0 then
B06-base64-more-than-one-unit-left|base64.adb|if Src'Length - S > 4 then|if Src'Length - S >= 4 then
B07-base64-padding-room|base64.adb|if Dst'Length - D < (if Padding then 4 else 3) then|if Dst'Length - D < (if Padding then 3 else 3) then
B08-base64-alphabet-option|base64.adb|(U32 (if URL then Base_64_Decode_URL (B) else Base_64_Decode_Std (B)));|(U32 (if URL then Base_64_Decode_Std (B) else Base_64_Decode_URL (B)));
I01-max10-boundary|int_conv.adb|Max10 : constant U64 := 1844674407370955161;|Max10 : constant U64 := 1844674407370955160;
I02-max1-boundary|int_conv.adb|Max1  : constant U8 := 5;|Max1  : constant U8 := 6;
I03-hex-overflow-test|int_conv.adb|if Interfaces.Shift_Right (V, 60) /= 0 then|if Interfaces.Shift_Right (V, 61) /= 0 then
I04-bare-0x-reads-past-end-9d41525a|int_conv.adb|               return Hexadecimal (P);\n            end if;\n            return Bad_Argument;|               return Hexadecimal (P);\n            end if;
I05-int64-min-boundary|int_conv.adb|elsif R.Value = 16#8000_0000_0000_0000# then|elsif R.Value = 16#8000_0000_0000_0001# then
I06-first-hundred-table-entry|tables.adb|16#39#, 16#36#, 16#39#, 16#37#, 16#39#, 16#38#, 16#39#, 16#39#];|16#39#, 16#36#, 16#39#, 16#37#, 16#39#, 16#38#, 16#39#, 16#38#];
I07-align-right-off-by-one|int_conv.adb|(if At_Right then Dst'Last + 1 - Len else Dst'First);|(if At_Right then Dst'Last - Len else Dst'First);
I08-underscore-option-test|int_conv.adb|if Is_Byte (At_P (K), '_') and then Underscores then\n               null;\n            else\n               Digit := Decimal_Digits (At_P (K));|if Is_Byte (At_P (K), '_') then\n               null;\n            else\n               Digit := Decimal_Digits (At_P (K));
I09-0x-prefix-not-opt-in-a698cbde|int_conv.adb|if P < Q and then Has (Options, Parse_Number_IXX_Allow_0X_Prefix) then|if P < Q then
I10-0d-prefix-takes-the-0x-option-a698cbde|int_conv.adb|if P < Q and then Has (Options, Parse_Number_IXX_Allow_0D_Prefix) then|if P < Q and then Has (Options, Parse_Number_IXX_Allow_0X_Prefix) then
F01-eisel-lemire-halfway-test|f64_fast.adb|(Ret_Mantissa and 3) = 1 then|(Ret_Mantissa and 3) = 3 then
F02-shortcut-round-to-even|f64_fast.adb|(Rest or else (M53 and 1) /= 0) then|(Rest or else (M53 and 1) = 0) then
F03-rounded-integer-half|hpd.adb|Round_Up := H.Digit (DP) >= 5;|Round_Up := H.Digit (DP) > 5;
F04-hpd-left-shift-table-entry|float_tables.adb|16#100D#, 16#1812#, 16#1817#|16#100D#, 16#1012#, 16#1817#
F05-powers-of-10-table-entry-1e100|powers_of_10.adb|[16#593C2626705F9C56#, 16#924D692CA61BE758#]|[16#593C2626705F9C56#, 16#924D692CA61BE759#]
F06-to-f64-powers-entry|f64_slow.adb|33, 36, 39, 43, 46, 49, 53, 56, 59];|33, 36, 40, 43, 46, 49, 53, 56, 59];
F07-decimal-point-clamp|hpd-parsing.adb|H.Decimal_Point := +Decimal_Point_Range + 1;|H.Decimal_Point := +Decimal_Point_Range;
F08-leading-zero-after-separator|hpd-parsing.adb|DP := DP - 1;|DP := DP - 0;
F09-exp-large-too-small-4be865da|hpd-parsing.adb|Exp_Large : constant := 2 ** 24;|Exp_Large : constant := 2847;
F10-reject-inf-nan-flag|f64_slow.adb|      if Has (Options, Parse_Number_FXX_Reject_Inf_And_Nan) then\n         return Bad_Argument;\n      end if;\n\n      Skip_Underscores;|      if Has (Options, Parse_Number_FXX_Decimal_Separator_Is_A_Comma) then\n         return Bad_Argument;\n      end if;\n\n      Skip_Underscores;
F11-precision-clamp|float_conv.adb|Prec := (if Precision > 4095 then 4095 else Natural (Precision));|Prec := (if Precision > 4096 then 4096 else Natural (Precision));
F12-exponent-width|hpd-rendering.adb|Exp_Len  : constant Text_Length := (if Exp < 100 then 2 else 3);|Exp_Len  : constant Text_Length := (if Exp < 10 then 2 else 3);
F13-just-enough-inclusive|hpd-just_enough.adb|Inclusive := (Mantissa and 1) = 0;|Inclusive := (Mantissa and 1) /= 0;
F14-rshift-zero-cutoff|hpd-shifts.adb|      if H.Decimal_Point < -Decimal_Point_Range then\n         --  After the shift|      if H.Decimal_Point <= -Decimal_Point_Range then\n         --  After the shift
F15-801-digits-before-point-c99f5af9|hpd-parsing.adb|                  DP := DP + 1;\n                  if not Is_Byte (At_P, '0') then|                  DP := DP + 0;\n                  if not Is_Byte (At_P, '0') then
R01-shortcut-division-sticky-bit|f64_fast.adb|Round_To_F64 (QH, QL, R /= 0, -75 - Z - K)|Round_To_F64 (QH, QL, False, -75 - Z - K)
R04b-powers-of-10-low-word-1e-5|powers_of_10.adb|16#0FCF80DC33721D53#|16#0FCF80DC33721D54#
R05-rounded-integer-ignores-truncated|hpd.adb|Round_Up := H.Truncated or else (DP > 0 and then|Round_Up := (DP > 0 and then
R07b-after-separator-zero-at-799-dropped|hpd-parsing.adb|elsif ND < Digits_Precision then|elsif ND < Digits_Precision - 1 then
R09-upper-delta-or-to-and|hpd-just_enough.adb|if Hd /= 9 or else Ud /= 0 then|if Hd /= 9 and then Ud /= 0 then
R12-rshift-trailing-truncated-flag|hpd-shifts.adb|elsif New_Digit > 0 then\n            H.Truncated := True;|elsif New_Digit > 0 then\n            null;
E01-f16-overflow-threshold|ieee_754.adb|elsif Exp > 16#40E# then  --  Truncate to the largest finite f16.|elsif Exp > 16#40F# then  --  Truncate to the largest finite f16.
E02-f32-nan-quiet-bit|ieee_754.adb|return Sign or 16#7FF8_0000_0000_0000# or Shl (Man, 29);|return Sign or 16#7FF0_0000_0000_0000# or Shl (Man, 29);
E03-f16-subnormal-shift|ieee_754.adb|Shift := 1051 - Natural (Exp);  --  1051 = 0x3F0 + 53 - 10.|Shift := 1050 - Natural (Exp);  --  1051 = 0x3F0 + 53 - 10.
LIST
}

run_one() {
    name="$1"; profile="$2"; copy="$3"
    log="$scratch/$name.$profile.log"
    if ! (cd "$copy" && alr exec -- gprbuild -q -P wuffs_strconv_tests.gpr -XWUFFS_PROFILE="$profile") > "$log" 2>&1; then
        echo "$name ($profile): killed by the build"; return
    fi
    if (cd "$copy" && timeout 1200 bin/strconv_tests) >> "$log" 2>&1; then
        echo "$name ($profile): SURVIVED"
    elif grep -q '^FAIL: ' "$log"; then
        echo "$name ($profile): killed by: $(grep '^FAIL: ' "$log" | sed 's/^FAIL: //' | cut -c1-60 | head -n 3 | tr '\n' ',' | sed 's/,$//')"
    elif [ "$profile" = release ]; then
        echo "$name ($profile): NOT KILLED BY A CHECK (the program failed otherwise: see $log)"
    else
        echo "$name ($profile): killed by a run-time check: $(grep -m1 -i 'raised\|error' "$log" || true)"
    fi
}

# One mutant, both profiles, in its own copy.
mutate() {
    line="$1"
    name=$(printf '%s' "$line" | cut -d'|' -f1)
    file=$(printf '%s' "$line" | cut -d'|' -f2)
    old=$(printf '%s' "$line" | cut -d'|' -f3)
    new=$(printf '%s' "$line" | cut -d'|' -f4)
    copy="$scratch/$name"
    cp -r "$base" "$copy"
    rm -rf "$copy/obj" "$copy/bin"
    if ! python3 - "$copy/src/strconv/wuffs-base-strconv-$file" "$old" "$new" <<'PY'
import sys
p, old, new = sys.argv[1:4]
old = old.replace("\\n", "\n")
new = new.replace("\\n", "\n")
s = open(p).read()
if s.count(old) != 1:
    sys.exit(1)
open(p, "w").write(s.replace(old, new))
PY
    then
        echo "$name: INVALID (the text to replace was not found exactly once)"
        return
    fi
    for profile in checked release; do
        run_one "$name" "$profile" "$copy"
    done
    rm -rf "$copy/obj"
}

if [ $worker -eq 1 ]; then
    mutate "$line"
    exit 0
fi

cp -r "$base" "$scratch/00-unchanged"
for profile in checked release; do
    run_one 00-unchanged "$profile" "$scratch/00-unchanged"
done
rm -rf "$scratch/00-unchanged/obj"
mutants | tr '\n' '\0' | xargs -0 -P "$jobs" -n 1 sh "$here/mutation.sh" --one "$scratch"
echo "done"
