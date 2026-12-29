#!/bin/bash

source "${BASEDIR}/scripts/function.sh"

export FFMPEG_LIBS=("libavcodec" "libavdevice" "libavfilter" "libavformat" "libavutil" "libswresample" "libswscale")

get_ffmpeg_kit_version() {
  local FFMPEG_KIT_VERSION=$(sed -n 's/.*const FFmpegKitVersion.*@"\([^"]*\)".*/\1/p' "${BASEDIR}"/apple/src/FFmpegKitConfig.m)

  echo "${FFMPEG_KIT_VERSION}"
}

get_external_library_version() {
  local library_version=$(grep Version "${BASEDIR}"/prebuilt/"$(get_build_directory)"/pkgconfig/"$1".pc 2>>"${BASEDIR}"/build.log | sed 's/Version://g;s/\ //g')

  echo "${library_version}"
}

#
# 1. architecture index
#
disable_ios_architecture_not_supported_on_detected_sdk_version() {
  local ARCH_NAME=$(get_arch_name $1)

  case ${ARCH_NAME} in
  armv7 | armv7s | i386)

    # SUPPORTED UNTIL IOS SDK 10.3.1, AND REMOVED FROM MODERN XCODE SDKS
    if [[ $(compare_versions "$DETECTED_IOS_SDK_VERSION" "10.3.1") -le 0 ]] && [[ $(compare_versions "$IOS_MIN_VERSION" "10.3.1") -le 0 ]]; then
      local SUPPORTED=1
    else
      local SUPPORTED=0
    fi
    ;;
  arm64e)

    # INTRODUCED IN IOS SDK 10.1
    if [[ $(compare_versions "$DETECTED_IOS_SDK_VERSION" "10.1") -ge 1 ]]; then
      local SUPPORTED=1
    else
      local SUPPORTED=0
    fi
    ;;
  x86-64-mac-catalyst)

    # INTRODUCED IN IOS SDK 13.0
    if [[ $(compare_versions "$DETECTED_IOS_SDK_VERSION" "13.0") -ge 1 ]]; then
      local SUPPORTED=1
    else
      local SUPPORTED=0
    fi
    ;;
  arm64-mac-catalyst)

    # INTRODUCED IN IOS SDK 14.0
    if [[ $(compare_versions "$DETECTED_IOS_SDK_VERSION" "14.0") -ge 1 ]]; then
      local SUPPORTED=1
    else
      local SUPPORTED=0
    fi
    ;;
  arm64-simulator)

    # INTRODUCED IN IOS SDK 14.0
    if [[ $(compare_versions "$DETECTED_IOS_SDK_VERSION" "14.0") -ge 1 ]]; then
      local SUPPORTED=1
    else
      local SUPPORTED=0
    fi
    ;;
  *)
    local SUPPORTED=1
    ;;
  esac

  if [[ ${SUPPORTED} -ne 1 ]]; then
    if [[ -z ${BUILD_FORCE} ]]; then
      echo -e "INFO: Disabled ${ARCH_NAME} architecture which is not supported with Min iOS Target $IOS_MIN_VERSION and Min Mac Catalyst Target $MAC_CATALYST_MIN_VERSION on iOS SDK $DETECTED_IOS_SDK_VERSION\n" 1>>"${BASEDIR}"/build.log 2>&1
      disable_arch "${ARCH_NAME}"
    fi
  fi
}

#
# 1. architecture index
#
disable_tvos_architecture_not_supported_on_detected_sdk_version() {
  local ARCH_NAME=$(get_arch_name $1)

  case ${ARCH_NAME} in
  arm64-simulator)

    # INTRODUCED IN TVOS SDK 14.0
    if [[ $(compare_versions "$DETECTED_TVOS_SDK_VERSION" "14.0") -ge 1 ]]; then
      local SUPPORTED=1
    else
      local SUPPORTED=0
    fi
    ;;
  *)
    local SUPPORTED=1
    ;;
  esac

  if [[ ${SUPPORTED} -ne 1 ]]; then
    if [[ -z ${BUILD_FORCE} ]]; then
      echo -e "INFO: Disabled ${ARCH_NAME} architecture which is not supported on tvOS SDK $DETECTED_TVOS_SDK_VERSION\n" 1>>"${BASEDIR}"/build.log 2>&1
      disable_arch "${ARCH_NAME}"
    fi
  fi
}

#
# 1. architecture index
#
disable_macos_architecture_not_supported_on_detected_sdk_version() {
  local ARCH_NAME=$(get_arch_name $1)

  case ${ARCH_NAME} in
  arm64)

    # INTRODUCED IN MACOS SDK 11.0
    if [[ $(compare_versions "$DETECTED_MACOS_SDK_VERSION" "11.0") -ge 1 ]]; then
      local SUPPORTED=1
    else
      local SUPPORTED=0
    fi
    ;;
  *)
    local SUPPORTED=1
    ;;
  esac

  if [[ ${SUPPORTED} -ne 1 ]]; then
    if [[ -z ${BUILD_FORCE} ]]; then
      echo -e "INFO: Disabled ${ARCH_NAME} architecture which is not supported on macOS SDK $DETECTED_MACOS_SDK_VERSION\n" 1>>"${BASEDIR}"/build.log 2>&1
      disable_arch "${ARCH_NAME}"
    fi
  fi
}

#
# 1. architecture index
#
disable_visionos_architecture_not_supported_on_detected_sdk_version() {
  local ARCH_NAME=$(get_arch_name $1)

  # arm64 and arm64-simulator are both supported since visionOS (xros) SDK 1.0
  case ${ARCH_NAME} in
  *)
    local SUPPORTED=1
    ;;
  esac

  if [[ ${SUPPORTED} -ne 1 ]]; then
    if [[ -z ${BUILD_FORCE} ]]; then
      echo -e "INFO: Disabled ${ARCH_NAME} architecture which is not supported on visionOS SDK $DETECTED_VISIONOS_SDK_VERSION\n" 1>>"${BASEDIR}"/build.log 2>&1
      disable_arch "${ARCH_NAME}"
    fi
  fi
}

disable_tvos_videotoolbox_on_not_supported_sdk_version() {

  # INTRODUCED IN TVOS SDK 10.2
  if [[ $(compare_versions "$TVOS_MIN_VERSION" "10.2") -lt 0 ]]; then
    set_library "tvos-videotoolbox" 0
    echo -e "INFO: Disabled tvos-videotoolbox which is not supported on tvOS SDK $TVOS_MIN_VERSION\n" 1>>"${BASEDIR}"/build.log 2>&1
  fi
}

build_apple_architecture_variant_strings() {
  export ALL_IOS_ARCHITECTURES="$(get_apple_architectures_for_variant "${ARCH_VAR_IOS}")"
  export IPHONEOS_ARCHITECTURES="$(get_apple_architectures_for_variant "${ARCH_VAR_IPHONEOS}")"
  export IPHONE_SIMULATOR_ARCHITECTURES="$(get_apple_architectures_for_variant "${ARCH_VAR_IPHONESIMULATOR}")"
  export MAC_CATALYST_ARCHITECTURES="$(get_apple_architectures_for_variant "${ARCH_VAR_MAC_CATALYST}")"
  export ALL_TVOS_ARCHITECTURES="$(get_apple_architectures_for_variant "${ARCH_VAR_TVOS}")"
  export APPLETVOS_ARCHITECTURES="$(get_apple_architectures_for_variant "${ARCH_VAR_APPLETVOS}")"
  export APPLETV_SIMULATOR_ARCHITECTURES="$(get_apple_architectures_for_variant "${ARCH_VAR_APPLETVSIMULATOR}")"
  export MACOSX_ARCHITECTURES="$(get_apple_architectures_for_variant "${ARCH_VAR_MACOS}")"
  export ALL_VISIONOS_ARCHITECTURES="$(get_apple_architectures_for_variant "${ARCH_VAR_VISIONOS}")"
  export XROS_ARCHITECTURES="$(get_apple_architectures_for_variant "${ARCH_VAR_XROS}")"
  export XRSIMULATOR_ARCHITECTURES="$(get_apple_architectures_for_variant "${ARCH_VAR_XRSIMULATOR}")"
}

#
# 1. architecture variant
#
# DEPENDS TARGET_ARCH_LIST VARIABLE
#
is_apple_architecture_variant_supported() {
  local ARCHITECTURE_VARIANT="$1"
  local TARGET_ARCHITECTURES=("$(get_apple_architectures_for_variant "${ARCHITECTURE_VARIANT}")")
  local SUPPORTED="0"

  for ARCH in "${TARGET_ARCH_LIST[@]}"; do
    if [[ " ${TARGET_ARCHITECTURES[*]} " == *" ${ARCH} "* ]]; then
      SUPPORTED="1"
    fi
  done

  echo "${SUPPORTED}"
}

