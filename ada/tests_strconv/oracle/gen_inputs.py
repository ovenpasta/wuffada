#!/usr/bin/env python3
"""Generates the inputs that the C oracle and the Ada tests share, and the
explicit test cases taken from upstream's own tests.

    python3 gen_inputs.py [--check] [path/to/wuffs checkout]

Default checkout: ../../../wuffs.  Writes (relative to this directory):

  f64_strings.inc          C: the strings of the Parse_F64_Strings sweep
  f64_halfway.inc          C: the strings of the Parse_F64_Halfway sweep
  ../strconv_inputs.ads    Ada: the same strings (both lists)
  ../upstream_cases.ads    Ada: the expected values of upstream's
                           test_wuffs_strconv_* tests (wuffs/test/c/std/json.c),
                           which upstream derived from Go's strconv and by
                           hand, not from its C

The strings are upstream's parse_number_f64 test strings followed by
EXTRA_STRINGS below.  With --check nothing is written; the exit status is
non-zero if a checked-in file is not this script's output.
"""

import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))

# More inputs for parse_number_f64, by category.  Python byte strings: any
# byte may appear.
EXTRA_STRINGS = [
    # Hexadecimal floats are not accepted.
    b"0x1p3", b"0x1.8p1", b"0X10", b"1p3", b"0x", b"0x1", b"-0x1p-2",
    # Separators.
    b"1,5", b"1,5e3", b",5", b"1,", b"1.", b".", b",", b"1.e3", b".e3", b"1e3.",
    b"1._5", b"_1.5_", b"1.5__e__3", b"1__.5", b"1..5", b"1,,5", b"1.5.", b"1,5,",
    # Leading zeroes.
    b"00", b"00.5", b"007", b"0.0", b"-0", b"+0", b"-0.0e-0", b"0e+0", b"0_0", b"0_",
    b"_0", b"00e5", b"0_.5", b"0__1", b"-00", b"000000000000000000000000000001",
    b"0.000000000000000000000000000001", b".000", b"0.", b"0,",
    # Signs.
    b"+", b"-", b"++1", b"+-1", b"-+1", b"--1", b"+_1", b"-_", b"_-_1", b"_+_", b"+.5",
    b"-.5", b"+e5", b"-e5",
    # Exponents.
    b"1e", b"1e+", b"1e-", b"1e_1", b"1e1_", b"1e_", b"1E+00000000000000000001",
    b"1e0000000000000000000000000000000308", b"1e-0000000000000000000000000000000324",
    b"1e16777215", b"1e16777216", b"1e16777217", b"1e-16777216", b"1e-16777217",
    b"1e2147483647", b"1e2147483648", b"1e-2147483649", b"1e99999999999999999999",
    b"123456789e-99999999999", b"1e+-1", b"1e1e1", b"1E", b"1Ee", b"0e99999999999999",
    b"1e309", b"1e-325", b"1e-324", b"2e-324", b"3e-324", b"1e308", b"1e-308",
    b"1e0", b"1e00", b"1e000", b"1e0000", b"1e-0", b"1e+0",
    # Mantissas around 2 ** 64 and 2 ** 53.
    b"18446744073709551615", b"18446744073709551616", b"18446744073709551617",
    b"184467440737095516150e-1", b"0.000000000000000000018446744073709551616e20",
    b"9007199254740993", b"9007199254740992.5", b"9007199254740993.0000000000000001",
    b"9007199254740991", b"9007199254740992", b"9007199254740994", b"9007199254740995",
    b"1000000000000000000000", b"10000000000000000000000", b"99999999999999999999",
    b"12345678901234567890", b"1234567890123456789", b"123456789012345678.9",
    b"0.1234567890123456789", b"0.12345678901234567890", b"1.2345678901234567890",
    # Subnormals and the smallest and largest numbers.
    b"4.9e-324", b"2.4703282292062327e-324", b"2.4703282292062328e-324",
    b"2.470328229206232720882e-324", b"5e-324", b"1e-323", b"2.2250738585072011e-308",
    b"2.2250738585072012e-308", b"2.225073858507201136057409796709131975934819546351645"
    b"6489E-308",
    b"1.7976931348623157e308", b"1.7976931348623158e308", b"1.7976931348623159e308",
    b"1.797693134862315807e308",
    b"179769313486231570814527423731704356798070567525844996598917476803157260780028"
    b"538760589558632766878171540458953514382464234321326889464182768467546703537516"
    b"986049910576551282076245490090389328944075868508455133942304583236903222948165"
    b"808559332123348274797826204144723168738177180919299881250404026184124858368",
    b"179769313486231580793728971405303415079934132710037826936173778980444968292764"
    b"750946647362398555302643869130627891843522497962211931520698611271883107024389"
    b"138542512012768934017640448806669262818271127296045609604126315651315036340032"
    b"0",
    b"-1.7976931348623157e308", b"-2.2250738585072014E-308", b"-5e-324", b"-1e-400",
    # inf and nan oddities.
    b"inF", b"infinit", b"infinityy", b"nana", b"na", b"i", b"n", b"INFINITY_",
    b"_inf_", b"-nan", b"+infinity", b"Infinity", b"in", b"infinity_", b"inf__",
    b"nan_", b"_nan", b"+_inf", b"-_infinity_", b"nan(1)", b"snan", b"qnan",
    b"inf1", b"nan1", b"1inf", b"infe", b"1nan",
    # Bytes that are not part of any number.
    b"1\x00", b"\x001", b"1 ", b" 1", b"1\n", b"\t1", b"1d2", b"1f", b"1.5f", b"1.5F",
    b"\xd9\xa1", b"\xff", b"1\xff", b"1\x80", b"\x80", b"1e\xff", b"0\x00", b"\x00",
    b"1:", b"1/", b"/", b":", b"1e/", b"1e:",
    # Many digits.
    b"0.1", b"0.2", b"0.3", b"0.7", b"1.1", b"2.675",
    b"3.14159265358979323846264338327950288419716939937510582097494459230781640628",
    b"0.000000000000000000000000000000000000000000000000000000000000000000000001",
    b"1000000000000000000000000000000000000000000000000000000000000000000000000",
    b"7.0e-10", b"7e-10", b"70e-11", b"0.0000000007",
    # Cases where Eisel-Lemire gives up.
    b"1e23", b"5.9604644775390625e-8", b"9999999999999999999", b"1.234e-45",
    b"7.2057594037927933e16", b"8.98846567431158e307", b"9.5e-322",
    b"2.0000000000000004", b"2.0000000000000002", b"2.0000000000000003",
    # The exact small-mantissa path (|exp10| <= 22, mantissa below 2 ** 53).
    b"123456789012345678e-22", b"9007199254740991e22", b"9007199254740991e-22",
    b"1e22", b"1e-22", b"4503599627370497e-22", b"-0e22", b"0e-22", b"3e22",
    b"3e-22", b"9007199254740991e-21", b"1.5e-21", b"8.5e-21", b"123.456e-20",
    b"0.1e-21", b"2.5e-22", b"7.5e22", b"9007199254740993e22", b"1e23", b"1e-23",
    # Underscores in odd places.
    b"_", b"__", b"_._", b"1_e_1", b"1e1__0", b"_1_._5_e_-_1_", b"1__", b"__1",
    b"-__1", b"+__1__", b"1._", b"._1", b"_e1", b"1_,5", b"1,_5",
]


