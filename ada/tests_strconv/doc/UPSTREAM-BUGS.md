# Upstream behaviours that the strconv port reproduces

The Ada strconv library (`ada/src/strconv`) is a port of upstream Wuffs' C
(`internal/cgen/base/strconv-public.h`, `intconv-submodule.c`,
`floatconv-submodule-code.c`, `floatconv-submodule-data.c`) and is required
to return exactly what the C returns, so it reproduces the behaviours
below.  Each was checked against upstream Wuffs at commit 578af8dc
(`release/c/wuffs-unsupported-snapshot.c`, built with gcc 14.2 and clang
19.1 for x86-64), and against our Wuffs fork (branch `wuffada`, commit
dbe30ce3), whose four files named above are identical to upstream's.  Line
numbers are those of `internal/cgen/base/` at 578af8dc, in
`floatconv-submodule-code.c` unless another file is named.  The port was
first written against a87f0bb8; none of the behaviours changed in
upstream's commits since then (the floatconv files are unchanged; a698cbde
changed only the integer parsers' "0d" and "0x" prefixes).

Options are written as numbers: 1 is `PARSE_NUMBER_XXX__ALLOW_MULTIPLE_LEADING_ZEROES`,
2 is `PARSE_NUMBER_XXX__ALLOW_UNDERSCORES`, 3 is both.  Results are the bits
of the returned double.

## (a) parse_number_f64: a leading zero digit with options 3

| Input, options 3 | C returns | Correct value |
|---|---|---|
| `0_0.5` | `0008000000000000` (1.1125369292536007e-308) | `3FE0000000000000` (0.5) |
| `0_002e-308` | `000730D67819E8D2` (9.9999999999999991e-309) | `000E61ACF033D1A4` (1.9999999999999998e-308) |
| `0_01405012572933855053e-32` | `0003F46B12D30779` (5.4997690314234969e-309) | `3D0FA35896983BCB` (1.405012572933855e-14) |
| `0_0002.54e307` | `7FF0000000000000` (+Inf) | `7FC215DCCBA5D407` (2.54e+307) |

The correct value is what the C itself returns for the same text without
the underscore and options 1 (`0.5`, `002e-308`, `01405012572933855053e-32`,
`0002.54e307`).  The same inputs with only option 2 are rejected (a second
leading zero needs option 1); with only option 1 they are rejected (`_`).

Cause.  `wuffs_private_impl__high_prec_dec__parse` drops leading zeroes
with the loop at line 331 (`for (; (p < q) && (*p == '0'); p++)`), which
stops at the first byte that is not `'0'`.  With options 3 that byte can be
`'_'`; the digit loop that follows (line 339 on) skips the underscore and
stores every further `'0'` as a digit (line 344, `h->digits[nd++]`), with
`dp = nd`.  The decimal is still the right number, but its first digit is
0, which the rest of the code assumes cannot happen:

* `wuffs_private_impl__high_prec_dec__to_f64` treats `decimal_point > 310`
  (line 1271) as certainly infinite.  Stored leading zeroes make the
  decimal point larger than the number's, so a finite number near the top
  of the range becomes +Inf (`0_0002.54e307`; with
  `PARSE_NUMBER_FXX__REJECT_INF_AND_NAN` it is rejected instead).
* After the scaling loops, `decimal_point` 0 or 1 is taken to mean that
  the number is in [0.1, 10), and `man3`, the first three digits (line
  1358), to be its leading digits.  Left shifts (`small_lshift`) keep
  leading zero digits (right shifts, `small_rshift`, drop them; for 300
  of the wrong cases of the sweep below, checked with exact arithmetic, the decimal's
  value after the scaling loops was right), so with `digits[0] == 0` the
  number is really below 0.1 (or below 1) and `man3` is too small.  The final shift
  is then too small, the 53-bit mantissa `man2` comes out below 2^52, and
  line 1415 (`if ((man2 >> 52) == 0)`) encodes the result as a subnormal:
  off by a power of two near the bottom of the range (`0_002e-308`),
  completely wrong elsewhere (`0_0.5`, `0_01405012572933855053e-32`).

