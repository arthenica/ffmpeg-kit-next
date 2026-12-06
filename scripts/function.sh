#!/bin/bash

source "${BASEDIR}"/scripts/source.sh

# Resolve patches using the same source reference as the library download.
get_library_patch_dir() {
  local LIB_NAME="$1"
  local SOURCE_REF
  SOURCE_REF=$(get_library_source "${LIB_NAME}" 2) || return 1
  local PATCH_DIR="${BASEDIR}/tools/patch/${LIB_NAME}/${SOURCE_REF}"

  if [[ -z "${SOURCE_REF}" ]] || [[ ! -d "${PATCH_DIR}" ]]; then
    echo "ERROR: No patch directory for ${LIB_NAME} source '${SOURCE_REF}': ${PATCH_DIR}" >&2
    return 1
  fi

  echo "${PATCH_DIR}"
}

#
# Confirms that a source transformation made by a scripts/<platform>/ffmpeg.sh recipe took effect.
# sed and awk exit 0 even when their pattern matches nothing, so every substitution is followed by
# this check. Both texts are fixed strings, not patterns.
#
# 1. file
# 2. text that must be present after the transformation
# 3. description of the transformation
# 4. text that must no longer be present (optional)
#
verify_ffmpeg_transformation() {
  local FILE="$1"
  local EXPECTED_TEXT="$2"
  local DESCRIPTION="$3"
  local REMOVED_TEXT="$4"

  if [[ ! -f "${FILE}" ]]; then
    echo -e "\n(*) FFmpeg source transformation \"${DESCRIPTION}\" failed: ${FILE} does not exist.\n" 1>>"${BASEDIR}"/build.log 2>&1
    return 1
  fi

  if ! grep -Fq -- "${EXPECTED_TEXT}" "${FILE}"; then
    echo -e "\n(*) FFmpeg source transformation \"${DESCRIPTION}\" failed: \"${EXPECTED_TEXT}\" is missing from ${FILE}. The FFmpeg source likely changed, so update the transformation in scripts/<platform>/ffmpeg.sh.\n" 1>>"${BASEDIR}"/build.log 2>&1
    return 1
  fi

  if [[ -n "${REMOVED_TEXT}" ]] && grep -Fq -- "${REMOVED_TEXT}" "${FILE}"; then
    echo -e "\n(*) FFmpeg source transformation \"${DESCRIPTION}\" failed: \"${REMOVED_TEXT}\" is still present in ${FILE}. The FFmpeg source likely changed, so update the transformation in scripts/<platform>/ffmpeg.sh.\n" 1>>"${BASEDIR}"/build.log 2>&1
    return 1
  fi

  echo -e "INFO: Verified FFmpeg source transformation: ${DESCRIPTION}\n" 1>>"${BASEDIR}"/build.log 2>&1
}

#
# Confirms, after FFmpeg configure, that the custom ffmpeg-kit protocols are registered. configure
# lists only the protocols declared as "extern const URLProtocol ff_<name>_protocol;" in
# libavformat/protocols.c, so a declaration it does not recognise would leave a protocol unreachable.
#
# 1..n. protocol names
#
verify_ffmpeg_kit_protocol_registration() {
  local FFKIT_PROTOCOL

  for FFKIT_PROTOCOL in "$@"; do
    verify_ffmpeg_transformation "${BASEDIR}/src/ffmpeg/libavformat/protocol_list.c" "&ff_${FFKIT_PROTOCOL}_protocol," "${FFKIT_PROTOCOL} protocol registration" || return 1
  done
}

get_arch_name() {
  case $1 in
  0) echo "arm-v7a" ;; # android
  1) echo "arm-v7a-neon" ;; # android
  2) echo "armv7" ;; # ios
  3) echo "armv7s" ;; # ios
  4) echo "arm64-v8a" ;; # android
  5) echo "arm64" ;; # ios, linux, tvos, macos, visionos
  6) echo "arm64e" ;; # ios
  7) echo "i386" ;; # ios
  8) echo "x86" ;; # android
  9) echo "x86-64" ;; # android, ios, linux, macos, tvos
  10) echo "x86-64-mac-catalyst" ;; # ios
  11) echo "arm64-mac-catalyst" ;; # ios
  12) echo "arm64-simulator" ;; # ios, tvos, visionos
  13) echo "wasm32" ;; # web
  esac
}

get_full_arch_name() {
  case $1 in
  9) echo "x86_64" ;;
  10) echo "x86_64-mac-catalyst" ;;
  *) get_arch_name "$1" ;;
  esac
}

from_arch_name() {
  case $1 in
  arm-v7a) echo 0 ;; # android
  arm-v7a-neon) echo 1 ;; # android
  armv7) echo 2 ;; # ios
  armv7s) echo 3 ;; # ios
  arm64-v8a) echo 4 ;; # android
  arm64) echo 5 ;; # ios, linux, tvos, macos, visionos
  arm64e) echo 6 ;; # ios
  i386) echo 7 ;; # ios
  x86) echo 8 ;; # android
  x86-64) echo 9 ;; # android, ios, linux, macos, tvos
  x86-64-mac-catalyst) echo 10 ;; # ios
  arm64-mac-catalyst) echo 11 ;; # ios
  arm64-simulator) echo 12 ;; # ios, visionos
  wasm32) echo 13 ;; # web
  esac
}

get_library_name() {
  case $1 in
  0) echo "fontconfig" ;;
  1) echo "freetype" ;;
  2) echo "fribidi" ;;
  3) echo "gmp" ;;
  4) echo "gnutls" ;;
  5) echo "lame" ;;
  6) echo "libass" ;;
  7) echo "libiconv" ;;
  8) echo "libtheora" ;;
  9) echo "libvorbis" ;;
  10) echo "libvpx" ;;
  11) echo "libwebp" ;;
  12) echo "libxml2" ;;
  13) echo "opencore-amr" ;;
  14) echo "shine" ;;
  15) echo "speex" ;;
  16) echo "dav1d" ;;
  17) echo "kvazaar" ;;
  18) echo "x264" ;;
  19) echo "xvidcore" ;;
  20) echo "x265" ;;
  21) echo "libvidstab" ;;
  22) echo "rubberband" ;;
  23) echo "libilbc" ;;
  24) echo "opus" ;;
  25) echo "snappy" ;;
  26) echo "soxr" ;;
  27) echo "libaom" ;;
  28) echo "chromaprint" ;;
  29) echo "twolame" ;;
  30) echo "sdl" ;;
  31) echo "tesseract" ;;
  32) echo "openh264" ;;
  33) echo "vo-amrwbenc" ;;
  34) echo "zimg" ;;
  35) echo "openssl" ;;
  36) echo "srt" ;;
  37) echo "giflib" ;;
  38) echo "jpeg" ;;
  39) echo "libogg" ;;
  40) echo "libpng" ;;
  41) echo "libuuid" ;;
  42) echo "nettle" ;;
  43) echo "tiff" ;;
  44) echo "expat" ;;
  45) echo "libsndfile" ;;
  46) echo "leptonica" ;;
  47) echo "libsamplerate" ;;
  48) echo "harfbuzz" ;;
  49) echo "cpu-features" ;;
  50)
    if [[ ${FFMPEG_KIT_BUILD_TYPE} == "android" ]]; then
      echo "android-zlib"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "ios" ]]; then
      echo "ios-zlib"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "linux" ]]; then
      echo "linux-zlib"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "macos" ]]; then
      echo "macos-zlib"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "tvos" ]]; then
      echo "tvos-zlib"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "visionos" ]]; then
      echo "visionos-zlib"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "web" ]]; then
      echo "web-zlib"
    fi
    ;;
  51) echo "linux-alsa" ;;
  52) echo "android-media-codec" ;;
  53)
    if [[ ${FFMPEG_KIT_BUILD_TYPE} == "ios" ]]; then
      echo "ios-audiotoolbox"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "macos" ]]; then
      echo "macos-audiotoolbox"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "tvos" ]]; then
      echo "tvos-audiotoolbox"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "visionos" ]]; then
      echo "visionos-audiotoolbox"
    fi
    ;;
  54)
    if [[ ${FFMPEG_KIT_BUILD_TYPE} == "ios" ]]; then
      echo "ios-bzip2"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "macos" ]]; then
      echo "macos-bzip2"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "tvos" ]]; then
      echo "tvos-bzip2"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "visionos" ]]; then
      echo "visionos-bzip2"
    fi
    ;;
  55)
    if [[ ${FFMPEG_KIT_BUILD_TYPE} == "ios" ]]; then
      echo "ios-videotoolbox"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "macos" ]]; then
      echo "macos-videotoolbox"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "tvos" ]]; then
      echo "tvos-videotoolbox"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "visionos" ]]; then
      echo "visionos-videotoolbox"
    fi
    ;;
  56)
    if [[ ${FFMPEG_KIT_BUILD_TYPE} == "ios" ]]; then
      echo "ios-avfoundation"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "macos" ]]; then
      echo "macos-avfoundation"
    fi
    ;;
  57)
    if [[ ${FFMPEG_KIT_BUILD_TYPE} == "ios" ]]; then
      echo "ios-libiconv"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "macos" ]]; then
      echo "macos-libiconv"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "tvos" ]]; then
      echo "tvos-libiconv"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "visionos" ]]; then
      echo "visionos-libiconv"
    fi
    ;;
  58)
    if [[ ${FFMPEG_KIT_BUILD_TYPE} == "ios" ]]; then
      echo "ios-libuuid"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "macos" ]]; then
      echo "macos-libuuid"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "tvos" ]]; then
      echo "tvos-libuuid"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "visionos" ]]; then
      echo "visionos-libuuid"
    fi
    ;;
  59)
    if [[ ${FFMPEG_KIT_BUILD_TYPE} == "macos" ]]; then
      echo "macos-coreimage"
    fi
    ;;
  60)
    if [[ ${FFMPEG_KIT_BUILD_TYPE} == "macos" ]]; then
      echo "macos-opencl"
    fi
    ;;
  62) echo "linux-fontconfig" ;;
  63) echo "linux-freetype" ;;
  64) echo "linux-fribidi" ;;
  65) echo "linux-gmp" ;;
  66) echo "linux-gnutls" ;;
  67) echo "linux-lame" ;;
  68) echo "linux-libass" ;;
  69) echo "linux-libiconv" ;;
  70) echo "linux-libtheora" ;;
  71) echo "linux-libvorbis" ;;
  72) echo "linux-libvpx" ;;
  73) echo "linux-libwebp" ;;
  74) echo "linux-libxml2" ;;
  75) echo "linux-opencore-amr" ;;
  76) echo "linux-shine" ;;
  77) echo "linux-speex" ;;
  78) echo "linux-opencl" ;;
  79) echo "linux-xvidcore" ;;
  80) echo "linux-x265" ;;
  81) echo "linux-libvidstab" ;;
  82) echo "linux-rubberband" ;;
  83) echo "linux-v4l2" ;;
  84) echo "linux-opus" ;;
  85) echo "linux-snappy" ;;
  86) echo "linux-soxr" ;;
  87) echo "linux-twolame" ;;
  89) echo "linux-tesseract" ;;
  90) echo "linux-vaapi" ;;
  91) echo "linux-vo-amrwbenc" ;;
  92) echo "linux-harfbuzz" ;;
  93) echo "vvenc" ;;
  94) echo "libsvtav1" ;;
  95) echo "libjxl" ;;
  96) echo "liblc3" ;;
  97) echo "web-libiconv" ;;
  98) echo "zlib" ;;
  99) echo "vulkan-headers" ;;
  100) echo "shaderc" ;;
  101) echo "libplacebo" ;;
  102) echo "moltenvk" ;;
  103) echo "windows-d3d11va" ;;
  104) echo "windows-d3d12va" ;;
  105) echo "windows-mediafoundation" ;;
  106)
    case ${FFMPEG_KIT_BUILD_TYPE} in
    ios | macos | tvos | visionos) echo "${FFMPEG_KIT_BUILD_TYPE}-metal" ;;
    esac
    ;;
  esac
}

from_library_name() {
  case $1 in
  fontconfig) echo 0 ;;
  freetype) echo 1 ;;
  fribidi) echo 2 ;;
  gmp) echo 3 ;;
  gnutls) echo 4 ;;
  lame) echo 5 ;;
  libass) echo 6 ;;
  libiconv) echo 7 ;;
  libtheora) echo 8 ;;
  libvorbis) echo 9 ;;
  libvpx) echo 10 ;;
  libwebp) echo 11 ;;
  libxml2) echo 12 ;;
  opencore-amr) echo 13 ;;
  shine) echo 14 ;;
  speex) echo 15 ;;
  dav1d) echo 16 ;;
  kvazaar) echo 17 ;;
  x264) echo 18 ;;
  xvidcore) echo 19 ;;
  x265) echo 20 ;;
  libvidstab) echo 21 ;;
  rubberband) echo 22 ;;
  libilbc) echo 23 ;;
  opus) echo 24 ;;
  snappy) echo 25 ;;
  soxr) echo 26 ;;
  libaom) echo 27 ;;
  chromaprint) echo 28 ;;
  twolame) echo 29 ;;
  sdl) echo 30 ;;
  tesseract) echo 31 ;;
  openh264) echo 32 ;;
  vo-amrwbenc) echo 33 ;;
  zimg) echo 34 ;;
  openssl) echo 35 ;;
  srt) echo 36 ;;
  giflib) echo 37 ;;
  jpeg) echo 38 ;;
  libogg) echo 39 ;;
  libpng) echo 40 ;;
  libuuid) echo 41 ;;
  nettle) echo 42 ;;
  tiff) echo 43 ;;
  expat) echo 44 ;;
  libsndfile) echo 45 ;;
  leptonica) echo 46 ;;
  libsamplerate) echo 47 ;;
  harfbuzz) echo 48 ;;
  cpu-features) echo 49 ;;
  android-zlib | ios-zlib | linux-zlib | macos-zlib | tvos-zlib | visionos-zlib | web-zlib) echo 50 ;;
  linux-alsa) echo 51 ;;
  android-media-codec) echo 52 ;;
  ios-audiotoolbox | macos-audiotoolbox | tvos-audiotoolbox | visionos-audiotoolbox) echo 53 ;;
  ios-bzip2 | macos-bzip2 | tvos-bzip2 | visionos-bzip2) echo 54 ;;
  ios-videotoolbox | macos-videotoolbox | tvos-videotoolbox | visionos-videotoolbox) echo 55 ;;
  ios-avfoundation | macos-avfoundation) echo 56 ;;
  ios-libiconv | macos-libiconv | tvos-libiconv | visionos-libiconv) echo 57 ;;
  ios-libuuid | macos-libuuid | tvos-libuuid | visionos-libuuid) echo 58 ;;
  macos-coreimage) echo 59 ;;
  macos-opencl) echo 60 ;;
  linux-fontconfig) echo 62 ;;
  linux-freetype) echo 63 ;;
  linux-fribidi) echo 64 ;;
  linux-gmp) echo 65 ;;
  linux-gnutls) echo 66 ;;
  linux-lame) echo 67 ;;
  linux-libass) echo 68 ;;
  linux-libiconv) echo 69 ;;
  linux-libtheora) echo 70 ;;
  linux-libvorbis) echo 71 ;;
  linux-libvpx) echo 72 ;;
  linux-libwebp) echo 73 ;;
  linux-libxml2) echo 74 ;;
  linux-opencore-amr) echo 75 ;;
  linux-shine) echo 76 ;;
  linux-speex) echo 77 ;;
  linux-opencl) echo 78 ;;
  linux-xvidcore) echo 79 ;;
  linux-x265) echo 80 ;;
  linux-libvidstab) echo 81 ;;
  linux-rubberband) echo 82 ;;
  linux-v4l2) echo 83 ;;
  linux-opus) echo 84 ;;
  linux-snappy) echo 85 ;;
  linux-soxr) echo 86 ;;
  linux-twolame) echo 87 ;;
  linux-tesseract) echo 89 ;;
  linux-vaapi) echo 90 ;;
  linux-vo-amrwbenc) echo 91 ;;
  linux-harfbuzz) echo 92 ;;
  vvenc) echo 93 ;;
  libsvtav1) echo 94 ;;
  libjxl) echo 95 ;;
  liblc3) echo 96 ;;
  web-iconv) echo 97 ;;
  zlib) echo 98 ;;
  vulkan-headers) echo 99 ;;
  shaderc) echo 100 ;;
  libplacebo) echo 101 ;;
  moltenvk) echo 102 ;;
  windows-d3d11va) echo 103 ;;
  windows-d3d12va) echo 104 ;;
  windows-mediafoundation) echo 105 ;;
  ios-metal | macos-metal | tvos-metal | visionos-metal) echo 106 ;;
  esac
}

get_common_library_indexes() {
  for library in {0..49}; do
    echo "${library}"
  done
  if [[ ${FFMPEG_KIT_BUILD_TYPE} == "windows" ]]; then
    echo "${LIBRARY_ZLIB}"
  fi
  echo "${LIBRARY_VVENC}"
  echo "${LIBRARY_LIBSVTAV1}"
  echo "${LIBRARY_LIBJXL}"
  echo "${LIBRARY_LIBLC3}"
  echo "${LIBRARY_VULKAN_HEADERS}"
  echo "${LIBRARY_SHADERC}"
  echo "${LIBRARY_LIBPLACEBO}"
  echo "${LIBRARY_MOLTENVK}"
}

