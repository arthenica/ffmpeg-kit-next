## 9.1.0
- Feature release based on native 9.1.0 (FFmpeg 9.1)
- `FFmpegKit.cancel()` and `FFmpegKit.cancel(sessionId)` now also stop sessions that wait to run or were started a moment ago. Before, the cancel was lost and the session ran to its end
- `copy_local_binaries.sh` stops when several native bundles match a platform. Choose one with `FFMPEG_KIT_ANDROID_BUNDLE` or `FFMPEG_KIT_IOS_BUNDLE`

## 9.0.2
- Bugfix release based on native 9.0.2 (FFmpeg 9.0.2)
- Deprecates named pipes in favour of FFmpegKit input/output buffers and streams
- Fixes [#85](https://github.com/arthenica/ffmpeg-kit-next/issues/85)

## 9.0.1
- Bugfix release based on native 9.0.1 (FFmpeg 9.0.2)
- Adds `FFmpegKitConfig.shutdown(int waitTimeout)` method

## 9.0.0
- Feature release based on native 9.0.0 (FFmpeg 9.0.1)
- Fixes [#22](https://github.com/arthenica/ffmpeg-kit-next/issues/22)

## 8.1.1
- Documents iPadOS as a supported platform

## 8.1.0
- Feature release based on native 8.1.0 (FFmpeg 8.1.2)

## 7.1.0
- Feature release based on native 7.1.0 (FFmpeg 7.1.5)
- Fixes [#1](https://github.com/arthenica/ffmpeg-kit-next/issues/1)

## 6.1.1
- Feature release based on native v6.1.1 (FFmpeg 6.1.6)

## 6.1.0
- Feature release based on native v6.1.0 (FFmpeg 6.1.2)
- Adds Flutter support for the native "ffkit" protocol classes:
  `FFmpegKitInputBuffer`, `FFmpegKitOutputBuffer`, `FFmpegKitStreamInput` and
  `FFmpegKitStreamOutput` for in-memory and streaming input/output