def c_unescape(lit):
    """The bytes of a C string literal's contents (simple escapes only)."""
    out = bytearray()
    i = 0
    while i < len(lit):
        c = lit[i]
        if c == "\\":
            n = lit[i + 1]
            if n == "x":
                j = i + 2
                while j < len(lit) and lit[j] in "0123456789abcdefABCDEF":
                    j += 1
                out.append(int(lit[i + 2:j], 16) & 0xFF)
                i = j
                continue
            out.append({"n": 10, "t": 9, "\\": 92, '"': 34, "0": 0}[n])
            i += 2
            continue
        out.append(ord(c))
        i += 1
    return bytes(out)


def function_body(src, name):
    i = src.index(name + "() {")
    j = src.index("\n}\n", i)
    return src[i:j]


def upstream_f64_cases(json_c):
    body = function_body(json_c, "test_wuffs_strconv_parse_number_f64_regular")
    cases = []
    for m in re.finditer(r'\{\s*\.want\s*=\s*(0x[0-9A-Fa-f]+|fail)\s*,\s*\.str\s*=\s*((?:"(?:[^"\\]|\\.)*"\s*)+)\}', body):
        want = None if m.group(1) == "fail" else int(m.group(1), 16)
        lits = re.findall(r'"((?:[^"\\]|\\.)*)"', m.group(2))
        cases.append((want, b"".join(c_unescape(l) for l in lits)))
    return cases


