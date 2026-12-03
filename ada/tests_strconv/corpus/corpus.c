// The C twin of ../strconv_corpus.adb: runs upstream Wuffs'
// wuffs_base__parse_number_f64 over parse-number-fxx-test-data files and
// prints, per file, the number of lines, of mismatches with the line's F64
// and the digest of every (status, bits) result.  See run_corpus.sh.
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

static char g_line[1000001];

int main(int argc, char** argv) {
  int bad_total = 0;
  for (int a = 1; a < argc; a++) {
    FILE* f = fopen(argv[a], "r");
    if (!f) {
      return 2;
    }
    uint64_t h = 0xCBF29CE484222325ull;
    long lines = 0, bad = 0;
    while (fgets(g_line, sizeof g_line, f)) {
      size_t n = strlen(g_line);
      while ((n > 0) && ((g_line[n - 1] == '\n') || (g_line[n - 1] == '\r'))) {
        n--;
      }
      if ((n <= 30) || (g_line[4] != ' ') || (g_line[13] != ' ') || (g_line[30] != ' ')) {
        continue;
      }
      uint64_t want = strtoull(g_line + 14, NULL, 16);
      size_t len = n - 31;
      uint8_t* s = malloc(len ? len : 1);
      memcpy(s, g_line + 31, len);
      wuffs_base__result_f64 r =
          wuffs_base__parse_number_f64(wuffs_base__make_slice_u8(s, len), 0);
      free(s);
      uint64_t bits = wuffs_base__ieee_754_bit_representation__from_f64_to_u64(r.value);
      uint64_t st = (r.status.repr == NULL)                                   ? 0
                    : (r.status.repr == wuffs_base__error__bad_argument)        ? 1
                    : (r.status.repr == wuffs_base__error__bad_argument_length_too_long) ? 3
                                                                                 : 99;
      h = (h ^ st) * 0x100000001B3ull;
      h = (h ^ bits) * 0x100000001B3ull;
      lines++;
      if ((st != 0) || (bits != want)) {
        bad++;
      }
    }
    fclose(f);
    bad_total += (int)bad;
    printf("%s %ld %ld %016" PRIX64 "\n", argv[a], lines, bad, h);
  }
  return bad_total ? 1 : 0;
}
