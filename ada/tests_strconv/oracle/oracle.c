// Oracle for ada/tests_strconv: runs upstream Wuffs' own C string
// conversions (wuffs_base__parse_number_*, render_number_*, base_16__*,
// base_64__*, ieee_754_bit_representation__*) over fixed input sweeps and
// prints 64-bit digests of everything they return and write, as Ada
// constants.  The Ada tests run the same sweeps through Wuffs.Base.Strconv
// and compare.
//
// Build and run via ./regen.sh, which writes ../strconv_oracle_data.ads.
//
// Each sweep here has a twin of the same name in the Ada tests
// (test_*_sweeps.adb).  The two must enumerate the same cases, draw random
// numbers and call mix() in the same order.
//
// Every source and destination is malloc'ed at exactly the length passed,
// so that AddressSanitizer sees any access outside it.

#define WUFFS_IMPLEMENTATION
#define WUFFS_CONFIG__MODULES
#define WUFFS_CONFIG__MODULE__BASE
#define WUFFS_CONFIG__MODULE__BASE__CORE
#define WUFFS_CONFIG__MODULE__BASE__INTCONV
#define WUFFS_CONFIG__MODULE__BASE__FLOATCONV

#include WUFFS_C_FILE

#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

// ---------------- Digest, checkpoints, random numbers

static uint64_t g_h;
static uint64_t g_rng;
static uint64_t g_marks[100000];
static size_t g_num_marks;
static long long g_cases;

static void begin(uint64_t seed) {
  g_h = 0xCBF29CE484222325ull;
  g_rng = seed;
  g_num_marks = 0;
  g_cases = 0;
}

static void mix(uint64_t v) {
  g_h = (g_h ^ v) * 0x100000001B3ull;
}

static void mix_bytes(const uint8_t* p, size_t n) {
  for (size_t i = 0; i < n; i++) {
    mix(p[i]);
  }
}

static void mark(void) {
  if (g_num_marks >= (sizeof(g_marks) / sizeof(g_marks[0]))) {
    fprintf(stderr, "too many marks\n");
    exit(1);
  }
  g_marks[g_num_marks++] = g_h;
}

static uint64_t rnd(void) {
  g_rng = (g_rng * 6364136223846793005ull) + 1442695040888963407ull;
  return g_rng ^ (g_rng >> 31);
}

// A random number in 0 .. n - 1.
static uint64_t pick(uint64_t n) {
  return (rnd() >> 33) % n;
}

static uint64_t status_id(wuffs_base__status s) {
  const char* r = s.repr;
  if (r == NULL) {
    return 0;
  } else if (r == wuffs_base__error__bad_argument) {
    return 1;
  } else if (r == wuffs_base__error__out_of_bounds) {
    return 2;
  } else if (r == wuffs_base__error__bad_argument_length_too_long) {
    return 3;
  } else if (r == wuffs_base__error__bad_data) {
    return 4;
  } else if (r == wuffs_base__suspension__short_read) {
    return 5;
  } else if (r == wuffs_base__suspension__short_write) {
    return 6;
  }
  return 99;
}

static void finish(const char* name) {
  printf("   %s : constant Wuffs.U64 := 16#%016" PRIX64 "#;\n", name, g_h);
  printf("   %s_Cases : constant := %lld;\n", name, g_cases);
  printf("   %s_Marks : constant Mark_Array (0 .. %zu) :=\n     [", name,
         g_num_marks ? g_num_marks - 1 : 0);
  if (g_num_marks == 0) {
    printf("0 => 0];\n");
    return;
  }
  for (size_t i = 0; i < g_num_marks; i++) {
    if (i > 0) {
      printf((i % 4) ? ", " : ",\n      ");
    }
    printf("16#%016" PRIX64 "#", g_marks[i]);
  }
  if (g_num_marks == 1) {
    // A one-element positional aggregate is not legal Ada.
    printf("];\n");
  } else {
    printf("];\n");
  }
}

// A fresh malloc'ed copy of p[0 .. n] (exactly n bytes; never NULL).
static uint8_t* dup(const uint8_t* p, size_t n) {
  uint8_t* q = malloc(n ? n : 1);
  if (!q) {
    abort();
  }
  if (n) {
    memcpy(q, p, n);
  }
  return q;
}

// The destination's bytes before each call: dst[i] = 0xA5 ^ i.
static uint8_t* new_dst(size_t n) {
  uint8_t* q = malloc(n ? n : 1);
  if (!q) {
    abort();
  }
  for (size_t i = 0; i < n; i++) {
    q[i] = (uint8_t)(0xA5 ^ i);
  }
  return q;
}

// ---------------- Base-16

static const uint8_t g_bad_hex[10] = {'g', 'G', ':', '/', '@', '`', 0x00, 0xFF, ' ', 'x'};
static const char g_hex[] = "0123456789abcdefABCDEF";

typedef wuffs_base__transform__output (*transform_func)(wuffs_base__slice_u8,
                                                        wuffs_base__slice_u8,
                                                        bool,
                                                        uint32_t);

static void run_transform(transform_func f,
                          const uint8_t* src,
                          size_t src_len,
                          size_t dst_len,
                          bool closed,
                          uint32_t options) {
  uint8_t* s = dup(src, src_len);
  uint8_t* d = new_dst(dst_len);
  wuffs_base__transform__output o =
      f(wuffs_base__make_slice_u8(d, dst_len),
        wuffs_base__make_slice_u8(s, src_len), closed, options);
  mix(status_id(o.status));
  mix(o.num_dst);
  mix(o.num_src);
  mix_bytes(d, dst_len);
  g_cases++;
  free(s);
  free(d);
}

// Fills src (length n) for base-16 function fn (0 decode2, 1 decode4, 2
// encode2, 3 encode4) in mode 0 (random bytes) or 1 (valid input).
static void fill_base16(uint8_t* src, size_t n, int fn, int mode) {
  for (size_t i = 0; i < n; i++) {
    uint8_t r = (uint8_t)(rnd() >> 56);
    if ((mode == 0) || (fn >= 2)) {
      src[i] = r;
    } else if ((fn == 1) && ((i % 4) == 0)) {
      src[i] = '\\';
    } else if ((fn == 1) && ((i % 4) == 1)) {
      src[i] = 'x';
    } else {
      src[i] = (uint8_t)g_hex[r % 22];
    }
  }
}