#
# 1. <library name>
#
is_library_supported_on_platform() {
  local library_index=$(from_library_name "$1")
  case ${library_index} in
  # ALL
  16 | 17 | 18 | 23 | 27 | 28 | 30 | 32 | 34 | 35 | 36 | 93 | 94 | 95 | 96)
    echo "0"
    ;;

  # PLATFORM zlib
  50)
    if [[ ${FFMPEG_KIT_BUILD_TYPE} == "android" ]] && [[ $1 == "android-zlib" ]]; then
      echo "0"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "ios" ]] && [[ $1 == "ios-zlib" ]]; then
      echo "0"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "linux" ]] && [[ $1 == "linux-zlib" ]]; then
      echo "0"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "macos" ]] && [[ $1 == "macos-zlib" ]]; then
      echo "0"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "tvos" ]] && [[ $1 == "tvos-zlib" ]]; then
      echo "0"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "visionos" ]] && [[ $1 == "visionos-zlib" ]]; then
      echo "0"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "web" ]] && [[ $1 == "web-zlib" ]]; then
      echo "0"
    else
      echo "1"
    fi
    ;;

  # ALL EXCEPT LINUX
  0 | 1 | 2 | 3 | 4 | 5 | 6 | 8 | 9 | 10 | 11 | 12 | 13 | 14 | 15 | 19 | 20 | 21 | 22 | 24 | 25 | 26 | 29 | 31 | 33 | 37 | 38 | 39 | 40 | 42 | 43 | 44 | 45 | 46 | 47 | 48)
    if [[ ${FFMPEG_KIT_BUILD_TYPE} == "linux" ]]; then
      echo "1"
    else
      echo "0"
    fi
    ;;

  # ANDROID OR WINDOWS
  7)
    if [[ ${FFMPEG_KIT_BUILD_TYPE} == "android" ]] || [[ ${FFMPEG_KIT_BUILD_TYPE} == "windows" ]]; then
      echo "0"
    else
      echo "1"
    fi
    ;;

  # ANDROID
  41 | 49 | 52)
    if [[ ${FFMPEG_KIT_BUILD_TYPE} == "android" ]]; then
      echo "0"
    else
      echo "1"
    fi
    ;;

  # ONLY LINUX
  51)
    if [[ ${FFMPEG_KIT_BUILD_TYPE} == "linux" ]]; then
      echo "0"
    else
      echo "1"
    fi
    ;;

  # ONLY IOS, MACOS AND VISIONOS
  56)
    if [[ ${FFMPEG_KIT_BUILD_TYPE} == "ios" ]] && [[ $1 == "ios-avfoundation" ]]; then
      echo "0"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "macos" ]] && [[ $1 == "macos-avfoundation" ]]; then
      echo "0"
    else
      echo "1"
    fi
    ;;

  # IOS, MACOS, TVOS AND VISIONOS
  53 | 54 | 55 | 57 | 58 | 106)
    if [[ ${FFMPEG_KIT_BUILD_TYPE} == "ios" ]] || [[ ${FFMPEG_KIT_BUILD_TYPE} == "tvos" ]] || [[ ${FFMPEG_KIT_BUILD_TYPE} == "macos" ]] || [[ ${FFMPEG_KIT_BUILD_TYPE} == "visionos" ]]; then
      echo "0"
    else
      echo "1"
    fi
    ;;

  # ONLY MACOS
  59 | 60)
    if [[ ${FFMPEG_KIT_BUILD_TYPE} == "macos" ]]; then
      echo "0"
    else
      echo "1"
    fi
    ;;

  # ONLY LINUX
  62 | 63 | 64 | 65 | 66 | 67 | 68 | 69 | 70 | 71 | 72 | 73 | 74 | 75 | 76 | 77 | 78 | 79 | 80 | 81 | 82 | 83 | 84 | 85 | 86 | 87 | 89 | 90 | 91 | 92)
    if [[ ${FFMPEG_KIT_BUILD_TYPE} == "linux" ]]; then
      echo "0"
    else
      echo "1"
    fi
    ;;

  # ONLY WEB
  97)
    if [[ ${FFMPEG_KIT_BUILD_TYPE} == "web" ]]; then
      echo "0"
    else
      echo "1"
    fi
    ;;

  # ONLY WINDOWS
  98)
    if [[ ${FFMPEG_KIT_BUILD_TYPE} == "windows" ]]; then
      echo "0"
    else
      echo "1"
    fi
    ;;

  # ALL EXCEPT WEB
  99 | 100 | 101)
    if [[ ${FFMPEG_KIT_BUILD_TYPE} == "web" ]]; then
      echo "1"
    else
      echo "0"
    fi
    ;;

  # ONLY IOS, MACOS, TVOS AND VISIONOS
  102)
    if [[ ${FFMPEG_KIT_BUILD_TYPE} == "ios" ]] || [[ ${FFMPEG_KIT_BUILD_TYPE} == "macos" ]] || [[ ${FFMPEG_KIT_BUILD_TYPE} == "tvos" ]] || [[ ${FFMPEG_KIT_BUILD_TYPE} == "visionos" ]]; then
      echo "0"
    else
      echo "1"
    fi
    ;;

  # ONLY WINDOWS
  103 | 104 | 105)
    if [[ ${FFMPEG_KIT_BUILD_TYPE} == "windows" ]]; then
      echo "0"
    else
      echo "1"
    fi
    ;;
  *)
    echo "1"
    ;;
  esac
}

#
# 1. <arch name>
#
is_arch_supported_on_platform() {
  local arch_index=$(from_arch_name "$1")
  case ${arch_index} in
  $ARCH_X86_64)
    echo 1
    ;;

    # ANDROID
  $ARCH_ARM_V7A | $ARCH_ARM_V7A_NEON | $ARCH_ARM64_V8A | $ARCH_X86)
    if [[ ${FFMPEG_KIT_BUILD_TYPE} == "android" ]]; then
      echo 1
    else
      echo 0
    fi
    ;;

    # IOS
  $ARCH_ARMV7 | $ARCH_ARMV7S | $ARCH_ARM64E | $ARCH_I386 | $ARCH_X86_64_MAC_CATALYST | $ARCH_ARM64_MAC_CATALYST)
    if [[ ${FFMPEG_KIT_BUILD_TYPE} == "ios" ]]; then
      echo 1
    else
      echo 0
    fi
    ;;

    # IOS, TVOS OR VISIONOS
  $ARCH_ARM64_SIMULATOR)
    if [[ ${FFMPEG_KIT_BUILD_TYPE} == "ios" ]] || [[ ${FFMPEG_KIT_BUILD_TYPE} == "tvos" ]] || [[ ${FFMPEG_KIT_BUILD_TYPE} == "visionos" ]]; then
      echo 1
    else
      echo 0
    fi
    ;;

    # IOS, LINUX, MACOS, TVOS, VISIONOS OR WINDOWS
  $ARCH_ARM64)
    if [[ ${FFMPEG_KIT_BUILD_TYPE} == "ios" ]] || [[ ${FFMPEG_KIT_BUILD_TYPE} == "linux" ]] || [[ ${FFMPEG_KIT_BUILD_TYPE} == "macos" ]] || [[ ${FFMPEG_KIT_BUILD_TYPE} == "tvos" ]] || [[ ${FFMPEG_KIT_BUILD_TYPE} == "visionos" ]] || [[ ${FFMPEG_KIT_BUILD_TYPE} == "windows" ]]; then
      echo 1
    else
      echo 0
    fi
    ;;

    # WEB
  $ARCH_WASM32)
    if [[ ${FFMPEG_KIT_BUILD_TYPE} == "web" ]]; then
      echo 1
    else
      echo 0
    fi
    ;;
  *)
    echo 0
    ;;
  esac
}

get_package_config_file_name() {
  case $1 in
  1) echo "freetype2" ;;
  5) echo "libmp3lame" ;;
  8) echo "theora" ;;
  9) echo "vorbis" ;;
  10) echo "vpx" ;;
  12) echo "libxml-2.0" ;;
  13) echo "opencore-amrnb" ;;
  21) echo "vidstab" ;;
  27) echo "aom" ;;
  28) echo "libchromaprint" ;;
  30) echo "sdl3" ;;
  38) echo "libjpeg" ;;
  39) echo "ogg" ;;
  43) echo "libtiff-4" ;;
  45) echo "sndfile" ;;
  46) echo "lept" ;;
  47) echo "samplerate" ;;
  58) echo "uuid" ;;
  93) echo "libvvenc" ;;
  94) echo "SvtAv1Enc" ;;
  95) echo "libjxl" ;;
  96) echo "lc3" ;;
  99) echo "vulkan" ;;
  100) echo "shaderc" ;;
  101) echo "libplacebo" ;;
  102) echo "vulkan" ;;
  *) echo "$(get_library_name "$1")" ;;
  esac
}

get_package_name_cflag() {
  echo "-DFFMPEG_KIT_PACKAGE_NAME=${FFMPEG_KIT_PACKAGE_NAME}"
}

get_meson_target_host_family() {
  case ${FFMPEG_KIT_BUILD_TYPE} in
  android)
    echo "android"
    ;;
  linux)
    echo "linux"
    ;;
  windows)
    echo "windows"
    ;;
  *)
    echo "darwin"
    ;;
  esac
}

get_meson_target_cpu_family() {
  case ${ARCH} in
  arm64*)
    echo "aarch64"
    ;;
  arm*)
    echo "arm"
    ;;
  x86-64*)
    echo "x86_64"
    ;;
  x86*)
    echo "x86"
    ;;
  *)
    echo "${ARCH}"
    ;;
  esac
}

get_target() {
  case ${ARCH} in
  *-mac-catalyst)
    echo "$(get_target_cpu)-apple-ios$(get_min_sdk_version)-macabi"
    ;;
  armv7 | armv7s | arm64e)
    echo "$(get_target_cpu)-apple-ios$(get_min_sdk_version)"
    ;;
  i386)
    echo "$(get_target_cpu)-apple-ios$(get_min_sdk_version)-simulator"
    ;;
  arm64)
    if [[ ${FFMPEG_KIT_BUILD_TYPE} == "ios" ]]; then
      echo "$(get_target_cpu)-apple-ios$(get_min_sdk_version)"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "macos" ]]; then
      echo "$(get_target_cpu)-apple-macos$(get_min_sdk_version)"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "tvos" ]]; then
      echo "$(get_target_cpu)-apple-tvos$(get_min_sdk_version)"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "visionos" ]]; then
      echo "$(get_target_cpu)-apple-xros$(get_min_sdk_version)"
    fi
    ;;
  arm64-simulator)
    if [[ ${FFMPEG_KIT_BUILD_TYPE} == "ios" ]]; then
      echo "$(get_target_cpu)-apple-ios$(get_min_sdk_version)-simulator"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "tvos" ]]; then
      echo "$(get_target_cpu)-apple-tvos$(get_min_sdk_version)-simulator"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "visionos" ]]; then
      echo "$(get_target_cpu)-apple-xros$(get_min_sdk_version)-simulator"
    fi
    ;;
  x86-64)
    if [[ ${FFMPEG_KIT_BUILD_TYPE} == "android" ]]; then
      echo "x86_64-linux-android"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "ios" ]]; then
      echo "$(get_target_cpu)-apple-ios$(get_min_sdk_version)-simulator"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "linux" ]]; then
      echo "$(get_target_cpu)-linux-gnu"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "macos" ]]; then
      echo "$(get_target_cpu)-apple-darwin$(get_min_sdk_version)"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "tvos" ]]; then
      echo "$(get_target_cpu)-apple-tvos$(get_min_sdk_version)-simulator"
    fi
    ;;
  *)
    get_host
    ;;
  esac
}

get_host() {
  case ${ARCH} in
  arm-v7a | arm-v7a-neon)
    echo "arm-linux-androideabi"
    ;;
  armv7 | armv7s | arm64e | i386 | *-mac-catalyst)
    echo "$(get_target_cpu)-ios-darwin"
    ;;
  arm64-simulator)
    if [[ ${FFMPEG_KIT_BUILD_TYPE} == "ios" ]]; then
      echo "$(get_target_cpu)-ios-darwin"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "tvos" ]]; then
      echo "$(get_target_cpu)-tvos-darwin"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "visionos" ]]; then
      echo "$(get_target_cpu)-xros-darwin"
    fi
    ;;
  arm64-v8a)
    echo "aarch64-linux-android"
    ;;
  arm64)
    if [[ ${FFMPEG_KIT_BUILD_TYPE} == "ios" ]]; then
      echo "$(get_target_cpu)-ios-darwin"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "linux" ]]; then
      echo "$(get_target_cpu)-linux-gnu"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "macos" ]]; then
      echo "$(get_target_cpu)-apple-darwin"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "tvos" ]]; then
      echo "$(get_target_cpu)-tvos-darwin"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "visionos" ]]; then
      echo "$(get_target_cpu)-xros-darwin"
    fi
    ;;
  x86)
    echo "i686-linux-android"
    ;;
  x86-64)
    if [[ ${FFMPEG_KIT_BUILD_TYPE} == "android" ]]; then
      echo "x86_64-linux-android"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "ios" ]]; then
      echo "$(get_target_cpu)-ios-darwin"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "linux" ]]; then
      echo "$(get_target_cpu)-linux-gnu"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "macos" ]]; then
      echo "$(get_target_cpu)-apple-darwin"
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "tvos" ]]; then
      echo "$(get_target_cpu)-tvos-darwin"
    fi
    ;;
  esac
}

# SETS HOST_CC, THE C COMPILER FOR TOOLS THAT RUN ON THE BUILD MACHINE, LIKE
# FFmpeg's HOST PROGRAMS. A HOST_CC SET BY THE USER ALWAYS WINS.
#
# THE DEFAULT MUST BE THE SAME FOR EVERY CALL IN A RUN. ONCE EXPORTED, IT CANNOT
# BE TOLD APART FROM A HOST_CC SET BY THE USER, SO LATER CALLS KEEP IT.
#
# 1. default compiler
set_host_cc() {
  export HOST_CC="${HOST_CC:-$1}"

  if [[ -z ${HOST_CC} ]]; then
    echo -e "\n(*) No C compiler found for the build machine. Install clang or set HOST_CC\n" 1>&2
    exit 1
  fi
}

#
# 1. key
# 2. value
#
generate_custom_library_environment_variables() {
  CUSTOM_KEY=$(echo "CUSTOM_$1" | sed "s/\-/\_/g" | tr '[a-z]' '[A-Z]')
  CUSTOM_VALUE="$2"

  export "${CUSTOM_KEY}"="${CUSTOM_VALUE}"

  echo -e "INFO: Custom library env variable generated: ${CUSTOM_KEY}=${CUSTOM_VALUE}\n" 1>>"${BASEDIR}"/build.log 2>&1
}

set_custom_library_option() {
  local CUSTOM_LIBRARY_OPTION_KEY="$1"
  local CUSTOM_LIBRARY_OPTION_VALUE="$2"

  echo -e "INFO: Custom library options detected: ${CUSTOM_LIBRARY_OPTION_KEY} ${CUSTOM_LIBRARY_OPTION_VALUE}\n" 1>>"${BASEDIR}"/build.log 2>&1

  generate_custom_library_environment_variables "${CUSTOM_LIBRARY_OPTION_KEY}" "${CUSTOM_LIBRARY_OPTION_VALUE}"
}

skip_library() {
  SKIP_VARIABLE=$(echo "SKIP_$1" | sed "s/\-/\_/g")

  export "${SKIP_VARIABLE}"=1
}

no_output_redirection() {
  export NO_OUTPUT_REDIRECTION=1
}

no_workspace_cleanup_library() {
  NO_WORKSPACE_CLEANUP_VARIABLE=$(echo "NO_WORKSPACE_CLEANUP_$1" | sed "s/\-/\_/g")

  export "${NO_WORKSPACE_CLEANUP_VARIABLE}"=1
}

no_link_time_optimization() {
  export NO_LINK_TIME_OPTIMIZATION=1
}

get_help_command() {
  if [[ -n ${FFMPEG_KIT_HELP_COMMAND:-} ]]; then
    echo "${FFMPEG_KIT_HELP_COMMAND}"
  else
    echo "$0"
  fi
}

print_deprecated_option() {
  echo -e "\n(*) Deprecated option \"$1\". Use \"$2\" instead.\n"
  echo -e "WARNING: Deprecated option \"$1\". Use \"$2\" instead.\n" 1>>"${BASEDIR}"/build.log 2>&1
}

enable_debug() {
  export FFMPEG_KIT_DEBUG="-g"

  BUILD_TYPE_ID+="debug "
}

optimize_for_speed() {
  export FFMPEG_KIT_OPTIMIZED_FOR_SPEED="1"
}

print_unknown_option() {
  local COMMAND
  COMMAND=$(get_help_command)

  echo -e "\n(*) Unknown option \"$1\".\n\nSee ${COMMAND} --help for available options.\n"
  exit 1
}

print_unknown_library() {
  local COMMAND
  COMMAND=$(get_help_command)

  echo -e "\n(*) Unknown library \"$1\".\n\nSee ${COMMAND} --help for available libraries.\n"
  exit 1
}

print_unknown_virtual_library() {
  echo -e "\n(*) Unknown virtual library \"$1\".\n\nThis is a bug and must be reported to project developers.\n"
  exit 1
}

print_unknown_arch() {
  local COMMAND
  COMMAND=$(get_help_command)

  echo -e "\n(*) Unknown architecture \"$1\".\n\nSee ${COMMAND} --help for available architectures.\n"
  exit 1
}

print_unknown_arch_variant() {
  local COMMAND
  COMMAND=$(get_help_command)

  echo -e "\n(*) Unknown architecture variant \"$1\".\n\nSee ${COMMAND} --help for available architecture variants.\n"
  exit 1
}

display_version() {
  COMMAND=$(get_help_command | sed -e 's/\.\///g')

  echo -e "\
$COMMAND v$(get_ffmpeg_kit_version)
Copyright (c) 2018-2022 Taner Sener\n\
License LGPLv3.0: GNU LGPL version 3 or later\n\
<https://www.gnu.org/licenses/lgpl-3.0.en.html>\n\
This is free software: you can redistribute it and/or modify it under the terms of the \
GNU Lesser General Public License as published by the Free Software Foundation, \
either version 3 of the License, or (at your option) any later version."
}

get_ffmpeg_libavcodec_version() {
  local MAJOR=$(grep -Eo ' LIBAVCODEC_VERSION_MAJOR .*' "${BASEDIR}"/src/ffmpeg/libavcodec/version_major.h | sed -e 's|LIBAVCODEC_VERSION_MAJOR||g;s| ||g')
  local MINOR=$(grep -Eo ' LIBAVCODEC_VERSION_MINOR .*' "${BASEDIR}"/src/ffmpeg/libavcodec/version.h | sed -e 's|LIBAVCODEC_VERSION_MINOR||g;s| ||g')
  local MICRO=$(grep -Eo ' LIBAVCODEC_VERSION_MICRO .*' "${BASEDIR}"/src/ffmpeg/libavcodec/version.h | sed -e 's|LIBAVCODEC_VERSION_MICRO||g;s| ||g')

  echo "${MAJOR}.${MINOR}.${MICRO}"
}

get_ffmpeg_libavcodec_major_version() {
  local MAJOR=$(grep -Eo ' LIBAVCODEC_VERSION_MAJOR .*' "${BASEDIR}"/src/ffmpeg/libavcodec/version_major.h | sed -e 's|LIBAVCODEC_VERSION_MAJOR||g;s| ||g')

  echo "${MAJOR}"
}

get_ffmpeg_libavdevice_version() {
  local MAJOR=$(grep -Eo ' LIBAVDEVICE_VERSION_MAJOR .*' "${BASEDIR}"/src/ffmpeg/libavdevice/version_major.h | sed -e 's|LIBAVDEVICE_VERSION_MAJOR||g;s| ||g')
  local MINOR=$(grep -Eo ' LIBAVDEVICE_VERSION_MINOR .*' "${BASEDIR}"/src/ffmpeg/libavdevice/version.h | sed -e 's|LIBAVDEVICE_VERSION_MINOR||g;s| ||g')
  local MICRO=$(grep -Eo ' LIBAVDEVICE_VERSION_MICRO .*' "${BASEDIR}"/src/ffmpeg/libavdevice/version.h | sed -e 's|LIBAVDEVICE_VERSION_MICRO||g;s| ||g')

  echo "${MAJOR}.${MINOR}.${MICRO}"
}

get_ffmpeg_libavdevice_major_version() {
  local MAJOR=$(grep -Eo ' LIBAVDEVICE_VERSION_MAJOR .*' "${BASEDIR}"/src/ffmpeg/libavdevice/version_major.h | sed -e 's|LIBAVDEVICE_VERSION_MAJOR||g;s| ||g')

  echo "${MAJOR}"
}

