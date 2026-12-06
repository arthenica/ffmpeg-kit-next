#!/bin/bash

source "${BASEDIR}/scripts/function.sh"

prepare_inline_sed || exit 1

enable_default_web_architectures() {
  ENABLED_ARCHITECTURES[ARCH_WASM32]=1
}

get_ffmpeg_kit_version() {
  local FFMPEG_KIT_VERSION
  FFMPEG_KIT_VERSION=$(sed -n 's/.*FFmpegKitVersion = "\([^"]*\)".*/\1/p' "${BASEDIR}/web/src/FFmpegKitConfig.h" 2>>"${BASEDIR}"/build.log)

  echo "${FFMPEG_KIT_VERSION}"
}

get_build_directory() {
  echo "web-wasm32"
}

get_bundle_directory() {
  echo "bundle-web-wasm32"
}

get_web_linkage_mode() {
  echo "${FFMPEG_KIT_WEB_LINKAGE:-dynamic}"
}

web_linkage_is_static() {
  [[ $(get_web_linkage_mode) == "static" ]]
}

validate_web_linkage_mode() {
  case "$(get_web_linkage_mode)" in
  dynamic | static)
    return 0
    ;;
  *)
    echo -e "\n(*) Invalid web linkage mode '${FFMPEG_KIT_WEB_LINKAGE}'. Use 'dynamic' or 'static'.\n"
    return 1
    ;;
  esac
}

validate_web_ffmpegkit_library() {
  local LIB_DIRECTORY="$1"
  local LIBRARY="libffmpegkit.so"

  if web_linkage_is_static; then
    LIBRARY="libffmpegkit.a"
  fi

  if [[ ! -s "${LIB_DIRECTORY}/${LIBRARY}" ]]; then
    local MESSAGE="ERROR: Web $(get_web_linkage_mode) build requires ${LIB_DIRECTORY}/${LIBRARY}; the file is missing or empty."
    if ! web_linkage_is_static; then
      MESSAGE+=" Dynamic builds require GNU Libtool >= 2.5.4 with Emscripten shared-library support; a static archive cannot satisfy this build."
    fi
    echo -e "\n${MESSAGE}\n" 1>>"${BASEDIR}"/build.log
    return 1
  fi
}

get_target_cpu() {
  echo "wasm32"
}

get_cmake_system_processor() {
  echo "wasm32"
}

get_target() {
  echo "${FFMPEG_KIT_WEB_TARGET:-wasm32-unknown-emscripten}"
}

get_host() {
  echo "${FFMPEG_KIT_WEB_TARGET:-wasm32-unknown-emscripten}"
}

get_meson_target_host_family() {
  echo "emscripten"
}

get_meson_target_cpu_family() {
  echo "wasm32"
}

get_web_pkg_config_libdir() {
  local PKG_CONFIG_LIBDIR_VALUE="${INSTALL_PKG_CONFIG_DIR}"

  if [[ -n ${FFMPEG_KIT_WEB_PKG_CONFIG_LIBDIR:-} ]]; then
    PKG_CONFIG_LIBDIR_VALUE+=":${FFMPEG_KIT_WEB_PKG_CONFIG_LIBDIR}"
  fi

  echo "${PKG_CONFIG_LIBDIR_VALUE}"
}

get_web_thread_cflags() {
  if [[ ${FFMPEG_KIT_WEB_PTHREADS:-1} == "1" ]]; then
    echo "-pthread"
  fi
}

get_web_simd_cflags() {
  if [[ ${FFMPEG_KIT_WEB_RELAXED_SIMD:-0} == "1" ]]; then
    echo "-msimd128 -mrelaxed-simd"
  else
    echo "-msimd128"
  fi
}

get_common_includes() {
  echo ""
}

get_common_cflags() {
  # -sSUPPORT_LONGJMP=wasm: C libraries that use setjmp/longjmp (e.g. libvpx) must
  # use wasm-based SjLj to match the wasm exception handling used by the wrapper and
  # the main module (-fwasm-exceptions). Emscripten forbids mixing wasm exceptions
  # with the default emscripten/JS SjLj, which otherwise leaves emscripten_longjmp
  # undefined at the final link.
  #
  # -sWASM_LEGACY_EXCEPTIONS=0 must also be set here: wasm SjLj emits exception-handling
  # opcodes at compile time, so without this flag the C libraries emit *legacy* EH
  # opcodes (the emscripten default) while the C++ wrapper, the main module, and the
  # link step all emit *new* EH opcodes. Linking the two produces a module that mixes
  # legacy and new exception handling, which the browser refuses to instantiate
  # ("module uses a mix of legacy and new exception handling instructions").
  echo "-fstrict-aliasing -fPIC -DWEB -DFFMPEG_KIT_WEB -sSUPPORT_LONGJMP=wasm -sWASM_LEGACY_EXCEPTIONS=0"
}

get_arch_specific_cflags() {
  echo "-DFFMPEG_KIT_WASM32 -sSUPPORT_LONGJMP=wasm $(get_web_simd_cflags) $(get_web_thread_cflags)"
}

get_size_optimization_cflags() {
  if [[ -z ${FFMPEG_KIT_OPTIMIZED_FOR_SPEED} ]]; then
    local OPTIMIZATION_LEVEL="-O2"
  else
    local OPTIMIZATION_LEVEL="-O3"
  fi

  case $1 in
  ffmpeg)
    echo "${OPTIMIZATION_LEVEL} -ffunction-sections -fdata-sections"
    ;;
  *)
    echo "${OPTIMIZATION_LEVEL} -ffunction-sections -fdata-sections"
    ;;
  esac
}

get_app_specific_cflags() {
  case $1 in
  ffmpeg)
    echo "-Wno-unused-function"
    ;;
  ffmpeg-kit)
    echo "-Wno-unused-function -Wno-pointer-sign -Wno-switch -Wno-deprecated-declarations $(get_package_name_cflag)"
    ;;
  libvpx)
    # clock_gettime / CLOCK_MONOTONIC (used by vpx_ports/vpx_timer.h) are POSIX symbols
    # that Emscripten's musl headers hide under the strict -std=gnu99 in the web CFLAGS.
    # Re-enable the POSIX.1-2001 declarations for this library.
    echo "-D_POSIX_C_SOURCE=200112L -std=gnu99 -Wno-unused-function"
    ;;
  *)
    echo "-std=gnu99 -Wno-unused-function"
    ;;
  esac
}