static void sweep_base16(void) {
  static const transform_func fs[4] = {
      wuffs_base__base_16__decode2, wuffs_base__base_16__decode4,
      wuffs_base__base_16__encode2, wuffs_base__base_16__encode4};
  static const uint32_t opts[2] = {0x00000000, 0xFFFFFFFF};
  uint8_t src[64];
  begin(1);
  for (int fn = 0; fn < 4; fn++) {
    for (size_t len = 0; len <= 64; len++) {
      size_t max_dst = (fn == 0)   ? (len / 2) + 2
                       : (fn == 1) ? (len / 4) + 2
                       : (fn == 2) ? (2 * len) + 3
                                   : (4 * len) + 3;
      // Modes: 0 random, 1 valid, 2 + k valid with a bad byte at k.
      size_t num_modes = 2 + ((fn < 2) ? len : 0);
      for (size_t mode = 0; mode < num_modes; mode++) {
        fill_base16(src, len, fn, (mode == 0) ? 0 : 1);
        if (mode >= 2) {
          src[mode - 2] = g_bad_hex[(mode - 2) % 10];
        }
        for (size_t dst_len = 0; dst_len <= max_dst; dst_len++) {
          for (int closed = 0; closed < 2; closed++) {
            run_transform(fs[fn], src, len, dst_len, closed,
                          opts[(dst_len + mode) % 2]);
          }
        }
      }
      mark();
    }
  }
  finish("Base16");
}

// ---------------- Base-64

static const char g_b64_std[] =
    "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
static const char g_b64_url[] =
    "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
static const uint8_t g_bad_b64[10] = {'=', '*', ' ', '\n', 0x00,
                                      0x80, '-', '+', '_',  '/'};

static const uint32_t g_b64_opts[10] = {
    0x00000000, 0x00000001, 0x00000002, 0x00000003, 0x00000100,
    0x00000101, 0x00000102, 0x00000103, 0xFFFFFFFF, 0x80000000};

// Base-64 text of length n.  Mode 0: random bytes.  1: random characters
// of the option's alphabet.  2: of the other alphabet.  3: the encoding of
// random data, with padding if n is a multiple of 4.
static void fill_base64(uint8_t* src, size_t n, uint32_t options, int mode) {
  const char* own = (options & 0x100) ? g_b64_url : g_b64_std;
  const char* other = (options & 0x100) ? g_b64_std : g_b64_url;
  for (size_t i = 0; i < n; i++) {
    uint64_t r = rnd() >> 56;
    src[i] = (mode == 0)   ? (uint8_t)r
             : (mode == 2) ? (uint8_t)other[r % 64]
                           : (uint8_t)own[r % 64];
  }
  if ((mode == 3) && (n > 0)) {
    // Make the last unit's unused bits zero, or pad it.
    size_t rem = n % 4;
    if (rem == 2) {
      src[n - 1] = (uint8_t)own[(rnd() >> 56) % 4 * 16];
    } else if (rem == 3) {
      src[n - 1] = (uint8_t)own[(rnd() >> 56) % 16 * 4];
    } else if (rem == 0) {
      uint64_t r = rnd() >> 56;
      if (r & 1) {
        src[n - 1] = '=';
        src[n - 2] = (uint8_t)own[(r >> 1) % 16 * 4];
      } else if (r & 2) {
        src[n - 1] = '=';
        src[n - 2] = '=';
        src[n - 3] = (uint8_t)own[(r >> 2) % 4 * 16];
      }
    }
  }
}

static void sweep_base64(void) {
  uint8_t src[64];
  begin(2);
  for (int o = 0; o < 10; o++) {
    uint32_t options = g_b64_opts[o];
    // Encode.
    for (size_t len = 0; len <= 64; len++) {
      for (size_t i = 0; i < len; i++) {
        src[i] = (uint8_t)(rnd() >> 56);
      }
      size_t max_dst = ((len + 2) / 3 * 4) + 3;
      for (size_t dst_len = 0; dst_len <= max_dst; dst_len++) {
        for (int closed = 0; closed < 2; closed++) {
          run_transform(wuffs_base__base_64__encode, src, len, dst_len, closed,
                        options);
        }
      }
    }
    mark();
    // Decode.
    for (size_t len = 0; len <= 64; len++) {
      size_t max_dst = (len / 4 * 3) + 3;
      // Modes: 0 .. 3 as fill_base64, 4 + k mode 3 with a bad byte at k.
      size_t num_modes = 4 + len;
      for (size_t mode = 0; mode < num_modes; mode++) {
        fill_base64(src, len, options, (mode < 4) ? (int)mode : 3);
        if (mode >= 4) {
          src[mode - 4] = g_bad_b64[(mode - 4) % 10];
        }
        for (size_t dst_len = 0; dst_len <= max_dst; dst_len++) {
          for (int closed = 0; closed < 2; closed++) {
            run_transform(wuffs_base__base_64__decode, src, len, dst_len,
                          closed, options);
          }
        }
      }
      mark();
    }
  }
  finish("Base64");
}

// ---------------- Parsing integers

// Every combination of ALLOW_MULTIPLE_LEADING_ZEROES (0x1),
// ALLOW_UNDERSCORES (0x2), ALLOW_0D_PREFIX (0x200) and ALLOW_0X_PREFIX
// (0x800); then the reserved 0b and 0o bits (0x100, 0x400) alone, every
// bit but the two prefix bits, every bit but those of the first two
// options, and every bit.
#define NUM_PARSE_OPTS 20
static const uint32_t g_parse_opts[NUM_PARSE_OPTS] = {
    0x00000000, 0x00000001, 0x00000002, 0x00000003, 0x00000200,
    0x00000201, 0x00000202, 0x00000203, 0x00000800, 0x00000801,
    0x00000802, 0x00000803, 0x00000A00, 0x00000A01, 0x00000A02,
    0x00000A03, 0x00000500, 0xFFFFF5FF, 0xFFFFFFFC, 0xFFFFFFFF};