#
# 1. architecture variant
#
# DEPENDS TARGET_ARCH_LIST VARIABLE
#
create_ffmpeg_universal_library() {
  local ARCHITECTURE_VARIANT="$1"
  local TARGET_ARCHITECTURES=("$(get_apple_architectures_for_variant "${ARCHITECTURE_VARIANT}")")
  local LIBRARY_NAME="ffmpeg"
  local UNIVERSAL_LIBRARY_DIRECTORY="${BASEDIR}/.tmp/$(get_universal_library_directory "${ARCHITECTURE_VARIANT}")"
  local FFMPEG_UNIVERSAL_LIBRARY_DIRECTORY="${UNIVERSAL_LIBRARY_DIRECTORY}/${LIBRARY_NAME}"
  local LIPO="$(xcrun --sdk "$(get_default_sdk_name)" -f lipo)"

  if [[ $(is_apple_architecture_variant_supported "${ARCHITECTURE_VARIANT}") -eq 0 ]]; then

    # THERE ARE NO ARCHITECTURES ENABLED FOR THIS LIBRARY TYPE
    return
  fi

  # INITIALIZE UNIVERSAL LIBRARY DIRECTORY
  initialize_folder "${FFMPEG_UNIVERSAL_LIBRARY_DIRECTORY}"
  initialize_folder "${FFMPEG_UNIVERSAL_LIBRARY_DIRECTORY}/include"
  initialize_folder "${FFMPEG_UNIVERSAL_LIBRARY_DIRECTORY}/lib"

  local FFMPEG_DEFAULT_BUILD_PATH="${BASEDIR}/prebuilt/$(get_default_build_directory)/ffmpeg"

  # COPY HEADER FILES
  cp -r "${FFMPEG_DEFAULT_BUILD_PATH}"/include/* "${FFMPEG_UNIVERSAL_LIBRARY_DIRECTORY}"/include 1>>"${BASEDIR}"/build.log 2>&1 || exit 1
  cp "${FFMPEG_DEFAULT_BUILD_PATH}"/include/config.h "${FFMPEG_UNIVERSAL_LIBRARY_DIRECTORY}"/include 1>>"${BASEDIR}"/build.log 2>&1 || exit 1

  for FFMPEG_LIB in "${FFMPEG_LIBS[@]}"; do
    local FFMPEG_LIB_UNIVERSAL_LIBRARY_PATH="${FFMPEG_UNIVERSAL_LIBRARY_DIRECTORY}/lib/${FFMPEG_LIB}.dylib"

    LIPO_COMMAND="${LIPO} -create"

    for ARCH in "${TARGET_ARCH_LIST[@]}"; do
      if [[ " ${TARGET_ARCHITECTURES[*]} " == *" ${ARCH} "* ]]; then
        local FULL_LIBRARY_PATH="${BASEDIR}/prebuilt/$(get_build_directory)/${LIBRARY_NAME}/lib/${FFMPEG_LIB}.$(get_ffmpeg_library_version ${FFMPEG_LIB}).dylib"
        LIPO_COMMAND+=" ${FULL_LIBRARY_PATH}"
      fi
    done

    LIPO_COMMAND+=" -output ${FFMPEG_LIB_UNIVERSAL_LIBRARY_PATH}"

    ${LIPO_COMMAND} 1>>"${BASEDIR}"/build.log 2>&1

    [[ $? -ne 0 ]] && exit_universal_library "${FFMPEG_LIB}"

  done

  # COPY UNIVERSAL LIBRARY LICENSES
  if [[ ${GPL_ENABLED} == "yes" ]]; then
    cp "${BASEDIR}"/tools/license/LICENSE.GPLv3 "${FFMPEG_UNIVERSAL_LIBRARY_DIRECTORY}"/LICENSE 1>>"${BASEDIR}"/build.log 2>&1 || exit 1
  else
    cp "${BASEDIR}"/LICENSE "${FFMPEG_UNIVERSAL_LIBRARY_DIRECTORY}"/LICENSE 1>>"${BASEDIR}"/build.log 2>&1 || exit 1
  fi
  for library in $(get_common_library_indexes); do
    if [[ ${ENABLED_LIBRARIES[$library]} -eq 1 ]]; then
        local ENABLED_LIBRARY_NAME="$(get_library_name ${library})"
        local ENABLED_LIBRARY_NAME_UPPERCASE=$(echo "${ENABLED_LIBRARY_NAME}" | tr '[a-z]' '[A-Z]')

        RC=$(copy_external_library_license "${library}" "${FFMPEG_UNIVERSAL_LIBRARY_DIRECTORY}"/LICENSE.${ENABLED_LIBRARY_NAME_UPPERCASE})

        [[ ${RC} -ne 0 ]] && exit_universal_library "${LIBRARY_NAME}"

        RC=$(copy_bundled_license_files "${ENABLED_LIBRARY_NAME}" "${FFMPEG_UNIVERSAL_LIBRARY_DIRECTORY}" uppercase)

        [[ ${RC} -ne 0 ]] && exit_universal_library "${LIBRARY_NAME}"
    fi
  done

  # COPY CUSTOM LIBRARY LICENSES
  for custom_library_index in "${CUSTOM_LIBRARIES[@]}"; do
    library_name="CUSTOM_LIBRARY_${custom_library_index}_NAME"
    library_name_uppercase=$(echo "${!library_name}" | tr '[a-z]' '[A-Z]')
    relative_license_path="CUSTOM_LIBRARY_${custom_library_index}_LICENSE_FILE"

    destination_license_path="${FFMPEG_UNIVERSAL_LIBRARY_DIRECTORY}/LICENSE.${library_name_uppercase}"

    cp "${BASEDIR}/src/${!library_name}/${!relative_license_path}" "${destination_license_path}" 1>>"${BASEDIR}"/build.log 2>&1

    RC=$?

    if [[ ${RC} -ne 0 ]]; then
      echo -e "ERROR: Failed to copy the license file of custom library ${!library_name}\n" 1>>"${BASEDIR}"/build.log 2>&1
      exit 1
    fi

    echo -e "DEBUG: Copied the license file of custom library ${!library_name} successfully\n" 1>>"${BASEDIR}"/build.log 2>&1
  done

  echo -e "DEBUG: ${LIBRARY_NAME} universal library built for $(get_apple_architecture_variant "${ARCHITECTURE_VARIANT}") platform successfully\n" 1>>"${BASEDIR}"/build.log 2>&1
}

#
# 1. architecture variant
#
# DEPENDS TARGET_ARCH_LIST VARIABLE
#
create_ffmpeg_kit_universal_library() {
  local ARCHITECTURE_VARIANT="$1"
  local TARGET_ARCHITECTURES=("$(get_apple_architectures_for_variant "${ARCHITECTURE_VARIANT}")")
  local LIBRARY_NAME="ffmpeg-kit"
  local UNIVERSAL_LIBRARY_DIRECTORY="${BASEDIR}/.tmp/$(get_universal_library_directory "${ARCHITECTURE_VARIANT}")"
  local FFMPEG_KIT_UNIVERSAL_LIBRARY_DIRECTORY="${UNIVERSAL_LIBRARY_DIRECTORY}/${LIBRARY_NAME}"
  local LIPO="$(xcrun --sdk "$(get_default_sdk_name)" -f lipo)"

  if [[ $(is_apple_architecture_variant_supported "${ARCHITECTURE_VARIANT}") -eq 0 ]]; then

    # THERE ARE NO ARCHITECTURES ENABLED FOR THIS LIBRARY TYPE
    return
  fi

  # INITIALIZE UNIVERSAL LIBRARY DIRECTORY
  initialize_folder "${FFMPEG_KIT_UNIVERSAL_LIBRARY_DIRECTORY}"
  initialize_folder "${FFMPEG_KIT_UNIVERSAL_LIBRARY_DIRECTORY}/include"
  initialize_folder "${FFMPEG_KIT_UNIVERSAL_LIBRARY_DIRECTORY}/lib"

  local FFMPEG_KIT_DEFAULT_BUILD_PATH="${BASEDIR}/prebuilt/$(get_default_build_directory)/ffmpeg-kit"

  # COPY HEADER FILES
  cp -r "${FFMPEG_KIT_DEFAULT_BUILD_PATH}"/include/* "${FFMPEG_KIT_UNIVERSAL_LIBRARY_DIRECTORY}"/include 1>>"${BASEDIR}"/build.log 2>&1 || exit 1

  local FFMPEG_KIT_UNIVERSAL_LIBRARY_PATH="${FFMPEG_KIT_UNIVERSAL_LIBRARY_DIRECTORY}/lib/libffmpegkit.dylib"

  LIPO_COMMAND="${LIPO} -create"

  for ARCH in "${TARGET_ARCH_LIST[@]}"; do
    if [[ " ${TARGET_ARCHITECTURES[*]} " == *" ${ARCH} "* ]]; then
      local FULL_LIBRARY_PATH="${BASEDIR}/prebuilt/$(get_build_directory)/${LIBRARY_NAME}/lib/libffmpegkit.dylib"
      LIPO_COMMAND+=" ${FULL_LIBRARY_PATH}"
    fi
  done

  LIPO_COMMAND+=" -output ${FFMPEG_KIT_UNIVERSAL_LIBRARY_PATH}"

  ${LIPO_COMMAND} 1>>"${BASEDIR}"/build.log 2>&1

  [[ $? -ne 0 ]] && exit_universal_library "${LIBRARY_NAME}"

  # COPY UNIVERSAL LIBRARY LICENSES
  if [[ ${GPL_ENABLED} == "yes" ]]; then
    cp "${BASEDIR}"/tools/license/LICENSE.GPLv3 "${FFMPEG_KIT_UNIVERSAL_LIBRARY_DIRECTORY}"/LICENSE 1>>"${BASEDIR}"/build.log 2>&1 || exit 1
  else
    cp "${BASEDIR}"/LICENSE "${FFMPEG_KIT_UNIVERSAL_LIBRARY_DIRECTORY}"/LICENSE 1>>"${BASEDIR}"/build.log 2>&1 || exit 1
  fi

  cp "${BASEDIR}"/tools/source/SOURCE "${FFMPEG_KIT_UNIVERSAL_LIBRARY_DIRECTORY}"/SOURCE 1>>"${BASEDIR}"/build.log 2>&1 || exit 1

  echo -e "DEBUG: ${LIBRARY_NAME} universal library built for $(get_apple_architecture_variant "${ARCHITECTURE_VARIANT}") platform successfully\n" 1>>"${BASEDIR}"/build.log 2>&1
}

#
# 1. architecture variant
#
create_ffmpeg_framework() {
  local ARCHITECTURE_VARIANT="$1"
  local LIBRARY_NAME="ffmpeg"
  local UNIVERSAL_LIBRARY_DIRECTORY="${BASEDIR}/.tmp/$(get_universal_library_directory "${ARCHITECTURE_VARIANT}")"
  local FFMPEG_UNIVERSAL_LIBRARY_PATH="${UNIVERSAL_LIBRARY_DIRECTORY}/${LIBRARY_NAME}"

  if [[ $(is_apple_architecture_variant_supported "${ARCHITECTURE_VARIANT}") -eq 0 ]]; then

    # THERE ARE NO ARCHITECTURES ENABLED FOR THIS LIBRARY TYPE
    return
  fi

  for FFMPEG_LIB in "${FFMPEG_LIBS[@]}"; do
    local FFMPEG_LIB_UPPERCASE=$(echo "${FFMPEG_LIB}" | tr '[a-z]' '[A-Z]')
    local CAPITAL_CASE_FFMPEG_LIB_NAME=$(to_capital_case "${FFMPEG_LIB}")

    # EXTRACT FFMPEG VERSION
    local FFMPEG_LIB_VERSION="$(get_ffmpeg_library_version $FFMPEG_LIB)"

    # INITIALIZE FRAMEWORK DIRECTORY
    local FFMPEG_LIB_FRAMEWORK_PATH="${BASEDIR}/prebuilt/$(get_framework_directory "${ARCHITECTURE_VARIANT}")/${FFMPEG_LIB}.framework"
    initialize_folder "${FFMPEG_LIB_FRAMEWORK_PATH}"

    if [[ ${ARCHITECTURE_VARIANT} -eq ${ARCH_VAR_MAC_CATALYST} ]] || [[ ${ARCHITECTURE_VARIANT} -eq ${ARCH_VAR_MACOS} ]]; then

      # VERSIONED FRAMEWORK

      local FFMPEG_LIB_FRAMEWORK_RESOURCE_PATH="${FFMPEG_LIB_FRAMEWORK_PATH}/Versions/A/Resources"

      initialize_folder "${FFMPEG_LIB_FRAMEWORK_PATH}/Versions/A/Headers"
      initialize_folder "${FFMPEG_LIB_FRAMEWORK_PATH}/Versions/A/Resources"

      # LINK CURRENT VERSION
      ln -s "A" "${FFMPEG_LIB_FRAMEWORK_PATH}/Versions/Current" 1>>"${BASEDIR}"/build.log 2>&1 || exit 1
      ln -s "Versions/Current/Headers" "${FFMPEG_LIB_FRAMEWORK_PATH}/Headers" 1>>"${BASEDIR}"/build.log 2>&1 || exit 1
      ln -s "Versions/Current/Resources" "${FFMPEG_LIB_FRAMEWORK_PATH}/Resources" 1>>"${BASEDIR}"/build.log 2>&1 || exit 1
      ln -s "Versions/Current/${FFMPEG_LIB}" "${FFMPEG_LIB_FRAMEWORK_PATH}/${FFMPEG_LIB}" 1>>"${BASEDIR}"/build.log 2>&1 || exit 1

      # COPY HEADER FILES
      cp -r "${FFMPEG_UNIVERSAL_LIBRARY_PATH}/include/${FFMPEG_LIB}"/* "${FFMPEG_LIB_FRAMEWORK_PATH}/Versions/A/Headers" 1>>"${BASEDIR}"/build.log 2>&1 || exit 1

      # COPY LIBRARY FILE
      cp "${FFMPEG_UNIVERSAL_LIBRARY_PATH}/lib/${FFMPEG_LIB}.dylib" "${FFMPEG_LIB_FRAMEWORK_PATH}/Versions/A/${FFMPEG_LIB}" 1>>"${BASEDIR}"/build.log 2>&1 || exit 1

    else

      # DEFAULT FRAMEWORK

      local FFMPEG_LIB_FRAMEWORK_RESOURCE_PATH="${FFMPEG_LIB_FRAMEWORK_PATH}"

      initialize_folder "${FFMPEG_LIB_FRAMEWORK_PATH}/Headers"

      # COPY HEADER FILES
      cp -r "${FFMPEG_UNIVERSAL_LIBRARY_PATH}/include/${FFMPEG_LIB}"/* "${FFMPEG_LIB_FRAMEWORK_PATH}"/Headers 1>>"${BASEDIR}"/build.log 2>&1 || exit 1

      # COPY LIBRARY FILE
      cp "${FFMPEG_UNIVERSAL_LIBRARY_PATH}/lib/${FFMPEG_LIB}.dylib" "${FFMPEG_LIB_FRAMEWORK_PATH}/${FFMPEG_LIB}" 1>>"${BASEDIR}"/build.log 2>&1 || exit 1

    fi

    # COPY FRAMEWORK LICENSES
    if [[ "${GPL_ENABLED}" == "yes" ]]; then
      cp "${BASEDIR}"/tools/license/LICENSE.GPLv3 "${FFMPEG_LIB_FRAMEWORK_RESOURCE_PATH}/LICENSE" 1>>"${BASEDIR}"/build.log 2>&1 || exit 1
    else
      cp "${BASEDIR}"/LICENSE "${FFMPEG_LIB_FRAMEWORK_RESOURCE_PATH}/LICENSE" 1>>"${BASEDIR}"/build.log 2>&1 || exit 1
    fi

    # COPY EXTERNAL LIBRARY LICENSES
    if [[ "${FFMPEG_LIB}" == "libavcodec" ]]; then
      for library in $(get_common_library_indexes); do
        if [[ ${ENABLED_LIBRARIES[$library]} -eq 1 ]]; then
            local ENABLED_LIBRARY_NAME="$(get_library_name ${library})"
            local ENABLED_LIBRARY_NAME_UPPERCASE=$(echo "${ENABLED_LIBRARY_NAME}" | tr '[a-z]' '[A-Z]')

            RC=$(copy_external_library_license "${library}" ${FFMPEG_LIB_FRAMEWORK_RESOURCE_PATH}/LICENSE.${ENABLED_LIBRARY_NAME_UPPERCASE})

            [[ ${RC} -ne 0 ]] && exit_universal_library "${LIBRARY_NAME}"

            RC=$(copy_bundled_license_files "${ENABLED_LIBRARY_NAME}" "${FFMPEG_LIB_FRAMEWORK_RESOURCE_PATH}" uppercase)

            [[ ${RC} -ne 0 ]] && exit_universal_library "${LIBRARY_NAME}"
        fi
      done

      # COPY CUSTOM LIBRARY LICENSES
      for custom_library_index in "${CUSTOM_LIBRARIES[@]}"; do
        library_name="CUSTOM_LIBRARY_${custom_library_index}_NAME"
        library_name_uppercase=$(echo "${!library_name}" | tr '[a-z]' '[A-Z]')
        relative_license_path="CUSTOM_LIBRARY_${custom_library_index}_LICENSE_FILE"

        destination_license_path="${FFMPEG_LIB_FRAMEWORK_RESOURCE_PATH}/LICENSE.${ENABLED_LIBRARY_NAME_UPPERCASE}"

        cp "${BASEDIR}/src/${!library_name}/${!relative_license_path}" "${destination_license_path}" 1>>"${BASEDIR}"/build.log 2>&1

        RC=$?

        if [[ ${RC} -ne 0 ]]; then
          echo -e "ERROR: Failed to copy the license file of custom library ${!library_name}\n" 1>>"${BASEDIR}"/build.log 2>&1
          exit 1
        fi

        echo -e "DEBUG: Copied the license file of custom library ${!library_name} successfully\n" 1>>"${BASEDIR}"/build.log 2>&1
      done
    fi

    build_info_plist "${FFMPEG_LIB_FRAMEWORK_RESOURCE_PATH}/Info.plist" "${FFMPEG_LIB}" "com.arthenica.ffmpegkit.${CAPITAL_CASE_FFMPEG_LIB_NAME}" "${FFMPEG_LIB_VERSION}" "${FFMPEG_LIB_VERSION}" "${ARCHITECTURE_VARIANT}"

    echo -e "DEBUG: ${FFMPEG_LIB} framework built for $(get_apple_architecture_variant "${ARCHITECTURE_VARIANT}") platform successfully\n" 1>>"${BASEDIR}"/build.log 2>&1
  done
}

#
# 1. architecture variant
#
create_ffmpeg_kit_framework() {
  local ARCHITECTURE_VARIANT="$1"
  local LIBRARY_NAME="ffmpeg-kit"
  local UNIVERSAL_LIBRARY_DIRECTORY="${BASEDIR}/.tmp/$(get_universal_library_directory "${ARCHITECTURE_VARIANT}")"
  local FFMPEG_KIT_UNIVERSAL_LIBRARY_DIRECTORY="${UNIVERSAL_LIBRARY_DIRECTORY}/${LIBRARY_NAME}"

  if [[ $(is_apple_architecture_variant_supported "${ARCHITECTURE_VARIANT}") -eq 0 ]]; then

    # THERE ARE NO ARCHITECTURES ENABLED FOR THIS LIBRARY TYPE
    return
  fi

  local FFMPEG_KIT_VERSION=$(get_ffmpeg_kit_version)

  # INITIALIZE FRAMEWORK DIRECTORY
  local FFMPEG_KIT_FRAMEWORK_PATH="${BASEDIR}/prebuilt/$(get_framework_directory "${ARCHITECTURE_VARIANT}")/ffmpegkit.framework"
  initialize_folder "${FFMPEG_KIT_FRAMEWORK_PATH}"

  if [[ ${ARCHITECTURE_VARIANT} -eq ${ARCH_VAR_MAC_CATALYST} ]] || [[ ${ARCHITECTURE_VARIANT} -eq ${ARCH_VAR_MACOS} ]]; then

    # VERSIONED FRAMEWORK

    local FFMPEG_KIT_FRAMEWORK_RESOURCE_PATH="${FFMPEG_KIT_FRAMEWORK_PATH}/Versions/A/Resources"

    initialize_folder "${FFMPEG_KIT_FRAMEWORK_PATH}/Versions/A/Headers"
    initialize_folder "${FFMPEG_KIT_FRAMEWORK_PATH}/Versions/A/Modules"
    initialize_folder "${FFMPEG_KIT_FRAMEWORK_PATH}/Versions/A/Resources"

    # LINK CURRENT VERSION
    ln -s "A" "${FFMPEG_KIT_FRAMEWORK_PATH}/Versions/Current" 1>>"${BASEDIR}"/build.log 2>&1 || exit 1
    ln -s "Versions/Current/Headers" "${FFMPEG_KIT_FRAMEWORK_PATH}/Headers" 1>>"${BASEDIR}"/build.log 2>&1 || exit 1
    ln -s "Versions/Current/Modules" "${FFMPEG_KIT_FRAMEWORK_PATH}/Modules" 1>>"${BASEDIR}"/build.log 2>&1 || exit 1
    ln -s "Versions/Current/Resources" "${FFMPEG_KIT_FRAMEWORK_PATH}/Resources" 1>>"${BASEDIR}"/build.log 2>&1 || exit 1
    ln -s "Versions/Current/ffmpegkit" "${FFMPEG_KIT_FRAMEWORK_PATH}/ffmpegkit" 1>>"${BASEDIR}"/build.log 2>&1 || exit 1

    # COPY HEADER FILES
    cp -r "${FFMPEG_KIT_UNIVERSAL_LIBRARY_DIRECTORY}"/include/* "${FFMPEG_KIT_FRAMEWORK_PATH}/Versions/A/Headers" 1>>"${BASEDIR}"/build.log 2>&1 || exit 1

    # COPY LIBRARY FILE
    cp "${FFMPEG_KIT_UNIVERSAL_LIBRARY_DIRECTORY}/lib/libffmpegkit.dylib" "${FFMPEG_KIT_FRAMEWORK_PATH}/Versions/A/ffmpegkit" 1>>"${BASEDIR}"/build.log 2>&1 || exit 1

  else

    # DEFAULT FRAMEWORK

    local FFMPEG_KIT_FRAMEWORK_RESOURCE_PATH="${FFMPEG_KIT_FRAMEWORK_PATH}"

    initialize_folder "${FFMPEG_KIT_FRAMEWORK_PATH}/Headers"
    initialize_folder "${FFMPEG_KIT_FRAMEWORK_PATH}/Modules"

    # COPY HEADER FILES
    cp -r "${FFMPEG_KIT_UNIVERSAL_LIBRARY_DIRECTORY}"/include/* "${FFMPEG_KIT_FRAMEWORK_PATH}"/Headers 1>>"${BASEDIR}"/build.log 2>&1 || exit 1

    # COPY LIBRARY FILE
    cp "${FFMPEG_KIT_UNIVERSAL_LIBRARY_DIRECTORY}/lib/libffmpegkit.dylib" "${FFMPEG_KIT_FRAMEWORK_PATH}"/ffmpegkit 1>>"${BASEDIR}"/build.log 2>&1 || exit 1

  fi

  # COPY FRAMEWORK LICENSES
  if [[ "${GPL_ENABLED}" == "yes" ]]; then
    cp "${BASEDIR}"/tools/license/LICENSE.GPLv3 "${FFMPEG_KIT_FRAMEWORK_RESOURCE_PATH}/LICENSE" 1>>"${BASEDIR}"/build.log 2>&1 || exit 1
  else
    cp "${BASEDIR}"/LICENSE "${FFMPEG_KIT_FRAMEWORK_RESOURCE_PATH}/LICENSE" 1>>"${BASEDIR}"/build.log 2>&1 || exit 1
  fi

  cp "${BASEDIR}/tools/source/SOURCE" "${FFMPEG_KIT_FRAMEWORK_RESOURCE_PATH}/SOURCE" 1>>"${BASEDIR}"/build.log 2>&1 || exit 1

  # COPYING STRIP SCRIPT FOR SHARED LIBRARY
  cp ${BASEDIR}/tools/apple/strip-frameworks.sh ${FFMPEG_KIT_FRAMEWORK_RESOURCE_PATH} 1>>${BASEDIR}/build.log 2>&1 || exit 1

  build_info_plist "${FFMPEG_KIT_FRAMEWORK_RESOURCE_PATH}/Info.plist" "ffmpegkit" "com.arthenica.ffmpegkit.FFmpegKit" "${FFMPEG_KIT_VERSION}" "${FFMPEG_KIT_VERSION}" "${ARCHITECTURE_VARIANT}"
  build_modulemap "${FFMPEG_KIT_FRAMEWORK_PATH}/Modules/module.modulemap"

  echo -e "DEBUG: ffmpeg-kit framework built for $(get_apple_architecture_variant "${ARCHITECTURE_VARIANT}") platform successfully\n" 1>>"${BASEDIR}"/build.log 2>&1
}

create_ffmpeg_xcframework() {
  for FFMPEG_LIB in "${FFMPEG_LIBS[@]}"; do

    # INITIALIZE FRAMEWORK DIRECTORY
    local FRAMEWORK_NAME="${FFMPEG_LIB}"
    local XCFRAMEWORK_PATH=${BASEDIR}/prebuilt/$(get_xcframework_directory)/${FRAMEWORK_NAME}.xcframework

    initialize_folder "${XCFRAMEWORK_PATH}"

    local BUILD_COMMAND="xcodebuild -create-xcframework "

    for ARCHITECTURE_VARIANT in "${ARCHITECTURE_VARIANT_ARRAY[@]}"; do
      if [[ $(is_apple_architecture_variant_supported "${ARCHITECTURE_VARIANT}") -eq 1 ]]; then
        local FRAMEWORK_PATH=${BASEDIR}/prebuilt/$(get_framework_directory "${ARCHITECTURE_VARIANT}")/${FRAMEWORK_NAME}.framework
        BUILD_COMMAND+=" -framework ${FRAMEWORK_PATH}"
      fi
    done

    BUILD_COMMAND+=" -output ${XCFRAMEWORK_PATH}"

    # EXECUTE CREATE FRAMEWORK COMMAND
    COMMAND_OUTPUT=$(${BUILD_COMMAND} 2>&1)
    RC=$?
    echo -e "DEBUG: ${COMMAND_OUTPUT}\n" 1>>"${BASEDIR}"/build.log 2>&1

    if [[ ${RC} -ne 0 ]]; then
      exit_xcframework "${FRAMEWORK_NAME}"
    fi

    # DO NOT ALLOW EMPTY FRAMEWORKS
    if [[ ${COMMAND_OUTPUT} == *"is empty in library"* ]]; then
      exit_xcframework "${FRAMEWORK_NAME}"
    fi

    echo -e "DEBUG: xcframework for ${FFMPEG_LIB} built successfully\n" 1>>"${BASEDIR}"/build.log 2>&1
  done
}

create_ffmpeg_kit_xcframework() {
  local FRAMEWORK_NAME="ffmpegkit"

  # INITIALIZE FRAMEWORK DIRECTORY
  local XCFRAMEWORK_PATH=${BASEDIR}/prebuilt/$(get_xcframework_directory)/${FRAMEWORK_NAME}.xcframework

  initialize_folder "${XCFRAMEWORK_PATH}"
  local BUILD_COMMAND="xcodebuild -create-xcframework "

  for ARCHITECTURE_VARIANT in "${ARCHITECTURE_VARIANT_ARRAY[@]}"; do
    if [[ $(is_apple_architecture_variant_supported "${ARCHITECTURE_VARIANT}") -eq 1 ]]; then
      local FRAMEWORK_PATH=${BASEDIR}/prebuilt/$(get_framework_directory "${ARCHITECTURE_VARIANT}")/${FRAMEWORK_NAME}.framework
      BUILD_COMMAND+=" -framework ${FRAMEWORK_PATH}"
    fi
  done

  BUILD_COMMAND+=" -output ${XCFRAMEWORK_PATH}"

  # EXECUTE CREATE FRAMEWORK COMMAND
  COMMAND_OUTPUT=$(${BUILD_COMMAND} 2>&1)
  RC=$?
  echo -e "DEBUG: ${COMMAND_OUTPUT}\n" 1>>"${BASEDIR}"/build.log 2>&1

  if [[ ${RC} -ne 0 ]]; then
    exit_xcframework "${FRAMEWORK_NAME}"
  fi

  # DO NOT ALLOW EMPTY FRAMEWORKS
  if [[ ${COMMAND_OUTPUT} == *"is empty in library"* ]]; then
    exit_xcframework "${FRAMEWORK_NAME}"
  fi

  echo -e "DEBUG: xcframework for ffmpeg-kit built successfully\n" 1>>"${BASEDIR}"/build.log 2>&1
}

set_default_min_ios_platform_version() {
  if [[ $(compare_versions "$DETECTED_IOS_SDK_VERSION" "12.1") -le 0 ]]; then
    export IOS_MIN_VERSION=$DETECTED_IOS_SDK_VERSION
  elif [[ $(compare_versions "$DETECTED_IOS_SDK_VERSION" "27.0") -ge 0 ]]; then
    # SDK 27 libc++ no longer supports iOS deployment targets below 15.0.
    export IOS_MIN_VERSION=${APPLE_SDK27_MIN_IOS_VERSION}
  else
    export IOS_MIN_VERSION=12.1
  fi

  if [[ $(compare_versions "$DETECTED_IOS_SDK_VERSION" "14.0") -le 0 ]]; then
    export MAC_CATALYST_MIN_VERSION=13.1
  elif [[ $(compare_versions "$DETECTED_IOS_SDK_VERSION" "27.0") -ge 0 ]]; then
    export MAC_CATALYST_MIN_VERSION=${APPLE_SDK27_MIN_MAC_CATALYST_VERSION}
  else
    export MAC_CATALYST_MIN_VERSION=14.0
  fi
}

set_default_min_macos_platform_version() {
  if [[ $(compare_versions "$DETECTED_MACOS_SDK_VERSION" "10.15") -le 0 ]]; then
    export MACOS_MIN_VERSION=$DETECTED_MACOS_SDK_VERSION
  elif [[ $(compare_versions "$DETECTED_MACOS_SDK_VERSION" "27.0") -ge 0 ]]; then
    # SDK 27 libc++ requires macOS 11.0 or newer.
    export MACOS_MIN_VERSION=${APPLE_SDK27_MIN_MACOS_VERSION}
  else
    export MACOS_MIN_VERSION=10.15
  fi
}

set_default_min_tvos_platform_version() {
  if [[ $(compare_versions "$DETECTED_TVOS_SDK_VERSION" "11.0") -le 0 ]]; then
    export TVOS_MIN_VERSION=$DETECTED_TVOS_SDK_VERSION
  elif [[ $(compare_versions "$DETECTED_TVOS_SDK_VERSION" "27.0") -ge 0 ]]; then
    # SDK 27 libc++ requires tvOS 15.0 or newer.
    export TVOS_MIN_VERSION=${APPLE_SDK27_MIN_TVOS_VERSION}
  else
    export TVOS_MIN_VERSION=11.0
  fi
}

set_default_min_visionos_platform_version() {
  if [[ $(compare_versions "$DETECTED_VISIONOS_SDK_VERSION" "1.0") -le 0 ]]; then
    export VISIONOS_MIN_VERSION=$DETECTED_VISIONOS_SDK_VERSION
  else
    export VISIONOS_MIN_VERSION=1.0
  fi
}

# RAISES THE MINIMUM OS VERSION OF EACH GIVEN PLATFORM (ios, mac-catalyst, macos,
# tvos, visionos) TO THE FLOOR REQUIRED BY THE XCODE SDK AND BY THE ENABLED
# LIBRARIES, OR FAILS WHEN THE USER REQUESTED A LOWER TARGET EXPLICITLY.
#
# TWO FLOORS EXIST, THE HIGHER ONE THAT APPLIES WINS. NO FLOOR, NO CHECK.
# 1. XCODE SDK 27+ (APPLE_SDK27_MIN_*): SAME VALUES AS THE SDK 27 DEFAULTS
# 2. MOLTENVK ENABLED, ALSO BY libplacebo (APPLE_MOLTENVK_MIN_*): MOLTENVK RUNTIME FLOORS
#
# OPTIONAL VARIABLES: APPLE_TARGET_FLAG_<PLATFORM> OVERRIDES THE OPTION NAME
# (--target) USED IN MESSAGES, E.G. --ios-target IN apple.sh
apply_apple_min_version_floors() {
  local PLATFORM
  for PLATFORM in "$@"; do
    local SDK_VERSION FLAG_VARIABLE DEFAULT_FLAG MIN_VARIABLE EXPLICIT_VARIABLE SDK27_FLOOR MOLTENVK_FLOOR
    case ${PLATFORM} in
    ios)
      SDK_VERSION=${DETECTED_IOS_SDK_VERSION}
      MIN_VARIABLE=IOS_MIN_VERSION
      EXPLICIT_VARIABLE=IOS_TARGET_EXPLICIT
      FLAG_VARIABLE=APPLE_TARGET_FLAG_IOS
      DEFAULT_FLAG=--target
      SDK27_FLOOR=${APPLE_SDK27_MIN_IOS_VERSION}
      MOLTENVK_FLOOR=${APPLE_MOLTENVK_MIN_IOS_VERSION}
      ;;
    mac-catalyst)
      SDK_VERSION=${DETECTED_IOS_SDK_VERSION}
      MIN_VARIABLE=MAC_CATALYST_MIN_VERSION
      EXPLICIT_VARIABLE=MAC_CATALYST_TARGET_EXPLICIT
      FLAG_VARIABLE=APPLE_TARGET_FLAG_MAC_CATALYST
      DEFAULT_FLAG=--mac-catalyst-target
      SDK27_FLOOR=${APPLE_SDK27_MIN_MAC_CATALYST_VERSION}
      MOLTENVK_FLOOR=${APPLE_MOLTENVK_MIN_MAC_CATALYST_VERSION}
      ;;
    macos)
      SDK_VERSION=${DETECTED_MACOS_SDK_VERSION}
      MIN_VARIABLE=MACOS_MIN_VERSION
      EXPLICIT_VARIABLE=MACOS_TARGET_EXPLICIT
      FLAG_VARIABLE=APPLE_TARGET_FLAG_MACOS
      DEFAULT_FLAG=--target
      SDK27_FLOOR=${APPLE_SDK27_MIN_MACOS_VERSION}
      MOLTENVK_FLOOR=${APPLE_MOLTENVK_MIN_MACOS_VERSION}
      ;;
    tvos)
      SDK_VERSION=${DETECTED_TVOS_SDK_VERSION}
      MIN_VARIABLE=TVOS_MIN_VERSION
      EXPLICIT_VARIABLE=TVOS_TARGET_EXPLICIT
      FLAG_VARIABLE=APPLE_TARGET_FLAG_TVOS
      DEFAULT_FLAG=--target
      SDK27_FLOOR=${APPLE_SDK27_MIN_TVOS_VERSION}
      MOLTENVK_FLOOR=${APPLE_MOLTENVK_MIN_TVOS_VERSION}
      ;;
    visionos)
      SDK_VERSION=${DETECTED_VISIONOS_SDK_VERSION}
      MIN_VARIABLE=VISIONOS_MIN_VERSION
      EXPLICIT_VARIABLE=VISIONOS_TARGET_EXPLICIT
      FLAG_VARIABLE=APPLE_TARGET_FLAG_VISIONOS
      DEFAULT_FLAG=--target
      SDK27_FLOOR=""
      MOLTENVK_FLOOR=${APPLE_MOLTENVK_MIN_VISIONOS_VERSION}
      ;;
    esac

    # COLLECT THE FLOORS THAT APPLY
    local SDK27_APPLIES=0 MOLTENVK_APPLIES=0 FLOOR=""
    if [[ -n ${SDK27_FLOOR} && -n ${SDK_VERSION} && $(compare_versions "${SDK_VERSION}" "27.0") -ge 0 ]]; then
      SDK27_APPLIES=1
      FLOOR=${SDK27_FLOOR}
    fi
    if [[ ${ENABLED_LIBRARIES[$LIBRARY_MOLTENVK]:-0} -eq 1 ]]; then
      MOLTENVK_APPLIES=1
      if [[ -z ${FLOOR} || $(compare_versions "${MOLTENVK_FLOOR}" "${FLOOR}") -gt 0 ]]; then
        FLOOR=${MOLTENVK_FLOOR}
      fi
    fi

    # NO FLOOR, NO CHECK
    if [[ -z ${FLOOR} ]]; then
      continue
    fi

    # NAME THE FLOORS THAT SET THE EFFECTIVE FLOOR
    local REASON=""
    if [[ ${SDK27_APPLIES} -eq 1 && $(compare_versions "${SDK27_FLOOR}" "${FLOOR}") -eq 0 ]]; then
      REASON="Xcode SDK ${SDK_VERSION}"
    fi
    if [[ ${MOLTENVK_APPLIES} -eq 1 && $(compare_versions "${MOLTENVK_FLOOR}" "${FLOOR}") -eq 0 ]]; then
      REASON="${REASON:+${REASON} and }MoltenVK"
    fi

    local CURRENT=${!MIN_VARIABLE}
    if [[ $(compare_versions "${CURRENT}" "${FLOOR}") -lt 0 ]]; then
      if [[ -n ${!EXPLICIT_VARIABLE} ]]; then
        local FLAG=${!FLAG_VARIABLE:-${DEFAULT_FLAG}}
        echo -e "\n(*): Invalid value for ${FLAG}: '${CURRENT}' is below the minimum ${FLOOR} required for ${PLATFORM} by ${REASON}.\n"
        echo -e "\n(*): Invalid value for ${FLAG}: '${CURRENT}' is below the minimum ${FLOOR} required for ${PLATFORM} by ${REASON}.\n" 1>>"${BASEDIR}"/build.log 2>&1
        exit 1
      fi

      export "${MIN_VARIABLE}=${FLOOR}"
      echo -e "INFO: Raised the minimum ${PLATFORM} deployment target from ${CURRENT} to ${FLOOR}, required by ${REASON}.\n"
      echo -e "INFO: Raised the minimum ${PLATFORM} deployment target from ${CURRENT} to ${FLOOR}, required by ${REASON}.\n" 1>>"${BASEDIR}"/build.log 2>&1
    fi
  done
}

# FAILS WHEN LIBPLACEBO OR VULKAN-HEADERS IS ENABLED WITHOUT MOLTENVK
validate_apple_vulkan_libraries() {
  if [[ ${ENABLED_LIBRARIES[$LIBRARY_MOLTENVK]:-0} -eq 1 ]]; then
    return
  fi

  local MESSAGE
  if [[ ${ENABLED_LIBRARIES[$LIBRARY_LIBPLACEBO]:-0} -eq 1 ]]; then
    MESSAGE="libplacebo on Apple platforms needs moltenvk, which provides the Vulkan driver. Do not disable moltenvk when libplacebo is enabled."
  elif [[ ${ENABLED_LIBRARIES[$LIBRARY_VULKAN_HEADERS]:-0} -eq 1 ]]; then
    MESSAGE="vulkan-headers on Apple platforms needs moltenvk, which provides the Vulkan driver. Use --enable-lib-moltenvk, which also enables vulkan-headers."
  else
    return
  fi

  echo -e "\n(*) Invalid configuration detected. ${MESSAGE}\n"
  echo -e "\n(*) Invalid configuration detected. ${MESSAGE}\n" 1>>"${BASEDIR}"/build.log 2>&1
  exit 1
}

#
# DEPENDS TARGET_ARCH_LIST VARIABLE
#
get_default_build_directory() {
  ARCH=${TARGET_ARCH_LIST[0]}
  get_build_directory
}

get_build_directory() {
  case ${ARCH} in
  x86-64)
    echo "apple-${FFMPEG_KIT_BUILD_TYPE}-x86_64-$(get_min_sdk_version)"
    ;;
  x86-64-mac-catalyst)
    echo "apple-${FFMPEG_KIT_BUILD_TYPE}-x86_64-mac-catalyst-$(get_min_sdk_version)"
    ;;
  *)
    echo "apple-${FFMPEG_KIT_BUILD_TYPE}-${ARCH}-$(get_min_sdk_version)"
    ;;
  esac
}

#
# 1. framework type
#
get_framework_directory() {
  local FRAMEWORK_TYPE="$1"

  case $FRAMEWORK_TYPE in
  "${ARCH_VAR_IOS}")
    echo "bundle-apple-framework-ios-${IOS_MIN_VERSION}"
    ;;
  "${ARCH_VAR_IPHONEOS}")
    echo "bundle-apple-framework-iphoneos-${IOS_MIN_VERSION}"
    ;;
  "${ARCH_VAR_IPHONESIMULATOR}")
    echo "bundle-apple-framework-iphonesimulator-${IOS_MIN_VERSION}"
    ;;
  "${ARCH_VAR_MAC_CATALYST}")
    echo "bundle-apple-framework-mac-catalyst-${MAC_CATALYST_MIN_VERSION}"
    ;;
  "${ARCH_VAR_TVOS}")
    echo "bundle-apple-framework-tvos-${TVOS_MIN_VERSION}"
    ;;
  "${ARCH_VAR_APPLETVOS}")
    echo "bundle-apple-framework-appletvos-${TVOS_MIN_VERSION}"
    ;;
  "${ARCH_VAR_APPLETVSIMULATOR}")
    echo "bundle-apple-framework-appletvsimulator-${TVOS_MIN_VERSION}"
    ;;
  "${ARCH_VAR_MACOS}")
    echo "bundle-apple-framework-macos-${MACOS_MIN_VERSION}"
    ;;
  "${ARCH_VAR_VISIONOS}")
    echo "bundle-apple-framework-visionos-${VISIONOS_MIN_VERSION}"
    ;;
  "${ARCH_VAR_XROS}")
    echo "bundle-apple-framework-xros-${VISIONOS_MIN_VERSION}"
    ;;
  "${ARCH_VAR_XRSIMULATOR}")
    echo "bundle-apple-framework-xrsimulator-${VISIONOS_MIN_VERSION}"
    ;;
  esac
}

get_xcframework_directory() {
  echo "bundle-apple-xcframework-${FFMPEG_KIT_BUILD_TYPE}-$(get_min_sdk_version)"
}

#
# 1. architecture variant
#
get_universal_library_directory() {
  local ARCHITECTURE_VARIANT="$1"

  case ${ARCHITECTURE_VARIANT} in
  "${ARCH_VAR_IOS}")
    echo "bundle-apple-universal-ios-$(get_min_sdk_version)"
    ;;
  "${ARCH_VAR_IPHONEOS}")
    echo "bundle-apple-universal-iphoneos-$(get_min_sdk_version)"
    ;;
  "${ARCH_VAR_IPHONESIMULATOR}")
    echo "bundle-apple-universal-iphonesimulator-$(get_min_sdk_version)"
    ;;
  "${ARCH_VAR_MAC_CATALYST}")
    echo "bundle-apple-universal-mac-catalyst-$(get_min_sdk_version)"
    ;;
  "${ARCH_VAR_TVOS}")
    echo "bundle-apple-universal-tvos-$(get_min_sdk_version)"
    ;;
  "${ARCH_VAR_APPLETVOS}")
    echo "bundle-apple-universal-appletvos-$(get_min_sdk_version)"
    ;;
  "${ARCH_VAR_APPLETVSIMULATOR}")
    echo "bundle-apple-universal-appletvsimulator-$(get_min_sdk_version)"
    ;;
  "${ARCH_VAR_MACOS}")
    echo "bundle-apple-universal-macos-$(get_min_sdk_version)"
    ;;
  "${ARCH_VAR_VISIONOS}")
    echo "bundle-apple-universal-visionos-$(get_min_sdk_version)"
    ;;
  "${ARCH_VAR_XROS}")
    echo "bundle-apple-universal-xros-$(get_min_sdk_version)"
    ;;
  "${ARCH_VAR_XRSIMULATOR}")
    echo "bundle-apple-universal-xrsimulator-$(get_min_sdk_version)"
    ;;
  esac
}

#
# 1. architecture variant
#
get_apple_architecture_variant() {
  local ARCHITECTURE_VARIANT="$1"

  case ${ARCHITECTURE_VARIANT} in
  "${ARCH_VAR_IOS}")
    echo "ios"
    ;;
  "${ARCH_VAR_IPHONEOS}")
    echo "iphoneos"
    ;;
  "${ARCH_VAR_IPHONESIMULATOR}")
    echo "iphonesimulator"
    ;;
  "${ARCH_VAR_MAC_CATALYST}")
    echo "mac-catalyst"
    ;;
  "${ARCH_VAR_TVOS}")
    echo "tvos"
    ;;
  "${ARCH_VAR_APPLETVOS}")
    echo "appletvos"
    ;;
  "${ARCH_VAR_APPLETVSIMULATOR}")
    echo "appletvsimulator"
    ;;
  "${ARCH_VAR_MACOS}")
    echo "macos"
    ;;
  "${ARCH_VAR_VISIONOS}")
    echo "visionos"
    ;;
  "${ARCH_VAR_XROS}")
    echo "xros"
    ;;
  "${ARCH_VAR_XRSIMULATOR}")
    echo "xrsimulator"
    ;;
  esac
}

#
# 1. architecture variant
#
get_apple_architectures_for_variant() {
  local ARCHITECTURE_VARIANT="$1"

  local ARCHITECTURES=""

  case ${ARCHITECTURE_VARIANT} in
  "${ARCH_VAR_IOS}")
    for index in ${ARCH_ARMV7} ${ARCH_ARMV7S} ${ARCH_ARM64} ${ARCH_ARM64E} ${ARCH_I386} ${ARCH_X86_64} ${ARCH_X86_64_MAC_CATALYST} ${ARCH_ARM64_MAC_CATALYST} ${ARCH_ARM64_SIMULATOR}; do
      ARCHITECTURES+=" $(get_full_arch_name "${index}") "
    done
    ;;
  "${ARCH_VAR_IPHONEOS}")
    for index in ${ARCH_ARMV7} ${ARCH_ARMV7S} ${ARCH_ARM64} ${ARCH_ARM64E}; do
      ARCHITECTURES+=" $(get_full_arch_name "${index}") "
    done
    ;;
  "${ARCH_VAR_IPHONESIMULATOR}")
    for index in ${ARCH_I386} ${ARCH_X86_64} ${ARCH_ARM64_SIMULATOR}; do
      ARCHITECTURES+=" $(get_full_arch_name "${index}") "
    done
    ;;
  "${ARCH_VAR_MAC_CATALYST}")
    for index in ${ARCH_X86_64_MAC_CATALYST} ${ARCH_ARM64_MAC_CATALYST}; do
      ARCHITECTURES+=" $(get_full_arch_name "${index}") "
    done
    ;;
  "${ARCH_VAR_TVOS}")
    for index in ${ARCH_ARM64} ${ARCH_X86_64} ${ARCH_ARM64_SIMULATOR}; do
      ARCHITECTURES+=" $(get_full_arch_name "${index}") "
    done
    ;;
  "${ARCH_VAR_APPLETVOS}")
    for index in ${ARCH_ARM64}; do
      ARCHITECTURES+=" $(get_full_arch_name "${index}") "
    done
    ;;
  "${ARCH_VAR_APPLETVSIMULATOR}")
    for index in ${ARCH_X86_64} ${ARCH_ARM64_SIMULATOR}; do
      ARCHITECTURES+=" $(get_full_arch_name "${index}") "
    done
    ;;
  "${ARCH_VAR_MACOS}")
    for index in ${ARCH_ARM64} ${ARCH_X86_64}; do
      ARCHITECTURES+=" $(get_full_arch_name "${index}") "
    done
    ;;
  "${ARCH_VAR_VISIONOS}")
    for index in ${ARCH_ARM64} ${ARCH_ARM64_SIMULATOR}; do
      ARCHITECTURES+=" $(get_full_arch_name "${index}") "
    done
    ;;
  "${ARCH_VAR_XROS}")
    for index in ${ARCH_ARM64}; do
      ARCHITECTURES+=" $(get_full_arch_name "${index}") "
    done
    ;;
  "${ARCH_VAR_XRSIMULATOR}")
    for index in ${ARCH_ARM64_SIMULATOR}; do
      ARCHITECTURES+=" $(get_full_arch_name "${index}") "
    done
    ;;
  esac

  echo "${ARCHITECTURES}"
}

get_cmake_osx_architectures() {
  case ${ARCH} in
  arm64 | arm64-*)
    echo "arm64"
    ;;
  arm64e)
    echo "arm64e"
    ;;
  x86-64*)
    echo "x86_64"
    ;;
  *)
    echo "${ARCH}"
    ;;
  esac
}

get_target_cpu() {
  case ${ARCH} in
  arm64*)
    echo "arm64"
    ;;
  x86-64*)
    echo "x86_64"
    ;;
  *)
    echo "${ARCH}"
    ;;
  esac
}

get_static_archive_name() {
  case $1 in
  5) echo "libmp3lame" ;;
  6) echo "libass" ;;
  10) echo "libvpx" ;;
  12) echo "libxml2" ;;
  21) echo "libvidstab" ;;
  23) echo "libilbc" ;;
  27) echo "libaom" ;;
  29) echo "libtwolame" ;;
  30) echo "libSDL3" ;;
  31) echo "libtesseract" ;;
  34) echo "libgif" ;;
  36) echo "libogg" ;;
  37) echo "libpng" ;;
  42) echo "libsndfile" ;;
  43) echo "liblept" ;;
  44) echo "libsamplerate" ;;
  *) echo lib"$(get_library_name "$1")" ;;
  esac
}

build_modulemap() {
  local FILE_PATH="$1"

  local C_API_HEADER="";
  if [[ ${FFMPEG_KIT_BUILD_TYPE} == "macos" ]]; then
    C_API_HEADER=$'  header "ffmpegkit_c.h"\n'
  fi

  cat >"${FILE_PATH}" <<EOF
framework module ffmpegkit {

  header "AbstractSession.h"
  header "ArchDetect.h"
  header "AtomicLong.h"
  header "Chapter.h"
  header "FFmpegKit.h"
  header "FFmpegKitConfig.h"
  header "FFmpegKitInputBuffer.h"
  header "FFmpegKitOutputBuffer.h"
  header "FFmpegSession.h"
  header "FFmpegKitStreamInput.h"
  header "FFmpegKitStreamOutput.h"
  header "FFmpegSessionCompleteCallback.h"
  header "FFprobeKit.h"
  header "FFprobeSession.h"
  header "FFprobeSessionCompleteCallback.h"
  header "Level.h"
  header "Log.h"
  header "LogCallback.h"
  header "LogRedirectionStrategy.h"
  header "MediaInformation.h"
  header "MediaInformationJsonParser.h"
  header "MediaInformationSession.h"
  header "MediaInformationSessionCompleteCallback.h"
  header "Packages.h"
  header "ReturnCode.h"
  header "Session.h"
  header "SessionState.h"
  header "Statistics.h"
  header "StatisticsCallback.h"
  header "StreamInformation.h"
${C_API_HEADER}
  export *
}
EOF
}

#
# Creates a local Swift package manifest (Package.swift) inside the given
# xcframework bundle directory ($1) so the prebuilt bundle can be consumed
# directly via SPM, e.g.
#
#   .package(path: "<path to the prebuilt xcframework bundle folder>")
#   import ffmpegkit
#
# Used for both the apple umbrella bundle and the per-platform (ios/macos/tvos)
# xcframework bundles. The manifest references the xcframeworks by relative
# path, therefore it does not require hosting, versioning or checksums. The
# framework set is identical across build variants (min, https, full, ...);
# only the binary content differs, exactly as with the CocoaPods packages.
#
create_spm_package() {
  local PACKAGE_DIRECTORY="$1"
  local PACKAGE_FILE="${PACKAGE_DIRECTORY}/Package.swift"

  # 1. BINARY TARGETS AND PRODUCT TARGET REFERENCES (FFMPEG LIBRARIES + FFMPEGKIT)
  local BINARY_TARGETS=""
  local PRODUCT_TARGETS=""
  for LIBRARY in "${FFMPEG_LIBS[@]}" "ffmpegkit"; do
    BINARY_TARGETS+="        .binaryTarget(name: \"${LIBRARY}\", path: \"${LIBRARY}.xcframework\"),"$'\n'
    PRODUCT_TARGETS+="                \"${LIBRARY}\","$'\n'
  done

  # 2. SUPPORTED PLATFORMS
  #    per-platform builds expose a single platform; the apple umbrella build
  #    derives the platforms from the architecture variants packaged
  local PLATFORMS=""
  case ${FFMPEG_KIT_BUILD_TYPE} in
  ios)
    PLATFORMS+="        .iOS(\"${IOS_MIN_VERSION:-12.1}\"),"$'\n'
    ;;
  macos)
    PLATFORMS+="        .macOS(\"${MACOS_MIN_VERSION:-10.15}\"),"$'\n'
    ;;
  tvos)
    PLATFORMS+="        .tvOS(\"${TVOS_MIN_VERSION:-11.0}\"),"$'\n'
    ;;
  visionos)
    PLATFORMS+="        .visionOS(\"${VISIONOS_MIN_VERSION:-1.0}\"),"$'\n'
    ;;
  *)
    local HAS_IOS=0
    local HAS_MACOS=0
    local HAS_TVOS=0
    local HAS_VISIONOS=0
    for VARIANT in "${TARGET_ARCHITECTURE_VARIANT_INDEX_ARRAY[@]}"; do
      case ${VARIANT} in
      "${ARCH_VAR_IPHONEOS}" | "${ARCH_VAR_IPHONESIMULATOR}" | "${ARCH_VAR_MAC_CATALYST}")
        HAS_IOS=1
        ;;
      "${ARCH_VAR_APPLETVOS}" | "${ARCH_VAR_APPLETVSIMULATOR}")
        HAS_TVOS=1
        ;;
      "${ARCH_VAR_MACOS}")
        HAS_MACOS=1
        ;;
      "${ARCH_VAR_XROS}" | "${ARCH_VAR_XRSIMULATOR}")
        HAS_VISIONOS=1
        ;;
      esac
    done
    if [[ ${HAS_IOS} -eq 1 ]]; then
      PLATFORMS+="        .iOS(\"${IOS_MIN_VERSION:-12.1}\"),"$'\n'
    fi
    if [[ ${HAS_MACOS} -eq 1 ]]; then
      PLATFORMS+="        .macOS(\"${MACOS_MIN_VERSION:-10.15}\"),"$'\n'
    fi
    if [[ ${HAS_TVOS} -eq 1 ]]; then
      PLATFORMS+="        .tvOS(\"${TVOS_MIN_VERSION:-11.0}\"),"$'\n'
    fi
    if [[ ${HAS_VISIONOS} -eq 1 ]]; then
      PLATFORMS+="        .visionOS(\"${VISIONOS_MIN_VERSION:-1.0}\"),"$'\n'
    fi
    ;;
  esac

  # .visionOS(...) in a Package manifest requires swift-tools-version 5.9 or
  # later; keep the historical 5.7 for packages that do not include visionOS.
  local SWIFT_TOOLS_VERSION="5.7"
  if [[ ${PLATFORMS} == *".visionOS("* ]]; then
    SWIFT_TOOLS_VERSION="5.9"
  fi

  # 3. WRITE THE MANIFEST NEXT TO THE UMBRELLA XCFRAMEWORKS
  cat >"${PACKAGE_FILE}" <<EOF
// swift-tools-version:${SWIFT_TOOLS_VERSION}
import PackageDescription

let package = Package(
    name: "ffmpeg-kit",
    platforms: [
${PLATFORMS}    ],
    products: [
        .library(
            name: "ffmpeg-kit",
            targets: [
${PRODUCT_TARGETS}            ]
        )
    ],
    targets: [
${BINARY_TARGETS}    ]
)
EOF

  echo -e "DEBUG: Created local Swift package manifest at ${PACKAGE_FILE}\n" 1>>"${BASEDIR}"/build.log 2>&1
}

#
# Mac Catalyst versions are iOS versions, but LSMinimumSystemVersion holds a macOS version. The macOS SDK contains the
# table that Xcode uses to translate them. A version that is not in the table gets the value of the next lower one, and
# a version below the first entry gets the value of the first entry.
#
# 1. mac catalyst version
#
get_macos_version_of_mac_catalyst() {
  local MAC_CATALYST_VERSION="$1"
  local SDK_SETTINGS="$(xcrun --sdk macosx --show-sdk-path 2>>"${BASEDIR}"/build.log)/SDKSettings.plist"
  local MACOS_VERSION

  MACOS_VERSION=$(plutil -extract VersionMap.iOSMac_macOS json -o - "${SDK_SETTINGS}" 2>>"${BASEDIR}"/build.log |
    tr -d '{}" \n' | tr ',' '\n' | awk -F: -v version="${MAC_CATALYST_VERSION}" '
      function number(text, parts) {
        split(text, parts, ".")
        return parts[1] * 1000000 + parts[2] * 1000 + parts[3]
      }
      NF == 2 {
        key = number($1)
        if (first == "" || key < first_key) { first = $2; first_key = key }
        if (key <= number(version) && (match_value == "" || key > match_key)) { match_value = $2; match_key = key }
      }
      END { print (match_value != "" ? match_value : first) }')

  if [[ ! ${MACOS_VERSION} =~ ^[0-9]+(\.[0-9]+)*$ ]]; then
    echo -e "ERROR: Failed to find the macOS version of Mac Catalyst ${MAC_CATALYST_VERSION} in ${SDK_SETTINGS}\n" 1>>"${BASEDIR}"/build.log 2>&1
    return 1
  fi

  echo "${MACOS_VERSION}"
}

#
# A plain framework contains all enabled architectures of its platform. It is a simulator framework only when none of them
# is a device architecture.
#
# 1. architecture variant
#
# DEPENDS TARGET_ARCH_LIST VARIABLE
#
is_apple_simulator_framework() {
  local DEVICE_VARIANT

  case $1 in
  "${ARCH_VAR_IPHONESIMULATOR}" | "${ARCH_VAR_APPLETVSIMULATOR}" | "${ARCH_VAR_XRSIMULATOR}")
    echo "1"
    return
    ;;
  "${ARCH_VAR_IOS}")
    DEVICE_VARIANT="${ARCH_VAR_IPHONEOS}"
    ;;
  "${ARCH_VAR_TVOS}")
    DEVICE_VARIANT="${ARCH_VAR_APPLETVOS}"
    ;;
  "${ARCH_VAR_VISIONOS}")
    DEVICE_VARIANT="${ARCH_VAR_XROS}"
    ;;
  *)
    echo "0"
    return
    ;;
  esac

  if [[ $(is_apple_architecture_variant_supported "${DEVICE_VARIANT}") -eq 0 ]]; then
    echo "1"
  else
    echo "0"
  fi
}

build_info_plist() {
  local FILE_PATH="$1"
  local FRAMEWORK_NAME="$2"
  local FRAMEWORK_ID="$3"
  local FRAMEWORK_SHORT_VERSION="$4"
  local FRAMEWORK_VERSION="$5"
  local ARCHITECTURE_VARIANT="$6"

  case ${FFMPEG_KIT_BUILD_TYPE} in
  ios)
    case ${ARCHITECTURE_VARIANT} in
    "${ARCH_VAR_MAC_CATALYST}")
      local MINIMUM_VERSION_KEY="LSMinimumSystemVersion"
      local MINIMUM_OS_VERSION
      MINIMUM_OS_VERSION="$(get_macos_version_of_mac_catalyst "${MAC_CATALYST_MIN_VERSION}")" || exit 1
      local SUPPORTED_PLATFORMS="MacOSX"
      ;;
    *)
      local MINIMUM_VERSION_KEY="MinimumOSVersion"
      local MINIMUM_OS_VERSION="${IOS_MIN_VERSION}"
      local SUPPORTED_PLATFORMS="iPhoneOS"
      if [[ $(is_apple_simulator_framework "${ARCHITECTURE_VARIANT}") -eq 1 ]]; then
        SUPPORTED_PLATFORMS="iPhoneSimulator"
      fi
      ;;
    esac
    ;;
  tvos)
    local MINIMUM_VERSION_KEY="MinimumOSVersion"
    local MINIMUM_OS_VERSION="${TVOS_MIN_VERSION}"
    local SUPPORTED_PLATFORMS="AppleTVOS"
    if [[ $(is_apple_simulator_framework "${ARCHITECTURE_VARIANT}") -eq 1 ]]; then
      SUPPORTED_PLATFORMS="AppleTVSimulator"
    fi
    ;;
  macos)
    local MINIMUM_VERSION_KEY="LSMinimumSystemVersion"
    local MINIMUM_OS_VERSION="${MACOS_MIN_VERSION}"
    local SUPPORTED_PLATFORMS="MacOSX"
    ;;
  visionos)
    local MINIMUM_VERSION_KEY="MinimumOSVersion"
    local MINIMUM_OS_VERSION="${VISIONOS_MIN_VERSION}"
    local SUPPORTED_PLATFORMS="XROS"
    if [[ $(is_apple_simulator_framework "${ARCHITECTURE_VARIANT}") -eq 1 ]]; then
      SUPPORTED_PLATFORMS="XRSimulator"
    fi
    ;;
  esac

  cat >${FILE_PATH} <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>en</string>
	<key>CFBundleExecutable</key>
	<string>${FRAMEWORK_NAME}</string>
	<key>CFBundleIdentifier</key>
	<string>${FRAMEWORK_ID}</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>${FRAMEWORK_NAME}</string>
	<key>CFBundlePackageType</key>
	<string>FMWK</string>
	<key>CFBundleShortVersionString</key>
	<string>${FRAMEWORK_SHORT_VERSION}</string>
	<key>CFBundleVersion</key>
	<string>${FRAMEWORK_VERSION}</string>
	<key>CFBundleSignature</key>
	<string>????</string>
	<key>${MINIMUM_VERSION_KEY}</key>
	<string>${MINIMUM_OS_VERSION}</string>
	<key>CFBundleSupportedPlatforms</key>
	<array>
		<string>${SUPPORTED_PLATFORMS}</string>
	</array>
	<key>NSPrincipalClass</key>
	<string></string>
</dict>
</plist>
EOF
}

get_default_sdk_name() {
  case ${FFMPEG_KIT_BUILD_TYPE} in
  ios)
    echo "iphoneos"
    ;;
  tvos)
    echo "appletvos"
    ;;
  macos)
    echo "macosx"
    ;;
  visionos)
    echo "xros"
    ;;
  esac
}

get_sdk_name() {
  case ${ARCH} in
  armv7 | armv7s | arm64e)
    echo "iphoneos"
    ;;
  arm64)
    case ${FFMPEG_KIT_BUILD_TYPE} in
    ios)
      echo "iphoneos"
      ;;
    tvos)
      echo "appletvos"
      ;;
    macos)
      echo "macosx"
      ;;
    visionos)
      echo "xros"
      ;;
    esac
    ;;
  x86-64)
    case ${FFMPEG_KIT_BUILD_TYPE} in
    ios)
      echo "iphonesimulator"
      ;;
    tvos)
      echo "appletvsimulator"
      ;;
    macos)
      echo "macosx"
      ;;
    esac
    ;;
  i386)
    echo "iphonesimulator"
    ;;
  arm64-simulator)
    case ${FFMPEG_KIT_BUILD_TYPE} in
    ios)
      echo "iphonesimulator"
      ;;
    tvos)
      echo "appletvsimulator"
      ;;
    visionos)
      echo "xrsimulator"
      ;;
    esac
    ;;
  *-mac-catalyst)
    echo "macosx"
    ;;
  esac
}

create_apple_metal_compiler() {
  local METAL_DIRECTORY="${FFMPEG_KIT_TMPDIR}/metal/$(get_build_directory)"
  local METAL_TARGET="$(get_target)"
  local METAL_COMPILER_PATH
  METAL_TARGET="air64-${METAL_TARGET#*-}"
  METAL_TARGET="${METAL_TARGET/-apple-darwin/-apple-macos}"

  echo -e "INFO: Probing the default Metal compiler (lookup and -v).\n" >>"${BASEDIR}/build.log"
  METAL_COMPILER_PATH=$(xcrun --sdk "${SDK_NAME}" --find metal 2>>"${BASEDIR}/build.log")
  if [[ -z ${METAL_COMPILER_PATH} ]] || ! "${METAL_COMPILER_PATH}" -v >>"${BASEDIR}/build.log" 2>&1; then
    echo -e "\nWARN: Default Metal compiler probe failed; trying the explicit Metal toolchain.\n" >>"${BASEDIR}/build.log"
    METAL_COMPILER_PATH=$(xcrun --toolchain Metal --sdk "${SDK_NAME}" --find metal 2>>"${BASEDIR}/build.log")
    if [[ -z ${METAL_COMPILER_PATH} ]] || ! "${METAL_COMPILER_PATH}" -v >>"${BASEDIR}/build.log" 2>&1; then
      echo -e "\nERROR: Metal compiler unavailable. Install Apple's Metal Toolchain with: xcodebuild -downloadComponent MetalToolchain\n" >&2
      return 1
    fi
  fi

  echo -e "\nINFO: Using Metal compiler: ${METAL_COMPILER_PATH}\n" >>"${BASEDIR}/build.log"
  mkdir -p "${METAL_DIRECTORY}" || return 1
  printf '#!/bin/bash\nexec %q -target %q -isysroot %q "$@"\n' \
    "${METAL_COMPILER_PATH}" "${METAL_TARGET}" "${SDK_PATH}" >"${METAL_DIRECTORY}/metal" || return 1
  chmod +x "${METAL_DIRECTORY}/metal" || return 1
  echo "${METAL_DIRECTORY}/metal"
}

get_min_version_cflags() {
  case ${ARCH} in
  armv7 | armv7s | arm64e)
    echo "-miphoneos-version-min=$(get_min_sdk_version)"
    ;;
  arm64)
    case ${FFMPEG_KIT_BUILD_TYPE} in
    ios)
      echo "-miphoneos-version-min=$(get_min_sdk_version)"
      ;;
    tvos)
      echo "-mappletvos-version-min=$(get_min_sdk_version)"
      ;;
    macos)
      echo "-mmacosx-version-min=$(get_min_sdk_version)"
      ;;
    visionos)
      echo ""
      ;;
    esac
    ;;
  x86-64)
    case ${FFMPEG_KIT_BUILD_TYPE} in
    ios)
      echo "-mios-simulator-version-min=$(get_min_sdk_version)"
      ;;
    tvos)
      echo "-mappletvsimulator-version-min=$(get_min_sdk_version)"
      ;;
    macos)
      echo "-mmacosx-version-min=$(get_min_sdk_version)"
      ;;
    esac
    ;;
  i386)
    echo "-mios-simulator-version-min=$(get_min_sdk_version)"
    ;;
  arm64-simulator)
    case ${FFMPEG_KIT_BUILD_TYPE} in
    ios)
      echo "-mios-simulator-version-min=$(get_min_sdk_version)"
      ;;
    tvos)
      echo "-mappletvsimulator-version-min=$(get_min_sdk_version)"
      ;;
    visionos)
      echo ""
      ;;
    esac
    ;;
  *-mac-catalyst)
    echo "-miphoneos-version-min=$(get_min_sdk_version)"
    ;;
  esac
}

# NOTE: iOS uses a single global minimum (IOS_MIN_VERSION) for every
# architecture except Mac Catalyst. arm64e is intentionally NOT special-cased
# here even though its built slice always reports minos 14.0 instead of the
# requested value. That bump is applied by the linker (ld64), which clamps
# arm64e to iOS 14.0 because arm64e userland (pointer authentication) does not
# exist before iOS 14. It is harmless: the fat binary also carries an arm64
# slice at IOS_MIN_VERSION, and dyld falls back to it on any device that cannot
# use arm64e, so no device is locked out. See also set_default_min_xx_platform_version().
get_min_sdk_version() {
  case ${ARCH} in
  *-mac-catalyst)
    echo "${MAC_CATALYST_MIN_VERSION}"
    ;;
  *)
    case ${FFMPEG_KIT_BUILD_TYPE} in
    ios)
      echo "${IOS_MIN_VERSION}"
      ;;
    tvos)
      echo "${TVOS_MIN_VERSION}"
      ;;
    macos)
      echo "${MACOS_MIN_VERSION}"
      ;;
    visionos)
      echo "${VISIONOS_MIN_VERSION}"
      ;;
    esac
    ;;
  esac
}

get_min_sdk_version_flag() {
  echo "-DFFMPEG_KIT_MIN_SDK=$(get_min_sdk_version)"
}

get_sdk_path() {
  echo "$(xcrun --sdk "$(get_sdk_name)" --show-sdk-path 2>>"${BASEDIR}"/build.log)"
}

#
# 1. XCFRAMEWORK NAME
#
exit_xcframework() {
  echo -e "ERROR: Building $1 xcframework failed\n" 1>>"${BASEDIR}"/build.log 2>&1
  exit 1
}

#
# 1. FRAMEWORK NAME
#
exit_framework() {
  echo -e "ERROR: Building $1 framework failed\n" 1>>"${BASEDIR}"/build.log 2>&1
  exit 1
}

#
# 1. UNIVERSAL LIBRARY NAME
#
exit_universal_library() {
  echo -e "\nERROR: Failed to build universal $1 library\n" 1>>"${BASEDIR}"/build.log 2>&1
  exit 1
}

create_mason_cross_file() {
  cat >"$1" <<EOF
[binaries]
c = '$CC'
cpp = '$CXX'
ar = '$AR'
strip = '$STRIP'
pkg-config = 'pkg-config'

[properties]
has_function_printf = true

[host_machine]
system = '$(get_meson_target_host_family)'
cpu_family = '$(get_meson_target_cpu_family)'
cpu = '$(get_target_cpu)'
endian = 'little'

[built-in options]
default_library = 'static'
prefix = '${LIB_INSTALL_PREFIX}'
EOF
}

create_fontconfig_package_config() {
  local FONTCONFIG_VERSION="$1"

  cat >"${INSTALL_PKG_CONFIG_DIR}/fontconfig.pc" <<EOF
prefix=${BASEDIR}/prebuilt/$(get_build_directory)/fontconfig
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
Requires:  freetype2 >= 21.0.15, uuid, expat >= 2.2.0, libiconv
Requires.private:
Libs: -L\${libdir} -lfontconfig
Libs.private:
Cflags: -I\${includedir}
EOF
}

create_freetype_package_config() {
  local FREETYPE_VERSION="$1"

  cat >"${INSTALL_PKG_CONFIG_DIR}/freetype2.pc" <<EOF
prefix=${BASEDIR}/prebuilt/$(get_build_directory)/freetype
exec_prefix=\${prefix}
libdir=\${exec_prefix}/lib
includedir=\${prefix}/include

Name: FreeType 2
URL: https://freetype.org
Description: A free, high-quality, and portable font engine.
Version: ${FREETYPE_VERSION}
Requires: libpng
Requires.private: zlib, libbrotlidec
Libs: -L\${libdir} -lfreetype
Libs.private:
Cflags: -I\${includedir}/freetype2
EOF
}

create_giflib_package_config() {
  local GIFLIB_VERSION="$1"

  cat >"${INSTALL_PKG_CONFIG_DIR}/giflib.pc" <<EOF
prefix=${BASEDIR}/prebuilt/$(get_build_directory)/giflib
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
prefix=${BASEDIR}/prebuilt/$(get_build_directory)/gmp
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
  local EXTRA_LIBS="$2"

  cat >"${INSTALL_PKG_CONFIG_DIR}/gnutls.pc" <<EOF
prefix=${BASEDIR}/prebuilt/$(get_build_directory)/gnutls
exec_prefix=\${prefix}
libdir=\${exec_prefix}/lib
includedir=\${prefix}/include

Name: gnutls
Description: GNU TLS Implementation

Version: ${GNUTLS_VERSION}
Requires: nettle, hogweed
Cflags: -I\${includedir}
Libs: -L\${libdir} -lgnutls ${EXTRA_LIBS}
Libs.private: -lgmp
EOF
}

create_libmp3lame_package_config() {
  local LAME_VERSION="$1"

  cat >"${INSTALL_PKG_CONFIG_DIR}/libmp3lame.pc" <<EOF
prefix=${BASEDIR}/prebuilt/$(get_build_directory)/lame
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
  local LIB_ICONV_VERSION=$(grep '_LIBICONV_VERSION' "${SDK_PATH}"/usr/include/iconv.h | grep -Eo '0x.*' | grep -Eo '.*    ')

  # AFTER XCODE 15.0, libcharset DOES NOT CONTAIN ALL ARCHITECTURES WE SUPPORT
  if [[ -n "$DETECTED_IOS_SDK_VERSION" && $(compare_versions "$DETECTED_IOS_SDK_VERSION" "17.0") -ge 0 ]] ||
   [[ -n "$DETECTED_MACOS_SDK_VERSION" && $(compare_versions "$DETECTED_MACOS_SDK_VERSION" "14.0") -ge 0 ]] ||
   [[ -n "$DETECTED_TVOS_SDK_VERSION" && $(compare_versions "$DETECTED_TVOS_SDK_VERSION" "17.0") -ge 0 ]]; then
    local _REQUIRES_LIBS="-liconv"
  else
    local _REQUIRES_LIBS="-liconv -lcharset"
  fi

  cat >"${INSTALL_PKG_CONFIG_DIR}/libiconv.pc" <<EOF
prefix=${SDK_PATH}/usr
exec_prefix=\${prefix}
libdir=\${exec_prefix}/lib
includedir=\${prefix}/include

Name: libiconv
Description: Character set conversion library
Version: ${LIB_ICONV_VERSION}

Requires:
Libs: -L\${libdir} ${_REQUIRES_LIBS}
Cflags: -I\${includedir}
EOF
}

create_libpng_package_config() {
  local LIBPNG_VERSION="$1"

  cat >"${INSTALL_PKG_CONFIG_DIR}/libpng.pc" <<EOF
prefix=${BASEDIR}/prebuilt/$(get_build_directory)/libpng
exec_prefix=\${prefix}
libdir=\${exec_prefix}/lib
includedir=\${prefix}/include

Name: libpng
Description: Loads and saves PNG files
Version: ${LIBPNG_VERSION}
Requires:
Cflags: -I\${includedir}
Libs: -L\${libdir} -lpng
EOF
}

create_libplacebo_package_config() {
  local LIBPLACEBO_VERSION="$1"

  # libplacebo HAS C++ SOURCES, SO IT ALSO NEEDS THE C++ RUNTIME. SHADERC ARRIVES THROUGH Requires
  cat >"${INSTALL_PKG_CONFIG_DIR}/libplacebo.pc" <<EOF
prefix=${LIB_INSTALL_BASE}/libplacebo
exec_prefix=\${prefix}
libdir=\${exec_prefix}/lib
includedir=\${prefix}/include

pl_has_d3d11=0
pl_has_dovi=1
pl_has_gl_proc_addr=1
pl_has_glslang=0
pl_has_lcms=0
pl_has_libdovi=0
pl_has_opengl=0
pl_has_shaderc=1
pl_has_vk_proc_addr=0
pl_has_vulkan=1
pl_has_xxhash=0

Name: libplacebo
Description: Reusable library for GPU-accelerated video/image rendering
Version: ${LIBPLACEBO_VERSION}
Requires: shaderc >= 2019.1
Libs: -L\${libdir} -lplacebo -lm
Libs.private: -lc++
Cflags: -I\${includedir} -DPL_HAVE_PTHREAD -DPL_STATIC
EOF
}

create_libvorbis_package_config() {
  local LIBVORBIS_VERSION="$1"

  cat >"${INSTALL_PKG_CONFIG_DIR}/vorbis.pc" <<EOF
prefix=${BASEDIR}/prebuilt/$(get_build_directory)/libvorbis
exec_prefix=\${prefix}
libdir=\${prefix}/lib
includedir=\${prefix}/include

Name: vorbis
Description: vorbis is the primary Ogg Vorbis library
Version: ${LIBVORBIS_VERSION}

Requires: ogg
Libs: -L\${libdir} -lvorbis -lm
Cflags: -I\${includedir}
EOF

  cat >"${INSTALL_PKG_CONFIG_DIR}/vorbisenc.pc" <<EOF
prefix=${BASEDIR}/prebuilt/$(get_build_directory)/libvorbis
exec_prefix=\${prefix}
libdir=\${prefix}/lib
includedir=\${prefix}/include

Name: vorbisenc
Description: vorbisenc is a library that provides a convenient API for setting up an encoding environment using libvorbis
Version: ${LIBVORBIS_VERSION}

Requires: vorbis
Conflicts:
Libs: -L\${libdir} -lvorbisenc
Cflags: -I\${includedir}
EOF

  cat >"${INSTALL_PKG_CONFIG_DIR}/vorbisfile.pc" <<EOF
prefix=${BASEDIR}/prebuilt/$(get_build_directory)/libvorbis
exec_prefix=\${prefix}
libdir=\${prefix}/lib
includedir=\${prefix}/include

Name: vorbisfile
Description: vorbisfile is a library that provides a convenient high-level API for decoding and basic manipulation of all Vorbis I audio streams
Version: ${LIBVORBIS_VERSION}

Requires: vorbis
Conflicts:
Libs: -L\${libdir} -lvorbisfile
Cflags: -I\${includedir}
EOF
}

create_libxml2_package_config() {
  local LIBXML2_VERSION="$1"

  cat >"${INSTALL_PKG_CONFIG_DIR}/libxml-2.0.pc" <<EOF
prefix=${BASEDIR}/prebuilt/$(get_build_directory)/libxml2
exec_prefix=\${prefix}
libdir=\${exec_prefix}/lib
includedir=\${prefix}/include
modules=1

Name: libXML
Version: ${LIBXML2_VERSION}
Description: libXML library version2.
Requires: libiconv
Libs: -L\${libdir} -lxml2
Libs.private:   -lz -lm
Cflags: -I\${includedir} -I\${includedir}/libxml2
EOF
}

#
# REWRITES THE vulkan.pc WRITTEN BY vulkan-headers (create_vulkan_package_config) SO IT ALSO LINKS THE STATIC MOLTENVK
# LIBRARY, WHICH FFMPEG USES WITH --enable-vulkan-static. THE HEADERS STAY THE ONES OF vulkan-headers. EVERYTHING IS IN
# Libs, NOT Libs.private, BECAUSE FFMPEG READS THIS FILE WITHOUT --static
#
# 1. <version>, THE VERSION OF THE VULKAN HEADERS
#
create_moltenvk_package_config() {
  local VULKAN_VERSION="$1"
  local MOLTENVK_FRAMEWORKS="-framework Metal -framework Foundation -framework QuartzCore -framework IOSurface -framework CoreGraphics"

  case ${ARCH} in
  *-mac-catalyst)
    # MOLTENVK COMPILES ITS macOS IOKit CODE FOR MAC CATALYST TOO (MVK_MACOS COVERS TARGET_OS_MACCATALYST), BUT ITS VIEW
    # CODE IS THE iOS ONE: THE CATALYST SDK DEFINES __IPHONE_OS_VERSION_MAX_ALLOWED, SO mvk_vulkan.h SETS
    # VK_USE_PLATFORM_IOS_MVK AND MOLTENVK USES UIView AND UIScreen. ITS AppKit CODE IS FOR MVK_MACOS && !MVK_MACCAT ONLY
    MOLTENVK_FRAMEWORKS+=" -framework IOKit -framework UIKit"
    ;;
  *)
    case ${FFMPEG_KIT_BUILD_TYPE} in
    macos)
      MOLTENVK_FRAMEWORKS+=" -framework IOKit -framework AppKit"
      ;;
    *)
      MOLTENVK_FRAMEWORKS+=" -framework UIKit"
      ;;
    esac
    ;;
  esac

  cat >"${INSTALL_PKG_CONFIG_DIR}/vulkan.pc" <<EOF
prefix=${LIB_INSTALL_BASE}/moltenvk
exec_prefix=\${prefix}
libdir=\${exec_prefix}/lib
includedir=${LIB_INSTALL_BASE}/vulkan-headers/include

Name: vulkan
Description: Vulkan Headers and the static MoltenVK Vulkan implementation
Version: ${VULKAN_VERSION}

Libs: -L\${libdir} -lMoltenVK ${MOLTENVK_FRAMEWORKS} -lc++
Cflags: -I\${includedir}
EOF
}

#
# 1. shaderc version
# 2. library directory name (lib or lib64)
#
create_shaderc_package_config() {
  local SHADERC_VERSION="$1"
  local SHADERC_LIB_DIR_NAME="$2"
  local SHADERC_PC_NAME

  # BOTH FILES DESCRIBE THE STATIC BUNDLE OF SHADERC, GLSLANG AND SPIRV-TOOLS (libshaderc_combined.a), WHICH NEEDS THE
  # C++ RUNTIME. libplacebo READS shaderc.pc
  for SHADERC_PC_NAME in shaderc shaderc_combined; do
    cat >"${INSTALL_PKG_CONFIG_DIR}/${SHADERC_PC_NAME}.pc" <<EOF || return 1
prefix=${LIB_INSTALL_BASE}/shaderc
exec_prefix=\${prefix}
libdir=\${exec_prefix}/${SHADERC_LIB_DIR_NAME}
includedir=\${prefix}/include

Name: shaderc
Description: Tools and libraries for Vulkan shader compilation
Version: ${SHADERC_VERSION}
URL: https://github.com/google/shaderc

Libs: -L\${libdir} -lshaderc_combined
Libs.private: -lc++
Cflags: -I\${includedir}
EOF
  done
}

create_snappy_package_config() {
  local SNAPPY_VERSION="$1"

  cat >"${INSTALL_PKG_CONFIG_DIR}/snappy.pc" <<EOF
prefix=${BASEDIR}/prebuilt/$(get_build_directory)/snappy
exec_prefix=\${prefix}
libdir=\${prefix}/lib
includedir=\${prefix}/include

Name: snappy
Description: a fast compressor/decompressor
Version: ${SNAPPY_VERSION}

Requires:
Libs: -L\${libdir} -lz -lc++
Cflags: -I\${includedir}
EOF
}

create_soxr_package_config() {
  local SOXR_VERSION="$1"

  cat >"${INSTALL_PKG_CONFIG_DIR}/soxr.pc" <<EOF
prefix=${BASEDIR}/prebuilt/$(get_build_directory)/soxr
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

create_tesseract_package_config() {
  local TESSERACT_VERSION="$1"

  cat >"${INSTALL_PKG_CONFIG_DIR}/tesseract.pc" <<EOF
prefix=${BASEDIR}/prebuilt/$(get_build_directory)/tesseract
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

Requires: lept
Libs: -L\${libdir} -ltesseract -framework Accelerate
Cflags: -I\${includedir}
EOF
}

create_libuuid_system_package_config() {
  local UUID_VERSION="$1"

  cat >"${INSTALL_PKG_CONFIG_DIR}/uuid.pc" <<EOF
prefix=${SDK_PATH}
exec_prefix=\${prefix}
libdir=\${exec_prefix}/usr/lib
includedir=\${prefix}/include

Name: uuid
Description: Universally unique id library
Version: ${UUID_VERSION}
Requires:
Cflags: -I\${includedir}
Libs: -L\${libdir}
EOF
}

create_vulkan_package_config() {
  local VULKAN_VERSION="$1"

  # HEADERS ONLY. moltenvk REWRITES THIS FILE WITH ITS STATIC LIBRARY (create_moltenvk_package_config)
  cat >"${INSTALL_PKG_CONFIG_DIR}/vulkan.pc" <<EOF
prefix=${LIB_INSTALL_BASE}/vulkan-headers
exec_prefix=\${prefix}
includedir=\${prefix}/include

Name: vulkan
Description: Vulkan Headers
Version: ${VULKAN_VERSION}

Cflags: -I\${includedir}
EOF
}

create_xvidcore_package_config() {
  local XVIDCORE_VERSION="$1"

  cat >"${INSTALL_PKG_CONFIG_DIR}/xvidcore.pc" <<EOF
prefix=${BASEDIR}/prebuilt/$(get_build_directory)/xvidcore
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

create_zlib_system_package_config() {
  ZLIB_VERSION=$(sed -n 's/.*#define ZLIB_VERSION "\([^"]*\)".*/\1/p' "${SDK_PATH}"/usr/include/zlib.h)

  cat >"${INSTALL_PKG_CONFIG_DIR}/zlib.pc" <<EOF
prefix=${SDK_PATH}/usr
exec_prefix=\${prefix}
libdir=\${exec_prefix}/lib
includedir=\${prefix}/include

Name: zlib
Description: zlib compression library
Version: ${ZLIB_VERSION}

Requires:
Libs: -L\${libdir} -lz
Cflags: -I\${includedir}
EOF
}

create_bzip2_system_package_config() {
  BZIP2_VERSION=$(grep -Eo 'version.*of' "${SDK_PATH}"/usr/include/bzlib.h | sed -e 's/of//;s/version//g;s/\ //g')

  cat >"${INSTALL_PKG_CONFIG_DIR}/bzip2.pc" <<EOF
prefix=${SDK_PATH}/usr
exec_prefix=\${prefix}
libdir=\${exec_prefix}/lib
includedir=\${prefix}/include

Name: bzip2
Description: library for lossless, block-sorting data compression
Version: ${BZIP2_VERSION}

Requires:
Libs: -L\${libdir} -lbz2
Cflags: -I\${includedir}
EOF
}