get_ffmpeg_libavfilter_version() {
  local MAJOR=$(grep -Eo ' LIBAVFILTER_VERSION_MAJOR .*' "${BASEDIR}"/src/ffmpeg/libavfilter/version_major.h | sed -e 's|LIBAVFILTER_VERSION_MAJOR||g;s| ||g')
  local MINOR=$(grep -Eo ' LIBAVFILTER_VERSION_MINOR .*' "${BASEDIR}"/src/ffmpeg/libavfilter/version.h | sed -e 's|LIBAVFILTER_VERSION_MINOR||g;s| ||g')
  local MICRO=$(grep -Eo ' LIBAVFILTER_VERSION_MICRO .*' "${BASEDIR}"/src/ffmpeg/libavfilter/version.h | sed -e 's|LIBAVFILTER_VERSION_MICRO||g;s| ||g')

  echo "${MAJOR}.${MINOR}.${MICRO}"
}

get_ffmpeg_libavfilter_major_version() {
  local MAJOR=$(grep -Eo ' LIBAVFILTER_VERSION_MAJOR .*' "${BASEDIR}"/src/ffmpeg/libavfilter/version_major.h | sed -e 's|LIBAVFILTER_VERSION_MAJOR||g;s| ||g')

  echo "${MAJOR}"
}

get_ffmpeg_libavformat_version() {
  local MAJOR=$(grep -Eo ' LIBAVFORMAT_VERSION_MAJOR .*' "${BASEDIR}"/src/ffmpeg/libavformat/version_major.h | sed -e 's|LIBAVFORMAT_VERSION_MAJOR||g;s| ||g')
  local MINOR=$(grep -Eo ' LIBAVFORMAT_VERSION_MINOR .*' "${BASEDIR}"/src/ffmpeg/libavformat/version.h | sed -e 's|LIBAVFORMAT_VERSION_MINOR||g;s| ||g')
  local MICRO=$(grep -Eo ' LIBAVFORMAT_VERSION_MICRO .*' "${BASEDIR}"/src/ffmpeg/libavformat/version.h | sed -e 's|LIBAVFORMAT_VERSION_MICRO||g;s| ||g')

  echo "${MAJOR}.${MINOR}.${MICRO}"
}

get_ffmpeg_libavformat_major_version() {
  local MAJOR=$(grep -Eo ' LIBAVFORMAT_VERSION_MAJOR .*' "${BASEDIR}"/src/ffmpeg/libavformat/version_major.h | sed -e 's|LIBAVFORMAT_VERSION_MAJOR||g;s| ||g')

  echo "${MAJOR}"
}

get_ffmpeg_libavutil_version() {
  local MAJOR=$(grep -Eo ' LIBAVUTIL_VERSION_MAJOR .*' "${BASEDIR}"/src/ffmpeg/libavutil/version.h | sed -e 's|LIBAVUTIL_VERSION_MAJOR||g;s| ||g')
  local MINOR=$(grep -Eo ' LIBAVUTIL_VERSION_MINOR .*' "${BASEDIR}"/src/ffmpeg/libavutil/version.h | sed -e 's|LIBAVUTIL_VERSION_MINOR||g;s| ||g')
  local MICRO=$(grep -Eo ' LIBAVUTIL_VERSION_MICRO .*' "${BASEDIR}"/src/ffmpeg/libavutil/version.h | sed -e 's|LIBAVUTIL_VERSION_MICRO||g;s| ||g')

  echo "${MAJOR}.${MINOR}.${MICRO}"
}

get_ffmpeg_libavutil_major_version() {
  local MAJOR=$(grep -Eo ' LIBAVUTIL_VERSION_MAJOR .*' "${BASEDIR}"/src/ffmpeg/libavutil/version_major.h | sed -e 's|LIBAVUTIL_VERSION_MAJOR||g;s| ||g')

  echo "${MAJOR}"
}

get_ffmpeg_libswresample_version() {
  local MAJOR=$(grep -Eo ' LIBSWRESAMPLE_VERSION_MAJOR .*' "${BASEDIR}"/src/ffmpeg/libswresample/version_major.h | sed -e 's|LIBSWRESAMPLE_VERSION_MAJOR||g;s| ||g')
  local MINOR=$(grep -Eo ' LIBSWRESAMPLE_VERSION_MINOR .*' "${BASEDIR}"/src/ffmpeg/libswresample/version.h | sed -e 's|LIBSWRESAMPLE_VERSION_MINOR||g;s| ||g')
  local MICRO=$(grep -Eo ' LIBSWRESAMPLE_VERSION_MICRO .*' "${BASEDIR}"/src/ffmpeg/libswresample/version.h | sed -e 's|LIBSWRESAMPLE_VERSION_MICRO||g;s| ||g')

  echo "${MAJOR}.${MINOR}.${MICRO}"
}

get_ffmpeg_libswresample_major_version() {
  local MAJOR=$(grep -Eo ' LIBSWRESAMPLE_VERSION_MAJOR .*' "${BASEDIR}"/src/ffmpeg/libswresample/version_major.h | sed -e 's|LIBSWRESAMPLE_VERSION_MAJOR||g;s| ||g')

  echo "${MAJOR}"
}

get_ffmpeg_libswscale_version() {
  local MAJOR=$(grep -Eo ' LIBSWSCALE_VERSION_MAJOR .*' "${BASEDIR}"/src/ffmpeg/libswscale/version_major.h | sed -e 's|LIBSWSCALE_VERSION_MAJOR||g;s| ||g')
  local MINOR=$(grep -Eo ' LIBSWSCALE_VERSION_MINOR .*' "${BASEDIR}"/src/ffmpeg/libswscale/version.h | sed -e 's|LIBSWSCALE_VERSION_MINOR||g;s| ||g')
  local MICRO=$(grep -Eo ' LIBSWSCALE_VERSION_MICRO .*' "${BASEDIR}"/src/ffmpeg/libswscale/version.h | sed -e 's|LIBSWSCALE_VERSION_MICRO||g;s| ||g')

  echo "${MAJOR}.${MINOR}.${MICRO}"
}

get_ffmpeg_libswscale_major_version() {
  local MAJOR=$(grep -Eo ' LIBSWSCALE_VERSION_MAJOR .*' "${BASEDIR}"/src/ffmpeg/libswscale/version_major.h | sed -e 's|LIBSWSCALE_VERSION_MAJOR||g;s| ||g')

  echo "${MAJOR}"
}

#
# 1. LIBRARY NAME
#
get_ffmpeg_library_version() {
  case $1 in
    libavcodec)
      echo "$(get_ffmpeg_libavcodec_version)"
    ;;
    libavdevice)
      echo "$(get_ffmpeg_libavdevice_version)"
    ;;
    libavfilter)
      echo "$(get_ffmpeg_libavfilter_version)"
    ;;
    libavformat)
      echo "$(get_ffmpeg_libavformat_version)"
    ;;
    libavutil)
      echo "$(get_ffmpeg_libavutil_version)"
    ;;
    libswresample)
      echo "$(get_ffmpeg_libswresample_version)"
    ;;
    libswscale)
      echo "$(get_ffmpeg_libswscale_version)"
    ;;
  esac
}

#
# 1. LIBRARY NAME
#
get_ffmpeg_library_major_version() {
  case $1 in
    libavcodec)
      echo "$(get_ffmpeg_libavcodec_major_version)"
    ;;
    libavdevice)
      echo "$(get_ffmpeg_libavdevice_major_version)"
    ;;
    libavfilter)
      echo "$(get_ffmpeg_libavfilter_major_version)"
    ;;
    libavformat)
      echo "$(get_ffmpeg_libavformat_major_version)"
    ;;
    libavutil)
      echo "$(get_ffmpeg_libavutil_major_version)"
    ;;
    libswresample)
      echo "$(get_ffmpeg_libswresample_major_version)"
    ;;
    libswscale)
      echo "$(get_ffmpeg_libswscale_major_version)"
    ;;
  esac
}

display_help_options() {
  echo -e "Options:"
  echo -e "  -h, --help\t\t\tdisplay this help and exit"
  echo -e "  -v, --version\t\t\tdisplay version information and exit"
  echo -e "  -d, --debug\t\t\tbuild with debug information"
  echo -e "  -s, --speed\t\t\toptimize for speed instead of size"
  echo -e "  -f, --force\t\t\tignore warnings"
  for option in "$@"; do
    if [ -n "${option}" ]; then
      echo -e "${option}"
    fi
  done
  echo -e ""
}

display_help_licensing() {
  echo -e "Licensing options:"
  echo -e "  --enable-gpl\t\t\tallow building GPL libraries, created libs will be licensed under the GPLv3.0 [no]\n"
}

display_help_common_libraries() {
  echo -e "  --enable-lib-chromaprint\tbuild with chromaprint [no]"
  echo -e "  --enable-lib-dav1d\t\tbuild with dav1d [no]"
  echo -e "  --enable-lib-fontconfig\tbuild with fontconfig [no]"
  echo -e "  --enable-lib-freetype\t\tbuild with freetype [no]"
  echo -e "  --enable-lib-fribidi\t\tbuild with fribidi [no]"
  echo -e "  --enable-lib-gmp\t\tbuild with gmp [no]"
  echo -e "  --enable-lib-gnutls\t\tbuild with gnutls [no]"
  echo -e "  --enable-lib-harfbuzz\t\tbuild with harfbuzz [no]"
  echo -e "  --enable-lib-kvazaar\t\tbuild with kvazaar [no]"
  echo -e "  --enable-lib-lame\t\tbuild with lame [no]"
  echo -e "  --enable-lib-libaom\t\tbuild with libaom [no]"
  echo -e "  --enable-lib-libass\t\tbuild with libass [no]"
  echo -e "  --enable-lib-libjxl\t\tbuild with libjxl [no]"
  echo -e "  --enable-lib-liblc3\t\tbuild with liblc3 [no]"
  case ${FFMPEG_KIT_BUILD_TYPE} in
  web) ;;
  *)
    echo -e "  --enable-lib-libplacebo\tbuild with libplacebo [no]"
    ;;
  esac
  echo -e "  --enable-lib-libsvtav1\tbuild with libsvtav1 [no]"

  case ${FFMPEG_KIT_BUILD_TYPE} in
  android | windows)
    echo -e "  --enable-lib-libiconv\t\tbuild with libiconv [no]"
    ;;
  esac

  echo -e "  --enable-lib-libilbc\t\tbuild with libilbc [no]"
  echo -e "  --enable-lib-libtheora\tbuild with libtheora [no]"
  echo -e "  --enable-lib-libvorbis\tbuild with libvorbis [no]"
  echo -e "  --enable-lib-libvpx\t\tbuild with libvpx [no]"
  echo -e "  --enable-lib-libwebp\t\tbuild with libwebp [no]"
  echo -e "  --enable-lib-libxml2\t\tbuild with libxml2 [no]"
  case ${FFMPEG_KIT_BUILD_TYPE} in
  ios | macos | tvos | visionos)
    echo -e "  --enable-lib-moltenvk\t\tbuild with moltenvk [no]"
    ;;
  esac
  echo -e "  --enable-lib-opencore-amr\tbuild with opencore-amr [no]"
  echo -e "  --enable-lib-openh264\t\tbuild with openh264 [no]"
  echo -e "  --enable-lib-openssl\t\tbuild with openssl [no]"
  echo -e "  --enable-lib-opus\t\tbuild with opus [no]"
  echo -e "  --enable-lib-sdl\t\tbuild with sdl [no]"
  echo -e "  --enable-lib-shine\t\tbuild with shine [no]"
  echo -e "  --enable-lib-snappy\t\tbuild with snappy [no]"
  echo -e "  --enable-lib-soxr\t\tbuild with soxr [no]"
  echo -e "  --enable-lib-speex\t\tbuild with speex [no]"
  echo -e "  --enable-lib-srt\t\tbuild with srt [no]"
  echo -e "  --enable-lib-tesseract\tbuild with tesseract [no]"
  echo -e "  --enable-lib-twolame\t\tbuild with twolame [no]"
  echo -e "  --enable-lib-vo-amrwbenc\tbuild with vo-amrwbenc [no]"
  case ${FFMPEG_KIT_BUILD_TYPE} in
  web) ;;
  *)
    echo -e "  --enable-lib-vulkan-headers\tbuild with vulkan-headers [no]"
    ;;
  esac
  echo -e "  --enable-lib-vvenc\t\tbuild with vvenc [no]"

  case ${FFMPEG_KIT_BUILD_TYPE} in
  windows)
    echo -e "  --enable-lib-zimg\t\tbuild with zimg [no]"
    echo -e "  --enable-lib-zlib\t\tbuild with zlib [no]\n"
    ;;
  *)
    echo -e "  --enable-lib-zimg\t\tbuild with zimg [no]\n"
    ;;
  esac
}

display_help_gpl_libraries() {
  echo -e "GPL libraries:"
  echo -e "  --enable-lib-libvidstab\tbuild with libvidstab [no]"
  echo -e "  --enable-lib-rubberband\tbuild with rubber band [no]"
  echo -e "  --enable-lib-x264\t\tbuild with x264 [no]"
  echo -e "  --enable-lib-x265\t\tbuild with x265 [no]"
  echo -e "  --enable-lib-xvidcore\t\tbuild with xvidcore [no]\n"
}

display_help_custom_libraries() {
  echo -e "Custom libraries:"
  echo -e "  --enable-lib-custom-[n]-name=value\t\t\tname of the custom library []"
  echo -e "  --enable-lib-custom-[n]-repo=value\t\t\tgit repository of the source code []"
  echo -e "  --enable-lib-custom-[n]-repo-commit=value\t\tgit commit to download the source code from []"
  echo -e "  --enable-lib-custom-[n]-repo-tag=value\t\tgit tag to download the source code from []"
  echo -e "  --enable-lib-custom-[n]-package-config-file-name=value\tpackage config file installed by the build script []"
  echo -e "  --enable-lib-custom-[n]-ffmpeg-enable-flag=value\tlibrary name used in ffmpeg configure script to enable the library []"
  echo -e "  --enable-lib-custom-[n]-license-file=value\t\tlicence file path relative to the library source folder []"
  if [ ${FFMPEG_KIT_BUILD_TYPE} == "android" ]; then
    echo -e "  --enable-lib-custom-[n]-uses-cpp\t\t\tflag to specify that the library uses libc++ []\n"
  else
    echo ""
  fi
}

display_help_advanced_options() {
  echo -e "Advanced options:"
  echo -e "  --disable-lib-LIBRARY\t\tdisable LIBRARY without disabling its dependencies [no]"
  echo -e "  --disable-lib-with-deps-LIBRARY\tdisable LIBRARY and its dependencies [no]"
  echo -e "  --reconf-lib-LIBRARY\t\trun autoreconf before building LIBRARY [no]"
  echo -e "  --redownload-lib-LIBRARY\tdownload LIBRARY even if it is detected as already downloaded [no]"
  echo -e "  --rebuild-lib-LIBRARY\t\tbuild LIBRARY even if it is detected as already built [no]"
  echo -e "  --lib-version-LIBRARY=n\toverride default LIBRARY version []"
  if [ -n "$1" ]; then
    echo -e "$1"
  fi
  if [ -n "$2" ]; then
    echo -e "$2"
  fi
  echo -e ""
}

#
# 1. <library name>
#
reconf_library() {
  local RECONF_VARIABLE=$(echo "RECONF_$1" | sed "s/\-/\_/g")
  local library_supported=0

  for library in $(get_common_library_indexes); do
    library_name=$(get_library_name ${library})
    local library_supported_on_platform=$(is_library_supported_on_platform "${library_name}")

    if [[ $1 != "ffmpeg" ]] && [[ ${library_name} == "$1" ]] && [[ ${library_supported_on_platform} -eq 0 ]]; then
      export ${RECONF_VARIABLE}=1
      RECONF_LIBRARIES+=($1)
      library_supported=1
    fi
  done

  if [[ ${library_supported} -ne 1 ]]; then
    export ${RECONF_VARIABLE}=1
    RECONF_LIBRARIES+=($1)
    echo -e "INFO: --reconf flag detected for custom library $1.\n" 1>>"${BASEDIR}"/build.log 2>&1
  else
    echo -e "INFO: --reconf flag detected for library $1.\n" 1>>"${BASEDIR}"/build.log 2>&1
  fi
}

#
# 1. <library name>
#
rebuild_library() {
  local REBUILD_VARIABLE=$(echo "REBUILD_$1" | sed "s/\-/\_/g")
  local library_supported=0

  for library in $(get_common_library_indexes); do
    library_name=$(get_library_name ${library})
    local library_supported_on_platform=$(is_library_supported_on_platform "${library_name}")

    if [[ $1 != "ffmpeg" ]] && [[ ${library_name} == "$1" ]] && [[ ${library_supported_on_platform} -eq 0 ]]; then
      export ${REBUILD_VARIABLE}=1
      REBUILD_LIBRARIES+=($1)
      library_supported=1
    fi
  done

  if [[ ${library_supported} -ne 1 ]]; then
    export ${REBUILD_VARIABLE}=1
    REBUILD_LIBRARIES+=($1)
    echo -e "INFO: --rebuild flag detected for custom library $1.\n" 1>>"${BASEDIR}"/build.log 2>&1
  else
    echo -e "INFO: --rebuild flag detected for library $1.\n" 1>>"${BASEDIR}"/build.log 2>&1
  fi
}

#
# 1. <library name>
#
redownload_library() {
  local REDOWNLOAD_VARIABLE=$(echo "REDOWNLOAD_$1" | sed "s/\-/\_/g")
  local library_supported=0

  for library in $(get_common_library_indexes); do
    library_name=$(get_library_name ${library})
    local library_supported_on_platform=$(is_library_supported_on_platform "${library_name}")

    if [[ ${library_name} == "$1" ]] && [[ ${library_supported_on_platform} -eq 0 ]]; then
      export ${REDOWNLOAD_VARIABLE}=1
      REDOWNLOAD_LIBRARIES+=($1)
      library_supported=1
    fi
  done

  if [[ "ffmpeg" == $1 ]]; then
    export ${REDOWNLOAD_VARIABLE}=1
    REDOWNLOAD_LIBRARIES+=($1)
    library_supported=1
  fi

  if [[ ${library_supported} -ne 1 ]]; then
    export ${REDOWNLOAD_VARIABLE}=1
    REDOWNLOAD_LIBRARIES+=($1)
    echo -e "INFO: --redownload flag detected for custom library $1.\n" 1>>"${BASEDIR}"/build.log 2>&1
  else
    echo -e "INFO: --redownload flag detected for library $1.\n" 1>>"${BASEDIR}"/build.log 2>&1
  fi
}

set_library_version() {
  local CUSTOM_VERSION_KEY="$1"
  local CUSTOM_VERSION_VALUE="$2"

  echo -e "INFO: Custom version detected: ${CUSTOM_VERSION_KEY} ${CUSTOM_VERSION_VALUE}\n" 1>>"${BASEDIR}"/build.log 2>&1

  generate_custom_version_environment_variables "${CUSTOM_VERSION_KEY}" "${CUSTOM_VERSION_VALUE}"
}