def upstream_int_cases(json_c, name, signed):
    body = function_body(json_c, name)
    cases = []
    for m in re.finditer(r'\{\s*\.want\s*=\s*([^,]+?)\s*,\s*\.str\s*=\s*"((?:[^"\\]|\\.)*)"\s*\}', body):
        w = m.group(1).strip()
        if w == "fail":
            want = None
        else:
            w = w.replace("(int64_t)", "").replace("(", "").replace(")", "")
            want = int(w, 16) if "0x" in w else int(w)
        cases.append((want, c_unescape(m.group(2))))
    return cases


def upstream_int_options(json_c, name):
    """The options that upstream's test passes with its test cases, as Ada
    names: "WUFFS_BASE__PARSE_NUMBER_IXX__ALLOW_0X_PREFIX" is
    Parse_Number_IXX_Allow_0X_Prefix."""
    body = function_body(json_c, name)
    m = re.search(r"strlen\(test_cases\[tc\]\.str\)\),\s*([A-Z0-9_|\s]+?)\);", body)
    if not m:
        sys.exit("gen_inputs.py: no options in %s" % name)
    names = []
    for c in m.group(1).split("|"):
        c = c.strip()
        if not c.startswith("WUFFS_BASE__"):
            sys.exit("gen_inputs.py: unexpected option %r in %s" % (c, name))
        group, opt = c[len("WUFFS_BASE__"):].split("__")
        words = group.split("_")
        ada = "_".join(w if w in ("XXX", "FXX", "IXX") else w.capitalize() for w in words)
        ada += "_" + "_".join(w if re.fullmatch(r"0[A-Z]", w) else w.capitalize()
                              for w in opt.split("_"))
        names.append(ada)
    return names


def upstream_render_f64_cases(json_c):
    body = function_body(json_c, "test_wuffs_strconv_render_number_f64")
    cases = []
    for blk in re.finditer(r"\{\s*\.x = (0x[0-9A-Fa-f]+),(.*?)\n      \}", body, re.S):
        x = int(blk.group(1), 16)
        fields = {}
        for f in re.finditer(r'\.(want_[_0-9a-z]+) =\s*((?:"[^"]*"\s*)+),', blk.group(2)):
            fields[f.group(1)] = "".join(re.findall(r'"([^"]*)"', f.group(2)))
        cases.append((x, [fields[k] for k in
                          ["want__e", "want__f", "want_0g", "want_2e", "want_3f", "want_4g"]]))
    return cases


def upstream_render_int_cases(json_c, name):
    body = function_body(json_c, name)
    cases = []
    for m in re.finditer(r'\{\.x = ([^,]+), \.want = "([^"]*)"\}', body):
        x = m.group(1).replace("ll", "").replace("(int64_t)", "").replace("(", "").replace(")", "")
        cases.append((int(x, 16), m.group(2)))
    return cases


def upstream_ieee_cases(json_c, name, field):
    body = function_body(json_c, name)
    cases = []
    for m in re.finditer(r"\." + field + r" = (0x[0-9A-Fa-f]+),\s*\.want_u64 = (0x[0-9A-Fa-f]+|nan_u64)", body):
        w = 0x7FFFFFFFFFFFFFFF if m.group(2) == "nan_u64" else int(m.group(2), 16)
        cases.append((int(m.group(1), 16), w))
    return cases


def c_literal(b):
    out = []
    for ch in b:
        if 0x20 <= ch < 0x7F and ch not in (0x22, 0x5C, 0x3F):
            out.append(chr(ch))
        else:
            out.append("\\%03o" % ch)
    return '"' + "".join(out) + '"'


def ada_pieces(b):
    """An Ada expression of type String for the bytes b."""
    pieces = []
    run = ""
    for ch in b:
        if 0x20 <= ch < 0x7F:
            run += '""' if ch == 0x22 else chr(ch)
        else:
            if run:
                pieces.append('"' + run + '"')
                run = ""
            pieces.append("Character'Val (%d)" % ch)
    if run or not pieces:
        pieces.append('"' + run + '"')
    return pieces