static void parse_ints(const uint8_t* p, size_t n) {
  uint8_t* s = dup(p, n);
  for (int o = 0; o < NUM_PARSE_OPTS; o++) {
    wuffs_base__result_u64 u = wuffs_base__parse_number_u64(
        wuffs_base__make_slice_u8(s, n), g_parse_opts[o]);
    mix(status_id(u.status));
    mix(u.value);
    wuffs_base__result_i64 i = wuffs_base__parse_number_i64(
        wuffs_base__make_slice_u8(s, n), g_parse_opts[o]);
    mix(status_id(i.status));
    mix((uint64_t)i.value);
    g_cases++;
  }
  free(s);
}

static const char g_int_alphabet[] = "0123456789aAfFgxXdD_+- .,";  // 25, +2

static uint8_t int_char(uint64_t k) {
  if (k < 25) {
    return (uint8_t)g_int_alphabet[k];
  }
  return (k == 25) ? 0x80 : 0xFF;
}

// Boundary numbers, as text.
static const char* g_int_boundaries[] = {
    "0",
    "1",
    "7",
    "9",
    "10",
    "99",
    "100",
    "4294967295",
    "4294967296",
    "9223372036854775806",
    "9223372036854775807",
    "9223372036854775808",
    "9223372036854775809",
    "9223372036854775810",
    "1844674407370955161",
    "1844674407370955162",
    "18446744073709551605",
    "18446744073709551609",
    "18446744073709551610",
    "18446744073709551614",
    "18446744073709551615",
    "18446744073709551616",
    "18446744073709551619",
    "18446744073709551620",
    "18446744073709551625",
    "19999999999999999999",
    "99999999999999999999",
    "184467440737095516150",
    "184467440737095516159",
    "0x0",
    "0x7FFFFFFFFFFFFFFF",
    "0x8000000000000000",
    "0x8000000000000001",
    "0xFFFFFFFFFFFFFFFF",
    "0x0FFFFFFFFFFFFFFFF",
    "0x10000000000000000",
    "0x1000000000000000",
    "0xfedcba9876543210",
    "0Xabcdef",
    "0d0",
    "0d18446744073709551615",
    "0D18446744073709551616",
    "0d9223372036854775808",
};

#define NUM_INT_BOUNDARIES \
  (sizeof(g_int_boundaries) / sizeof(g_int_boundaries[0]))

static void sweep_parse_int(void) {
  uint8_t buf[128];
  begin(3);

  // Every string of length 0 .. 3 over 27 characters.
  for (size_t len = 0; len <= 3; len++) {
    size_t total = 1;
    for (size_t i = 0; i < len; i++) {
      total *= 27;
    }
    for (size_t k = 0; k < total; k++) {
      size_t x = k;
      for (size_t i = 0; i < len; i++) {
        buf[i] = int_char(x % 27);
        x /= 27;
      }
      parse_ints(buf, len);
    }
    mark();
  }

  // Boundary numbers, with signs, leading zeroes and underscores at every
  // position, and every prefix.
  static const char* prefixes[6] = {"", "+", "-", "_", "0", "-_0_"};
  for (size_t b = 0; b < NUM_INT_BOUNDARIES; b++) {
    const char* t = g_int_boundaries[b];
    size_t tn = strlen(t);
    for (int pf = 0; pf < 6; pf++) {
      size_t pn = strlen(prefixes[pf]);
      memcpy(buf, prefixes[pf], pn);
      memcpy(buf + pn, t, tn);
      size_t n = pn + tn;
      for (size_t cut = 0; cut <= n; cut++) {
        parse_ints(buf, cut);
      }
      // One or two underscores at each position.
      for (size_t at = 0; at <= n; at++) {
        for (size_t u = 1; u <= 2; u++) {
          uint8_t tmp[128];
          memcpy(tmp, buf, at);
          memset(tmp + at, '_', u);
          memcpy(tmp + at + u, buf + at, n - at);
          parse_ints(tmp, n + u);
        }
      }
    }
    mark();
  }

  // Random strings over the 27 characters, weighted to digits, every
  // length 0 .. 40.
  for (int k = 0; k < 100000; k++) {
    size_t n = (size_t)pick(41);
    for (size_t i = 0; i < n; i++) {
      uint64_t r = pick(64);
      buf[i] = (r < 30) ? (uint8_t)('0' + (r % 10)) : int_char(pick(27));
    }
    parse_ints(buf, n);
    if ((k % 5000) == 4999) {
      mark();
    }
  }

  // Random byte strings.
  for (int k = 0; k < 20000; k++) {
    size_t n = (size_t)pick(41);
    for (size_t i = 0; i < n; i++) {
      buf[i] = (uint8_t)(rnd() >> 56);
    }
    parse_ints(buf, n);
  }
  mark();

  // The length limit: "000...01" of 0xFFFFF and 0x100000 bytes, and
  // "1___...___" of the same lengths.
  for (size_t n = 0xFFFFE; n <= 0x100001; n++) {
    uint8_t* big = malloc(n);
    memset(big, '0', n);
    big[n - 1] = '1';
    parse_ints(big, n);
    memset(big, '_', n);
    big[0] = '1';
    parse_ints(big, n);
    free(big);
  }
  mark();

  finish("Parse_Int");
}

// ---------------- Rendering integers

static const uint32_t g_render_int_opts[6] = {0x00000000, 0x00000100,
                                              0x00000200, 0x00000300,
                                              0xFFFFFFFF, 0xFFFFFCFF};

static void render_ints(uint64_t x) {
  for (int o = 0; o < 6; o++) {
    for (size_t dst_len = 0; dst_len <= 24; dst_len++) {
      uint8_t* d = new_dst(dst_len);
      size_t n = wuffs_base__render_number_u64(wuffs_base__make_slice_u8(d, dst_len),
                                               x, g_render_int_opts[o]);
      mix(n);
      mix_bytes(d, dst_len);
      free(d);
      d = new_dst(dst_len);
      n = wuffs_base__render_number_i64(wuffs_base__make_slice_u8(d, dst_len),
                                        (int64_t)x, g_render_int_opts[o]);
      mix(n);
      mix_bytes(d, dst_len);
      free(d);
      g_cases++;
    }
  }
}

