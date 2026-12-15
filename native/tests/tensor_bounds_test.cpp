#include <cstdio>
#include <limits>

#include "mlstudio/core.h"

namespace {
int failures = 0;

void expect(bool condition, const char* what) {
  if (!condition) {
    std::printf("FAILED: %s\n", what);
    ++failures;
  }
}
}  // namespace

int main() {
  expect(mlstudio_abi_version() == MLSTUDIO_ABI_VERSION, "abi version");

  const int64_t shape[] = {2, 3};
  const int64_t starts[] = {1, 0};
  const int64_t lengths[] = {1, 3};
  uint64_t count = 0;
  expect(mlstudio_check_slice(shape, starts, lengths, 2, &count) == MLSTUDIO_OK && count == 3,
         "valid slice");

  const int64_t too_long[] = {2, 3};
  count = 7;
  expect(mlstudio_check_slice(shape, starts, too_long, 2, &count) == MLSTUDIO_OUT_OF_RANGE,
         "out of range");
  expect(count == 7, "output unchanged on failure");

  const int64_t negative[] = {-1, 0};
  expect(mlstudio_check_slice(shape, negative, lengths, 2, &count) == MLSTUDIO_INVALID_ARGUMENT,
         "negative start");

  expect(mlstudio_check_slice(nullptr, nullptr, nullptr, 0, &count) == MLSTUDIO_OK && count == 1,
         "scalar");

  const int64_t big = std::numeric_limits<int64_t>::max();
  const int64_t huge[] = {big, big, big};
  const int64_t zeros[] = {0, 0, 0};
  expect(mlstudio_check_slice(huge, zeros, huge, 3, &count) == MLSTUDIO_OVERFLOW, "overflow");

  const int64_t near_end[] = {big, 0, 0};
  const int64_t two[] = {2, 0, 0};
  expect(mlstudio_check_slice(huge, near_end, two, 3, &count) == MLSTUDIO_OUT_OF_RANGE,
         "start plus length near int64 max");

  return failures == 0 ? 0 : 1;
}