Only numbers that reach this fallback are affected: the fast path never
sees them (it stops at `_`), and the fallback's own Eisel-Lemire attempt on
the first 19 digits returns the right result when it succeeds.  Of the
500,000 random `0_0...e±N` texts of the test sweep `Parse_F64_Leading_Zeroes`
(oracle.c), the C gets 51,321 (10.26%) wrong (compared with the same text
without the underscore, options 1).  The Ada returns exactly what the C
returns on all of them (the sweep's digest), as required.

The Ada's proofs do not depend on the first digit being non-zero: no
contract or invariant states it (the type's comment in
`wuffs-base-strconv-hpd.ads` says that it can be 0).  The termination
proof of the scaling loops uses only that the number is non-zero, which
its last digit shows.

A fix would be to drop the stored leading zeroes (or not store them) in
`high_prec_dec__parse`, e.g. not storing a `'0'` while `nd == 0` in the
digit loop and counting it in `dp` instead, as the after-separator loop
does at line 386.

## (b) parse_number_f64 rejects ".0"

| Input, options 0 | C returns |
|---|---|
| `.0`, `.00`, `-.0`, `+.0`, `.0e5` | `#base: bad argument` |
| `.5`, `0.0`, `0.` | ok: 0.5, 0, 0 |
| `,0` with `PARSE_NUMBER_FXX__DECIMAL_SEPARATOR_IS_A_COMMA` | `#base: bad argument` (`,5` is 0.5) |

Cause.  A separator with no digit before it sets
`no_digits_before_separator` (line 374).  The after-separator loop counts
zeroes before the first non-zero digit only in the decimal point (line
386, "Track leading zeroes implicitly"), not in `nd`, so after `.0` `nd` is
still 0 and line 460 (`if (nd == 0) { if (no_digits_before_separator) ...
bad_argument`) rejects the text, although a digit was present.  The
apparent intent is to reject `.` alone.  Nothing in strconv-public.h says
that `.0` is invalid while `.5` is valid; upstream's tests
(`test/c/std/json.c`) contain `"."` (must fail) but no `.0` or `.5`.

## (c) render_number_f64 ignores ALIGN_RIGHT for Inf and NaN

`wuffs_base__render_number_f64(dst, x, 0, RENDER_NUMBER_XXX__ALIGN_RIGHT)`
with a 12-byte `dst` writes `1.5` as `2` in `dst[11]` (right-aligned), but
`+Inf`, `-Inf` and `NaN` as `Inf`, `-Inf`, `NaN` in `dst[0 ..]`.

Cause.  `wuffs_base__render_number_f64` (line 1882) returns
`wuffs_private_impl__render_inf` / `__render_nan` (line 1899) for those
values, and both always write at `dst.ptr` (lines 1695-1728); they do not
look at `ALIGN_RIGHT`.  strconv-public.h documents `ALIGN_RIGHT` (line 78)
for every render function ("to render to the right side ... of the
destination slice"), and render_number_f64's comment says only that
extreme values are rendered as "NaN", "Inf", "+Inf" or "-Inf".

## (d) Undefined behaviour on an empty slice with a NULL pointer

`wuffs_base__make_slice_u8(NULL, 0)` is a valid empty slice, but:

* `wuffs_base__parse_number_f64` calls `memcpy(&z[0], s.ptr, s.len)` (line
  1501) with `s.ptr == NULL`: passing NULL to memcpy is undefined even for
  length 0 (C99 7.21.1).  gcc's and clang's UBSan report "null pointer
  passed as argument 2, which is declared to never be null" (line 24999
  of the snapshot at 578af8dc; gcc at -O0 and -O2, clang at -O1).
* `wuffs_private_impl__high_prec_dec__parse` (line 268),
  `wuffs_private_impl__parse_number_f64_special` (line 1137),
  `wuffs_base__parse_number_i64` (intconv-submodule.c line 110) and
  `wuffs_base__parse_number_u64` (intconv-submodule.c line 185) compute
  `s.ptr + s.len`, i.e. NULL + 0, which C does not define either; clang's
  UBSan reports "applying zero offset to null pointer" at each.

All return `#base: bad argument`, as expected; the oracle
(`tests_strconv/oracle/oracle.c`) therefore never passes a NULL pointer.

## (e) Dependence on the floating-point environment and on the compiler

* **Rounding mode.**  When the mantissa is below 2^53 and the exponent in
  -22 .. 22, parse_number_f64 computes `(double)man` times or divided by an
  exact power of ten (lines 1648-1653) in the current rounding mode.  With
  `fesetround(FE_UPWARD)`, `0.3` parses to `3FD3333333333334` instead of
  `3FD3333333333333` and `123456789e-7` to `4028B0FCD324D5A3` instead of
  `4028B0FCD324D5A2` (`FE_DOWNWARD`: `0.1` gives `3FB9999999999999`).  Other
  inputs go through Eisel-Lemire or the high-precision fallback, which are
  integer code and do not depend on it.
* **Excess precision.**  The same lines assume that the multiplication or
  division is rounded once to double.  Built with `-mfpmath=387` (x87,
  64-bit significand, as on 32-bit x86), the C gives a different result for
  3,286 of the 10,186 near-halfway inputs of the `Parse_F64_Halfway` sweep,
  e.g. `4676263225941854e-6` gives `41F16BA1D39F11D6` instead of
  `41F16BA1D39F11D5` (double rounding).
* **Right shift of a negative int.**  Eisel-Lemire computes
  `(217706 * exp10) >> 16` (line 991) with a negative `exp10` for numbers
  below 1; the result of `>>` on a negative signed value is
  implementation-defined (C99 6.5.7).  gcc and clang shift arithmetically
  (floor division), which the code needs.
* **Signalling NaN.**  `wuffs_base__ieee_754_bit_representation__from_u32_to_f64`
  (strconv-public.h line 199) converts the float with `(double)f`, so a
  signalling NaN gets whatever the hardware does: on x86-64 (SSE2) it is
  quieted, `7F800001` giving `7FF8000020000000`; other hardware can return
  a canonical NaN instead (RISC-V, or ARM in default-NaN mode).

The Ada computes the shortcut with integers (round to nearest, ties to
even, one rounding), shifts by floor division, and quiets a signalling NaN
as x86-64 does, so it matches the C as built for x86-64 with SSE2 in the
default rounding mode, which is the configuration the oracle uses (gcc and
clang, `-O2`, both giving the same digests).
