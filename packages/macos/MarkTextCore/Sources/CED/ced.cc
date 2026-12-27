#include "include/ced.h"
#include "compact_enc_det/compact_enc_det.h"

// The arguments match the `ced` npm binding that MarkText uses, so both apps
// give the same answer for the same file.
const char *ced_detect_encoding(const char *text, size_t length) {
  bool is_reliable;
  int bytes_consumed;
  Encoding encoding = CompactEncDet::DetectEncoding(
      text, static_cast<int>(length), nullptr, nullptr, nullptr, UNKNOWN_ENCODING,
      UNKNOWN_LANGUAGE, CompactEncDet::QUERY_CORPUS, true, &bytes_consumed, &is_reliable);
  return EncodingName(encoding);
}