get_cflags() {
  local ARCH_FLAGS
  local APP_FLAGS
  local COMMON_FLAGS
  local OPTIMIZATION_FLAGS
  local COMMON_INCLUDES

  ARCH_FLAGS=$(get_arch_specific_cflags)
  APP_FLAGS=$(get_app_specific_cflags "$1")
  COMMON_FLAGS=$(get_common_cflags)
  if [[ -z ${FFMPEG_KIT_DEBUG} ]]; then
    OPTIMIZATION_FLAGS=$(get_size_optimization_cflags "$1")
  else
    OPTIMIZATION_FLAGS="${FFMPEG_KIT_DEBUG}"
  fi
  COMMON_INCLUDES=$(get_common_includes)

  echo "${ARCH_FLAGS} ${APP_FLAGS} ${COMMON_FLAGS} ${OPTIMIZATION_FLAGS} ${COMMON_INCLUDES} ${EXTRA_CFLAGS}"
}

get_cxxflags() {
  local OPTIMIZATION_FLAGS
  local BUILD_DATE
  local USES_FFMPEG_KIT_PROTOCOLS

  if [[ -z ${FFMPEG_KIT_DEBUG} ]]; then
    if [[ -z ${FFMPEG_KIT_OPTIMIZED_FOR_SPEED} ]]; then
      OPTIMIZATION_FLAGS="-O2 -ffunction-sections -fdata-sections"
    else
      OPTIMIZATION_FLAGS="-O3 -ffunction-sections -fdata-sections"
    fi
  else
    OPTIMIZATION_FLAGS="${FFMPEG_KIT_DEBUG}"
  fi

  BUILD_DATE="-DFFMPEG_KIT_BUILD_DATE=$(date +%Y%m%d 2>>"${BASEDIR}"/build.log)"
  if [[ -z ${NO_FFMPEG_KIT_PROTOCOLS} ]]; then
    USES_FFMPEG_KIT_PROTOCOLS="-DUSES_FFMPEG_KIT_PROTOCOLS"
  else
    USES_FFMPEG_KIT_PROTOCOLS=""
  fi

  case $1 in
  ffmpeg)
    echo "$(get_arch_specific_cflags) -std=c++17 -fwasm-exceptions -sWASM_LEGACY_EXCEPTIONS=0 ${OPTIMIZATION_FLAGS} ${EXTRA_CXXFLAGS}"
    ;;
  ffmpeg-kit)
    echo "$(get_arch_specific_cflags) -std=c++17 -fPIC -fwasm-exceptions -sWASM_LEGACY_EXCEPTIONS=0 ${OPTIMIZATION_FLAGS} ${EXTRA_CXXFLAGS} ${BUILD_DATE} $(get_package_name_cflag) ${USES_FFMPEG_KIT_PROTOCOLS}"
    ;;
  opencore-amr)
    echo "$(get_arch_specific_cflags) -fwasm-exceptions -sWASM_LEGACY_EXCEPTIONS=0 ${OPTIMIZATION_FLAGS} ${EXTRA_CXXFLAGS}"
    ;;
  zimg)
    echo "$(get_arch_specific_cflags) -std=c++17 -fwasm-exceptions -include exception -sWASM_LEGACY_EXCEPTIONS=0 ${OPTIMIZATION_FLAGS} ${EXTRA_CXXFLAGS}"
    ;;
  *)
    echo "$(get_arch_specific_cflags) -std=c++17 -fwasm-exceptions -sWASM_LEGACY_EXCEPTIONS=0 ${OPTIMIZATION_FLAGS} ${EXTRA_CXXFLAGS}"
    ;;
  esac
}

get_ldflags() {
  local OPTIMIZATION_FLAGS

  if [[ -z ${FFMPEG_KIT_DEBUG} ]]; then
    if [[ -z ${FFMPEG_KIT_OPTIMIZED_FOR_SPEED} ]]; then
      OPTIMIZATION_FLAGS="-O2"
    else
      OPTIMIZATION_FLAGS="-O3"
    fi
  else
    OPTIMIZATION_FLAGS="${FFMPEG_KIT_DEBUG}"
  fi

  # -sSUPPORT_LONGJMP=wasm must match the compile-time setting (see get_common_cflags)
  # so every link step (FFmpeg side modules, the main module) uses wasm-based SjLj.
  # -fwasm-exceptions -sWASM_LEGACY_EXCEPTIONS=0 select the standard wasm exception
  # model at link time, matching how the C++ libraries and the main module are
  # compiled (get_cxxflags). Both are required: the legacy flag picks the EH model,
  # and -fwasm-exceptions makes emcc link the exception-enabled libc++abi variant
  # (the default -noexcept variant omits __cpp_exception, so FFmpeg's configure
  # test links against an exception-using C++ library like rubberband would fail).
  echo "$(get_web_simd_cflags) $(get_web_thread_cflags) -sSUPPORT_LONGJMP=wasm -fwasm-exceptions -sWASM_LEGACY_EXCEPTIONS=0 ${OPTIMIZATION_FLAGS} ${EXTRA_LDFLAGS}"
}

set_toolchain_paths() {
  # CROSS-COMPILING, SO TOOLS THAT RUN ON THE BUILD MACHINE NEED THEIR OWN
  # COMPILER
  set_host_cc "$(command -v clang)"

  export CC=$(command -v emcc)
  export CXX=$(command -v em++)
  export AS="${CC}"
  export AR=$(command -v emar)
  export LD="${CC}"
  export RANLIB=$(command -v emranlib)
  export STRIP=$(command -v emstrip)
  export NM=$(command -v emnm)

  export INSTALL_PKG_CONFIG_DIR="${BASEDIR}/prebuilt/$(get_build_directory)/pkgconfig"
  export LIB_ICONV_PACKAGE_CONFIG_PATH="${INSTALL_PKG_CONFIG_DIR}/libiconv.pc"
  export ZLIB_PACKAGE_CONFIG_PATH="${INSTALL_PKG_CONFIG_DIR}/zlib.pc"

  if [ ! -d "${INSTALL_PKG_CONFIG_DIR}" ]; then
    mkdir -p "${INSTALL_PKG_CONFIG_DIR}" 1>>"${BASEDIR}"/build.log 2>&1
  fi

  if [ ! -f "${LIB_ICONV_PACKAGE_CONFIG_PATH}" ]; then
    create_libiconv_system_package_config
  fi

  if [ ! -f "${ZLIB_PACKAGE_CONFIG_PATH}" ]; then
    create_zlib_system_package_config
  fi
}

