#include <limits>

#include "mlstudio/core.h"

uint32_t mlstudio_abi_version(void) { return MLSTUDIO_ABI_VERSION; }

mlstudio_status mlstudio_check_slice(const int64_t* shape, const int64_t* starts,
                                     const int64_t* lengths, size_t rank,
                                     uint64_t* element_count) {
  if (element_count == nullptr ||
      (rank > 0 && (shape == nullptr || starts == nullptr || lengths == nullptr))) {
    return MLSTUDIO_INVALID_ARGUMENT;
  }
  uint64_t count = 1;
  for (size_t i = 0; i < rank; ++i) {
    if (shape[i] < 0 || starts[i] < 0 || lengths[i] < 0) {
      return MLSTUDIO_INVALID_ARGUMENT;
    }
    // Written as a subtraction so that start + length cannot overflow.
    if (starts[i] > shape[i] || lengths[i] > shape[i] - starts[i]) {
      return MLSTUDIO_OUT_OF_RANGE;
    }
    const auto length = static_cast<uint64_t>(lengths[i]);
    if (length != 0 && count > std::numeric_limits<uint64_t>::max() / length) {
      return MLSTUDIO_OVERFLOW;
    }
    count *= length;
  }
  *element_count = count;
  return MLSTUDIO_OK;
}