def ada_string_lines(b, indent):
    """Lines of an Ada String expression for b, at most 96 columns."""
    pieces = []
    for p in ada_pieces(b):
        if p.startswith('"'):
            inner = p[1:-1]
            while len(inner) > 60:
                cut = 60
                if inner[cut - 1] == '"' :
                    cut -= 1
                # Do not split a doubled quote.
                k = 0
                while k < cut:
                    k += 2 if inner[k:k + 2] == '""' else 1
                cut = k
                pieces.append('"' + inner[:cut] + '"')
                inner = inner[cut:]
            pieces.append('"' + inner + '"')
        else:
            pieces.append(p)
    lines = []
    cur = ""
    for p in pieces:
        if cur and len(indent) + len(cur) + 3 + len(p) > 96:
            lines.append(cur)
            cur = "& " + p
        else:
            cur = p if not cur else cur + " & " + p
    lines.append(cur)
    return [indent + l for l in lines]


def ada_string_array(name, strings, comment):
    """String I (from 1) of the list is Name_Data (Name_End (I - 1) + 1 ..
    Name_End (I)): one constant and its cumulative end offsets, so that no
    function returns a String (the tests have no secondary stack)."""
    out = ["   --  " + c for c in comment]
    out.append("   %s_Count : constant := %d;" % (name, len(strings)))
    out.append("   %s_Data : constant String :=" % name)
    allb = b"".join(strings)
    lines = ada_string_lines(allb, "     ") if allb else ['     ""']
    lines[-1] += ";"
    out += lines
    ends = [0]
    for st in strings:
        ends.append(ends[-1] + len(st))
    out.append("   %s_End : constant array (0 .. %s_Count) of Natural :=" % (name, name))
    rows = []
    cur = ""
    for e in ends:
        t = str(e)
        if cur and len(cur) + len(t) + 2 > 88:
            rows.append(cur + ",")
            cur = t
        else:
            cur = t if not cur else cur + ", " + t
    rows.append(cur)
    out.append("     [" + "\n      ".join(rows) + "];")
    return out


class Xorshift:
    """A fixed generator (not Python's random), so that the output never
    depends on the Python version."""

    def __init__(self, seed):
        self.x = seed

    def next(self):
        x = self.x
        x ^= (x << 13) & 0xFFFFFFFFFFFFFFFF
        x ^= x >> 7
        x ^= (x << 17) & 0xFFFFFFFFFFFFFFFF
        self.x = x
        return x

    def below(self, n):
        return self.next() % n


def halfway_strings():
    """Texts "MANe-K" and "MANeK" (MAN < 2 ** 53, K <= 22) that take
    parse_number_f64's exact shortcut (C: one double division or
    multiplication, correctly rounded) with an exact result at or very
    near a halfway point between two doubles.

    Quotients: MAN * 2 ** M = (2Y + 1) * 5 ** K + D exactly, for a 53-bit Y
    and D in {-3, -1, 1, 3} (which also gives both parities of Y), so that
    MAN / 10 ** K is within D / 5 ** K of a halfway point between two
    doubles, scaled (no exact tie is possible: (2Y + 1) * 5 ** K is odd).
    For K >= 16 only the division's remainder (the sticky bit) tells "just
    above" from "exactly at" the halfway point.

    Products: MAN * 5 ** K of L > 53 bits whose low L - 53 bits are
    2 ** (L - 54) + D (D in -1 .. 1: just below, exactly at and just above
    a halfway point), for both parities of the 53-bit result."""
    rng = Xorshift(0x9E3779B97F4A7C15)
    out = []
    for k in range(1, 23):
        p5 = 5 ** k
        for _ in range(40):
            hi = rng.next()
            for d in (-3, -1, 1, 3):
                for extra in (0, 1):
                    # M such that MAN = ((2Y + 1) * 5 ** K + D) / 2 ** M has
                    # 53 (EXTRA = 0) or 52 bits, for a 53-bit Y.
                    m = (54 + p5.bit_length() - 1) - 53 + extra
                    # 2Y + 1 = -D / 5 ** K (mod 2 ** M), odd since D is.
                    low = (-d * pow(p5, -1, 1 << m)) % (1 << m)
                    odd = ((((1 << 52) | (hi >> 12)) << 1) & ~((1 << m) - 1)) | low
                    if odd.bit_length() != 54:
                        continue
                    num = odd * p5 + d
                    if num % (1 << m) != 0:
                        continue
                    man = num >> m
                    if 0 < man < (1 << 53):
                        out.append(b"%de-%d" % (man, k))
    for k in range(1, 23):
        p5 = 5 ** k
        for _ in range(40):
            man = rng.below(1 << 53)
            w = man * p5
            if w.bit_length() <= 54:
                man |= 1 << 52
                w = man * p5
            s = w.bit_length() - 53
            if s < 1:
                continue
            for d in (-1, 0, 1):
                low = (1 << (s - 1)) + d
                if low < 0:
                    continue
                for flip in (0, 1):
                    # MAN's low S bits decide W's low S bits (5 ** K is odd):
                    # solve MAN * 5 ** K = LOW (mod 2 ** S); FLIP adds 2 ** S,
                    # which flips the parity of the 53-bit result.
                    inv = pow(p5, -1, 1 << s)
                    m2 = ((man >> s) << s) | ((low * inv) % (1 << s))
                    m2 += flip << s
                    if 0 < m2 < (1 << 53) and (m2 * p5).bit_length() == s + 53:
                        out.append(b"%de%d" % (m2, k))
    return out