static void sweep_render_int(void) {
  begin(4);
  // 0, 1, 2 and every power of 10 and of 2, each -1, +0 and +1, and their
  // negations (as int64_t).
  uint64_t p10 = 1;
  for (int i = 0; i < 20; i++) {
    for (int d = -1; d <= 1; d++) {
      render_ints(p10 + (uint64_t)d);
      render_ints(0 - (p10 + (uint64_t)d));
    }
    p10 *= 10;
  }
  for (int i = 0; i < 64; i++) {
    uint64_t p2 = ((uint64_t)1) << i;
    for (int d = -1; d <= 1; d++) {
      render_ints(p2 + (uint64_t)d);
      render_ints(0 - (p2 + (uint64_t)d));
    }
  }
  mark();
  for (int k = 0; k < 20000; k++) {
    uint64_t r = rnd();
    render_ints(r >> pick(64));
    if ((k % 2000) == 1999) {
      mark();
    }
  }
  finish("Render_Int");
}


// ---------------- IEEE 754 helpers

static uint64_t f64_bits(double d) {
  return wuffs_base__ieee_754_bit_representation__from_f64_to_u64(d);
}

static void ieee_f64(uint64_t u) {
  double d = wuffs_base__ieee_754_bit_representation__from_u64_to_f64(u);
  wuffs_base__lossy_value_u16 a =
      wuffs_base__ieee_754_bit_representation__from_f64_to_u16_truncate(d);
  wuffs_base__lossy_value_u32 b =
      wuffs_base__ieee_754_bit_representation__from_f64_to_u32_truncate(d);
  mix(a.value);
  mix(a.lossy);
  mix(b.value);
  mix(b.lossy);
  g_cases++;
}

static void sweep_ieee(void) {
  begin(5);
  // Every sign and exponent, with mantissas 0, 1, 2, the top bit, all ones
  // and a random one.
  for (uint64_t sign = 0; sign < 2; sign++) {
    for (uint64_t exp = 0; exp < 2048; exp++) {
      uint64_t mans[6] = {0, 1, 2, 0x0008000000000000ull, 0x000FFFFFFFFFFFFFull,
                          rnd() & 0x000FFFFFFFFFFFFFull};
      for (int i = 0; i < 6; i++) {
        ieee_f64((sign << 63) | (exp << 52) | mans[i]);
      }
    }
  }
  mark();
  // Low mantissa bits around each truncation threshold.
  for (int k = 0; k < 200000; k++) {
    uint64_t r = rnd();
    uint64_t exp = 0x360 + pick(0x130);
    uint64_t man = r & (((uint64_t)1 << pick(53)) - 1);
    ieee_f64((r & 0x8000000000000000ull) | (exp << 52) | man);
  }
  mark();
  for (int k = 0; k < 200000; k++) {
    ieee_f64(rnd());
  }
  mark();
  // Every u16; u32 with every exponent and edge mantissas, and random.
  for (uint32_t u = 0; u < 65536; u++) {
    mix(f64_bits(wuffs_base__ieee_754_bit_representation__from_u16_to_f64(
        (uint16_t)u)));
    g_cases++;
  }
  mark();
  for (uint32_t sign = 0; sign < 2; sign++) {
    for (uint32_t exp = 0; exp < 256; exp++) {
      uint32_t mans[7] = {0, 1, 2, 0x400000, 0x3FFFFF, 0x7FFFFF,
                          (uint32_t)(rnd() >> 41)};
      for (int i = 0; i < 7; i++) {
        uint32_t u = (sign << 31) | (exp << 23) | mans[i];
        mix(f64_bits(wuffs_base__ieee_754_bit_representation__from_u32_to_f64(u)));
        g_cases++;
      }
    }
  }
  for (int k = 0; k < 200000; k++) {
    uint32_t u = (uint32_t)(rnd() >> 32);
    mix(f64_bits(wuffs_base__ieee_754_bit_representation__from_u32_to_f64(u)));
    g_cases++;
  }
  mark();
  finish("IEEE");
}

// ---------------- Parsing floats

static const uint32_t g_f64_parse_opts[8] = {
    0x00000000, 0x00000001, 0x00000002, 0x00000010,
    0x00000020, 0x00000033, 0xFFFFFFFF, 0xFFFFFFCC};

static void parse_f64_opts(const uint8_t* p, size_t n, uint32_t options) {
  uint8_t* s = dup(p, n);
  wuffs_base__result_f64 r =
      wuffs_base__parse_number_f64(wuffs_base__make_slice_u8(s, n), options);
  mix(status_id(r.status));
  mix(f64_bits(r.value));
  g_cases++;
  free(s);
}

// Parses with every option in g_f64_parse_opts.
static void parse_f64(const uint8_t* p, size_t n) {
  for (int o = 0; o < 8; o++) {
    parse_f64_opts(p, n, g_f64_parse_opts[o]);
  }
}

// The strings of f64_strings.inc: upstream's test cases and more.
static const struct {
  const char* s;
  size_t n;
} g_f64_strings[] = {
#include "f64_strings.inc"
};

#define NUM_F64_STRINGS (sizeof(g_f64_strings) / sizeof(g_f64_strings[0]))

static void sweep_parse_f64_strings(void) {
  uint8_t buf[64];
  begin(6);
  for (size_t i = 0; i < NUM_F64_STRINGS; i++) {
    // The string and every prefix of it.
    size_t n = g_f64_strings[i].n;
    for (size_t cut = 0; cut <= n; cut++) {
      parse_f64((const uint8_t*)g_f64_strings[i].s, n - cut);
    }
    if ((i % 50) == 49) {
      mark();
    }
  }
  mark();
  // "inf", "infinity" and "nan" in every case, with signs, underscores and
  // trailing junk.
  static const char* words[3] = {"inf", "infinity", "nan"};
  static const char* prefixes[6] = {"", "+", "-", "_", "+_", "_-_"};
  static const char* suffixes[5] = {"", "_", "__", "x", "inf"};
  for (int w = 0; w < 3; w++) {
    size_t wn = strlen(words[w]);
    for (uint32_t c = 0; c < (1u << wn); c++) {
      for (int pf = 0; pf < 6; pf++) {
        for (int sf = 0; sf < 5; sf++) {
          size_t n = 0;
          size_t pn = strlen(prefixes[pf]);
          memcpy(buf, prefixes[pf], pn);
          n += pn;
          for (size_t i = 0; i < wn; i++) {
            char ch = words[w][i];
            buf[n++] = (uint8_t)(((c >> i) & 1) ? (ch - 0x20) : ch);
          }
          size_t sn = strlen(suffixes[sf]);
          memcpy(buf + n, suffixes[sf], sn);
          n += sn;
          parse_f64(buf, n);
        }
      }
    }
    mark();
  }
  finish("Parse_F64_Strings");
}

