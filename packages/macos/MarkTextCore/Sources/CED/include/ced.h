#pragma once
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Name of the most likely encoding, as compact_enc_det spells it. The string is static.
const char *ced_detect_encoding(const char *text, size_t length);

#ifdef __cplusplus
}
#endif