copy_web_config_sub() {
  local CONFIG_SOURCE="${FFMPEG_KIT_TMPDIR}/source/config"

  if [[ -f "${CONFIG_SOURCE}/config.guess" && -f "${CONFIG_SOURCE}/config.sub" ]]; then
    overwrite_file "${CONFIG_SOURCE}/config.guess" "${BASEDIR}/web/config.guess" || return 1
    overwrite_file "${CONFIG_SOURCE}/config.sub" "${BASEDIR}/web/config.sub" || return 1
  fi
}

prepare_rapidjson_headers() {
  RAPIDJSON_INCLUDE_BASE="${FFMPEG_KIT_TMPDIR}/source/rapidjson/include"

  if [ ! -d "${RAPIDJSON_INCLUDE_BASE}/rapidjson" ]; then
    echo -e "\nERROR: rapidjson headers not found at ${RAPIDJSON_INCLUDE_BASE}. Run download_rapidjson first.\n" 1>>"${BASEDIR}"/build.log 2>&1
    return 1
  fi

  echo -e "INFO: Using rapidjson headers at ${RAPIDJSON_INCLUDE_BASE}/rapidjson\n" 1>>"${BASEDIR}"/build.log 2>&1
}

create_giflib_package_config() {
  local GIFLIB_VERSION="$1"

  cat >"${INSTALL_PKG_CONFIG_DIR}/giflib.pc" <<EOF
prefix="${LIB_INSTALL_BASE}"/giflib
exec_prefix=\${prefix}
libdir=\${prefix}/lib
includedir=\${prefix}/include

Name: giflib
Description: gif library
Version: ${GIFLIB_VERSION}

Requires:
Libs: -L\${libdir} -lgif
Cflags: -I\${includedir}
EOF
}

create_gmp_package_config() {
  local GMP_VERSION="$1"

  cat >"${INSTALL_PKG_CONFIG_DIR}/gmp.pc" <<EOF
prefix="${LIB_INSTALL_BASE}"/gmp
exec_prefix=\${prefix}
libdir=\${prefix}/lib
includedir=\${prefix}/include

Name: gmp
Description: gnu mp library
Version: ${GMP_VERSION}

Requires:
Libs: -L\${libdir} -lgmp
Cflags: -I\${includedir}
EOF
}

create_gnutls_package_config() {
  local GNUTLS_VERSION="$1"

  cat >"${INSTALL_PKG_CONFIG_DIR}/gnutls.pc" <<EOF
prefix="${LIB_INSTALL_BASE}"/gnutls
exec_prefix=\${prefix}
libdir=\${exec_prefix}/lib
includedir=\${prefix}/include

Name: gnutls
Description: GNU TLS Implementation

Version: ${GNUTLS_VERSION}
Requires: nettle, hogweed
Cflags: -I\${includedir}
Libs: -L\${libdir} -lgnutls
Libs.private: -lgmp
EOF
}

# Convert a space-separated flag string to a meson array literal
to_meson_array() {
  local out=""
  local token
  for token in $1; do
    out+="'${token}', "
  done
  echo "[${out%, }]"
}

create_mason_cross_file() {
  # Unlike autotools, meson ignores the CFLAGS/CXXFLAGS/LDFLAGS environment in
  # cross builds, so the web flags (-fPIC, -pthread, -msimd128, wasm exceptions)
  # must be embedded here or the objects cannot be linked into side modules.
  cat >"$1" <<EOF
[binaries]
c = '$CC'
cpp = '$CXX'
ar = '$AR'
strip = '$STRIP'
pkg-config = 'pkg-config'

[properties]
has_function_printf = true
needs_exe_wrapper = true
pkg_config_libdir = '$(get_web_pkg_config_libdir)'

[host_machine]
system = '$(get_meson_target_host_family)'
cpu_family = '$(get_meson_target_cpu_family)'
cpu = '$(get_cmake_system_processor)'
endian = 'little'

[built-in options]
default_library = 'static'
prefix = '${LIB_INSTALL_PREFIX}'
c_args = $(to_meson_array "${CFLAGS}")
cpp_args = $(to_meson_array "${CXXFLAGS}")
c_link_args = $(to_meson_array "${LDFLAGS}")
cpp_link_args = $(to_meson_array "${LDFLAGS}")
EOF
}

create_freetype_package_config() {
  local FREETYPE_VERSION="$1"

  # No zlib/libbrotlidec requires (unlike Android): web freetype uses Emscripten's
  # zlib port (-sUSE_ZLIB=1, added by the ffmpeg script) and builds without brotli.
  cat >"${INSTALL_PKG_CONFIG_DIR}/freetype2.pc" <<EOF
prefix="${LIB_INSTALL_BASE}"/freetype
exec_prefix=\${prefix}
libdir=\${exec_prefix}/lib
includedir=\${prefix}/include

Name: FreeType 2
URL: https://freetype.org
Description: A free, high-quality, and portable font engine.
Version: ${FREETYPE_VERSION}
Requires: libpng, libbrotlidec, zlib
Libs: -L\${libdir} -lfreetype
Cflags: -I\${includedir}/freetype2
EOF
}

create_fontconfig_package_config() {
  local FONTCONFIG_VERSION="$1"
  local REQUIRES="freetype2 >= 21.0.15, expat >= 2.2.0"

  if [[ ${ENABLED_LIBRARIES[LIBRARY_WEB_LIBICONV]} -eq 1 ]]; then
    REQUIRES+=", libiconv"
  fi

  # No uuid require (unlike Android): fontconfig 2.18 does not use uuid.
  cat >"${INSTALL_PKG_CONFIG_DIR}/fontconfig.pc" <<EOF
prefix="${LIB_INSTALL_BASE}"/fontconfig
exec_prefix=\${prefix}
libdir=\${exec_prefix}/lib
includedir=\${prefix}/include
sysconfdir=\${prefix}/etc
localstatedir=\${prefix}/var
PACKAGE=fontconfig
confdir=\${sysconfdir}/fonts
cachedir=\${localstatedir}/cache/\${PACKAGE}

Name: Fontconfig
Description: Font configuration and customization library
Version: ${FONTCONFIG_VERSION}
Requires: ${REQUIRES}
Libs: -L\${libdir} -lfontconfig
Cflags: -I\${includedir}
EOF
}