// A decimal big number, little-endian digits, for the exact decimal value
// of m * 2 ** e.
static uint8_t g_big[1400];
static size_t g_big_len;

static void big_set(uint64_t v) {
  g_big_len = 0;
  do {
    g_big[g_big_len++] = (uint8_t)(v % 10);
    v /= 10;
  } while (v);
}

static void big_mul(uint32_t k) {
  uint32_t carry = 0;
  for (size_t i = 0; i < g_big_len; i++) {
    uint32_t x = (g_big[i] * k) + carry;
    g_big[i] = (uint8_t)(x % 10);
    carry = x / 10;
  }
  while (carry) {
    g_big[g_big_len++] = (uint8_t)(carry % 10);
    carry /= 10;
  }
}

// g_big -= 1 (g_big > 0).
static void big_dec(void) {
  size_t i = 0;
  while (g_big[i] == 0) {
    g_big[i++] = 9;
  }
  g_big[i]--;
  while ((g_big_len > 1) && (g_big[g_big_len - 1] == 0)) {
    g_big_len--;
  }
}

// g_big := v * 2 ** e2 * 10 ** -exp10 (an integer); returns exp10.
static int big_exact(uint64_t v, int e2) {
  big_set(v);
  if (e2 >= 0) {
    for (int i = 0; i < e2; i++) {
      big_mul(2);
    }
    return 0;
  }
  for (int i = 0; i < -e2; i++) {
    big_mul(5);
  }
  return e2;
}

// Writes g_big's digits, then `nines` '9's, then "e" and exp10 - nines.
static size_t big_text(uint8_t* buf, int exp10, int nines) {
  size_t n = 0;
  for (size_t i = g_big_len; i-- > 0;) {
    buf[n++] = (uint8_t)('0' + g_big[i]);
  }
  for (int i = 0; i < nines; i++) {
    buf[n++] = '9';
  }
  n += (size_t)sprintf((char*)(buf + n), "e%d", exp10 - nines);
  return n;
}

static uint8_t g_text[2000];

// The texts around the double m * 2 ** e (m < 2 ** 53, m > 0): its exact
// value, the exact halfway points to the doubles below and above (as if
// m - 1 and m + 1 were doubles), and just above and below each halfway
// point.
static void parse_around(uint64_t m, int e, uint32_t options) {
  static const int tails[3] = {1, 5, 40};
  int x = big_exact(m, e);
  parse_f64_opts(g_text, big_text(g_text, x, 0), options);
  for (int side = 0; side < 2; side++) {
    uint64_t h = side ? (2 * m) + 1 : (2 * m) - 1;
    x = big_exact(h, e - 1);
    parse_f64_opts(g_text, big_text(g_text, x, 0), options);
    // Just above: one more digit 1.
    size_t n = big_text(g_text, x, 0);
    size_t k = 0;
    while (g_text[k] != 'e') {
      k++;
    }
    memmove(g_text + k + 1, g_text + k, n - k);
    g_text[k] = '1';
    n = k + 1 + (size_t)sprintf((char*)(g_text + k + 1), "e%d", x - 1);
    parse_f64_opts(g_text, n, options);
    // Just below: minus one in the last digit, then nines.
    big_dec();
    parse_f64_opts(g_text, big_text(g_text, x, tails[side + (int)(m & 1)]),
                   options);
  }
}

static void sweep_parse_f64_boundaries(void) {
  uint8_t buf[64];
  begin(7);
  // Powers of 10, and their neighbours in the last of 17 digits.
  for (int k = -345; k <= 330; k++) {
    int n = sprintf((char*)buf, "1e%d", k);
    parse_f64(buf, (size_t)n);
    n = sprintf((char*)buf, "9.9999999999999999e%d", k - 1);
    parse_f64(buf, (size_t)n);
    n = sprintf((char*)buf, "1.0000000000000001e%d", k);
    parse_f64(buf, (size_t)n);
    n = sprintf((char*)buf, "-0.00000000000000000000001e%d", k + 23);
    parse_f64(buf, (size_t)n);
  }
  mark();
  // Every power of 2 (normal and subnormal) and the halfway points around.
  for (int e = -1074; e <= 1023; e++) {
    uint64_t m = 1;
    int ee = e;
    if (e > -1022) {
      // As a 53-bit mantissa.
      m = (uint64_t)1 << 52;
      ee = e - 52;
    }
    parse_around(m, ee, 0x20 * (uint32_t)(e & 1));
    if ((e % 100) == 99) {
      mark();
    }
  }
  mark();
  // The largest double, the largest subnormal, the smallest normal.
  parse_around(0x1FFFFFFFFFFFFFull, 971, 0);
  parse_around(0x1FFFFFFFFFFFFFull, 971, 0x20);
  parse_around(0xFFFFFFFFFFFFFull, -1074, 0);
  parse_around((uint64_t)1 << 52, -1074, 0);
  mark();
  // Random doubles.
  for (int k = 0; k < 4000; k++) {
    uint64_t r = rnd();
    uint64_t m = (r >> 11) | ((uint64_t)1 << 52);
    int e = (int)pick(2046) - 1074;
    if ((r & 7) == 0) {
      m = (r >> 12) | 1;  // Subnormal.
      e = -1074;
    }
    parse_around(m, e, 0);
    if ((k % 500) == 499) {
      mark();
    }
  }
  finish("Parse_F64_Boundaries");
}

// Random decimal strings: [sign] digits [sep digits] [e [sign] digits],
// with some underscores, junk and lengths, and random options.
static const char g_f64_junk[] = "_,.xeE+-i n0d";  // 13