process_common_build_option() {
  case $1 in
  --skip=*)
    skip_library "${1#--skip=}"
    ;;
  --enable-lib-all)
    ENABLE_ALL_LIBRARIES="1"
    ;;
  --enable-gpl)
    export GPL_ENABLED="yes"
    ;;
  --enable-lib-custom-*)
    local CUSTOM_LIBRARY_OPTION_KEY="library-${1#--enable-lib-custom-}"
    CUSTOM_LIBRARY_OPTION_KEY="${CUSTOM_LIBRARY_OPTION_KEY%%=*}"
    set_custom_library_option "${CUSTOM_LIBRARY_OPTION_KEY}" "${1##*=}"
    ;;
  --enable-lib-*)
    enable_library "${1#--enable-lib-}"
    ;;
  --disable-lib-with-deps-*)
    disabled_libraries_with_deps+=("${1#--disable-lib-with-deps-}")
    ;;
  --disable-lib-*)
    disabled_libraries+=("${1#--disable-lib-}")
    ;;
  --disable-arch-*)
    disable_arch "${1#--disable-arch-}"
    ;;
  --arch=*)
    enable_architectures "${1#--arch=}"
    ;;
  --reconf-lib-*)
    reconf_library "${1#--reconf-lib-}"
    ;;
  --rebuild-lib-*)
    rebuild_library "${1#--rebuild-lib-}"
    ;;
  --redownload-lib-*)
    redownload_library "${1#--redownload-lib-}"
    ;;
  --lib-version-*)
    local CUSTOM_VERSION_KEY="${1#--lib-version-}"
    CUSTOM_VERSION_KEY="${CUSTOM_VERSION_KEY%%=*}"
    set_library_version "${CUSTOM_VERSION_KEY}" "${1##*=}"
    ;;

  # Deprecated aliases. Keep these cases isolated so removal is a small edit.
  --skip-*)
    local SKIP_LIBRARY="${1#--skip-}"
    print_deprecated_option "$1" "--skip=${SKIP_LIBRARY}"
    skip_library "${SKIP_LIBRARY}"
    ;;
  --full)
    print_deprecated_option "$1" "--enable-lib-all"
    ENABLE_ALL_LIBRARIES="1"
    ;;
  --enable-custom-library-*)
    local CUSTOM_LIBRARY_OPTION_KEY="${1#--enable-custom-}"
    CUSTOM_LIBRARY_OPTION_KEY="${CUSTOM_LIBRARY_OPTION_KEY%%=*}"
    print_deprecated_option "$1" "--enable-lib-custom-${CUSTOM_LIBRARY_OPTION_KEY#library-}"
    set_custom_library_option "${CUSTOM_LIBRARY_OPTION_KEY}" "${1##*=}"
    ;;
  --enable-*)
    local ENABLED_LIBRARY="${1#--enable-}"
    print_deprecated_option "$1" "--enable-lib-${ENABLED_LIBRARY}"
    enable_library "${ENABLED_LIBRARY}"
    ;;
  --disable-*)
    local DISABLED_ARCH="${1#--disable-}"
    print_deprecated_option "$1" "--disable-arch-${DISABLED_ARCH}"
    disable_arch "${DISABLED_ARCH}"
    ;;
  --reconf-*)
    local CONF_LIBRARY="${1#--reconf-}"
    print_deprecated_option "$1" "--reconf-lib-${CONF_LIBRARY}"
    reconf_library "${CONF_LIBRARY}"
    ;;
  --rebuild-*)
    local BUILD_LIBRARY="${1#--rebuild-}"
    print_deprecated_option "$1" "--rebuild-lib-${BUILD_LIBRARY}"
    rebuild_library "${BUILD_LIBRARY}"
    ;;
  --redownload-*)
    local DOWNLOAD_LIBRARY="${1#--redownload-}"
    print_deprecated_option "$1" "--redownload-lib-${DOWNLOAD_LIBRARY}"
    redownload_library "${DOWNLOAD_LIBRARY}"
    ;;
  --version-*)
    local CUSTOM_VERSION_KEY="${1#--version-}"
    CUSTOM_VERSION_KEY="${CUSTOM_VERSION_KEY%%=*}"
    print_deprecated_option "$1" "--lib-version-${CUSTOM_VERSION_KEY}=${1##*=}"
    set_library_version "${CUSTOM_VERSION_KEY}" "${1##*=}"
    ;;
  *)
    return 1
    ;;
  esac

  return 0
}

#
# 1. library name
# 2. ignore unknown libraries
#
enable_library() {
  if [ -n "$1" ]; then
    local library_supported_on_platform=$(is_library_supported_on_platform "$1")
    if [[ $library_supported_on_platform == 0 ]]; then
      set_library "$1" 1
    elif [[ $2 -ne 1 ]]; then
      print_unknown_library "$1"
    fi
  fi
}

disable_library() {
  if [ -n "$1" ]; then
    local library_supported_on_platform=$(is_library_supported_on_platform "$1")
    local library_index=$(from_library_name "$1")

    if [[ $library_supported_on_platform == 0 ]] && [[ -n ${library_index} ]]; then
      ENABLED_LIBRARIES[$library_index]=0
    else
      print_unknown_library "$1"
    fi
  fi
}

enable_all_libraries() {
  for library in {0..106}; do
    if [[ ${GPL_ENABLED} == "yes" ]] || [[ $(is_gpl_licensed "${library}") -eq 1 ]]; then
      enable_library "$(get_library_name "${library}")" 1
    fi
  done
}

#
# 1. library name
# 2. enable/disable
#
set_library() {
  local library_supported_on_platform=$(is_library_supported_on_platform "$1")
  if [[ $library_supported_on_platform -ne 0 ]]; then
    return
  fi

  case $1 in
  android-zlib | ios-zlib | linux-zlib | macos-zlib | tvos-zlib | visionos-zlib | web-zlib)
    ENABLED_LIBRARIES[LIBRARY_SYSTEM_ZLIB]=$2
    ;;
  linux-alsa)
    ENABLED_LIBRARIES[LIBRARY_LINUX_ALSA]=$2
    ;;
  android-media-codec)
    ENABLED_LIBRARIES[LIBRARY_ANDROID_MEDIA_CODEC]=$2
    ;;
  ios-audiotoolbox | macos-audiotoolbox | tvos-audiotoolbox | visionos-audiotoolbox)
    ENABLED_LIBRARIES[LIBRARY_APPLE_AUDIOTOOLBOX]=$2
    ;;
  ios-bzip2 | macos-bzip2 | tvos-bzip2 | visionos-bzip2)
    ENABLED_LIBRARIES[LIBRARY_APPLE_BZIP2]=$2
    ;;
  ios-videotoolbox | macos-videotoolbox | tvos-videotoolbox | visionos-videotoolbox)
    ENABLED_LIBRARIES[LIBRARY_APPLE_VIDEOTOOLBOX]=$2
    ;;
  ios-metal | macos-metal | tvos-metal | visionos-metal)
    ENABLED_LIBRARIES[LIBRARY_APPLE_METAL]=$2
    ;;
  ios-avfoundation | macos-avfoundation)
    ENABLED_LIBRARIES[LIBRARY_APPLE_AVFOUNDATION]=$2
    ;;
  ios-libiconv | macos-libiconv | tvos-libiconv | visionos-libiconv)
    ENABLED_LIBRARIES[LIBRARY_APPLE_LIBICONV]=$2
    ;;
  ios-libuuid | macos-libuuid | tvos-libuuid | visionos-libuuid)
    ENABLED_LIBRARIES[LIBRARY_APPLE_LIBUUID]=$2
    ;;
  macos-coreimage)
    ENABLED_LIBRARIES[LIBRARY_APPLE_COREIMAGE]=$2
    ;;
  macos-opencl)
    ENABLED_LIBRARIES[LIBRARY_APPLE_OPENCL]=$2
    ;;
  chromaprint)
    ENABLED_LIBRARIES[LIBRARY_CHROMAPRINT]=$2
    ;;
  cpu-features)
    # CPU-FEATURES IS ALWAYS ENABLED
    ENABLED_LIBRARIES[LIBRARY_CPU_FEATURES]=1
    ;;
  dav1d)
    ENABLED_LIBRARIES[LIBRARY_DAV1D]=$2
    ;;
  fontconfig)
    ENABLED_LIBRARIES[LIBRARY_FONTCONFIG]=$2
    ENABLED_LIBRARIES[LIBRARY_EXPAT]=$2
    set_virtual_library "libiconv" $2
    set_virtual_library "libuuid" $2
    set_library "freetype" $2
    ;;
  freetype)
    ENABLED_LIBRARIES[LIBRARY_FREETYPE]=$2
    set_virtual_library "zlib" $2
    set_library "libpng" $2
    set_library "libjxl" $2
    ;;
  fribidi)
    ENABLED_LIBRARIES[LIBRARY_FRIBIDI]=$2
    ;;
  gmp)
    ENABLED_LIBRARIES[LIBRARY_GMP]=$2
    ;;
  gnutls)
    ENABLED_LIBRARIES[LIBRARY_GNUTLS]=$2
    set_virtual_library "zlib" $2
    set_library "nettle" $2
    set_library "gmp" $2
    set_virtual_library "libiconv" $2
    ;;
  harfbuzz)
    ENABLED_LIBRARIES[LIBRARY_HARFBUZZ]=$2
    set_library "freetype" $2
    ;;
  kvazaar)
    ENABLED_LIBRARIES[LIBRARY_KVAZAAR]=$2
    ;;
  lame)
    ENABLED_LIBRARIES[LIBRARY_LAME]=$2
    set_virtual_library "libiconv" $2
    ;;
  libaom)
    ENABLED_LIBRARIES[LIBRARY_LIBAOM]=$2
    ;;
  libass)
    ENABLED_LIBRARIES[LIBRARY_LIBASS]=$2
    ENABLED_LIBRARIES[LIBRARY_EXPAT]=$2
    set_virtual_library "libuuid" $2
    set_library "freetype" $2
    set_library "fribidi" $2
    set_library "fontconfig" $2
    set_library "harfbuzz" $2
    set_virtual_library "libiconv" $2
    ;;
  libiconv)
    ENABLED_LIBRARIES[LIBRARY_LIBICONV]=$2
    ;;
  web-iconv)
    ENABLED_LIBRARIES[LIBRARY_WEB_LIBICONV]=$2
    ;;
  libilbc)
    ENABLED_LIBRARIES[LIBRARY_LIBILBC]=$2
    ;;
  libjxl)
    ENABLED_LIBRARIES[LIBRARY_LIBJXL]=$2
    ;;
  liblc3)
    ENABLED_LIBRARIES[LIBRARY_LIBLC3]=$2
    ;;
  libplacebo)
    ENABLED_LIBRARIES[LIBRARY_LIBPLACEBO]=$2
    set_library "vulkan-headers" $2
    set_library "shaderc" $2
    set_library "moltenvk" $2
    ;;
  libpng)
    ENABLED_LIBRARIES[LIBRARY_LIBPNG]=$2
    set_virtual_library "zlib" $2
    ;;
  libsvtav1)
    ENABLED_LIBRARIES[LIBRARY_LIBSVTAV1]=$2
    ;;
  moltenvk)
    ENABLED_LIBRARIES[LIBRARY_MOLTENVK]=$2
    set_library "vulkan-headers" $2
    ;;
  shaderc)
    ENABLED_LIBRARIES[LIBRARY_SHADERC]=$2
    ;;
  vulkan-headers)
    ENABLED_LIBRARIES[LIBRARY_VULKAN_HEADERS]=$2
    ;;
  windows-d3d11va)
    ENABLED_LIBRARIES[LIBRARY_WINDOWS_D3D11VA]=$2
    ;;
  windows-d3d12va)
    ENABLED_LIBRARIES[LIBRARY_WINDOWS_D3D12VA]=$2
    ;;
  windows-mediafoundation)
    ENABLED_LIBRARIES[LIBRARY_WINDOWS_MEDIAFOUNDATION]=$2
    set_library "windows-d3d11va" $2
    ;;
  libtheora)
    ENABLED_LIBRARIES[LIBRARY_LIBTHEORA]=$2
    ENABLED_LIBRARIES[LIBRARY_LIBOGG]=$2
    set_library "libvorbis" $2
    ;;
  libuuid)
    ENABLED_LIBRARIES[LIBRARY_LIBUUID]=$2
    ;;
  libvidstab)
    ENABLED_LIBRARIES[LIBRARY_LIBVIDSTAB]=$2
    ;;
  libvorbis)
    ENABLED_LIBRARIES[LIBRARY_LIBVORBIS]=$2
    ENABLED_LIBRARIES[LIBRARY_LIBOGG]=$2
    ;;
  libvpx)
    ENABLED_LIBRARIES[LIBRARY_LIBVPX]=$2
    ;;
  libwebp)
    ENABLED_LIBRARIES[LIBRARY_LIBWEBP]=$2
    ENABLED_LIBRARIES[LIBRARY_GIFLIB]=$2
    ENABLED_LIBRARIES[LIBRARY_JPEG]=$2
    set_library "tiff" $2
    set_library "libpng" $2
    ;;
  libxml2)
    ENABLED_LIBRARIES[LIBRARY_LIBXML2]=$2
    set_virtual_library "libiconv" $2
    set_virtual_library "zlib" $2
    ;;
  opencore-amr)
    ENABLED_LIBRARIES[LIBRARY_OPENCOREAMR]=$2
    ;;
  openh264)
    ENABLED_LIBRARIES[LIBRARY_OPENH264]=$2
    ;;
  openssl)
    ENABLED_LIBRARIES[LIBRARY_OPENSSL]=$2
    set_virtual_library "zlib" $2
    ;;
  opus)
    ENABLED_LIBRARIES[LIBRARY_OPUS]=$2
    ;;
  rubberband)
    ENABLED_LIBRARIES[LIBRARY_RUBBERBAND]=$2
    ENABLED_LIBRARIES[LIBRARY_SNDFILE]=$2
    ENABLED_LIBRARIES[LIBRARY_LIBSAMPLERATE]=$2
    ;;
  sdl)
    ENABLED_LIBRARIES[LIBRARY_SDL]=$2
    ;;
  shine)
    ENABLED_LIBRARIES[LIBRARY_SHINE]=$2
    ;;
  snappy)
    ENABLED_LIBRARIES[LIBRARY_SNAPPY]=$2
    set_virtual_library "zlib" $2
    ;;
  soxr)
    ENABLED_LIBRARIES[LIBRARY_SOXR]=$2
    ;;
  speex)
    ENABLED_LIBRARIES[LIBRARY_SPEEX]=$2
    ;;
  srt)
    ENABLED_LIBRARIES[LIBRARY_SRT]=$2
    set_library "openssl" $2
    ;;
  tesseract)
    ENABLED_LIBRARIES[LIBRARY_TESSERACT]=$2
    ENABLED_LIBRARIES[LIBRARY_LEPTONICA]=$2
    ENABLED_LIBRARIES[LIBRARY_LIBWEBP]=$2
    ENABLED_LIBRARIES[LIBRARY_GIFLIB]=$2
    ENABLED_LIBRARIES[LIBRARY_JPEG]=$2
    set_virtual_library "zlib" $2
    set_library "tiff" $2
    set_library "libpng" $2
    ;;
  twolame)
    ENABLED_LIBRARIES[LIBRARY_TWOLAME]=$2
    ENABLED_LIBRARIES[LIBRARY_SNDFILE]=$2
    ;;
  vo-amrwbenc)
    ENABLED_LIBRARIES[LIBRARY_VO_AMRWBENC]=$2
    ;;
  vvenc)
    ENABLED_LIBRARIES[LIBRARY_VVENC]=$2
    ;;
  x264)
    ENABLED_LIBRARIES[LIBRARY_X264]=$2
    ;;
  x265)
    ENABLED_LIBRARIES[LIBRARY_X265]=$2
    ;;
  xvidcore)
    ENABLED_LIBRARIES[LIBRARY_XVIDCORE]=$2
    ;;
  zimg)
    ENABLED_LIBRARIES[LIBRARY_ZIMG]=$2
    ;;
  expat | giflib | jpeg | leptonica | libogg)
    # THESE LIBRARIES ARE NOT ENABLED DIRECTLY
    ;;
  libsamplerate)
    if [[ ${FFMPEG_KIT_BUILD_TYPE} == "web" ]]; then
      ENABLED_LIBRARIES[LIBRARY_LIBSAMPLERATE]=$2
    fi
    ;;
  libsndfile)
    if [[ ${FFMPEG_KIT_BUILD_TYPE} == "web" ]]; then
      ENABLED_LIBRARIES[LIBRARY_SNDFILE]=$2
    fi
    ;;
  nettle)
    ENABLED_LIBRARIES[LIBRARY_NETTLE]=$2
    set_library "gmp" $2
    ;;
  tiff)
    ENABLED_LIBRARIES[LIBRARY_TIFF]=$2
    ENABLED_LIBRARIES[LIBRARY_JPEG]=$2
    set_virtual_library "zlib" $2
    ;;
  zlib)
    ENABLED_LIBRARIES[LIBRARY_ZLIB]=$2
    ;;
  linux-fontconfig)
    ENABLED_LIBRARIES[LIBRARY_LINUX_FONTCONFIG]=$2
    set_library "linux-libiconv" $2
    set_library "linux-freetype" $2
    ;;
  linux-freetype)
    ENABLED_LIBRARIES[LIBRARY_LINUX_FREETYPE]=$2
    set_virtual_library "zlib" $2
    ;;
  linux-fribidi)
    ENABLED_LIBRARIES[LIBRARY_LINUX_FRIBIDI]=$2
    ;;
  linux-gmp)
    ENABLED_LIBRARIES[LIBRARY_LINUX_GMP]=$2
    ;;
  linux-gnutls)
    ENABLED_LIBRARIES[LIBRARY_LINUX_GNUTLS]=$2
    set_virtual_library "zlib" $2
    set_library "linux-gmp" $2
    set_library "linux-libiconv" $2
    ;;
  linux-lame)
    ENABLED_LIBRARIES[LIBRARY_LINUX_LAME]=$2
    set_library "linux-libiconv" $2
    ;;
  linux-libass)
    ENABLED_LIBRARIES[LIBRARY_LINUX_LIBASS]=$2
    set_library "linux-freetype" $2
    set_library "linux-fribidi" $2
    set_library "linux-fontconfig" $2
    set_library "linux-harfbuzz" $2
    set_library "linux-libiconv" $2
    ;;
  linux-harfbuzz)
    ENABLED_LIBRARIES[LIBRARY_LINUX_HARFBUZZ]=$2
    set_library "linux-freetype" $2
    ;;
  linux-libiconv)
    ENABLED_LIBRARIES[LIBRARY_LINUX_LIBICONV]=$2
    ;;
  linux-libtheora)
    ENABLED_LIBRARIES[LIBRARY_LINUX_LIBTHEORA]=$2
    set_library "linux-libvorbis" $2
    ;;
  linux-libvidstab)
    ENABLED_LIBRARIES[LIBRARY_LINUX_LIBVIDSTAB]=$2
    ;;
  linux-libvorbis)
    ENABLED_LIBRARIES[LIBRARY_LINUX_LIBVORBIS]=$2
    ;;
  linux-libvpx)
    ENABLED_LIBRARIES[LIBRARY_LINUX_LIBVPX]=$2
    ;;
  linux-libwebp)
    ENABLED_LIBRARIES[LIBRARY_LINUX_LIBWEBP]=$2
    set_virtual_library "zlib" $2
    ;;
  linux-libxml2)
    ENABLED_LIBRARIES[LIBRARY_LINUX_LIBXML2]=$2
    set_library "linux-libiconv" $2
    ;;
  linux-vaapi)
    ENABLED_LIBRARIES[LIBRARY_LINUX_VAAPI]=$2
    ;;
  linux-opencl)
    ENABLED_LIBRARIES[LIBRARY_LINUX_OPENCL]=$2
    ;;
  linux-opencore-amr)
    ENABLED_LIBRARIES[LIBRARY_LINUX_OPENCOREAMR]=$2
    ;;
  linux-opus)
    ENABLED_LIBRARIES[LIBRARY_LINUX_OPUS]=$2
    ;;
  linux-rubberband)
    ENABLED_LIBRARIES[LIBRARY_LINUX_RUBBERBAND]=$2
    ;;
  linux-shine)
    ENABLED_LIBRARIES[LIBRARY_LINUX_SHINE]=$2
    ;;
  linux-snappy)
    ENABLED_LIBRARIES[LIBRARY_LINUX_SNAPPY]=$2
    set_virtual_library "zlib" $2
    ;;
  linux-soxr)
    ENABLED_LIBRARIES[LIBRARY_LINUX_SOXR]=$2
    ;;
  linux-speex)
    ENABLED_LIBRARIES[LIBRARY_LINUX_SPEEX]=$2
    ;;
  linux-tesseract)
    ENABLED_LIBRARIES[LIBRARY_LINUX_TESSERACT]=$2
    ENABLED_LIBRARIES[LIBRARY_LINUX_LIBWEBP]=$2
    set_virtual_library "zlib" $2
    ;;
  linux-twolame)
    ENABLED_LIBRARIES[LIBRARY_LINUX_TWOLAME]=$2
    ;;
  linux-v4l2)
    ENABLED_LIBRARIES[LIBRARY_LINUX_V4L2]=$2
    ;;
  linux-vo-amrwbenc)
    ENABLED_LIBRARIES[LIBRARY_LINUX_VO_AMRWBENC]=$2
    ;;
  linux-x265)
    ENABLED_LIBRARIES[LIBRARY_LINUX_X265]=$2
    ;;
  linux-xvidcore)
    ENABLED_LIBRARIES[LIBRARY_LINUX_XVIDCORE]=$2
    ;;
  *)
    print_unknown_library $1
    ;;
  esac
}