create_tesseract_package_config() {
  local TESSERACT_VERSION="$1"

  # No "zlib" in Requires (unlike Android): zlib comes from Emscripten's port and
  # has no .pc; -lc++_shared is dropped because the C++ runtime resolves at the
  # main-module link.
  cat >"${INSTALL_PKG_CONFIG_DIR}/tesseract.pc" <<EOF
prefix="${LIB_INSTALL_BASE}"/tesseract
exec_prefix=\${prefix}
bindir=\${exec_prefix}/bin
datarootdir=\${prefix}/share
datadir=\${datarootdir}
libdir=\${exec_prefix}/lib
includedir=\${prefix}/include

Name: tesseract
Description: An OCR Engine that was developed at HP Labs between 1985 and 1995... and now at Google.
URL: https://github.com/tesseract-ocr/tesseract
Version: ${TESSERACT_VERSION}

Requires: lept, libjpeg, libpng, giflib, libwebp, libtiff-4
Libs: -L\${libdir} -ltesseract
Cflags: -I\${includedir}
EOF
}

create_xvidcore_package_config() {
  local XVIDCORE_VERSION="$1"

  cat >"${INSTALL_PKG_CONFIG_DIR}/xvidcore.pc" <<EOF
prefix="${LIB_INSTALL_BASE}"/xvidcore
exec_prefix=\${prefix}
libdir=\${prefix}/lib
includedir=\${prefix}/include

Name: xvidcore
Description: the main MPEG-4 de-/encoding library
Version: ${XVIDCORE_VERSION}

Requires:
Libs: -L\${libdir}
Cflags: -I\${includedir}
EOF
}

create_libxml2_package_config() {
  local LIBXML2_VERSION="$1"
  local REQUIRES="libiconv, zlib"

  cat >"${INSTALL_PKG_CONFIG_DIR}/libxml-2.0.pc" <<EOF
prefix="${LIB_INSTALL_BASE}"/libxml2
exec_prefix=\${prefix}
libdir=\${exec_prefix}/lib
includedir=\${prefix}/include
modules=1

Name: libXML
Version: ${LIBXML2_VERSION}
Description: libXML library version2.
Requires: ${REQUIRES}
Libs: -L\${libdir} -lxml2
Libs.private: -lm
Cflags: -I\${includedir} -I\${includedir}/libxml2
EOF
}

create_chromaprint_package_config() {
  local CHROMAPRINT_VERSION="$1"

  cat >"${INSTALL_PKG_CONFIG_DIR}/libchromaprint.pc" <<EOF
prefix="${LIB_INSTALL_BASE}"/chromaprint
exec_prefix=\${prefix}
libdir=\${exec_prefix}/lib
includedir=\${prefix}/include

Name: chromaprint
Description: Audio fingerprint library
URL: http://acoustid.org/chromaprint
Version: ${CHROMAPRINT_VERSION}
Libs: -L\${libdir} -lchromaprint
Libs.private: -lm
Cflags: -I\${includedir}
EOF
}

create_snappy_package_config() {
  local SNAPPY_VERSION="$1"

  # No -lz (unlike Android): web snappy builds with -DHAVE_LIBZ=0, and the C++
  # runtime resolves at the main-module link.
  cat >"${INSTALL_PKG_CONFIG_DIR}/snappy.pc" <<EOF
prefix="${LIB_INSTALL_BASE}"/snappy
exec_prefix=\${prefix}
libdir=\${prefix}/lib
includedir=\${prefix}/include

Name: snappy
Description: a fast compressor/decompressor
Version: ${SNAPPY_VERSION}

Requires:
Libs: -L\${libdir} -lsnappy
Cflags: -I\${includedir}
EOF
}

create_soxr_package_config() {
  local SOXR_VERSION="$1"

  cat >"${INSTALL_PKG_CONFIG_DIR}/soxr.pc" <<EOF
prefix="${LIB_INSTALL_BASE}"/soxr
exec_prefix=\${prefix}
libdir=\${prefix}/lib
includedir=\${prefix}/include

Name: soxr
Description: High quality, one-dimensional sample-rate conversion library
Version: ${SOXR_VERSION}

Requires:
Libs: -L\${libdir} -lsoxr
Cflags: -I\${includedir}
EOF
}

create_srt_package_config() {
  local SRT_VERSION="$1"

  cat >"${INSTALL_PKG_CONFIG_DIR}/srt.pc" <<EOF
prefix="${LIB_INSTALL_BASE}"/srt
exec_prefix=\${prefix}
libdir=\${exec_prefix}/lib
includedir=\${prefix}/include

Name: srt
Description: SRT library set
Version: ${SRT_VERSION}

Libs: -L\${libdir} -lsrt
Libs.private:
Cflags: -I\${includedir} -I\${includedir}/srt
Requires.private: openssl libcrypto
EOF
}

create_libmp3lame_package_config() {
  local LAME_VERSION="$1"

  cat >"${INSTALL_PKG_CONFIG_DIR}/libmp3lame.pc" <<EOF
prefix="${LIB_INSTALL_BASE}"/lame
exec_prefix=\${prefix}
libdir=\${exec_prefix}/lib
includedir=\${prefix}/include

Name: libmp3lame
Description: lame mp3 encoder library
Version: ${LAME_VERSION}

Requires:
Libs: -L\${libdir} -lmp3lame
Cflags: -I\${includedir}
EOF
}

create_libiconv_system_package_config() {
  local EMSCRIPTEN_PREFIX="/usr"
  local EMSCRIPTEN_INCLUDE_DIR

  if [[ -n ${CC:-} ]]; then
    EMSCRIPTEN_INCLUDE_DIR=$("${CC}" --print-file-name=include 2>>"${BASEDIR}"/build.log)
    if [[ -n ${EMSCRIPTEN_INCLUDE_DIR} && ${EMSCRIPTEN_INCLUDE_DIR} != "include" ]]; then
      EMSCRIPTEN_PREFIX="${EMSCRIPTEN_INCLUDE_DIR%/include}"
    fi
  fi

  cat >"${INSTALL_PKG_CONFIG_DIR}/libiconv.pc" <<EOF
prefix=${EMSCRIPTEN_PREFIX}
exec_prefix=\${prefix}
libdir=\${exec_prefix}/lib
includedir=\${prefix}/include

Name: libiconv
Description: POSIX iconv API provided by Emscripten musl libc
Version: 0

Libs:
Cflags:
EOF
}