static size_t random_f64_text(uint8_t* buf) {
  size_t n = 0;
  uint64_t shape = rnd();
  if (shape & 1) {
    buf[n++] = (shape & 2) ? '-' : '+';
  }
  size_t int_digits = (size_t)pick(((shape >> 2) & 3) == 0 ? 30 : 20);
  uint64_t zeros = pick(4);
  for (size_t i = 0; i < int_digits; i++) {
    buf[n++] = (uint8_t)('0' + ((i < zeros) ? 0 : pick(10)));
  }
  if ((shape >> 4) & 1) {
    buf[n++] = ((shape >> 5) & 7) == 0 ? ',' : '.';
    size_t frac = (size_t)pick(((shape >> 8) & 3) == 0 ? 40 : 20);
    for (size_t i = 0; i < frac; i++) {
      buf[n++] = (uint8_t)('0' + pick(10));
    }
  }
  if ((shape >> 10) & 1) {
    buf[n++] = ((shape >> 11) & 1) ? 'e' : 'E';
    uint64_t s = (shape >> 12) & 3;
    if (s == 1) {
      buf[n++] = '-';
    } else if (s == 2) {
      buf[n++] = '+';
    }
    size_t ed = 1 + (size_t)pick(((shape >> 14) & 7) == 0 ? 12 : 3);
    for (size_t i = 0; i < ed; i++) {
      buf[n++] = (uint8_t)('0' + pick(10));
    }
  }
  // Junk: a few random bytes replaced or inserted.
  uint64_t j = (shape >> 17) & 15;
  for (uint64_t i = 0; (i < j) && (i < 3) && (n > 0); i++) {
    size_t at = (size_t)pick(n + 1);
    uint8_t ch = (uint8_t)g_f64_junk[pick(13)];
    if ((shape >> (21 + i)) & 1) {
      memmove(buf + at + 1, buf + at, n - at);
      buf[at] = ch;
      n++;
    } else if (at < n) {
      buf[at] = ch;
    }
  }
  return n;
}

static void sweep_parse_f64_random(void) {
  uint8_t buf[256];
  begin(8);
  for (int k = 0; k < 3000000; k++) {
    size_t n = random_f64_text(buf);
    uint32_t options = (uint32_t)pick(64);
    options = (options & 0x3) | ((options & 0xC) << 2) |
              ((options & 0x30) ? 0x100 << (options >> 4) : 0);
    parse_f64_opts(buf, n, options);
    if ((k % 100000) == 99999) {
      mark();
    }
  }
  finish("Parse_F64_Random");
}

// Long inputs: about 800 digits (the high-precision decimal's limit),
// leading zeroes cancelled by exponents, and the length limit.
static void sweep_parse_f64_long(void) {
  begin(9);
  size_t cap = 0x100002;
  uint8_t* buf = malloc(cap);
  for (size_t len = 790; len <= 812; len++) {
    for (int form = 0; form < 6; form++) {
      size_t n = 0;
      if (form == 0) {  // "1222...2" + "e-" (len - 1)
        buf[n++] = '1';
        for (size_t i = 1; i < len; i++) {
          buf[n++] = '2';
        }
        n += (size_t)sprintf((char*)(buf + n), "e-%zu", len - 1);
      } else if (form == 1) {  // "0." + "0" * len + "1e" len + 1
        buf[n++] = '0';
        buf[n++] = '.';
        for (size_t i = 0; i < len; i++) {
          buf[n++] = '0';
        }
        n += (size_t)sprintf((char*)(buf + n), "1e%zu", len + 1);
      } else if (form == 2) {  // "4.9406564584124654" + "0" * len + "1e-324"
        n += (size_t)sprintf((char*)(buf + n), "4.9406564584124654");
        for (size_t i = 0; i < len; i++) {
          buf[n++] = '0';
        }
        n += (size_t)sprintf((char*)(buf + n), "1e-324");
      } else if (form == 3) {  // len random digits, "." and 10 more
        for (size_t i = 0; i < len; i++) {
          buf[n++] = (uint8_t)('0' + ((i == 0) ? 1 + pick(9) : pick(10)));
        }
        buf[n++] = '.';
        for (size_t i = 0; i < 10; i++) {
          buf[n++] = (uint8_t)('0' + pick(10));
        }
      } else if (form == 4) {  // "9" * len + "e-" len
        for (size_t i = 0; i < len; i++) {
          buf[n++] = '9';
        }
        n += (size_t)sprintf((char*)(buf + n), "e-%zu", len - 300);
      } else {  // a halfway point with a long tail: "2.5" + "0" * len + "1"
        n += (size_t)sprintf((char*)(buf + n), "9007199254740993");
        for (size_t i = 0; i < len; i++) {
          buf[n++] = '0';
        }
        buf[n++] = (len & 1) ? '1' : '0';
      }
      parse_f64(buf, n);
    }
  }
  mark();
  // 30000 zeroes before or after the significant digit (upstream's test),
  // and exponents with many leading zeroes or huge values.
  for (int form = 0; form < 8; form++) {
    size_t n = 0;
    size_t z = 30000;
    if (form == 0) {
      buf[n++] = '0';
      buf[n++] = '.';
      memset(buf + n, '0', z);
      n += z;
      n += (size_t)sprintf((char*)(buf + n), "1e30001");
    } else if (form == 1) {
      buf[n++] = '1';
      memset(buf + n, '0', z);
      n += z;
      n += (size_t)sprintf((char*)(buf + n), "e-30000");
    } else if (form == 2) {
      n += (size_t)sprintf((char*)(buf + n), "1e");
      memset(buf + n, '0', z);
      n += z;
      n += (size_t)sprintf((char*)(buf + n), "308");
    } else if (form == 3) {
      n += (size_t)sprintf((char*)(buf + n), "1e-");
      memset(buf + n, '0', z);
      n += z;
      n += (size_t)sprintf((char*)(buf + n), "324");
    } else if (form == 4) {
      n += (size_t)sprintf((char*)(buf + n), "1e");
      memset(buf + n, '9', z);
      n += z;
    } else if (form == 5) {
      n += (size_t)sprintf((char*)(buf + n), "0.");
      memset(buf + n, '0', z);
      n += z;
      n += (size_t)sprintf((char*)(buf + n), "1e99999999999999999999");
    } else if (form == 6) {
      memset(buf + n, '1', z);
      n += z;
      n += (size_t)sprintf((char*)(buf + n), "e-16777216");
    } else {
      n += (size_t)sprintf((char*)(buf + n), "1e-");
      memset(buf + n, '9', z);
      n += z;
    }
    parse_f64(buf, n);
  }
  mark();
  // The length limit, 0xFFFFF bytes: accepted below or at, rejected above.
  for (size_t n = 0xFFFFE; n <= 0x100001; n++) {
    memset(buf, '0', n);
    buf[0] = '1';
    buf[1] = '.';
    parse_f64(buf, n);
    memset(buf, '_', n);
    buf[0] = '5';
    parse_f64(buf, n);
  }
  mark();
  // Halfway points H between two doubles (the lower one with an even
  // mantissa) plus 10 ** -K, with the '1' at digit index 785 .. 805 of the
  // high-precision decimal: right shifts push it past the 800th digit
  // (index 799 and below) or parsing does (800 and above), so only the
  // truncated flag says that the value is above H.
  static const char* halfway[6] = {"9007199254740993", "9007199254740997",
                                   "9007199254790373", "18014398509481986",
                                   "1152921504606847104", "27021597764222977"};
  for (int i = 0; i < 6; i++) {
    size_t hn = strlen(halfway[i]);
    for (size_t idx = 785; idx <= 805; idx++) {
      size_t n = 0;
      memcpy(buf, halfway[i], hn);
      n += hn;
      buf[n++] = '.';
      memset(buf + n, '0', idx - hn);
      n += idx - hn;
      buf[n++] = '1';
      parse_f64(buf, n);
    }
  }
  mark();
  free(buf);
  finish("Parse_F64_Long");
}