#
# 1. library name
# 2. enable/disable
#
# These libraries are supported by all platforms.
#
set_virtual_library() {
  case $1 in
  libiconv)
    if [[ ${FFMPEG_KIT_BUILD_TYPE} == "ios" ]] || [[ ${FFMPEG_KIT_BUILD_TYPE} == "tvos" ]] || [[ ${FFMPEG_KIT_BUILD_TYPE} == "macos" ]] || [[ ${FFMPEG_KIT_BUILD_TYPE} == "visionos" ]] || [[ ${FFMPEG_KIT_BUILD_TYPE} == "apple" ]]; then
      ENABLED_LIBRARIES[LIBRARY_APPLE_LIBICONV]=$2
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "web" ]]; then
      ENABLED_LIBRARIES[LIBRARY_WEB_LIBICONV]=$2
    else
      ENABLED_LIBRARIES[LIBRARY_LIBICONV]=$2
    fi
    ;;
  libuuid)
    if [[ ${FFMPEG_KIT_BUILD_TYPE} == "ios" ]] || [[ ${FFMPEG_KIT_BUILD_TYPE} == "tvos" ]] || [[ ${FFMPEG_KIT_BUILD_TYPE} == "macos" ]] || [[ ${FFMPEG_KIT_BUILD_TYPE} == "visionos" ]] || [[ ${FFMPEG_KIT_BUILD_TYPE} == "apple" ]]; then
      ENABLED_LIBRARIES[LIBRARY_APPLE_LIBUUID]=$2
    elif [[ ${FFMPEG_KIT_BUILD_TYPE} == "web" ]] || [[ ${FFMPEG_KIT_BUILD_TYPE} == "windows" ]]; then
      # No libuuid consumer on web or windows: fontconfig 2.18 no longer uses uuid
      :
    else
      ENABLED_LIBRARIES[LIBRARY_LIBUUID]=$2
    fi
    ;;
  zlib)
    if [[ ${FFMPEG_KIT_BUILD_TYPE} == "windows" ]]; then
      ENABLED_LIBRARIES[LIBRARY_ZLIB]=$2
    else
      ENABLED_LIBRARIES[LIBRARY_SYSTEM_ZLIB]=$2
    fi
    ;;
  *)
    print_unknown_virtual_library $1
    ;;
  esac
}

disable_arch() {
  local arch_supported_on_platform=$(is_arch_supported_on_platform "$1")
  if [[ $arch_supported_on_platform == 1 ]]; then
    set_arch "$1" 0
  else
    print_unknown_arch "$1"
  fi
}

enable_arch() {
  local arch_supported_on_platform=$(is_arch_supported_on_platform "$1")
  if [[ $arch_supported_on_platform == 1 ]]; then
    set_arch "$1" 1
  else
    print_unknown_arch "$1"
  fi
}

disable_all_architectures() {
  for arch in {0..13}; do
    ENABLED_ARCHITECTURES[$arch]=0
  done
}

enable_architectures() {
  local ARCH_LIST="$1"
  local -a ARCH_ARRAY

  if [[ -z ${ARCH_LIST} ]]; then
    print_unknown_arch "${ARCH_LIST}"
  fi

  disable_all_architectures

  IFS=',' read -r -a ARCH_ARRAY <<<"${ARCH_LIST}"
  for arch in "${ARCH_ARRAY[@]}"; do
    if [[ -z ${arch} ]]; then
      print_unknown_arch "${ARCH_LIST}"
    fi
    enable_arch "${arch}"
  done
}

set_arch() {
  case $1 in
  arm-v7a)
    ENABLED_ARCHITECTURES[ARCH_ARM_V7A]=$2
    ;;
  arm-v7a-neon)
    ENABLED_ARCHITECTURES[ARCH_ARM_V7A_NEON]=$2
    ;;
  armv7)
    ENABLED_ARCHITECTURES[ARCH_ARMV7]=$2
    ;;
  armv7s)
    ENABLED_ARCHITECTURES[ARCH_ARMV7S]=$2
    ;;
  arm64-v8a)
    ENABLED_ARCHITECTURES[ARCH_ARM64_V8A]=$2
    ;;
  arm64)
    ENABLED_ARCHITECTURES[ARCH_ARM64]=$2
    ;;
  arm64-mac-catalyst)
    ENABLED_ARCHITECTURES[ARCH_ARM64_MAC_CATALYST]=$2
    ;;
  arm64-simulator)
    ENABLED_ARCHITECTURES[ARCH_ARM64_SIMULATOR]=$2
    ;;
  arm64e)
    ENABLED_ARCHITECTURES[ARCH_ARM64E]=$2
    ;;
  i386)
    ENABLED_ARCHITECTURES[ARCH_I386]=$2
    ;;
  x86)
    ENABLED_ARCHITECTURES[ARCH_X86]=$2
    ;;
  x86-64)
    ENABLED_ARCHITECTURES[ARCH_X86_64]=$2
    ;;
  x86-64-mac-catalyst)
    ENABLED_ARCHITECTURES[ARCH_X86_64_MAC_CATALYST]=$2
    ;;
  wasm32)
    ENABLED_ARCHITECTURES[ARCH_WASM32]=$2
    ;;
  *)
    print_unknown_arch "$1"
    ;;
  esac
}

check_if_dependency_rebuilt() {
  case $1 in
  cpu-features)
    set_dependency_rebuilt_flag "libvpx"
    set_dependency_rebuilt_flag "openh264"
    ;;
  expat)
    set_dependency_rebuilt_flag "fontconfig"
    set_dependency_rebuilt_flag "libass"
    ;;
  fontconfig)
    set_dependency_rebuilt_flag "libass"
    ;;
  freetype)
    set_dependency_rebuilt_flag "fontconfig"
    set_dependency_rebuilt_flag "libass"
    set_dependency_rebuilt_flag "harfbuzz"
    ;;
  fribidi)
    set_dependency_rebuilt_flag "libass"
    ;;
  giflib)
    set_dependency_rebuilt_flag "libwebp"
    set_dependency_rebuilt_flag "leptonica"
    set_dependency_rebuilt_flag "tesseract"
    ;;
  gmp)
    set_dependency_rebuilt_flag "gnutls"
    set_dependency_rebuilt_flag "nettle"
    ;;
  harfbuzz)
    set_dependency_rebuilt_flag "libass"
    ;;
  jpeg)
    set_dependency_rebuilt_flag "tiff"
    set_dependency_rebuilt_flag "libwebp"
    set_dependency_rebuilt_flag "leptonica"
    set_dependency_rebuilt_flag "tesseract"
    ;;
  leptonica)
    set_dependency_rebuilt_flag "tesseract"
    ;;
  libiconv)
    set_dependency_rebuilt_flag "fontconfig"
    set_dependency_rebuilt_flag "gnutls"
    set_dependency_rebuilt_flag "lame"
    set_dependency_rebuilt_flag "libass"
    set_dependency_rebuilt_flag "libxml2"
    ;;
  libjxl)
    set_dependency_rebuilt_flag "freetype"
    ;;
  nettle)
    set_dependency_rebuilt_flag "gnutls"
    ;;
  libogg)
    set_dependency_rebuilt_flag "libvorbis"
    set_dependency_rebuilt_flag "libtheora"
    ;;
  libpng)
    set_dependency_rebuilt_flag "freetype"
    set_dependency_rebuilt_flag "libwebp"
    set_dependency_rebuilt_flag "libass"
    set_dependency_rebuilt_flag "leptonica"
    set_dependency_rebuilt_flag "tesseract"
    ;;
  libsamplerate)
    set_dependency_rebuilt_flag "rubberband"
    ;;
  libsndfile)
    set_dependency_rebuilt_flag "twolame"
    set_dependency_rebuilt_flag "rubberband"
    ;;
  libuuid)
    set_dependency_rebuilt_flag "fontconfig"
    set_dependency_rebuilt_flag "libass"
    ;;
  moltenvk)
    set_dependency_rebuilt_flag "libplacebo"
    ;;
  shaderc)
    set_dependency_rebuilt_flag "libplacebo"
    ;;
  vulkan-headers)
    set_dependency_rebuilt_flag "libplacebo"
    set_dependency_rebuilt_flag "moltenvk"
    ;;
  libvorbis)
    set_dependency_rebuilt_flag "libtheora"
    ;;
  libwebp)
    set_dependency_rebuilt_flag "leptonica"
    set_dependency_rebuilt_flag "tesseract"
    ;;
  nettle)
    set_dependency_rebuilt_flag "gnutls"
    ;;
  openssl)
    set_dependency_rebuilt_flag "srt"
    ;;
  tiff)
    set_dependency_rebuilt_flag "libwebp"
    set_dependency_rebuilt_flag "leptonica"
    set_dependency_rebuilt_flag "tesseract"
    ;;
  zlib)
    set_dependency_rebuilt_flag "freetype"
    set_dependency_rebuilt_flag "gnutls"
    set_dependency_rebuilt_flag "leptonica"
    set_dependency_rebuilt_flag "libpng"
    set_dependency_rebuilt_flag "libxml2"
    set_dependency_rebuilt_flag "openssl"
    set_dependency_rebuilt_flag "snappy"
    set_dependency_rebuilt_flag "tesseract"
    set_dependency_rebuilt_flag "tiff"
    ;;
  esac
}

set_dependency_rebuilt_flag() {
  DEPENDENCY_REBUILT_VARIABLE=$(echo "DEPENDENCY_REBUILT_$1" | sed "s/\-/\_/g")
  export "${DEPENDENCY_REBUILT_VARIABLE}"=1
}

print_enabled_architectures() {
  echo -n "Architectures: "

  let enabled=0
  for print_arch in {0..13}; do
    if [[ ${ENABLED_ARCHITECTURES[$print_arch]} -eq 1 ]]; then
      if [[ ${enabled} -ge 1 ]]; then
        echo -n ", "
      fi
      echo -n "$(get_arch_name "${print_arch}")"
      enabled=$((${enabled} + 1))
    fi
  done

  if [ ${enabled} -gt 0 ]; then
    echo ""
  else
    echo "none"
  fi
}

print_enabled_architecture_variants() {
  echo -n "Architecture variants: "

  let enabled=0
  for print_arch_var in {1..11}; do
    if [[ ${ENABLED_ARCHITECTURE_VARIANTS[$print_arch_var]} -eq 1 ]]; then
      if [[ ${enabled} -ge 1 ]]; then
        echo -n ", "
      fi
      echo -n "$(get_apple_architecture_variant "${print_arch_var}")"
      enabled=$((${enabled} + 1))
    fi
  done

  if [ ${enabled} -gt 0 ]; then
    echo ""
  else
    echo "none"
  fi
}

print_enabled_libraries() {
  echo -n "Libraries: "

  let enabled=0

  # SUPPLEMENTARY LIBRARIES NOT PRINTED
  for library in {50..57} {59..92} ${LIBRARY_WEB_LIBICONV} ${LIBRARY_ZLIB} {0..36} ${LIBRARY_VVENC} ${LIBRARY_LIBSVTAV1} ${LIBRARY_LIBJXL} ${LIBRARY_LIBLC3} {99..106}; do
    if [[ ${ENABLED_LIBRARIES[$library]} -eq 1 ]]; then
      if [[ ${enabled} -ge 1 ]]; then
        echo -n ", "
      fi
      echo -n "$(get_library_name "${library}")"
      enabled=$((${enabled} + 1))
    fi
  done

  if [ ${enabled} -gt 0 ]; then
    echo ""
  else
    echo "none"
  fi
}

print_enabled_xcframeworks() {
  echo -n "xcframeworks: "

  let enabled=0

  # SUPPLEMENTARY LIBRARIES NOT PRINTED
  for library in $(get_common_library_indexes); do
    if [[ ${ENABLED_LIBRARIES[$library]} -eq 1 ]]; then
      if [[ ${enabled} -ge 1 ]]; then
        echo -n ", "
      fi
      echo -n "$(get_library_name "${library}")"
      enabled=$((${enabled} + 1))
    fi
  done

  if [[ ${enabled} -ge 1 ]]; then
    echo -n ", "
  fi

  for FFMPEG_LIB in "${FFMPEG_LIBS[@]}"; do
    echo -n "${FFMPEG_LIB}, "
  done

  echo "ffmpeg-kit"
}

print_reconfigure_requested_libraries() {
  local counter=0

  for RECONF_LIBRARY in "${RECONF_LIBRARIES[@]}"; do
    if [[ ${counter} -eq 0 ]]; then
      echo -n "Reconfigure: "
    else
      echo -n ", "
    fi

    echo -n "${RECONF_LIBRARY}"

    counter=$((${counter} + 1))
  done

  if [[ ${counter} -gt 0 ]]; then
    echo ""
  fi
}

print_rebuild_requested_libraries() {
  local counter=0

  for REBUILD_LIBRARY in "${REBUILD_LIBRARIES[@]}"; do
    if [[ ${counter} -eq 0 ]]; then
      echo -n "Rebuild: "
    else
      echo -n ", "
    fi

    echo -n "${REBUILD_LIBRARY}"

    counter=$((${counter} + 1))
  done

  if [[ ${counter} -gt 0 ]]; then
    echo ""
  fi
}

print_redownload_requested_libraries() {
  local counter=0

  for REDOWNLOAD_LIBRARY in "${REDOWNLOAD_LIBRARIES[@]}"; do
    if [[ ${counter} -eq 0 ]]; then
      echo -n "Redownload: "
    else
      echo -n ", "
    fi

    echo -n "${REDOWNLOAD_LIBRARY}"

    counter=$((${counter} + 1))
  done

  if [[ ${counter} -gt 0 ]]; then
    echo ""
  fi
}

print_custom_libraries() {
  local counter=0

  for index in {1..20}; do
    LIBRARY_NAME="CUSTOM_LIBRARY_${index}_NAME"
    LIBRARY_REPO="CUSTOM_LIBRARY_${index}_REPO"
    LIBRARY_REPO_COMMIT="CUSTOM_LIBRARY_${index}_REPO_COMMIT"
    LIBRARY_REPO_TAG="CUSTOM_LIBRARY_${index}_REPO_TAG"
    LIBRARY_PACKAGE_CONFIG_FILE_NAME="CUSTOM_LIBRARY_${index}_PACKAGE_CONFIG_FILE_NAME"
    LIBRARY_FFMPEG_ENABLE_FLAG="CUSTOM_LIBRARY_${index}_FFMPEG_ENABLE_FLAG"
    LIBRARY_LICENSE_FILE="CUSTOM_LIBRARY_${index}_LICENSE_FILE"
    LIBRARY_USES_CPP="CUSTOM_LIBRARY_${index}_USES_CPP"

    if [[ -z "${!LIBRARY_NAME}" ]]; then
      echo -e "INFO: Custom library ${index} not detected\n" 1>>"${BASEDIR}"/build.log 2>&1
      break
    fi

    if [[ -z "${!LIBRARY_REPO}" ]]; then
      echo -e "INFO: Custom library ${index} repo not set\n" 1>>"${BASEDIR}"/build.log 2>&1
      continue
    fi

    if [[ -z "${!LIBRARY_REPO_COMMIT}" ]] && [[ -z "${!LIBRARY_REPO_TAG}" ]]; then
      echo -e "INFO: Custom library ${index} repo source not set. Both commit id and tag are empty\n" 1>>"${BASEDIR}"/build.log 2>&1
      continue
    fi

    if [[ -z "${!LIBRARY_PACKAGE_CONFIG_FILE_NAME}" ]]; then
      echo -e "INFO: Custom library ${index} package config file not set\n" 1>>"${BASEDIR}"/build.log 2>&1
      continue
    fi

    if [[ -z "${!LIBRARY_FFMPEG_ENABLE_FLAG}" ]]; then
      echo -e "INFO: Custom library ${index} ffmpeg enable flag not set\n" 1>>"${BASEDIR}"/build.log 2>&1
      continue
    fi

    if [[ -z "${!LIBRARY_LICENSE_FILE}" ]]; then
      echo -e "INFO: Custom library ${index} license file not set\n" 1>>"${BASEDIR}"/build.log 2>&1
      continue
    fi

    if [[ -n "${!LIBRARY_USES_CPP}" ]] && [[ ${FFMPEG_KIT_BUILD_TYPE} == "android" ]]; then
      echo -e "INFO: Custom library ${index} is marked as uses libc++ \n" 1>>"${BASEDIR}"/build.log 2>&1
      export CUSTOM_LIBRARY_USES_CPP=1
    fi

    CUSTOM_LIBRARIES+=("${index}")

    if [[ ${counter} -eq 0 ]]; then
      echo -n "Custom libraries: "
    else
      echo -n ", "
    fi

    echo -n "${!LIBRARY_NAME}"

    echo -e "INFO: Custom library options found for ${!LIBRARY_NAME}\n" 1>>"${BASEDIR}"/build.log 2>&1

    counter=$((${counter} + 1))
  done

  if [[ ${counter} -gt 0 ]]; then
    echo -e "INFO: ${counter} valid custom library definitions found\n" 1>>"${BASEDIR}"/build.log 2>&1
    echo ""
  fi
}

