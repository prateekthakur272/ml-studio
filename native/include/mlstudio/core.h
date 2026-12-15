/* Narrow, versioned C ABI. No C++ types or exceptions cross this boundary. */
#ifndef MLSTUDIO_CORE_H
#define MLSTUDIO_CORE_H

#include <stddef.h>
#include <stdint.h>

#if defined(_WIN32)
#if defined(MLSTUDIO_BUILDING)
#define MLSTUDIO_API __declspec(dllexport)
#else
#define MLSTUDIO_API __declspec(dllimport)
#endif
#else
#define MLSTUDIO_API __attribute__((visibility("default")))
#endif

#ifdef __cplusplus
extern "C" {
#endif

#define MLSTUDIO_ABI_VERSION 1u

typedef enum {
  MLSTUDIO_OK = 0,
  MLSTUDIO_INVALID_ARGUMENT = 1,
  MLSTUDIO_OUT_OF_RANGE = 2,
  MLSTUDIO_OVERFLOW = 3
} mlstudio_status;

MLSTUDIO_API uint32_t mlstudio_abi_version(void);

/* Validates a slice of a tensor and writes its element count.
 * shape, starts and lengths each hold `rank` values; rank 0 is a scalar.
 * On failure *element_count is left unchanged. */
MLSTUDIO_API mlstudio_status mlstudio_check_slice(const int64_t* shape,
                                                  const int64_t* starts,
                                                  const int64_t* lengths,
                                                  size_t rank,
                                                  uint64_t* element_count);

#ifdef __cplusplus
}
#endif
#endif