// The strings of f64_halfway.inc (gen_inputs.py: halfway_strings): "MANe-K"
// and "MANeK" whose exact shortcut (one double division or multiplication)
// has its exact result at or very near a halfway point between two doubles.
static const struct {
  const char* s;
  size_t n;
} g_f64_halfway[] = {
#include "f64_halfway.inc"
};

#define NUM_F64_HALFWAY (sizeof(g_f64_halfway) / sizeof(g_f64_halfway[0]))

static void sweep_parse_f64_halfway(void) {
  begin(11);
  for (size_t i = 0; i < NUM_F64_HALFWAY; i++) {
    parse_f64((const uint8_t*)g_f64_halfway[i].s, g_f64_halfway[i].n);
    if ((i % 2000) == 1999) {
      mark();
    }
  }
  mark();
  finish("Parse_F64_Halfway");
}

// With ALLOW_UNDERSCORES | ALLOW_MULTIPLE_LEADING_ZEROES (options 3), "0_0..."
// makes upstream's high-precision parser keep leading zero digits, which its
// fallback mishandles (doc/UPSTREAM-BUGS.md).  Random "0_" + zeroes + digits
// [+ "." + digits] + "e" + exponent, all with options 3; then long texts with
// a significant digit at index 799 of the high-precision decimal.
static size_t random_leading_zero_text(uint8_t* buf) {
  size_t n = 0;
  buf[n++] = '0';
  buf[n++] = '_';
  size_t zeros = 1 + (size_t)pick(4);
  for (size_t i = 0; i < zeros; i++) {
    buf[n++] = '0';
  }
  size_t nd = 1 + (size_t)pick(26);
  size_t sep = (pick(4) == 0) ? (size_t)pick(nd + 1) : nd + 1;
  for (size_t i = 0; i < nd; i++) {
    if (i == sep) {
      buf[n++] = '.';
    }
    buf[n++] = (uint8_t)('0' + pick(10));
  }
  buf[n++] = 'e';
  if (pick(2)) {
    buf[n++] = '-';
  }
  n += (size_t)sprintf((char*)(buf + n), "%d", (int)pick(345));
  return n;
}

static void sweep_parse_f64_leading_zeroes(void) {
  uint8_t buf[1000];
  begin(12);
  for (int k = 0; k < 500000; k++) {
    size_t n = random_leading_zero_text(buf);
    parse_f64_opts(buf, n, 3);
    if ((k % 50000) == 49999) {
      mark();
    }
  }
  // "0_0" + N + "e-" K with N = k * 5 ** K, an exact binary fraction
  // k / 2 ** K: Eisel-Lemire gives up on these (the table's 10 ** -K is
  // truncated) and the fallback then sees the leading zero digit, so the
  // result depends on the low 64 bits of the table's row for 10 ** -K.
  uint64_t p5 = 1;
  for (int k5 = 1; k5 <= 27; k5++) {
    p5 *= 5;
    for (int j = 0; j < 20; j++) {
      uint64_t lim = 1000000000000000000ull / p5;
      // A small multiplier (a value below 1) for half of them.
      uint64_t cap = (lim > 1) ? (lim - 1) : 1;
      uint64_t mul = 1 + pick(((j < 10) && (cap > 40)) ? 40 : cap);
      int n = sprintf((char*)buf, "0_0%llue-%d", (unsigned long long)(p5 * mul), k5);
      parse_f64_opts(buf, (size_t)n, 3);
    }
  }
  mark();
  // "0_" + z zeroes + "." + 30 random digits [+ "e" exponent]: the zeroes
  // are kept as digits 0 .. z - 1, so the digits after the separator sit
  // around index 799 (the last one kept).
  for (int z = 760; z <= 805; z++) {
    for (int form = 0; form < 3; form++) {
      size_t n = 0;
      buf[n++] = '0';
      buf[n++] = '_';
      memset(buf + n, '0', (size_t)z);
      n += (size_t)z;
      buf[n++] = '.';
      for (int i = 0; i < 30; i++) {
        buf[n++] = (uint8_t)('0' + ((i % 7 == 3) ? 0 : 1 + pick(9)));
      }
      if (form == 1) {
        n += (size_t)sprintf((char*)(buf + n), "e-%d", (int)pick(330));
      } else if (form == 2) {
        n += (size_t)sprintf((char*)(buf + n), "e%d", (int)pick(330));
      }
      parse_f64_opts(buf, n, 3);
      parse_f64_opts(buf, n, 0x23);
    }
  }
  mark();
  finish("Parse_F64_Leading_Zeroes");
}

// ---------------- Rendering floats

static const uint32_t g_f64_precisions[17] = {
    0, 1, 2, 3, 6, 10, 16, 17, 20, 50, 100, 400, 1000, 4095, 4096, 5000, 0xFFFFFFFF};

static uint8_t g_render_buf[5000];