# 1 - library index
get_external_library_license_path() {
  case $1 in
  1) echo "${BASEDIR}/src/$(get_library_name "$1")/LICENSE.TXT" ;;
  12) echo "${BASEDIR}/src/$(get_library_name "$1")/Copyright" ;;
  30 | 35) echo "${BASEDIR}/src/$(get_library_name "$1")/LICENSE.txt" ;;
  3 | 42) echo "${BASEDIR}/src/$(get_library_name "$1")/COPYING.LESSERv3" ;;
  5 | 44) echo "${BASEDIR}/src/$(get_library_name "$1")/$(get_library_name "$1")/COPYING" ;;
  19) echo "${BASEDIR}/src/$(get_library_name "$1")/$(get_library_name "$1")/LICENSE" ;;
  26) echo "${BASEDIR}/src/$(get_library_name "$1")/COPYING.LGPL" ;;
  28 | 38) echo "${BASEDIR}/src/$(get_library_name "$1")/LICENSE.md " ;;
  46) echo "${BASEDIR}/src/$(get_library_name "$1")/leptonica-license.txt" ;;
  93) echo "${BASEDIR}/src/$(get_library_name "$1")/LICENSE.txt" ;;
  43 |94 | 99) echo "${BASEDIR}/src/$(get_library_name "$1")/LICENSE.md" ;;
  4 | 10 | 13 | 17 | 21 | 27 | 31 | 32 | 36 | 40 | 49 | 95 | 96 | 98 | 100 | 101 | 102) echo "${BASEDIR}/src/$(get_library_name "$1")/LICENSE" ;;
  *) echo "${BASEDIR}/src/$(get_library_name "$1")/COPYING" ;;
  esac
}

# 1 - library index
# 2 - license path
copy_external_library_license() {
  license_path_array=("$2")
  for license_path in "${license_path_array[@]}"; do
    RESULT=$(copy_external_library_license_file "$1" "${license_path}")
    if [[ ${RESULT} -ne 0 ]]; then
      echo 1
      return
    fi
  done
  echo 0
}

# 1 - library index
# 2 - output path
copy_external_library_license_file() {
  cp $(get_external_library_license_path "$1") "$2" 1>>"${BASEDIR}"/build.log 2>&1
  if [[ $? -ne 0 ]]; then
    echo 1
    return
  fi
  echo 0
}

# THE LICENSES OF THE THIRD PARTY CODE THAT A LIBRARY BUNDLES STATICALLY, ONE LINE PER FILE AS
# "<component suffix> <path under src/<library name>/>". THESE ARE SHIPPED NEXT TO THE LICENSE OF THE LIBRARY ITSELF
#
# 1. <library name>
#
get_bundled_license_files() {
  case $1 in
  shaderc)
    echo "glslang third_party/glslang/LICENSE.txt"
    echo "spirv-tools third_party/spirv-tools/LICENSE"
    echo "spirv-headers third_party/spirv-headers/LICENSE"
    ;;
  libplacebo)
    # fast_float IS OFFERED UNDER Apache-2.0 OR MIT OR BSL-1.0, ALL THREE TEXTS ARE SHIPPED
    echo "fast-float-apache 3rdparty/fast_float/LICENSE-APACHE"
    echo "fast-float-mit 3rdparty/fast_float/LICENSE-MIT"
    echo "fast-float-boost 3rdparty/fast_float/LICENSE-BOOST"
    ;;
  moltenvk)
    # THE DEPENDENCIES MOLTENVK CLONES INTO External/ (moltenvk.sh). SPIRV-Cross IS OFFERED UNDER Apache-2.0 OR MIT AND ITS
    # BUNDLED KHRONOS HEADERS (spirv.hpp, GLSL.std.450.h, ...) UNDER LicenseRef-KhronosFreeUse, ALL THREE TEXTS ARE SHIPPED.
    # THE Vulkan-Headers NOTICE (LICENSE.md) ONLY POINTS AT ITS TWO TEXTS
    echo "cereal External/cereal/LICENSE"
    echo "spirv-cross-apache-2.0 External/SPIRV-Cross/LICENSE"
    echo "spirv-cross-mit External/SPIRV-Cross/LICENSES/MIT.txt"
    echo "spirv-cross-khronos External/SPIRV-Cross/LICENSES/LicenseRef-KhronosFreeUse.txt"
    echo "spirv-headers External/SPIRV-Headers/LICENSE"
    echo "spirv-tools External/SPIRV-Tools/LICENSE"
    echo "vulkan-headers-apache-2.0 External/Vulkan-Headers/LICENSES/Apache-2.0.txt"
    echo "vulkan-headers-mit External/Vulkan-Headers/LICENSES/MIT.txt"
    ;;
  vulkan-headers)
    # THE REGISTERED LICENSE (LICENSE.md) IS ONLY A NOTICE THAT POINTS AT THESE TEXTS
    echo "apache-2.0 LICENSES/Apache-2.0.txt"
    echo "mit LICENSES/MIT.txt"
    ;;
  esac
}

# COPIES THE LICENSE FILES OF THE THIRD PARTY CODE THAT A LIBRARY BUNDLES STATICALLY (get_bundled_license_files) INTO A
# DIRECTORY. A MISSING FILE IS AN ERROR. PRINTS 0 ON SUCCESS AND 1 ON FAILURE
#
# 1. <library name>
# 2. <destination directory>
# 3. <naming style>: "uppercase" FOR LICENSE.<LIB>-<SUFFIX> (APPLE AND WEB), "lowercase" FOR license_<lib>_<suffix>.txt (LINUX,
#    WINDOWS AND ANDROID: ONLY [a-z0-9_], AS ANDROID res/raw REQUIRES)
#
copy_bundled_license_files() {
  local LIB_NAME="$1"
  local DESTINATION_DIRECTORY="$2"
  local NAMING_STYLE="$3"
  local ENTRY SUFFIX RELATIVE_PATH SOURCE_PATH DESTINATION_NAME

  while read -r ENTRY; do
    [[ -z ${ENTRY} ]] && continue
    read -r SUFFIX RELATIVE_PATH <<<"${ENTRY}"
    SOURCE_PATH="${BASEDIR}/src/${LIB_NAME}/${RELATIVE_PATH}"

    case ${NAMING_STYLE} in
    uppercase)
      DESTINATION_NAME="LICENSE.$(echo "${LIB_NAME}-${SUFFIX}" | tr '[a-z]' '[A-Z]')"
      ;;
    lowercase)
      DESTINATION_NAME="license_$(echo "${LIB_NAME}_${SUFFIX}" | tr '[A-Z]' '[a-z]' | sed 's/[^a-z0-9_]/_/g').txt"
      ;;
    *)
      echo -e "ERROR: Unknown license naming style ${NAMING_STYLE}\n" 1>>"${BASEDIR}"/build.log 2>&1
      echo 1
      return 1
      ;;
    esac

    if ! cp "${SOURCE_PATH}" "${DESTINATION_DIRECTORY}/${DESTINATION_NAME}" 1>>"${BASEDIR}"/build.log 2>&1; then
      echo -e "ERROR: Failed to copy the bundled license file ${SOURCE_PATH} of ${LIB_NAME}\n" 1>>"${BASEDIR}"/build.log 2>&1
      echo 1
      return 1
    fi

    echo -e "DEBUG: Copied the bundled license file ${RELATIVE_PATH} of ${LIB_NAME} as ${DESTINATION_NAME}\n" 1>>"${BASEDIR}"/build.log 2>&1
  done < <(get_bundled_license_files "${LIB_NAME}")

  echo 0
}

get_cmake_build_directory() {
  echo "${FFMPEG_KIT_TMPDIR}/cmake/build/$(get_build_directory)/${LIB_NAME}"
}

get_apple_cmake_system_name() {
  case ${FFMPEG_KIT_BUILD_TYPE} in
  macos)
    echo "Darwin"
    ;;
  tvos)
    echo "tvOS"
    ;;
  visionos)
    echo "visionOS"
    ;;
  *)
    case ${ARCH} in
    *-mac-catalyst)
      echo "Darwin"
      ;;
    *)
      echo "iOS"
      ;;
    esac
    ;;
  esac
}

#
# 1. <library name>
#
autoreconf_library() {
  echo -e "\nINFO: Running full autoreconf for $1\n" 1>>"${BASEDIR}"/build.log 2>&1

  # FORCE INSTALL
  (autoreconf --force --install)

  local EXTRACT_RC=$?
  if [ ${EXTRACT_RC} -eq 0 ]; then
    echo -e "\nDEBUG: autoreconf completed successfully for $1\n" 1>>"${BASEDIR}"/build.log 2>&1
    return
  fi

  echo -e "\nDEBUG: Full autoreconf failed. Running full autoreconf with include for $1\n" 1>>"${BASEDIR}"/build.log 2>&1

  # FORCE INSTALL WITH m4
  (autoreconf --force --install -I m4)

  EXTRACT_RC=$?
  if [ ${EXTRACT_RC} -eq 0 ]; then
    echo -e "\nDEBUG: autoreconf completed successfully for $1\n" 1>>"${BASEDIR}"/build.log 2>&1
    return
  fi

  echo -e "\nDEBUG: Full autoreconf with include failed. Running autoreconf without force for $1\n" 1>>"${BASEDIR}"/build.log 2>&1

  # INSTALL WITHOUT FORCE
  (autoreconf --install)

  EXTRACT_RC=$?
  if [ ${EXTRACT_RC} -eq 0 ]; then
    echo -e "\nDEBUG: autoreconf completed successfully for $1\n" 1>>"${BASEDIR}"/build.log 2>&1
    return
  fi

  echo -e "\nDEBUG: Autoreconf without force failed. Running autoreconf without force with include for $1\n" 1>>"${BASEDIR}"/build.log 2>&1

  # INSTALL WITHOUT FORCE WITH m4
  (autoreconf --install -I m4)

  EXTRACT_RC=$?
  if [ ${EXTRACT_RC} -eq 0 ]; then
    echo -e "\nDEBUG: autoreconf completed successfully for $1\n" 1>>"${BASEDIR}"/build.log 2>&1
    return
  fi

  echo -e "\nDEBUG: Autoreconf without force with include failed. Running default autoreconf for $1\n" 1>>"${BASEDIR}"/build.log 2>&1

  # INSTALL DEFAULT
  (autoreconf)

  EXTRACT_RC=$?
  if [ ${EXTRACT_RC} -eq 0 ]; then
    echo -e "\nDEBUG: autoreconf completed successfully for $1\n" 1>>"${BASEDIR}"/build.log 2>&1
    return
  fi

  echo -e "\nDEBUG: Default autoreconf failed. Running default autoreconf with include for $1\n" 1>>"${BASEDIR}"/build.log 2>&1

  # INSTALL DEFAULT WITH m4
  (autoreconf -I m4)

  EXTRACT_RC=$?
  if [ ${EXTRACT_RC} -eq 0 ]; then
    echo -e "\nDEBUG: autoreconf completed successfully for $1\n" 1>>"${BASEDIR}"/build.log 2>&1
  else
    echo -e "\nDEBUG: Default autoreconf with include for $1 failed\n" 1>>"${BASEDIR}"/build.log 2>&1
  fi
}

#
# 1. <repo url>
# 2. <local folder path>
# 3. <commit id>
#
clone_git_repository_with_commit_id() {
  local RC

  (mkdir -p "$2" 1>>"${BASEDIR}"/build.log 2>&1)

  RC=$?

  if [[ ${RC} -ne 0 ]]; then
    echo -e "\nERROR: Failed to create local directory $2\n" 1>>"${BASEDIR}"/build.log 2>&1
    rm -rf "$2" 1>>"${BASEDIR}"/build.log 2>&1
    echo ${RC}
    return
  fi

  echo -e "INFO: Cloning commit id $3 from repository $1 into local directory $2\n" 1>>"${BASEDIR}"/build.log 2>&1

  (git clone "$1" "$2" --depth 1 1>>"${BASEDIR}"/build.log 2>&1)

  RC=$?

  if [[ ${RC} -ne 0 ]]; then
    echo -e "\nERROR: Failed to clone $1\n" 1>>"${BASEDIR}"/build.log 2>&1
    rm -rf "$2" 1>>"${BASEDIR}"/build.log 2>&1
    echo ${RC}
    return
  fi

  cd "$2" 1>>"${BASEDIR}"/build.log 2>&1

  RC=$?

  if [[ ${RC} -ne 0 ]]; then
    echo -e "\nERROR: Failed to cd into $2\n" 1>>"${BASEDIR}"/build.log 2>&1
    rm -rf "$2" 1>>"${BASEDIR}"/build.log 2>&1
    echo ${RC}
    return
  fi

  (git fetch --depth 1 origin "$3" 1>>"${BASEDIR}"/build.log 2>&1)

  RC=$?

  if [[ ${RC} -ne 0 ]]; then
    echo -e "\nERROR: Failed to fetch commit id $3 from $1\n" 1>>"${BASEDIR}"/build.log 2>&1
    rm -rf "$2" 1>>"${BASEDIR}"/build.log 2>&1
    echo ${RC}
    return
  fi

  (git checkout "$3" 1>>"${BASEDIR}"/build.log 2>&1)

  RC=$?

  if [[ ${RC} -ne 0 ]]; then
    echo -e "\nERROR: Failed to checkout commit id $3 from $1\n" 1>>"${BASEDIR}"/build.log 2>&1
    echo ${RC}
    return
  fi

  echo ${RC}
}

#
# 1. <repo url>
# 2. <tag name>
# 3. <local folder path>
#
clone_git_repository_with_tag() {
  local RC

  (mkdir -p "$3" 1>>"${BASEDIR}"/build.log 2>&1)

  RC=$?

  if [[ ${RC} -ne 0 ]]; then
    echo -e "\nERROR: Failed to create local directory $3\n" 1>>"${BASEDIR}"/build.log 2>&1
    rm -rf "$3" 1>>"${BASEDIR}"/build.log 2>&1
    echo ${RC}
    return
  fi

  echo -e "INFO: Cloning tag $2 from repository $1 into local directory $3\n" 1>>"${BASEDIR}"/build.log 2>&1

  (git clone --depth 1 --branch "$2" "$1" "$3" 1>>"${BASEDIR}"/build.log 2>&1)

  RC=$?

  if [[ ${RC} -ne 0 ]]; then
    echo -e "\nERROR: Failed to clone $1 -> $2\n" 1>>"${BASEDIR}"/build.log 2>&1
    rm -rf "$3" 1>>"${BASEDIR}"/build.log 2>&1
    echo ${RC}
    return
  fi

  echo ${RC}
}

# POINTS EVERY GITHUB SUBMODULE URL OF A CLONED REPOSITORY AT THE ARTHENICA FORK OF THE SAME NAME
# AND INITIALISES ONLY THE REQUESTED SUBMODULES. NON-GITHUB URLS ARE LEFT UNTOUCHED.
# THE RESULT IS PRINTED (0 ON SUCCESS, 1 ON FAILURE) AND ALSO RETURNED
#
# 1. <local repository path>
# 2... <submodule path>
#
init_submodules_from_arthenica() {
  local RC
  local REPOSITORY_PATH="$1"
  shift

  if [[ ! -f "${REPOSITORY_PATH}/.gitmodules" ]]; then
    echo -e "\nERROR: ${REPOSITORY_PATH}/.gitmodules not found\n" 1>>"${BASEDIR}"/build.log 2>&1
    echo 1
    return 1
  fi

  echo -e "INFO: Rewriting submodule urls of ${REPOSITORY_PATH} to the arthenica forks\n" 1>>"${BASEDIR}"/build.log 2>&1

  ${SED_INLINE} -E \
    -e 's#^([[:space:]]*url[[:space:]]*=[[:space:]]*)https://github\.com/[^/[:space:]]+/([^/[:space:]]+)[[:space:]]*$#\1https://github.com/arthenica/\2#' \
    -e 's#^([[:space:]]*url[[:space:]]*=[[:space:]]*https://github\.com/arthenica/[^[:space:]]+)\.git$#\1#' \
    "${REPOSITORY_PATH}/.gitmodules" 1>>"${BASEDIR}"/build.log 2>&1

  RC=$?

  if [[ ${RC} -ne 0 ]]; then
    echo -e "\nERROR: Failed to rewrite submodule urls in ${REPOSITORY_PATH}/.gitmodules\n" 1>>"${BASEDIR}"/build.log 2>&1
    echo 1
    return 1
  fi

  (git -C "${REPOSITORY_PATH}" submodule sync 1>>"${BASEDIR}"/build.log 2>&1)

  RC=$?

  if [[ ${RC} -ne 0 ]]; then
    echo -e "\nERROR: Failed to sync submodules of ${REPOSITORY_PATH}\n" 1>>"${BASEDIR}"/build.log 2>&1
    echo 1
    return 1
  fi

  echo -e "INFO: Initialising submodules $* of ${REPOSITORY_PATH}\n" 1>>"${BASEDIR}"/build.log 2>&1

  (git -C "${REPOSITORY_PATH}" submodule update --init "$@" 1>>"${BASEDIR}"/build.log 2>&1)

  RC=$?

  if [[ ${RC} -ne 0 ]]; then
    echo -e "\nERROR: Failed to initialise submodules $* of ${REPOSITORY_PATH}\n" 1>>"${BASEDIR}"/build.log 2>&1
    echo 1
    return 1
  fi

  echo 0
}

#
# CLONES THE THIRD PARTY SOURCES OF SHADERC (GLSLANG, SPIRV-TOOLS AND SPIRV-HEADERS) FROM THE ARTHENICA FORKS AT THE
# COMMITS LISTED IN THE DEPS FILE OF SHADERC. THIS IS THE ONLY PLACE THE THREE PINS ARE KEPT, SO THE HOST SPIR-V
# COMPILER (build_host_spirv_compiler) USES THEM TOO. BY DEFAULT THEY GO INTO third_party/ OF THE SHADERC CHECKOUT,
# WHERE THE CMAKE OF SHADERC LOOKS. A DIRECTORY THAT ALREADY HOLDS THE RIGHT COMMIT FROM THE RIGHT FORK IS KEPT
# THE RESULT IS PRINTED (0 ON SUCCESS, 1 ON FAILURE) AND ALSO RETURNED
#
# 1. <shaderc source path>
# 2. <glslang destination path, optional>
# 3. <spirv-tools destination path, optional>
# 4. <spirv-headers destination path, optional>
#
clone_shaderc_third_party() {
  local SHADERC_SOURCE_PATH="$1"
  local THIRD_PARTY THIRD_PARTY_NAME THIRD_PARTY_URL THIRD_PARTY_COMMIT THIRD_PARTY_PATH
  local GLSLANG_PATH="${2:-${SHADERC_SOURCE_PATH}/third_party/glslang}"
  local SPIRV_TOOLS_PATH="${3:-${SHADERC_SOURCE_PATH}/third_party/spirv-tools}"
  local SPIRV_HEADERS_PATH="${4:-${SHADERC_SOURCE_PATH}/third_party/spirv-headers}"

  for THIRD_PARTY in \
    "glslang https://github.com/arthenica/glslang e1b562a8bed273a02f30b59b66a5d499793cede5" \
    "spirv-tools https://github.com/arthenica/SPIRV-Tools ef96ed763b43b59b33b31b362f09a02b729fa1c9" \
    "spirv-headers https://github.com/arthenica/SPIRV-Headers 04fd3caa1e8267e4d95c806cad901181728e1006"; do
    read -r THIRD_PARTY_NAME THIRD_PARTY_URL THIRD_PARTY_COMMIT <<<"${THIRD_PARTY}"
    case "${THIRD_PARTY_NAME}" in
    glslang) THIRD_PARTY_PATH="${GLSLANG_PATH}" ;;
    spirv-tools) THIRD_PARTY_PATH="${SPIRV_TOOLS_PATH}" ;;
    spirv-headers) THIRD_PARTY_PATH="${SPIRV_HEADERS_PATH}" ;;
    esac

    if [[ $(git -C "${THIRD_PARTY_PATH}" rev-parse HEAD 2>/dev/null) == "${THIRD_PARTY_COMMIT}" ]] &&
      [[ $(git -C "${THIRD_PARTY_PATH}" remote get-url origin 2>/dev/null) == "${THIRD_PARTY_URL}" ]]; then
      echo -e "INFO: ${THIRD_PARTY_PATH} already holds commit ${THIRD_PARTY_COMMIT}\n" 1>>"${BASEDIR}"/build.log 2>&1
      continue
    fi

    if ! rm -rf "${THIRD_PARTY_PATH}" 1>>"${BASEDIR}"/build.log 2>&1; then
      echo -e "\nERROR: Failed to delete ${THIRD_PARTY_PATH}\n" 1>>"${BASEDIR}"/build.log 2>&1
      echo 1
      return 1
    fi

    if [[ $(clone_git_repository_with_commit_id "${THIRD_PARTY_URL}" "${THIRD_PARTY_PATH}" "${THIRD_PARTY_COMMIT}") -ne 0 ]]; then
      echo -e "\nERROR: Failed to clone ${THIRD_PARTY_URL} at ${THIRD_PARTY_COMMIT} into ${THIRD_PARTY_PATH}\n" 1>>"${BASEDIR}"/build.log 2>&1
      echo 1
      return 1
    fi
  done

  echo 0
}