def u64(v):
    return "16#%016X#" % (v & 0xFFFFFFFFFFFFFFFF)


def main():
    args = sys.argv[1:]
    check = False
    if args and args[0] == "--check":
        check = True
        args = args[1:]
    wuffs = args[0] if args else os.path.join(HERE, "../../../wuffs")
    json_c = open(os.path.join(wuffs, "test/c/std/json.c")).read()

    f64_cases = upstream_f64_cases(json_c)
    strings = []
    for _, s in f64_cases:
        if s not in strings:
            strings.append(s)
    for s in [b"001.25", b"_1.2__5", b"1,75", b"1e999", b"nan", b"", b"+", b"-", b"1e",
              b"1E", b"12.5e", b"_inf", b"inf_", b"-_nan", b"_+_NaN_", b"__InFinity__"]:
        if s not in strings:
            strings.append(s)
    for s in EXTRA_STRINGS:
        if s not in strings:
            strings.append(s)

    inc = ["// Generated by gen_inputs.py.  Do not edit.  {bytes, length}."]
    for s in strings:
        inc.append("{%s, %d}," % (c_literal(s), len(s)))
    inc_text = "\n".join(inc) + "\n"

    halfway = halfway_strings()
    hinc = ["// Generated by gen_inputs.py.  Do not edit.  {bytes, length}."]
    for s in halfway:
        hinc.append("{%s, %d}," % (c_literal(s), len(s)))
    hinc_text = "\n".join(hinc) + "\n"

    ads = ["--  Generated by oracle/gen_inputs.py.  Do not edit.",
           "--  The strings of the Parse_F64_Strings and Parse_F64_Halfway sweeps",
           "--  (oracle.c includes the same lists as f64_strings.inc and",
           "--  f64_halfway.inc).", "",
           "package Strconv_Inputs is", ""]
    ads += ada_string_array("F64_String", strings,
                            ["upstream's parse_number_f64 test strings, then more"])
    ads += [""]
    ads += ada_string_array("F64_Halfway", halfway,
                            ["The Parse_F64_Halfway sweep (oracle.c: f64_halfway.inc):",
                             "exact-shortcut quotients and products at or near halfway",
                             "points (gen_inputs.py: halfway_strings)."])
    ads += ["", "end Strconv_Inputs;"]
    ads_text = "\n".join(ads) + "\n"

    # Upstream's expected values.
    up = ["--  Generated by oracle/gen_inputs.py from upstream Wuffs' own tests",
          "--  (wuffs/test/c/std/json.c, test_wuffs_strconv_*), whose expected values",
          "--  come from Go's strconv and from hand calculation.  Do not edit.", "",
          "with Wuffs;", "with Wuffs.Base.Strconv;", "", "package Upstream_Cases is", "",
          "   use Wuffs;", "   use Wuffs.Base.Strconv;", "   use type Wuffs.U32;", "",
          "   --  test_wuffs_strconv_parse_number_f64_regular (ALLOW_UNDERSCORES): Ok",
          "   --  False means \"must fail\"."]
    up += ada_string_array("F64_Str", [s for _, s in f64_cases], [])
    up.append("   type F64_Want is record")
    up.append("      Ok   : Boolean;")
    up.append("      Bits : U64;")
    up.append("   end record;")
    up.append("   F64_Want_Table : constant array (1 .. F64_Str_Count) of F64_Want :=")
    rows = []
    for w, _ in f64_cases:
        rows.append("(%s, %s)" % ("True" if w is not None else "False", u64(w or 0)))
    up.append("     [" + ",\n      ".join(rows) + "];")
    up.append("")
    for fname, aname, signed in [("test_wuffs_strconv_parse_number_u64", "U64", False),
                                 ("test_wuffs_strconv_parse_number_i64", "I64", True)]:
        cases = upstream_int_cases(json_c, fname, signed)
        opts = upstream_int_options(json_c, fname)
        up.append("   --  %s, with the options it passes." % fname)
        up.append("   %s_Options : constant U32 :=" % aname)
        up.append("     " + "\n     or ".join(opts) + ";")
        up += ada_string_array("%s_Str" % aname, [s for _, s in cases], [])
        up.append("   %s_Want_Table : constant array (1 .. %s_Str_Count) of F64_Want :=" % (aname, aname))
        rows = ["(%s, %s)" % ("True" if w is not None else "False", u64(w or 0)) for w, _ in cases]
        up.append("     [" + ",\n      ".join(rows) + "];")
        up.append("")
    rcases = upstream_render_f64_cases(json_c)
    up.append("   --  test_wuffs_strconv_render_number_f64: for each X, the texts for")
    up.append("   --  (EXPONENT_PRESENT | JUST_ENOUGH), (EXPONENT_ABSENT | JUST_ENOUGH),")
    up.append("   --  precision 0 %g, precision 2 %e, precision 3 %f, precision 4 %g.")
    up.append("   Render_F64_Count : constant := %d;" % len(rcases))
    up.append("   Render_F64_X : constant array (1 .. Render_F64_Count) of U64 :=")
    up.append("     [" + ",\n      ".join(u64(x) for x, _ in rcases) + "];")
    up += ada_string_array("Render_F64_Want", [w.encode() for _, ws in rcases for w in ws],
                           ["entry 6 * (I - 1) + K for X (I) and format K"])
    up.append("")
    for fname, aname in [("test_wuffs_strconv_render_number_u64", "Render_U64"),
                         ("test_wuffs_strconv_render_number_i64", "Render_I64")]:
        cases = upstream_render_int_cases(json_c, fname)
        up.append("   --  %s (default options)." % fname)
        up.append("   %s_X : constant array (1 .. %d) of U64 :=" % (aname, len(cases)))
        up.append("     [" + ",\n      ".join(u64(x) for x, _ in cases) + "];")
        up += ada_string_array("%s_Want" % aname, [w.encode() for _, w in cases], [])
        up.append("")
    for fname, aname, field in [
            ("test_wuffs_strconv_ieee_754_bit_representation_from_u16", "From_U16", "u16_bits"),
            ("test_wuffs_strconv_ieee_754_bit_representation_from_u32", "From_U32", "u32_bits")]:
        cases = upstream_ieee_cases(json_c, fname, field)
        up.append("   --  %s: bits and the f64's bits." % fname)
        up.append("   %s_Cases : constant array (1 .. %d, 1 .. 2) of U64 :=" % (aname, len(cases)))
        up.append("     [" + ",\n      ".join("[%s, %s]" % (u64(a), u64(b)) for a, b in cases) + "];")
        up.append("")
    up.append("end Upstream_Cases;")
    up_text = "\n".join(up) + "\n"

    files = {
        os.path.join(HERE, "f64_strings.inc"): inc_text,
        os.path.join(HERE, "f64_halfway.inc"): hinc_text,
        os.path.join(HERE, "../strconv_inputs.ads"): ads_text,
        os.path.join(HERE, "../upstream_cases.ads"): up_text,
    }
    bad = 0
    for path, text in files.items():
        if check:
            try:
                same = open(path).read() == text
            except OSError:
                same = False
            if not same:
                print("gen_inputs.py: %s is not the script's output" % path)
                bad = 1
        else:
            with open(path, "w") as f:
                f.write(text)
    sys.exit(bad)


if __name__ == "__main__":
    main()