// Renders x with the options and precision into a 5000-byte destination,
// then into destinations of lengths 0, n - 1, n and n + 1 (every length up
// to n + 1 when n <= 30), mixing every byte of each; then parses the text
// back with the matching separator option.
static void render_f64(uint64_t x, uint32_t precision, uint32_t options) {
  double d = wuffs_base__ieee_754_bit_representation__from_u64_to_f64(x);
  uint8_t* dst = new_dst(5000);
  size_t n = wuffs_base__render_number_f64(wuffs_base__make_slice_u8(dst, 5000),
                                           d, precision, options);
  mix(n);
  size_t first = (options & 0x100) ? 5000 - n : 0;
  mix_bytes(dst + first, n);
  memcpy(g_render_buf, dst + first, n);
  free(dst);
  for (size_t len = 0; len <= n + 1; len++) {
    if ((n > 30) && (len != 0) && (len + 1 != n) && (len != n) && (len != n + 1)) {
      continue;
    }
    dst = new_dst(len);
    size_t m = wuffs_base__render_number_f64(wuffs_base__make_slice_u8(dst, len),
                                             d, precision, options);
    mix(m);
    mix_bytes(dst, len);
    free(dst);
  }
  parse_f64_opts(g_render_buf, n, (options & 0x1000) ? 0x10 : 0);
  g_cases++;
}

static uint64_t g_special_f64[] = {
    0x0000000000000000ull, 0x8000000000000000ull, 0x7FF0000000000000ull,
    0xFFF0000000000000ull, 0x7FF8000000000000ull, 0xFFF8000000000000ull,
    0x7FF0000000000001ull, 0x7FFFFFFFFFFFFFFFull, 0x0000000000000001ull,
    0x000FFFFFFFFFFFFFull, 0x0010000000000000ull, 0x7FEFFFFFFFFFFFFFull,
    0x3FF0000000000000ull, 0x3FB999999999999Aull, 0x3FD3333333333333ull,
    0x3FD3333333333334ull, 0x4415AF1D78B58C40ull, 0x44B52D02C7E14AF6ull,
    0x3E70000000000000ull, 0x0031FA182C40C60Dull, 0x4340000000000000ull,
    0x433FFFFFFFFFFFFFull, 0x408F400000000000ull, 0x3F50624DD2F1A9FCull,
    0x40F86A0000000000ull, 0x40F869F000000000ull, 0x412E848000000000ull,
    0x3EB0C6F7A0B5ED8Dull, 0x3EE4F8B588E368F1ull, 0xC00921FB54442D18ull,
};

static void sweep_render_f64(void) {
  begin(10);
  size_t num_special = sizeof(g_special_f64) / sizeof(g_special_f64[0]);
  // Specials: every option combination and every precision.
  for (size_t i = 0; i < num_special; i++) {
    for (uint32_t o = 0; o < 64; o++) {
      uint32_t options = ((o & 0x3) << 8) | ((o & 0x3C) << 10);
      for (int p = 0; p < 17; p++) {
        render_f64(g_special_f64[i], g_f64_precisions[p], options);
      }
    }
    mark();
  }
  // Random bit patterns and random "short" decimals: every option
  // combination, a random precision each.
  for (int k = 0; k < 6000; k++) {
    uint64_t x = rnd();
    if (k & 1) {
      // A double near a short decimal: small integer times a power of 10.
      uint8_t buf[64];
      int a = (int)pick(100000);
      int b = (int)pick(80) - 40;
      int n = sprintf((char*)buf, "%de%d", a, b);
      wuffs_base__result_f64 r = wuffs_base__parse_number_f64(
          wuffs_base__make_slice_u8(buf, (size_t)n), 0);
      x = f64_bits(r.value);
    }
    for (uint32_t o = 0; o < 64; o++) {
      uint32_t options = ((o & 0x3) << 8) | ((o & 0x3C) << 10);
      render_f64(x, g_f64_precisions[pick(17)], options);
    }
    if ((k % 500) == 499) {
      mark();
    }
  }
  // Doubles whose shortest ("just enough") rendering reaches upper_delta ==
  // 0 and then a digit pair with exactly one of hd != 9 and ud != 0 (found
  // by searching random doubles): every option combination, precision 0.
  static const uint64_t upper_delta_f64[36] = {
      0x43914B0ADDE584FDull, 0x4393AF71323E36DBull, 0x43973590A8BB2951ull,
      0x4397E9352CD508B7ull, 0x439B01D05577BBA5ull, 0x439B483EA981F0A3ull,
      0x439C02ED035C7215ull, 0x439CED49FE47BAA3ull, 0x439D95B49AC91BF7ull,
      0x439DFE3DFEB0B1F1ull, 0x439F893D95F43629ull, 0x439FE2A751D79ED1ull,
      0x43B115631053A9E3ull, 0x43BD60ACE02C3CB1ull, 0x43BE5A7B6AD6808Dull,
      0x43E793FAD98B8C3Dull, 0xC39089407AC7F3A1ull, 0xC393E63B5A32CD9Full,
      0xC394E80E223F3BAFull, 0xC394EE3079A11765ull, 0xC397B25D5D9EDDF1ull,
      0xC397CB937DDC6C8Dull, 0xC39803ED6493F65Full, 0xC39A788AA9FDDD7Dull,
      0xC39BE0AAE34D9C5Bull, 0xC39BF35BE4DAF2DFull, 0xC39C1EF270162CD1ull,
      0xC39E8A09FBCF35DBull, 0xC39E97BCBF3348D1ull, 0xC39F05E8FE16FDE1ull,
      0xC39F1D0A457061DBull, 0xC39F657A58F88CEDull, 0xC39F88CFA19F5FADull,
      0xC3B32A8CBA4C9A69ull, 0xC3B538DAAE1E10A7ull, 0xC3FBAEEBFF04A4B7ull,
  };
  for (size_t i = 0; i < 36; i++) {
    for (uint32_t o = 0; o < 64; o++) {
      uint32_t options = ((o & 0x3) << 8) | ((o & 0x3C) << 10);
      render_f64(upper_delta_f64[i], 0, options);
    }
  }
  mark();
  finish("Render_F64");
}

// ----------------

int main(void) {
  printf("   --  Base-16, base-64 and integer sweeps.\n");
  sweep_base16();
  sweep_base64();
  sweep_parse_int();
  sweep_render_int();
  printf("\n   --  Floating-point sweeps.\n");
  sweep_ieee();
  sweep_parse_f64_strings();
  sweep_parse_f64_boundaries();
  sweep_parse_f64_random();
  sweep_parse_f64_long();
  sweep_parse_f64_halfway();
  sweep_parse_f64_leading_zeroes();
  sweep_render_f64();
  return 0;
}