host_spirv_headers_include_dir() {
  echo "${FFMPEG_KIT_TMPDIR}/source/glslang/External/spirv-tools/external/spirv-headers/include"
}

#
# BUILDS GLSLANG FOR THE BUILD MACHINE, ONCE, AND PRINTS THE ABSOLUTE PATH OF THE glslang EXECUTABLE (RETURNS 1 ON FAILURE).
# FFMPEG COMPILES ITS BUILT-IN VULKAN SHADERS WITH IT (--glslc=). THE OPTIMIZER IS ON BECAUSE --enable-small PASSES -Os.
# THE SOURCES ARE THE ARTHENICA FORKS AT THE PINS OF SHADERC, IN ${FFMPEG_KIT_TMPDIR}/source/glslang. NOTHING IS INSTALLED.
# AN EXISTING WORKING BUILD IS REUSED AS IS (NO STALENESS CHECK). EVERYTHING RUNS IN A CLEAN ENVIRONMENT, BECAUSE THE
# CALLERS HOLD CROSS COMPILE STATE (CC, CFLAGS, SDKROOT, ...) THAT MUST NOT REACH A BUILD FOR THE BUILD MACHINE
#
build_host_spirv_compiler() {
  local HOST_GLSLANG_SOURCE="${FFMPEG_KIT_TMPDIR}/source/glslang"
  local HOST_GLSLANG_BUILD="${HOST_GLSLANG_SOURCE}/build-host"
  local HOST_GLSLANG="${HOST_GLSLANG_BUILD}/StandAlone/glslang"
  local HOST_ENV=(env -i "PATH=${PATH}" "HOME=${HOME}" "TMPDIR=${TMPDIR:-/tmp}")
  local HOST_CMAKE_ARGS=()
  local CANDIDATE
  local HOST_CC_PATH="" HOST_CXX_PATH=""
  local START_TIME
  local HOST_IS_MSYS2=0

  if [[ -x "${HOST_GLSLANG}" ]] && "${HOST_ENV[@]}" "${HOST_GLSLANG}" -v 1>/dev/null 2>&1; then
    echo -e "INFO: The host SPIR-V compiler already exists at ${HOST_GLSLANG}\n" 1>>"${BASEDIR}"/build.log 2>&1
    echo "${HOST_GLSLANG}"
    return 0
  fi

  echo -e "INFO: Building the host SPIR-V compiler in ${HOST_GLSLANG_BUILD}\n" 1>>"${BASEDIR}"/build.log 2>&1

  # ON MSYS2 THE HOST COMPILER AND CMAKE ARE NATIVE WINDOWS PROGRAMS, AND env -i DROPS THE VARIABLES THEY NEED: WITHOUT TEMP AND
  # TMP NATIVE clang FALLS BACK TO C:\Temp, AND SYSTEMROOT IS REQUIRED BY SOME WINDOWS APIS. THE SAME MSYSTEM CHECK AS
  # function-windows.sh. OTHER HOSTS (LINUX, macOS) KEEP THE ENVIRONMENT ABOVE UNCHANGED
  case "${MSYSTEM}" in
  CLANG64 | CLANGARM64)
    HOST_IS_MSYS2=1
    for CANDIDATE in TEMP TMP SYSTEMROOT MSYSTEM; do
      if [[ -n "${!CANDIDATE}" ]]; then
        HOST_ENV+=("${CANDIDATE}=${!CANDIDATE}")
      fi
    done
    ;;
  esac

  # THE HOST COMPILER. ON MSYS2 THE BUILD IS NATIVE, SO HOST AND TARGET ARE THE SAME MACHINE AND TOOLCHAIN
  if [[ ${HOST_IS_MSYS2} -eq 1 ]]; then
    HOST_CC_PATH=$(add_exe_suffix "${CC}")
    HOST_CXX_PATH=$(add_exe_suffix "${CXX}")
  elif [[ "$(uname)" == "Darwin" ]]; then
    [[ -n "${DEVELOPER_DIR}" ]] && HOST_ENV+=("DEVELOPER_DIR=${DEVELOPER_DIR}")
    HOST_CC_PATH=$("${HOST_ENV[@]}" xcrun --sdk macosx -f clang 2>>"${BASEDIR}"/build.log)
    HOST_CXX_PATH=$("${HOST_ENV[@]}" xcrun --sdk macosx -f clang++ 2>>"${BASEDIR}"/build.log)
    HOST_ENV+=("SDKROOT=$("${HOST_ENV[@]}" xcrun --sdk macosx --show-sdk-path 2>>"${BASEDIR}"/build.log)")
  else
    for CANDIDATE in cc gcc clang; do
      if [[ -z "${HOST_CC_PATH}" ]] && command -v "${CANDIDATE}" 1>/dev/null 2>&1; then HOST_CC_PATH=$(command -v "${CANDIDATE}"); fi
    done
    for CANDIDATE in c++ g++ clang++; do
      if [[ -z "${HOST_CXX_PATH}" ]] && command -v "${CANDIDATE}" 1>/dev/null 2>&1; then HOST_CXX_PATH=$(command -v "${CANDIDATE}"); fi
    done
  fi

  if [[ -z "${HOST_CC_PATH}" ]] || [[ -z "${HOST_CXX_PATH}" ]]; then
    echo -e "\nERROR: No host C and C++ compiler found for the host SPIR-V compiler\n" 1>>"${BASEDIR}"/build.log 2>&1
    return 1
  fi
  HOST_ENV+=("CC=${HOST_CC_PATH}" "CXX=${HOST_CXX_PATH}")

  if command -v ninja 1>/dev/null 2>&1; then
    HOST_CMAKE_ARGS+=(-G Ninja)
  fi

  if [[ $(clone_shaderc_third_party "${HOST_GLSLANG_SOURCE}" \
    "${HOST_GLSLANG_SOURCE}" \
    "${HOST_GLSLANG_SOURCE}/External/spirv-tools" \
    "${HOST_GLSLANG_SOURCE}/External/spirv-tools/external/spirv-headers") -ne 0 ]]; then
    echo -e "\nERROR: Failed to clone the sources of the host SPIR-V compiler\n" 1>>"${BASEDIR}"/build.log 2>&1
    return 1
  fi

  START_TIME=$(date +%s)

  rm -rf "${HOST_GLSLANG_BUILD}" 1>>"${BASEDIR}"/build.log 2>&1
  mkdir -p "${HOST_GLSLANG_BUILD}" 1>>"${BASEDIR}"/build.log 2>&1 || return 1

  "${HOST_ENV[@]}" cmake -Wno-dev "${HOST_CMAKE_ARGS[@]}" \
    -S "${HOST_GLSLANG_SOURCE}" \
    -B "${HOST_GLSLANG_BUILD}" \
    -DCMAKE_BUILD_TYPE=Release \
    -DENABLE_OPT=ON \
    -DENABLE_HLSL=OFF \
    -DBUILD_EXTERNAL=ON \
    -DGLSLANG_TESTS=OFF \
    -DENABLE_GLSLANG_BINARIES=ON \
    -DGLSLANG_ENABLE_INSTALL=OFF \
    -DBUILD_SHARED_LIBS=OFF \
    -DSPIRV_SKIP_EXECUTABLES=ON \
    -DSPIRV_SKIP_TESTS=ON 1>>"${BASEDIR}"/build.log 2>&1 || {
    echo -e "\nERROR: Failed to configure the host SPIR-V compiler\n" 1>>"${BASEDIR}"/build.log 2>&1
    return 1
  }

  "${HOST_ENV[@]}" cmake --build "${HOST_GLSLANG_BUILD}" --target glslang-standalone -j "$(get_cpu_count)" 1>>"${BASEDIR}"/build.log 2>&1 || {
    echo -e "\nERROR: Failed to build the host SPIR-V compiler\n" 1>>"${BASEDIR}"/build.log 2>&1
    return 1
  }

  if ! "${HOST_ENV[@]}" "${HOST_GLSLANG}" -v 1>/dev/null 2>&1; then
    echo -e "\nERROR: The host SPIR-V compiler ${HOST_GLSLANG} does not run\n" 1>>"${BASEDIR}"/build.log 2>&1
    return 1
  fi

  echo -e "INFO: Built the host SPIR-V compiler ${HOST_GLSLANG} in $(($(date +%s) - START_TIME)) seconds\n" 1>>"${BASEDIR}"/build.log 2>&1
  echo "${HOST_GLSLANG}"
}

#
# 1. library index
#
is_gpl_licensed() {
  for gpl_library in {$LIBRARY_X264,$LIBRARY_XVIDCORE,$LIBRARY_X265,$LIBRARY_LIBVIDSTAB,$LIBRARY_RUBBERBAND,$LIBRARY_LINUX_XVIDCORE,$LIBRARY_LINUX_X265,$LIBRARY_LINUX_LIBVIDSTAB,$LIBRARY_LINUX_RUBBERBAND}; do
    if [[ $gpl_library -eq $1 ]]; then
      echo 0
      return
    fi
  done

  echo 1
}

downloaded_library_sources() {

  # DOWNLOAD FFMPEG SOURCE CODE FIRST
  if [[ $(download_library_source "ffmpeg") -ne 0 ]]; then
    echo -e "failed"
    print_ffmpeg_source_resolution_error
    trap - EXIT
    exit 1
  fi

  # DOWNLOAD LIBRARY SOURCES
  for library in $(get_common_library_indexes); do
    if [[ ${ENABLED_LIBRARIES[$library]} -eq 1 ]]; then
      library_name=$(get_library_name "${library}")
      echo -e "\nDEBUG: Downloading library ${library_name}\n" 1>>"${BASEDIR}"/build.log 2>&1
      if [[ $(download_library_source "${library_name}") -ne 0 ]]; then
        exit 1
      fi
    fi
  done

  # DOWNLOAD CUSTOM LIBRARY SOURCES
  for custom_library_index in "${CUSTOM_LIBRARIES[@]}"; do
    library_name="CUSTOM_LIBRARY_${custom_library_index}_NAME"
    echo -e "\nDEBUG: Downloading custom library ${!library_name}\n" 1>>"${BASEDIR}"/build.log 2>&1
    if [[ $(download_custom_library_source "${custom_library_index}") -ne 0 ]]; then
      exit 1
    fi
  done

  echo -e "ok"

  if [[ $(validate_ffmpeg_source) -ne 0 ]]; then
    trap - EXIT
    exit 1
  fi
}

#
# 1. <url>
# 2. <local file name>
# 3. <on error action>
#
download() {
  if [ ! -d "${FFMPEG_KIT_TMPDIR}" ]; then
    mkdir -p "${FFMPEG_KIT_TMPDIR}"
  fi

  (curl --fail --location "$1" -o "${FFMPEG_KIT_TMPDIR}"/"$2" 1>>"${BASEDIR}"/build.log 2>&1)

  local RC=$?

  if [ ${RC} -eq 0 ]; then
    echo -e "\nDEBUG: Downloaded $1 to ${FFMPEG_KIT_TMPDIR}/$2\n" 1>>"${BASEDIR}"/build.log 2>&1
  else
    rm -f "${FFMPEG_KIT_TMPDIR}"/"$2" 1>>"${BASEDIR}"/build.log 2>&1

    echo -e -n "\nERROR: Failed to download $1 to ${FFMPEG_KIT_TMPDIR}/$2, rc=${RC}. " 1>>"${BASEDIR}"/build.log 2>&1

    if [ "$3" == "exit" ]; then
      echo -e "DEBUG: Build will now exit.\n" 1>>"${BASEDIR}"/build.log 2>&1
      exit 1
    else
      echo -e "DEBUG: Build will continue.\n" 1>>"${BASEDIR}"/build.log 2>&1
    fi
  fi

  echo ${RC}
}

print_ffmpeg_source_mismatch_warning() {
  local EXPECTED_SOURCE="$1"
  local ACTUAL_SOURCE="$2"
  local LOCAL_PATH="$3"

  echo -e "\n(*) WARNING: Cached FFmpeg source mismatch: expected ${EXPECTED_SOURCE}; found ${ACTUAL_SOURCE} at ${LOCAL_PATH}. Run with --redownload-lib-ffmpeg to refresh the cached source.\n" >&2
  echo -e "WARNING: Cached FFmpeg source mismatch. Expected ${EXPECTED_SOURCE}; found ${ACTUAL_SOURCE} at ${LOCAL_PATH}. Run with --redownload-lib-ffmpeg to refresh the cached source.\n" 1>>"${BASEDIR}"/build.log 2>&1
}

#
# 1. source type
#
get_ffmpeg_source_kind() {
  case $1 in
  TAG) echo "tag" ;;
  COMMIT) echo "commit" ;;
  *) echo "$1" ;;
  esac
}

# THE SELECTED FFMPEG RELEASE COULD NOT BE DOWNLOADED. NO OTHER RELEASE IS TRIED
print_ffmpeg_source_resolution_error() {
  local SOURCE_REPO_URL=""
  local SOURCE_ID=""
  local SOURCE_KIND=""

  SOURCE_REPO_URL=$(get_library_source "ffmpeg" 1)
  SOURCE_ID=$(get_library_source "ffmpeg" 2)
  SOURCE_KIND=$(get_ffmpeg_source_kind "$(get_library_source "ffmpeg" 3)")

  echo -e "\n(*) FFmpeg source resolution failed: ${SOURCE_KIND} ${SOURCE_ID} could not be downloaded from ${SOURCE_REPO_URL}. The build does not fall back to another FFmpeg release. Check network access and that ${SOURCE_REPO_URL} provides ${SOURCE_KIND} ${SOURCE_ID}, then run the build again. See build.log for the git output.\n" >&2
  echo -e "ERROR: FFmpeg source resolution failed: ${SOURCE_KIND} ${SOURCE_ID} could not be downloaded from ${SOURCE_REPO_URL}. The build does not fall back to another FFmpeg release.\n" 1>>"${BASEDIR}"/build.log 2>&1
}

#
# 1. local source path
# 2. source id
# 3. source type
#
print_ffmpeg_source_identity() {
  local LOCAL_PATH="$1"
  local SOURCE_ID="$2"
  local SOURCE_KIND=""
  local ORIGIN=""
  local RESOLVED_COMMIT=""

  SOURCE_KIND=$(get_ffmpeg_source_kind "$3")
  ORIGIN=$(git -C "${LOCAL_PATH}" config --get remote.origin.url 2>>"${BASEDIR}"/build.log)
  RESOLVED_COMMIT=$(git -C "${LOCAL_PATH}" rev-parse HEAD 2>>"${BASEDIR}"/build.log)

  echo -e "INFO: FFmpeg source: origin ${ORIGIN:-unknown}, ${SOURCE_KIND} ${SOURCE_ID}, resolved commit ${RESOLVED_COMMIT:-unknown}, at ${LOCAL_PATH}\n" 1>>"${BASEDIR}"/build.log 2>&1
}

#
# 1. local source path
# 2. source id
# 3. source type
#
ffmpeg_source_matches_expected() {
  local LOCAL_PATH="$1"
  local SOURCE_ID="$2"
  local SOURCE_TYPE="$3"
  local ACTUAL_COMMIT=""
  local ACTUAL_SOURCE=""
  local ACTUAL_TAG=""
  local EXPECTED_COMMIT=""
  local EXPECTED_SOURCE=""
  local IS_GIT_SOURCE=""

  IS_GIT_SOURCE=$(git -C "${LOCAL_PATH}" rev-parse --is-inside-work-tree 2>>"${BASEDIR}"/build.log)

  if [[ "${IS_GIT_SOURCE}" != "true" ]]; then
    print_ffmpeg_source_mismatch_warning "${SOURCE_TYPE} ${SOURCE_ID}" "a non-Git source directory" "${LOCAL_PATH}"
    echo 1
    return
  fi

  ACTUAL_COMMIT=$(git -C "${LOCAL_PATH}" rev-parse HEAD 2>>"${BASEDIR}"/build.log)

  case ${SOURCE_TYPE} in
  TAG)
    EXPECTED_SOURCE="tag ${SOURCE_ID}"
    ACTUAL_TAG=$(git -C "${LOCAL_PATH}" describe --tags --exact-match HEAD 2>>"${BASEDIR}"/build.log)

    if [[ "${ACTUAL_TAG}" == "${SOURCE_ID}" ]]; then
      echo 0
      return
    fi

    EXPECTED_COMMIT=$(git -C "${LOCAL_PATH}" rev-parse -q --verify "refs/tags/${SOURCE_ID}^{commit}" 2>>"${BASEDIR}"/build.log)

    if [[ -n ${EXPECTED_COMMIT} ]] && [[ "${ACTUAL_COMMIT}" == "${EXPECTED_COMMIT}" ]]; then
      echo 0
      return
    fi

    if [[ -n ${ACTUAL_TAG} ]]; then
      ACTUAL_SOURCE="tag ${ACTUAL_TAG}"
    else
      ACTUAL_SOURCE="commit $(git -C "${LOCAL_PATH}" rev-parse --short HEAD 2>>"${BASEDIR}"/build.log)"
    fi
    ;;
  COMMIT)
    EXPECTED_SOURCE="commit ${SOURCE_ID}"

    if [[ "${ACTUAL_COMMIT}" == "${SOURCE_ID}" ]] || [[ "${ACTUAL_COMMIT}" == "${SOURCE_ID}"* ]]; then
      echo 0
      return
    fi

    ACTUAL_SOURCE="commit $(git -C "${LOCAL_PATH}" rev-parse --short HEAD 2>>"${BASEDIR}"/build.log)"
    ;;
  *)
    echo 0
    return
    ;;
  esac

  print_ffmpeg_source_mismatch_warning "${EXPECTED_SOURCE}" "${ACTUAL_SOURCE}" "${LOCAL_PATH}"
  echo 1
}