create_zlib_system_package_config() {
  local EMSCRIPTEN_PREFIX="/usr"
  local EMSCRIPTEN_INCLUDE_DIR

  if [[ -n ${CC:-} ]]; then
    EMSCRIPTEN_INCLUDE_DIR=$("${CC}" --print-file-name=include 2>>"${BASEDIR}"/build.log)
    if [[ -n ${EMSCRIPTEN_INCLUDE_DIR} && ${EMSCRIPTEN_INCLUDE_DIR} != "include" ]]; then
      EMSCRIPTEN_PREFIX="${EMSCRIPTEN_INCLUDE_DIR%/include}"
    fi
  fi

  # zlib is not part of Emscripten's libc; it is supplied by the zlib port. The
  # -sUSE_ZLIB=1 flag (emitted here as both cflags and libs) makes Emscripten add
  # the port's headers at compile time and link the port at link time.
  cat >"${INSTALL_PKG_CONFIG_DIR}/zlib.pc" <<EOF
prefix=${EMSCRIPTEN_PREFIX}
exec_prefix=\${prefix}
libdir=\${exec_prefix}/lib
includedir=\${prefix}/include

Name: zlib
Description: zlib compression library provided by the Emscripten zlib port
Version: 1.3.1

Libs: -sUSE_ZLIB=1
Cflags: -sUSE_ZLIB=1
EOF
}

create_ffmpegkit_package_config() {
  local FFMPEGKIT_VERSION="$1"

  cat >"${INSTALL_PKG_CONFIG_DIR}/ffmpeg-kit-next.pc" <<EOF
prefix=${LIB_INSTALL_BASE}/ffmpeg-kit
exec_prefix=\${prefix}
libdir=\${exec_prefix}/lib
includedir=\${prefix}/include

Name: ffmpeg-kit-next
Description: FFmpeg for web applications
Version: ${FFMPEGKIT_VERSION}

Libs: -L\${libdir} -lffmpegkit
Requires: libavdevice, libavfilter, libswscale, libavformat, libavcodec, libswresample, libavutil
Cflags: -I\${includedir}
EOF
}

