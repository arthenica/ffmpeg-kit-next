#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 2 ]]; then
  echo "ERROR: Usage: $0 <repo-root> <ffmpeg-source-dir>" >&2
  exit 1
fi

BASEDIR="$1"
FFMPEG_SOURCE_DIR="$2"
PLATFORM_DIR="windows"
FFKIT_PROTOCOLS=(ffkitmem ffkitstream)
TEST_SOURCE="${BASEDIR}/tools/protocols/test/ffkit_protocol_id_test.c"
BUILD_DIR="${BASEDIR}/.tmp/ffkitprotocols/${PLATFORM_DIR}/tests"
HOST_CC="${HOST_CC:-cc}"

fail() {
  echo "ERROR: $1" >&2
  exit 1
}

check_file_exists() {
  local file="$1"

  [[ -f "${file}" ]] || fail "Expected file not found: ${file}"
}

check_contains() {
  local file="$1"
  local pattern="$2"
  local description="$3"

  check_file_exists "${file}"

  if ! grep -Fq "${pattern}" "${file}"; then
    fail "Missing ${description} in ${file}"
  fi
}

check_protocol_patch() {
  local protocol="$1"

  check_contains \
    "${FFMPEG_SOURCE_DIR}/libavformat/file.c" \
    "const URLProtocol ff_${protocol}_protocol" \
    "${protocol} URLProtocol"
  check_contains \
    "${FFMPEG_SOURCE_DIR}/libavformat/protocols.c" \
    "extern const URLProtocol ff_${protocol}_protocol;" \
    "${protocol} protocol declaration"
  check_contains \
    "${FFMPEG_SOURCE_DIR}/libavformat/hls.c" \
    "av_strstart(proto_name, \"${protocol}\", NULL)" \
    "${protocol} HLS allow-list entry"
}

echo -e "INFO: Validating custom ffmpeg-kit protocol source patches\n"

for protocol in "${FFKIT_PROTOCOLS[@]}"; do
  check_protocol_patch "${protocol}"
done

check_contains \
  "${FFMPEG_SOURCE_DIR}/libavformat/file.c" \
  "static int ffkit_parse_protocol_id" \
  "ffkit protocol id parser"

check_contains \
  "${FFMPEG_SOURCE_DIR}/libavutil/file.h" \
  "void av_set_ffkitmem_functions" \
  "ffkitmem function setter declaration"
check_contains \
  "${FFMPEG_SOURCE_DIR}/libavutil/file.c" \
  "ffkit_protocol_open_function _ffkitmem_open_function" \
  "ffkitmem callback storage"

check_contains \
  "${FFMPEG_SOURCE_DIR}/libavutil/file.h" \
  "void av_set_ffkitstream_functions" \
  "ffkitstream function setter declaration"
check_contains \
  "${FFMPEG_SOURCE_DIR}/libavutil/file.c" \
  "ffkit_protocol_open_function _ffkitstream_open_function" \
  "ffkitstream callback storage"

echo -e "INFO: Running host-only ffmpeg-kit protocol parser/runtime tests\n"

check_file_exists "${TEST_SOURCE}"
rm -rf "${BUILD_DIR}"
mkdir -p "${BUILD_DIR}"

TEST_BINARY="${BUILD_DIR}/ffkit_protocol_id_test.exe"

HOST_COMPILE_ARGS=(
  -std=c99
  -Wall
  -Wextra
  -Werror
  -I"${FFMPEG_SOURCE_DIR}"
  "${TEST_SOURCE}"
  -o "${TEST_BINARY}"
)

"${HOST_CC}" "${HOST_COMPILE_ARGS[@]}"

check_file_exists "${TEST_BINARY}"

"${TEST_BINARY}"