validate_ffmpeg_source() {
  local LIB_LOCAL_PATH="${BASEDIR}/src/ffmpeg"
  local SOURCE_ID=""
  local SOURCE_TYPE=""
  local RC=""

  echo -e "DEBUG: Validating FFmpeg source at ${LIB_LOCAL_PATH}\n" 1>>"${BASEDIR}"/build.log 2>&1

  SOURCE_ID=$(get_library_source "ffmpeg" 2)
  SOURCE_TYPE=$(get_library_source "ffmpeg" 3)

  RC=$(ffmpeg_source_matches_expected "${LIB_LOCAL_PATH}" "${SOURCE_ID}" "${SOURCE_TYPE}")

  if [[ ${RC} -eq 0 ]]; then
    print_ffmpeg_source_identity "${LIB_LOCAL_PATH}" "${SOURCE_ID}" "${SOURCE_TYPE}"
  fi

  echo "${RC}"
}

#
# 1. library name
#
download_library_source() {
  local SOURCE_REPO_URL=""
  local LIB_NAME="$1"
  local LIB_LOCAL_PATH=${BASEDIR}/src/${LIB_NAME}
  local SOURCE_ID=""
  local LIBRARY_RC=""
  local DOWNLOAD_RC=""
  local SOURCE_TYPE=""

  echo -e "DEBUG: Downloading library source: $1\n" 1>>"${BASEDIR}"/build.log 2>&1

  SOURCE_REPO_URL=$(get_library_source "${LIB_NAME}" 1)
  SOURCE_ID=$(get_library_source "${LIB_NAME}" 2)
  SOURCE_TYPE=$(get_library_source "${LIB_NAME}" 3)

  LIBRARY_RC=$(library_is_downloaded "${LIB_NAME}")

  if [ ${LIBRARY_RC} -eq 0 ]; then
    echo -e "INFO: $1 already downloaded. Source folder found at ${LIB_LOCAL_PATH}" 1>>"${BASEDIR}"/build.log 2>&1
    echo 0
    return
  fi

  if [ "${SOURCE_TYPE}" == "TAG" ]; then
    DOWNLOAD_RC=$(clone_git_repository_with_tag "${SOURCE_REPO_URL}" "${SOURCE_ID}" "${LIB_LOCAL_PATH}")
  else
    DOWNLOAD_RC=$(clone_git_repository_with_commit_id "${SOURCE_REPO_URL}" "${LIB_LOCAL_PATH}" "${SOURCE_ID}")
  fi

  if [ ${DOWNLOAD_RC} -ne 0 ]; then
    echo -e "ERROR: Downloading library $1 failed. Can not get library from ${SOURCE_REPO_URL}\n" 1>>"${BASEDIR}"/build.log 2>&1
    echo ${DOWNLOAD_RC}
  else
    echo -e "\nINFO: $1 library downloaded" 1>>"${BASEDIR}"/build.log 2>&1
    echo 0
  fi
}

#
# 1. custom library index
#
download_custom_library_source() {
  local LIBRARY_NAME="CUSTOM_LIBRARY_$1_NAME"
  local LIBRARY_REPO="CUSTOM_LIBRARY_$1_REPO"
  local LIBRARY_REPO_COMMIT="CUSTOM_LIBRARY_$1_REPO_COMMIT"
  local LIBRARY_REPO_TAG="CUSTOM_LIBRARY_$1_REPO_TAG"

  local SOURCE_REPO_URL=""
  local LIB_NAME="${!LIBRARY_NAME}"
  local LIB_LOCAL_PATH=${BASEDIR}/src/${LIB_NAME}
  local SOURCE_ID=""
  local LIBRARY_RC=""
  local DOWNLOAD_RC=""
  local SOURCE_TYPE=""

  echo -e "DEBUG: Downloading custom library source: ${LIB_NAME}\n" 1>>"${BASEDIR}"/build.log 2>&1

  SOURCE_REPO_URL=${!LIBRARY_REPO}
  if [ -n "${!LIBRARY_REPO_TAG}" ]; then
    SOURCE_ID=${!LIBRARY_REPO_TAG}
    SOURCE_TYPE="TAG"
  else
    SOURCE_ID=${!LIBRARY_REPO_COMMIT}
    SOURCE_TYPE="COMMIT"
  fi

  LIBRARY_RC=$(library_is_downloaded "${LIB_NAME}")

  if [ ${LIBRARY_RC} -eq 0 ]; then
    echo -e "INFO: ${LIB_NAME} already downloaded. Source folder found at ${LIB_LOCAL_PATH}" 1>>"${BASEDIR}"/build.log 2>&1
    echo 0
    return
  fi

  if [ "${SOURCE_TYPE}" == "TAG" ]; then
    DOWNLOAD_RC=$(clone_git_repository_with_tag "${SOURCE_REPO_URL}" "${SOURCE_ID}" "${LIB_LOCAL_PATH}")
  else
    DOWNLOAD_RC=$(clone_git_repository_with_commit_id "${SOURCE_REPO_URL}" "${LIB_LOCAL_PATH}" "${SOURCE_ID}")
  fi

  if [ ${DOWNLOAD_RC} -ne 0 ]; then
    echo -e "ERROR: Downloading custom library ${LIB_NAME} failed. Can not get library from ${SOURCE_REPO_URL}\n" 1>>"${BASEDIR}"/build.log 2>&1
    echo ${DOWNLOAD_RC}
  else
    echo -e "\nINFO: ${LIB_NAME} custom library downloaded" 1>>"${BASEDIR}"/build.log 2>&1
    echo 0
  fi
}

download_gnu_config() {
  local SOURCE_REPO_URL=""
  local LIB_NAME="config"
  local LIB_LOCAL_PATH="${FFMPEG_KIT_TMPDIR}/source/${LIB_NAME}"
  local SOURCE_ID=""
  local DOWNLOAD_RC=""
  local SOURCE_TYPE=""
  REDOWNLOAD_VARIABLE=$(echo "REDOWNLOAD_$LIB_NAME")

  echo -e "DEBUG: Downloading gnu config source.\n" 1>>"${BASEDIR}"/build.log 2>&1

  SOURCE_REPO_URL=$(get_library_source "${LIB_NAME}" 1)
  SOURCE_ID=$(get_library_source "${LIB_NAME}" 2)
  SOURCE_TYPE=$(get_library_source "${LIB_NAME}" 3)

  if [[ -d "${LIB_LOCAL_PATH}" ]]; then
    if [[ ${REDOWNLOAD_VARIABLE} -eq 1 ]]; then
      echo -e "INFO: gnu config already downloaded but re-download requested\n" 1>>"${BASEDIR}"/build.log 2>&1
      rm -rf "${LIB_LOCAL_PATH}" 1>>"${BASEDIR}"/build.log 2>&1
    else
      echo -e "INFO: gnu config already downloaded. Source folder found at ${LIB_LOCAL_PATH}\n" 1>>"${BASEDIR}"/build.log 2>&1
      return
    fi
  fi

  DOWNLOAD_RC=$(clone_git_repository_with_tag "${SOURCE_REPO_URL}" "${SOURCE_ID}" "${LIB_LOCAL_PATH}")

  if [[ ${DOWNLOAD_RC} -ne 0 ]]; then
    echo -e "ERROR: Downloading gnu config failed. Can not get source from ${SOURCE_REPO_URL}\n" 1>>"${BASEDIR}"/build.log 2>&1
    exit 1
  else
    echo -e "\nINFO: gnu config downloaded successfully\n" 1>>"${BASEDIR}"/build.log 2>&1
  fi
}

download_rapidjson() {
  local SOURCE_REPO_URL=""
  local LIB_NAME="rapidjson"
  local LIB_LOCAL_PATH="${FFMPEG_KIT_TMPDIR}/source/${LIB_NAME}"
  local SOURCE_ID=""
  local DOWNLOAD_RC=""
  local SOURCE_TYPE=""
  REDOWNLOAD_VARIABLE=$(echo "REDOWNLOAD_$LIB_NAME")

  echo -e "DEBUG: Downloading rapidjson source.\n" 1>>"${BASEDIR}"/build.log 2>&1

  SOURCE_REPO_URL=$(get_library_source "${LIB_NAME}" 1)
  SOURCE_ID=$(get_library_source "${LIB_NAME}" 2)
  SOURCE_TYPE=$(get_library_source "${LIB_NAME}" 3)

  if [[ -d "${LIB_LOCAL_PATH}" ]]; then
    if [[ ${REDOWNLOAD_VARIABLE} -eq 1 ]]; then
      echo -e "INFO: rapidjson already downloaded but re-download requested\n" 1>>"${BASEDIR}"/build.log 2>&1
      rm -rf "${LIB_LOCAL_PATH}" 1>>"${BASEDIR}"/build.log 2>&1
    else
      echo -e "INFO: rapidjson already downloaded. Source folder found at ${LIB_LOCAL_PATH}\n" 1>>"${BASEDIR}"/build.log 2>&1
      return
    fi
  fi

  if [[ "${SOURCE_TYPE}" == "TAG" ]]; then
    DOWNLOAD_RC=$(clone_git_repository_with_tag "${SOURCE_REPO_URL}" "${SOURCE_ID}" "${LIB_LOCAL_PATH}")
  else
    DOWNLOAD_RC=$(clone_git_repository_with_commit_id "${SOURCE_REPO_URL}" "${LIB_LOCAL_PATH}" "${SOURCE_ID}")
  fi

  if [[ ${DOWNLOAD_RC} -ne 0 ]]; then
    echo -e "ERROR: Downloading rapidjson failed. Can not get source from ${SOURCE_REPO_URL}\n" 1>>"${BASEDIR}"/build.log 2>&1
    exit 1
  else
    echo -e "\nINFO: rapidjson downloaded successfully\n" 1>>"${BASEDIR}"/build.log 2>&1
  fi
}

is_gnu_config_files_up_to_date() {
  echo $(grep aarch64-apple-darwin config.guess | wc -l 2>>"${BASEDIR}"/build.log)
}

get_cpu_count() {
  if [ -n "${BUILD_JOBS}" ]; then
    echo "${BUILD_JOBS}"
  elif [ "$(uname)" == "Darwin" ]; then
    echo $(sysctl -n hw.logicalcpu)
  else
    echo $(nproc)
  fi
}

#
# 1. <lib name>
#
library_is_downloaded() {
  local LOCAL_PATH
  local LIB_NAME=$1
  local FILE_COUNT
  local REDOWNLOAD_VARIABLE
  REDOWNLOAD_VARIABLE=$(echo "REDOWNLOAD_$1" | sed "s/\-/\_/g")

  LOCAL_PATH=${BASEDIR}/src/${LIB_NAME}

  echo -e "DEBUG: Checking if ${LIB_NAME} is already downloaded at ${LOCAL_PATH}\n" 1>>"${BASEDIR}"/build.log 2>&1

  if [ ! -d "${LOCAL_PATH}" ]; then
    echo -e "INFO: ${LOCAL_PATH} directory not found\n" 1>>"${BASEDIR}"/build.log 2>&1
    echo 1
    return
  fi

  FILE_COUNT=$(ls -l "${LOCAL_PATH}" | wc -l)

  if [[ ${FILE_COUNT} -eq 0 ]]; then
    echo -e "INFO: No files found under ${LOCAL_PATH}\n" 1>>"${BASEDIR}"/build.log 2>&1
    echo 1
    return
  fi

  if [[ ${REDOWNLOAD_VARIABLE} -eq 1 ]]; then
    echo -e "INFO: ${LIB_NAME} library already downloaded but re-download requested\n" 1>>"${BASEDIR}"/build.log 2>&1
    rm -rf "${LOCAL_PATH}" 1>>"${BASEDIR}"/build.log 2>&1
    echo 1
  else
    echo -e "INFO: ${LIB_NAME} library already downloaded\n" 1>>"${BASEDIR}"/build.log 2>&1
    echo 0
  fi
}

#
# LIBRARIES THAT INSTALL ONLY HEADERS AND A PACKAGE CONFIG FILE, NO lib DIRECTORY. PRINTS THE NAME OF THE PACKAGE
# CONFIG FILE (WITHOUT .pc) THAT THE RECIPE WRITES INTO THE SHARED pkgconfig DIRECTORY, OR NOTHING FOR OTHER LIBRARIES
#
# 1. <library name>
#
get_header_only_library_package_config_name() {
  case $1 in
  vulkan-headers) echo "vulkan" ;;
  esac
}

library_is_installed() {
  local INSTALL_PATH=$1
  local LIB_NAME=$2
  local HEADER_COUNT
  local LIB_COUNT
  local HEADER_ONLY_PC_NAME

  echo -e "DEBUG: Checking if ${LIB_NAME} is already built and installed at ${INSTALL_PATH}/${LIB_NAME}\n" 1>>"${BASEDIR}"/build.log 2>&1

  if [ ! -d "${INSTALL_PATH}"/"${LIB_NAME}" ]; then
    echo -e "INFO: ${INSTALL_PATH}/${LIB_NAME} directory not found\n" 1>>"${BASEDIR}"/build.log 2>&1
    echo 0
    return
  fi

  HEADER_ONLY_PC_NAME=$(get_header_only_library_package_config_name "${LIB_NAME}")
  if [[ -n ${HEADER_ONLY_PC_NAME} ]]; then
    echo -e "DEBUG: ${LIB_NAME} is a header only library, checking its headers and ${INSTALL_PATH}/pkgconfig/${HEADER_ONLY_PC_NAME}.pc\n" 1>>"${BASEDIR}"/build.log 2>&1

    if [[ -z $(ls -A "${INSTALL_PATH}/${LIB_NAME}/include" 2>/dev/null) ]]; then
      echo -e "INFO: No headers found under ${INSTALL_PATH}/${LIB_NAME}/include\n" 1>>"${BASEDIR}"/build.log 2>&1
      echo 0
      return
    fi

    if [[ ! -f "${INSTALL_PATH}/pkgconfig/${HEADER_ONLY_PC_NAME}.pc" ]]; then
      echo -e "INFO: ${INSTALL_PATH}/pkgconfig/${HEADER_ONLY_PC_NAME}.pc not found\n" 1>>"${BASEDIR}"/build.log 2>&1
      echo 0
      return
    fi

    echo -e "INFO: ${LIB_NAME} header only library is already built and installed\n" 1>>"${BASEDIR}"/build.log 2>&1
    echo 1
    return
  fi

  if [ ! -d "${INSTALL_PATH}/${LIB_NAME}/lib" ] && [ ! -d "${INSTALL_PATH}/${LIB_NAME}/lib64" ]; then
    echo -e "INFO: ${INSTALL_PATH}/${LIB_NAME}/lib{lib64} directory not found\n" 1>>"${BASEDIR}"/build.log 2>&1
    echo 0
    return
  fi

  if [ ! -d "${INSTALL_PATH}"/"${LIB_NAME}"/include ]; then
    echo -e "INFO: ${INSTALL_PATH}/${LIB_NAME}/include directory not found\n" 1>>"${BASEDIR}"/build.log 2>&1
    echo 0
    return
  fi

  HEADER_COUNT=$(ls -l "${INSTALL_PATH}"/"${LIB_NAME}"/include | wc -l)
  LIB_COUNT=$(ls -l ${INSTALL_PATH}/${LIB_NAME}/lib* | wc -l)

  if [[ ${HEADER_COUNT} -eq 0 ]]; then
    echo -e "INFO: No headers found under ${INSTALL_PATH}/${LIB_NAME}/include\n" 1>>"${BASEDIR}"/build.log 2>&1
    echo 0
    return
  fi

  if [[ ${LIB_COUNT} -eq 0 ]]; then
    echo -e "INFO: No libraries found under ${INSTALL_PATH}/${LIB_NAME}/lib{lib64}\n" 1>>"${BASEDIR}"/build.log 2>&1
    echo 0
    return
  fi

  echo -e "INFO: ${LIB_NAME} library is already built and installed\n" 1>>"${BASEDIR}"/build.log 2>&1
  echo 1
}

prepare_inline_sed() {
  local SED_BIN="${SED:-sed}"

  if ! "${SED_BIN}" --version >/dev/null 2>&1; then
    echo -e "ERROR: GNU sed is required. Provide GNU sed via SED= or build inside the project's Nix shell, which includes it\n" 1>&2
    return 1
  fi

  export SED="${SED_BIN}"
  export SED_INLINE="${SED_BIN} -i"
}

to_capital_case() {
  echo "$(echo ${1:0:1} | tr '[a-z]' '[A-Z]')${1:1}"
}

#
# 1. source file
# 2. destination file
#
overwrite_file() {
  rm -f "$2" 2>>"${BASEDIR}"/build.log
  cp "$1" "$2" 2>>"${BASEDIR}"/build.log
}

#
# 1. destination file
# 2. initial content
#
create_file() {
  echo "$2" > "$1" 2>>"${BASEDIR}"/build.log 2>&1
}

#
# 1. destination file
# 2. content to append
#
append_file() {
  echo "$2" >> "$1" 2>>"${BASEDIR}"/build.log 2>&1
}

compare_versions() {
  VERSION_PARTS_1=($(echo $1 | tr "." " "))
  VERSION_PARTS_2=($(echo $2 | tr "." " "))

  for((i=0;(i<${#VERSION_PARTS_1[@]})&&(i<${#VERSION_PARTS_2[@]});i++))
  do

    local CURRENT_PART_1=${VERSION_PARTS_1[$i]}
    local CURRENT_PART_2=${VERSION_PARTS_2[$i]}

    if [[ -z ${CURRENT_PART_1} ]]; then
      CURRENT_PART_1=0
    fi

    if [[ -z ${CURRENT_PART_2} ]]; then
      CURRENT_PART_2=0
    fi

    if [[ CURRENT_PART_1 -gt CURRENT_PART_2 ]]; then
      echo "1"
      return;
    elif [[ CURRENT_PART_1 -lt CURRENT_PART_2 ]]; then
      echo "-1"
      return;
    fi
  done

  echo "0"
  return;
}

#
# 1. command
#
command_exists() {
  local COMMAND=$1
  if [[ -n "$(command -v $COMMAND)" ]]; then
    echo 0
  else
    echo 1
  fi
}

#
# 1. folder path
#
initialize_folder() {
  rm -rf "$1" 1>>"${BASEDIR}"/build.log 2>&1
  if [[ $? -ne 0 ]]; then
    return 1
  fi

  mkdir -p "$1" 1>>"${BASEDIR}"/build.log 2>&1
  if [[ $? -ne 0 ]]; then
    return 1
  fi

  return 0
}

fail_operation() {
  if [[ "$?" -ne 0 ]]; then
    echo -e "failed\n"
    echo -e "See build.log for the details\n"
  fi
}

#
# 1. key
# 2. value
#
generate_custom_version_environment_variables() {
  VERSION_KEY=$(echo "VERSION_$1" | sed "s/\-/\_/g" | tr '[A-Z]' '[a-z]')
  VERSION_VALUE="$2"

  export "${VERSION_KEY}"="${VERSION_VALUE}"

  echo -e "INFO: Custom version env variable generated: ${VERSION_KEY}=${VERSION_VALUE}\n" 1>>"${BASEDIR}"/build.log 2>&1
}