get_web_bundle_library_search_flags() {
  local lib_dir

  for lib_dir in "${LIB_INSTALL_BASE}"/*/lib; do
    if [[ -d "${lib_dir}" ]]; then
      printf ' -L%s' "${lib_dir}"
    fi
  done
}

# FFmpeg appends -l<lib> once per detected codec, so e.g. -lvpx lands in
# EXTRALIBS-avcodec four times (vp8/vp9 decoder+encoder). Native linkers ignore
# the repeats (lazy archive inclusion), but the web build links FFmpeg libraries
# as -sSIDE_MODULE, which whole-includes static archives, so a repeated -l<lib>
# pulls the same objects multiple times -> duplicate symbols.
#
# Deduplicate the -l<archive> tokens GLOBALLY across all EXTRALIBS lines, keeping
# each on the first line it appears. FFmpeg links each shared lib against the
# combined EXTRALIBS of itself and its dependencies (FFEXTRALIBS), so a token in
# both EXTRALIBS-avcodec and EXTRALIBS-avfilter (e.g. -lwebpmux, pulled via the
# tesseract -> leptonica -> libwebp chain) would whole-include the same archive
# twice in libavfilter.so. Since every side module is combined into the main
# module, each static archive only needs to be whole-included once anywhere; an
# undefined reference in another side module resolves at the main-module link.
# System libs (-lm) and -L search paths are left per-line (harmless when repeated).
# -lz (pulled transitively via libpng's Libs.private) is dropped entirely:
# emscripten gives side modules no system libraries or ports, so -lz cannot
# resolve there. The zlib port is linked into the main module instead (see
# create_web_main_module), which exports its symbols to the side modules.
#
# The global dedup alone still leaves copies across side modules: FFEXTRALIBS
# also pulls in the EXTRALIBS line of every dependency, so libavdevice.so
# whole-included the archives of avfilter, avformat and avcodec, and so on down
# the chain. Every exported function costs a wasm table slot in every pthread
# worker at load time (updateGOT), and the copies took the full bundle to ~99k
# exports (~38k unique), enough to run workers out of memory. So each archive
# on a library's own line is wrapped in $(if $(filter <lib>,$(NAME)),...): it
# expands only while FFmpeg links that library. Libraries above it import the
# symbols from its side module, which is one of their dylink dependencies.
#
# awk exits 0 even when none of its patterns match, so a change in the format of
# config.mak would make the rewrite a silent no-op. The rewritten file is therefore
# checked by a second awk run (verify=1) before it replaces config.mak: the build
# fails if there are no <lib>_FFLIBS lines, a library named by a <lib>_FFLIBS line
# has no EXTRALIBS-<lib>= line (so it was never rewritten), -lz is still listed, an
# archive appears on more than one EXTRALIBS line, or an archive on a library's own
# line is not wrapped for that library. Each problem is written to build.log, and
# config.mak is left unchanged.
rewrite_web_ffmpeg_extralibs() {
  local CONFIG_FILE="$1"
  local REWRITTEN_CONFIG="${CONFIG_FILE}.dedup"

  if [[ ! -f "${CONFIG_FILE}" ]]; then
    echo -e "\n(*) FFmpeg configure did not create ${CONFIG_FILE}, so its EXTRALIBS lines cannot be rewritten.\n" 1>>"${BASEDIR}"/build.log 2>&1
    return 1
  fi

  local EXTRALIBS_AWK='
    function is_archive(flag) {
      return flag ~ /^-l/ && flag != "-lm" && flag != "-lpthread"
    }

    function scope_prefix(owner) {
      return "$(if $(filter " owner ",$(NAME)),"
    }

    function rewrite_extralibs(value, owner,    tokens, count, i, flag, line_seen, result) {
      count = split(value, tokens, " ")
      for (i = 1; i <= count; i++) {
        flag = tokens[i]
        if (flag == "" || flag == "-lz") continue
        if (is_archive(flag)) {
          if (archives[flag]++) continue
          if (owner in libraries) flag = scope_prefix(owner) flag ")"
        } else if (line_seen[flag]++) {
          continue
        }
        result = result (result == "" ? "" : " ") flag
      }
      return result
    }

    function report(problem) {
      print "EXTRALIBS check: " problem
      failed = 1
    }

    function verify_extralibs(value, variable, owner,    prefix, flag, start) {
      prefix = scope_prefix(owner)
      value = " " value
      # An archive can follow a space or the comma inside its Make wrapper.
      while (match(value, /[ ,]-l[^ )]+/)) {
        flag = substr(value, RSTART + 1, RLENGTH - 1)
        if (flag == "-lz") report("-lz is still listed on " variable)
        if (is_archive(flag)) {
          if (archives[flag]++) report(flag " is listed on more than one EXTRALIBS line")
          start = RSTART - length(prefix) + 1
          if ((owner in libraries) && (start < 1 || substr(value, start, length(prefix)) != prefix))
            report(flag " on " variable " is not wrapped in " prefix "...)")
        }
        value = substr(value, RSTART + RLENGTH)
      }
    }

    # Read config.mak twice so library owners are known before handling EXTRALIBS.
    NR == FNR {
      if (match($0, /^[a-z0-9]+_FFLIBS=/)) {
        libraries[substr($0, 1, RLENGTH - length("_FFLIBS="))] = 1
        have_libraries = 1
      }
      next
    }

    /^EXTRALIBS/ {
      equals = index($0, "=")
      variable = substr($0, 1, equals - 1)
      owner = substr(variable, length("EXTRALIBS-") + 1)
      value = substr($0, equals + 1)
      if (verify) {
        # Only the exact "EXTRALIBS-<lib>=" form counts as the line of library <lib>.
        if ($0 ~ /^EXTRALIBS-[a-z0-9]+=/) has_extralibs_line[owner] = 1
        verify_extralibs(value, variable, owner)
      } else if (!index($0, "$(if $(filter ")) {
        # Leave previously scoped lines intact on reruns.
        $0 = substr($0, 1, equals) rewrite_extralibs(value, owner)
      }
    }

    !verify { print }

    END {
      if (verify) {
        if (!have_libraries) report("config.mak has no <lib>_FFLIBS lines")
        # Without its EXTRALIBS-<lib>= line, a library was never rewritten above.
        for (library in libraries) {
          if (!(library in has_extralibs_line)) report("config.mak has no EXTRALIBS-" library "= line")
        }
        exit failed
      }
    }
  '

  # Verify the rewritten config in a fresh AWK process before replacing the original.
  if ! awk "${EXTRALIBS_AWK}" "${CONFIG_FILE}" "${CONFIG_FILE}" >"${REWRITTEN_CONFIG}" 2>>"${BASEDIR}"/build.log ||
     ! awk -v verify=1 "${EXTRALIBS_AWK}" "${REWRITTEN_CONFIG}" "${REWRITTEN_CONFIG}" 1>>"${BASEDIR}"/build.log 2>&1 ||
     ! mv "${REWRITTEN_CONFIG}" "${CONFIG_FILE}" 2>>"${BASEDIR}"/build.log; then
    rm -f "${REWRITTEN_CONFIG}"
    echo -e "\n(*) FFmpeg source transformation \"EXTRALIBS deduplication and scoping\" failed. See the diagnostics above.\n" 1>>"${BASEDIR}"/build.log 2>&1
    return 1
  fi
}

get_web_ffmpeg_external_ldflags() {
  local FFMPEG_PKG_CONFIG_LIBS

  FFMPEG_PKG_CONFIG_LIBS=$(
    PKG_CONFIG_LIBDIR="$(get_web_pkg_config_libdir)" pkg-config --libs --static \
      libavdevice libavfilter libswscale libavformat libavcodec libswresample libavutil \
      2>>"${BASEDIR}"/build.log
  ) || return 1

  printf '%s\n' "${FFMPEG_PKG_CONFIG_LIBS}" | awk '
    {
      for (i = 1; i <= NF; i++) {
        t = $i
        if (t ~ /^-l(avdevice|avfilter|swscale|avformat|avcodec|swresample|avutil)$/) continue
        if (t == "-lstdc++" || t == "-lc++" || t == "-lpthread") continue
        if (t ~ /^-sPTHREAD_POOL_SIZE=/ || t ~ /^-sUSE_ZLIB=/) continue
        if (seen[t]++) continue
        out = (out == "" ? t : out " " t)
      }
    }
    END {
      print out
    }
  '
}

create_web_main_module() {
  local FFMPEG_KIT_MAIN_MODULE_LIB_DIRECTORY="$1"
  local FFMPEG_KIT_MAIN_MODULE_OUTPUT_DIRECTORY="${2:-$1}"
  local FFMPEG_LIB_DIRECTORY="${LIB_INSTALL_BASE}/ffmpeg/lib"
  local FFMPEG_EXTERNAL_LDFLAGS
  local FFMPEG_EXTERNAL_LDFLAGS_ARRAY=()
  local FFMPEG_LIBRARY_SEARCH_FLAGS
  local EXPORTED_RUNTIME_METHODS
  local LINK_INPUTS=()
  local LINK_TRAILER=()
  local MAIN_MODULE_FLAGS=()
  local WEB_LINKAGE_MODE
  local ZLIB_PORT_FLAGS=()

  WEB_LINKAGE_MODE="$(get_web_linkage_mode)"
  validate_web_ffmpegkit_library "${FFMPEG_KIT_MAIN_MODULE_LIB_DIRECTORY}" || return 1

  if web_linkage_is_static; then
    EXPORTED_RUNTIME_METHODS="ccall,cwrap,FS"
    LINK_INPUTS=(
      -Wl,--whole-archive
      "${FFMPEG_KIT_MAIN_MODULE_LIB_DIRECTORY}/libffmpegkit.a"
      -Wl,--no-whole-archive
      -Wl,--start-group
      "${FFMPEG_LIB_DIRECTORY}/libavdevice.a"
      "${FFMPEG_LIB_DIRECTORY}/libavcodec.a"
      "${FFMPEG_LIB_DIRECTORY}/libavfilter.a"
      "${FFMPEG_LIB_DIRECTORY}/libavformat.a"
      "${FFMPEG_LIB_DIRECTORY}/libavutil.a"
      "${FFMPEG_LIB_DIRECTORY}/libswresample.a"
      "${FFMPEG_LIB_DIRECTORY}/libswscale.a"
    )
    LINK_TRAILER=(-Wl,--end-group)
  else
    EXPORTED_RUNTIME_METHODS="ccall,cwrap,FS,callMain"
    MAIN_MODULE_FLAGS=(-sMAIN_MODULE=2)
    LINK_INPUTS=(
      "${FFMPEG_KIT_MAIN_MODULE_LIB_DIRECTORY}/libffmpegkit.so"
      "${FFMPEG_LIB_DIRECTORY}/libavdevice.so"
      "${FFMPEG_LIB_DIRECTORY}/libavcodec.so"
      "${FFMPEG_LIB_DIRECTORY}/libavfilter.so"
      "${FFMPEG_LIB_DIRECTORY}/libavformat.so"
      "${FFMPEG_LIB_DIRECTORY}/libavutil.so"
      "${FFMPEG_LIB_DIRECTORY}/libswresample.so"
      "${FFMPEG_LIB_DIRECTORY}/libswscale.so"
    )
  fi

  echo -e "INFO: Creating libffmpegkit.js and libffmpegkit.wasm ${WEB_LINKAGE_MODE} main module\n" 1>>"${BASEDIR}"/build.log 2>&1

  # Extra diagnostics for --debug builds (FFMPEG_KIT_DEBUG is set by enable_debug):
  # runtime assertions, a stack-overflow guard, and function names in stack traces.
  local DEBUG_FLAGS=""
  if [[ -n ${FFMPEG_KIT_DEBUG} ]]; then
    DEBUG_FLAGS="-sASSERTIONS=2 -sSTACK_OVERFLOW_CHECK=2 -gline-tables-only"
  fi

  FFMPEG_EXTERNAL_LDFLAGS="$(get_web_ffmpeg_external_ldflags)" || return 1
  if [[ -n ${FFMPEG_EXTERNAL_LDFLAGS} ]]; then
    read -r -a FFMPEG_EXTERNAL_LDFLAGS_ARRAY <<<"${FFMPEG_EXTERNAL_LDFLAGS}"
  fi
  FFMPEG_LIBRARY_SEARCH_FLAGS="$(get_web_bundle_library_search_flags)"
  if [[ ${ENABLED_LIBRARIES[LIBRARY_SYSTEM_ZLIB]} -eq 1 ]]; then
    # Emscripten ports cannot be linked into side modules. If FFmpeg or one of
    # its external libraries enabled zlib, link the port into the main module.
    ZLIB_PORT_FLAGS=(-sUSE_ZLIB=1)
  fi

  "${CXX}" \
    $(get_ldflags ffmpeg-kit-wasm) \
    -fwasm-exceptions \
    -sWASM_LEGACY_EXCEPTIONS=0 \
    ${DEBUG_FLAGS} \
    -L"${FFMPEG_KIT_MAIN_MODULE_LIB_DIRECTORY}" \
    -L"${FFMPEG_LIB_DIRECTORY}" \
    ${FFMPEG_LIBRARY_SEARCH_FLAGS} \
    "${MAIN_MODULE_FLAGS[@]}" \
    -sEXPORT_ES6=1 \
    -sMODULARIZE=1 \
    -sEXPORT_NAME=FFmpegKitModule \
    -sPTHREAD_POOL_SIZE=navigator.hardwareConcurrency \
    -sALLOW_MEMORY_GROWTH=1 \
    -sINITIAL_MEMORY=64MB \
    -sMAXIMUM_MEMORY=4GB \
    -sSTACK_SIZE=5MB \
    -sFORCE_FILESYSTEM=1 \
    -sEXPORTED_RUNTIME_METHODS="${EXPORTED_RUNTIME_METHODS}" \
    -sENVIRONMENT=web,worker \
    -sWASM_BIGINT=1 \
    "${ZLIB_PORT_FLAGS[@]}" \
    -lembind \
    -lworkerfs.js \
    -o "${FFMPEG_KIT_MAIN_MODULE_OUTPUT_DIRECTORY}/libffmpegkit.js" \
    "${LINK_INPUTS[@]}" \
    "${FFMPEG_EXTERNAL_LDFLAGS_ARRAY[@]}" \
    "${LINK_TRAILER[@]}" \
    1>>"${BASEDIR}"/build.log 2>&1 || return 1

  local OUTPUT
  for OUTPUT in libffmpegkit.js libffmpegkit.wasm; do
    if [[ ! -s "${FFMPEG_KIT_MAIN_MODULE_OUTPUT_DIRECTORY}/${OUTPUT}" ]]; then
      local MESSAGE="ERROR: Web ${WEB_LINKAGE_MODE} main module is missing or empty: ${FFMPEG_KIT_MAIN_MODULE_OUTPUT_DIRECTORY}/${OUTPUT}"
      echo "${MESSAGE}" 1>>"${BASEDIR}"/build.log
      return 1
    fi
  done

  echo -e "\nINFO: Created libffmpegkit.js and libffmpegkit.wasm ${WEB_LINKAGE_MODE} main module\n" 1>>"${BASEDIR}"/build.log 2>&1

}

copy_web_runtime_license() {
  local LICENSE_NAME="$1"
  local LICENSE_DIRECTORY="$2"
  local LICENSE_FILE="${BASEDIR}/tools/license/LICENSE.${LICENSE_NAME}"

  if [[ ! -f "${LICENSE_FILE}" ]]; then
    echo -e "ERROR: Missing web runtime license file ${LICENSE_FILE}\n" 1>>"${BASEDIR}"/build.log 2>&1
    return 1
  fi

  cp "${LICENSE_FILE}" "${LICENSE_DIRECTORY}/LICENSE.${LICENSE_NAME}" 1>>"${BASEDIR}"/build.log 2>&1 || return 1
  echo -e "DEBUG: Copied the ${LICENSE_NAME} license file successfully\n" 1>>"${BASEDIR}"/build.log 2>&1
}

copy_web_runtime_licenses() {
  local LICENSE_DIRECTORY="$1"

  copy_web_runtime_license "EMSCRIPTEN" "${LICENSE_DIRECTORY}" || return 1
  copy_web_runtime_license "MUSL" "${LICENSE_DIRECTORY}" || return 1

  if [[ ${ENABLED_LIBRARIES[LIBRARY_SYSTEM_ZLIB]} -eq 1 ]]; then
    copy_web_runtime_license "ZLIB" "${LICENSE_DIRECTORY}" || return 1
  fi
}

create_web_bundle() {
  set_toolchain_paths ""

  local FFMPEG_KIT_BUNDLE_ROOT="${BASEDIR}/prebuilt/$(get_bundle_directory)/ffmpeg-kit-next"
  local FFMPEG_KIT_BUNDLE_LIB_DIRECTORY="${FFMPEG_KIT_BUNDLE_ROOT}/lib"
  local FFMPEG_KIT_BUNDLE_DIST_DIRECTORY="${FFMPEG_KIT_BUNDLE_ROOT}/dist"
  local FFMPEG_KIT_BUNDLE_LICENSES_DIRECTORY="${FFMPEG_KIT_BUNDLE_ROOT}/licenses"

  validate_web_ffmpegkit_library "${LIB_INSTALL_BASE}/ffmpeg-kit/lib" || return 1

  initialize_folder "${FFMPEG_KIT_BUNDLE_LIB_DIRECTORY}" || return 1
  initialize_folder "${FFMPEG_KIT_BUNDLE_DIST_DIRECTORY}" || return 1

  if ! web_linkage_is_static; then
    cp -L "${LIB_INSTALL_BASE}/ffmpeg-kit/lib/libffmpegkit.so" "${FFMPEG_KIT_BUNDLE_LIB_DIRECTORY}/libffmpegkit.so" 2>>"${BASEDIR}"/build.log || return 1
    for library in libavdevice libavcodec libavfilter libavformat libavutil libswresample libswscale; do
      cp -L "${LIB_INSTALL_BASE}/ffmpeg/lib/${library}.so" "${FFMPEG_KIT_BUNDLE_LIB_DIRECTORY}/${library}.so" 2>>"${BASEDIR}"/build.log || return 1
    done
  fi

  create_web_main_module "${LIB_INSTALL_BASE}/ffmpeg-kit/lib" "${FFMPEG_KIT_BUNDLE_LIB_DIRECTORY}" || return 1

  # Ship the hand-written JS binding layer plus its TypeScript declarations next to
  # lib/. The worker imports ../lib/libffmpegkit.js, so dist/ and lib/ must remain
  # siblings in the bundle.
  #
  # index.js is a barrel that re-exports from js/src/, and FFmpegKitFactory resolves
  # the worker as ../ffmpegkit.worker.js — so src/ must be copied as a subdirectory
  # of dist/, not flattened into it.
  cp "${BASEDIR}"/web/js/*.js "${BASEDIR}"/web/js/*.d.ts "${FFMPEG_KIT_BUNDLE_DIST_DIRECTORY}" 2>>"${BASEDIR}"/build.log || return 1
  cp -R "${BASEDIR}"/web/js/src "${FFMPEG_KIT_BUNDLE_DIST_DIRECTORY}"/src 2>>"${BASEDIR}"/build.log || return 1
  cp "${BASEDIR}"/web/package.dist.json "${FFMPEG_KIT_BUNDLE_ROOT}/package.json" 2>>"${BASEDIR}"/build.log || return 1

  # COPY THE FFMPEG-KIT LICENSE TO THE BUNDLE ROOT. Uppercase and extensionless
  # so npm/unpkg/GitHub auto-detect it, and kept out of lib/ where the binaries live.
  if [[ ${GPL_ENABLED} == "yes" ]]; then
    cp "${BASEDIR}"/tools/license/LICENSE.GPLv3 "${FFMPEG_KIT_BUNDLE_ROOT}"/LICENSE 1>>"${BASEDIR}"/build.log 2>&1 || return 1
  else
    cp "${BASEDIR}"/LICENSE "${FFMPEG_KIT_BUNDLE_ROOT}"/LICENSE 1>>"${BASEDIR}"/build.log 2>&1 || return 1
  fi

  # COPY EXTERNAL LIBRARY LICENSES INTO licenses/ AS LICENSE.<LIB> (matches the Apple bundle)
  initialize_folder "${FFMPEG_KIT_BUNDLE_LICENSES_DIRECTORY}" || return 1
  copy_web_runtime_licenses "${FFMPEG_KIT_BUNDLE_LICENSES_DIRECTORY}" || return 1

  for library in $(get_common_library_indexes); do
    if [[ ${ENABLED_LIBRARIES[$library]} -eq 1 ]]; then
      local ENABLED_LIBRARY_NAME="$(get_library_name ${library})"
      local ENABLED_LIBRARY_NAME_UPPERCASE=$(echo "${ENABLED_LIBRARY_NAME}" | tr '[a-z]' '[A-Z]')

      RC=$(copy_external_library_license "${library}" "${FFMPEG_KIT_BUNDLE_LICENSES_DIRECTORY}"/LICENSE.${ENABLED_LIBRARY_NAME_UPPERCASE})

      [[ ${RC} -ne 0 ]] && return 1
    fi
  done

  # COPY CUSTOM LIBRARY LICENSES INTO licenses/
  for custom_library_index in "${CUSTOM_LIBRARIES[@]}"; do
    library_name="CUSTOM_LIBRARY_${custom_library_index}_NAME"
    library_name_uppercase=$(echo "${!library_name}" | tr '[a-z]' '[A-Z]')
    relative_license_path="CUSTOM_LIBRARY_${custom_library_index}_LICENSE_FILE"

    cp "${BASEDIR}/src/${!library_name}/${!relative_license_path}" "${FFMPEG_KIT_BUNDLE_LICENSES_DIRECTORY}/LICENSE.${library_name_uppercase}" 1>>"${BASEDIR}"/build.log 2>&1 || return 1
  done

  # COPY THE SOURCE MANIFEST TO THE BUNDLE ROOT
  cp "${BASEDIR}"/tools/source/SOURCE "${FFMPEG_KIT_BUNDLE_ROOT}"/SOURCE 1>>"${BASEDIR}"/build.log 2>&1 || return 1
}
