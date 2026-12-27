/*
 * Copyright (c) 2026 Taner Sener
 *
 * This file is part of FFmpegKitNext.
 *
 * FFmpegKitNext is free software: you can redistribute it and/or modify
 * it under the terms of the GNU Lesser General License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * FFmpegKitNext is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU Lesser General License for more details.
 *
 * You should have received a copy of the GNU Lesser General License
 * along with FFmpegKitNext. If not, see <http://www.gnu.org/licenses/>.
 */

#ifndef FFMPEG_KIT_C_H
#define FFMPEG_KIT_C_H

/*
 * FFmpegKitNext flat C API for macOS.
 *
 * This is the C interface of libffmpegkit on macOS: functions over opaque
 * handles, plain integers and UTF-8 strings, with no Objective-C type in any
 * signature. It is meant for consumers that cannot use the Objective-C API,
 * such as Python through ctypes or cffi. Every function declared here is
 * exported by the library and nothing else is.
 *
 * The Objective-C API (FFmpegKit, FFmpegSession and friends) is unchanged and
 * remains the implementation behind these functions.
 *
 * MEMORY OWNERSHIP
 *
 *   - The library owns every allocation it hands out and every allocation is
 *     released by an ffk_*_free function from this header. Callers must never
 *     free returned memory themselves.
 *   - Every `char *` returned by this API is a heap allocated UTF-8 string
 *     owned by the caller and must be released with ffk_string_free(). A NULL
 *     return means the value is absent, never that an empty string was
 *     returned. `const char *` parameters are borrowed for the duration of the
 *     call and are never retained.
 *   - Every `uint8_t *` returned through an out parameter must be released
 *     with ffk_bytes_free().
 *   - Handles returned by this API are owned by the caller and must be
 *     released with the matching ffk_*_free function. Handles passed into
 *     callbacks are owned by the library and are only valid for the duration
 *     of the callback; use ffk_session_retain() to keep a session longer.
 *   - A list is a snapshot taken when it is returned. Elements taken from it
 *     are handles of their own and outlive the list.
 *   - Passing NULL for a handle is allowed: getters return 0 or NULL and
 *     ffk_*_free functions do nothing. Passing a handle of the wrong kind, or
 *     one that has already been released, is undefined behavior.
 *
 * TEXT
 *
 *   Text is UTF-8. A NULL text is the empty text, a NULL entry of an array of
 *   texts is an empty text, a NULL key of a key/value mapping is skipped and a
 *   NULL value of one is empty. Bytes that are not valid UTF-8 can not be held
 *   by the Objective-C classes behind this API, so a call given such text is
 *   rejected with an error and does nothing.
 *
 * ERROR HANDLING
 *
 *   No Objective-C exception ever escapes this API. Every entry point that can
 *   fail clears the calling thread's error slot on entry and, if the operation
 *   raises, stores the reason there and returns a neutral value (0, NULL or
 *   no-op). The ffk_*_free and ffk_*_list_size functions cannot fail and leave
 *   the slot alone, so an error outlives the release of the handles and
 *   strings of the failed call. Callers check ffk_has_error() and take the
 *   message with ffk_take_error(). The message can be of any length. A
 *   callback, a session delete listener or a free function runs with a slot
 *   of its own: what its own calls leave there is dropped when it returns, so
 *   it never shows up as the error of a call that it ran inside.
 *
 * CALLBACKS
 *
 *   Callbacks are a C function pointer plus a `void *user_data` cookie plus an
 *   ffk_free_cb that the library calls when it drops its last reference to the
 *   cookie. The library takes ownership of the cookie as soon as a call that
 *   accepts callbacks starts, even if that call fails or the callback is NULL,
 *   in which case the cookie is released before the call returns. Callbacks of
 *   asynchronous executions run on threads owned by the library. Nothing is
 *   promised about which thread that is, and asynchronous executions may run at
 *   the same time, so a callback has to be safe to run on any thread, next to
 *   another one. The *_get_*_callback() functions read back only callbacks that
 *   were registered through this API.
 *
 *   Complete callbacks run when execution finishes, without waiting for pending
 *   log delivery. Use ffk_session_get_output() or ffk_session_get_all_logs()
 *   to wait for that delivery, subject to their timeouts.
 *
 *   A global callback (ffk_config_enable_*_callback) can be replaced from any
 *   thread at any time, also while executions are running. The callback that
 *   was replaced can still be running on another thread when the call returns,
 *   and its cookie stays valid until its free function is called. That can
 *   happen on any thread, including one owned by the library, so release what
 *   the old callback uses from the free function, not after the replacing
 *   call.
 *
 *   The library does not release what it still holds when the process exits.
 *   The free function of a cookie that is still referenced then, by a session
 *   in the history, a global callback or a session delete listener, is not
 *   called. A consumer that needs its cookies released earlier releases each
 *   kind it registered: ffk_config_clear_sessions() for the callbacks of
 *   sessions, ffk_config_enable_*_callback() with a NULL callback for each
 *   global callback, and ffk_config_remove_session_delete_listener() for each
 *   session delete listener. A session that is still running, or that the
 *   consumer still holds a handle to, keeps its cookies until it has finished
 *   and the handle is released with ffk_session_free().
 *
 *   Before teardown, stop submissions and call ffk_config_shutdown(); if it
 *   returns 0, retry before releasing state used by active work. Completion callbacks
 *   may be dropped. Even after 1, queued blocks and handles may retain sessions
 *   and invoke cookie free functions later. Keep cleanup code and its runtime
 *   valid until queues drain and handles/callback registrations are released.
 *   See ffk_config_shutdown() for the timeout and callback grace rules.
 *
 * METADATA
 *
 *   Media, stream and chapter properties are exchanged as JSON text written by
 *   NSJSONSerialization: object keys are sorted and slashes are not escaped.
 *   Metadata given as JSON text has to be a JSON object; anything else leaves an
 *   object without properties.
 *
 *   A number property is a JSON integer that fits in 64 bits. A fraction, an
 *   exponent (5.0 and 1e2 are doubles although they are whole), a boolean, null
 *   and an integer outside the range are not numbers, but they are still there
 *   as JSON text.
 *
 * ENUMS
 *
 *   Enumerations cross this boundary as plain int:
 *
 *   - session state: 0 created, 1 running, 2 failed, 3 completed
 *   - log level: -16 stderr, -8 quiet, 0 panic, 8 fatal, 16 error, 24 warning,
 *     32 info, 40 verbose, 48 debug, 56 trace
 *   - log redirection strategy: 0 always print logs, 1 print logs when no
 *     callbacks are defined, 2 print logs when the global callback is not
 *     defined, 3 print logs when the session callback is not defined, 4 never
 *     print logs
 *   - signal: the POSIX signal number (2 SIGINT, 3 SIGQUIT, 13 SIGPIPE,
 *     15 SIGTERM, 24 SIGXCPU)
 *
 *   A log level is any int. FFmpeg compares every message with the level as a
 *   threshold and keeps the messages at or below it, so a value between two
 *   named levels, such as 20, is as valid as a named one.
 *
 *   The other enumerations have a closed set of values. A value outside of it
 *   is rejected the way text that is not valid UTF-8 is: the call stores the
 *   reason in the error slot, does nothing and returns a neutral value. The
 *   functions that create a session also take -1 as the log redirection
 *   strategy, for the strategy that ffk_config_set_log_redirection_strategy()
 *   configured. Any other value has to be a strategy.
 */

#include <stddef.h>
#include <stdint.h>

#define FFK_API __attribute__((visibility("default")))
#define FFMPEGKIT_DEPRECATED(message) __attribute__((deprecated(message)))

#ifdef __cplusplus
extern "C" {
#endif

/* ------------------------------------------------------------------------ */
/* Opaque handles                                                            */
/* ------------------------------------------------------------------------ */

typedef struct FFKSession FFKSession;
typedef struct FFKLog FFKLog;
typedef struct FFKStatistics FFKStatistics;
typedef struct FFKMediaInformation FFKMediaInformation;
typedef struct FFKStreamInformation FFKStreamInformation;
typedef struct FFKChapter FFKChapter;

typedef struct FFKStringList FFKStringList;
typedef struct FFKSessionList FFKSessionList;
typedef struct FFKLogList FFKLogList;
typedef struct FFKStatisticsList FFKStatisticsList;
typedef struct FFKStreamInformationList FFKStreamInformationList;
typedef struct FFKChapterList FFKChapterList;

/* ------------------------------------------------------------------------ */
/* Callback types                                                            */
/* ------------------------------------------------------------------------ */

/** Releases a callback cookie. Called by the library, runs consumer code. */
typedef void (*ffk_free_cb)(void *user_data);

typedef void (*ffk_log_cb)(FFKLog *log, void *user_data);
typedef void (*ffk_statistics_cb)(FFKStatistics *statistics, void *user_data);
typedef void (*ffk_session_cb)(FFKSession *session, void *user_data);
typedef void (*ffk_session_delete_cb)(long session_id, void *user_data);

/* ------------------------------------------------------------------------ */
/* Errors and memory                                                         */
/* ------------------------------------------------------------------------ */

/** Returns 1 when the last call on this thread failed, 0 otherwise. */
FFK_API int ffk_has_error(void);

/**
 * Takes the error message left by the last failed call on this thread and
 * clears the slot.
 *
 * @return error message to release with ffk_string_free(), or NULL
 */
FFK_API char *ffk_take_error(void);

/** Clears the calling thread's error slot. */
FFK_API void ffk_clear_error(void);

/** Releases a string returned by this API. NULL is ignored. */
FFK_API void ffk_string_free(char *value);

/** Releases a byte buffer returned by this API. NULL is ignored. */
FFK_API void ffk_bytes_free(uint8_t *data);

/* ------------------------------------------------------------------------ */
/* Lists                                                                     */
/* ------------------------------------------------------------------------ */

FFK_API size_t ffk_string_list_size(const FFKStringList *list);
/** @return element to release with ffk_string_free(), or NULL when out of range */
FFK_API char *ffk_string_list_get(const FFKStringList *list, size_t index);
FFK_API void ffk_string_list_free(FFKStringList *list);

FFK_API size_t ffk_session_list_size(const FFKSessionList *list);
/** @return element to release with ffk_session_free(), or NULL when out of range */
FFK_API FFKSession *ffk_session_list_get(const FFKSessionList *list, size_t index);
FFK_API void ffk_session_list_free(FFKSessionList *list);

FFK_API size_t ffk_log_list_size(const FFKLogList *list);
/** @return element to release with ffk_log_free(), or NULL when out of range */
FFK_API FFKLog *ffk_log_list_get(const FFKLogList *list, size_t index);
FFK_API void ffk_log_list_free(FFKLogList *list);

FFK_API size_t ffk_statistics_list_size(const FFKStatisticsList *list);
/** @return element to release with ffk_statistics_free(), or NULL when out of range */
FFK_API FFKStatistics *ffk_statistics_list_get(const FFKStatisticsList *list, size_t index);
FFK_API void ffk_statistics_list_free(FFKStatisticsList *list);

FFK_API size_t ffk_stream_information_list_size(const FFKStreamInformationList *list);
/** @return element to release with ffk_stream_information_free(), or NULL */
FFK_API FFKStreamInformation *ffk_stream_information_list_get(const FFKStreamInformationList *list, size_t index);
FFK_API void ffk_stream_information_list_free(FFKStreamInformationList *list);

FFK_API size_t ffk_chapter_list_size(const FFKChapterList *list);
/** @return element to release with ffk_chapter_free(), or NULL when out of range */
FFK_API FFKChapter *ffk_chapter_list_get(const FFKChapterList *list, size_t index);
FFK_API void ffk_chapter_list_free(FFKChapterList *list);

/* ------------------------------------------------------------------------ */
/* Log                                                                       */
/* ------------------------------------------------------------------------ */

FFK_API FFKLog *ffk_log_create(long session_id, int level, const char *message);
FFK_API void ffk_log_free(FFKLog *log);
FFK_API long ffk_log_get_session_id(const FFKLog *log);
FFK_API int ffk_log_get_level(const FFKLog *log);
FFK_API char *ffk_log_get_message(const FFKLog *log);

/* ------------------------------------------------------------------------ */
/* Statistics                                                                */
/* ------------------------------------------------------------------------ */

FFK_API FFKStatistics *ffk_statistics_create(long session_id, int video_frame_number, float video_fps, float video_quality, int64_t size, double time, double bitrate, double speed);
FFK_API void ffk_statistics_free(FFKStatistics *statistics);
FFK_API long ffk_statistics_get_session_id(const FFKStatistics *statistics);
FFK_API int ffk_statistics_get_video_frame_number(const FFKStatistics *statistics);
FFK_API float ffk_statistics_get_video_fps(const FFKStatistics *statistics);
FFK_API float ffk_statistics_get_video_quality(const FFKStatistics *statistics);
FFK_API int64_t ffk_statistics_get_size(const FFKStatistics *statistics);
FFK_API double ffk_statistics_get_time(const FFKStatistics *statistics);
FFK_API double ffk_statistics_get_bitrate(const FFKStatistics *statistics);
FFK_API double ffk_statistics_get_speed(const FFKStatistics *statistics);

/* ------------------------------------------------------------------------ */
/* Session                                                                   */
/* ------------------------------------------------------------------------ */

/**
 * Creates a plain session, the base every kit session is built on.
 *
 * @param log_redirection_strategy strategy as int, or -1 to use the value
 * configured with ffk_config_set_log_redirection_strategy()
 */
FFK_API FFKSession *ffk_abstract_session_create(const char *const *arguments, size_t argument_count, ffk_log_cb log_callback, void *log_user_data, ffk_free_cb log_free, int log_redirection_strategy);

/**
 * Creates an FFmpeg session without running it. While the library is running,
 * every session is added to history when it is created.
 *
 * @param log_redirection_strategy strategy as int, or -1 to use the value
 * configured with ffk_config_set_log_redirection_strategy()
 */
FFK_API FFKSession *ffk_ffmpeg_session_create(const char *const *arguments, size_t argument_count, ffk_session_cb complete_callback, void *complete_user_data, ffk_free_cb complete_free, ffk_log_cb log_callback, void *log_user_data, ffk_free_cb log_free, ffk_statistics_cb statistics_callback,
                                              void *statistics_user_data, ffk_free_cb statistics_free, int log_redirection_strategy);

FFK_API FFKSession *ffk_ffprobe_session_create(const char *const *arguments, size_t argument_count, ffk_session_cb complete_callback, void *complete_user_data, ffk_free_cb complete_free, ffk_log_cb log_callback, void *log_user_data, ffk_free_cb log_free, int log_redirection_strategy);

FFK_API FFKSession *ffk_media_information_session_create(const char *const *arguments, size_t argument_count, ffk_session_cb complete_callback, void *complete_user_data, ffk_free_cb complete_free, ffk_log_cb log_callback, void *log_user_data, ffk_free_cb log_free);

/** Releases a session handle. The session itself stays in the history. */
FFK_API void ffk_session_free(FFKSession *session);

/** @return a new handle for the same session, to release with ffk_session_free() */
FFK_API FFKSession *ffk_session_retain(const FFKSession *session);

FFK_API long ffk_session_get_session_id(const FFKSession *session);
/** @return creation time as milliseconds since the epoch */
FFK_API int64_t ffk_session_get_create_time(const FFKSession *session);
/** @return start time as milliseconds since the epoch, 0 before it started */
FFK_API int64_t ffk_session_get_start_time(const FFKSession *session);
/** @return end time as milliseconds since the epoch, 0 before it ended */
FFK_API int64_t ffk_session_get_end_time(const FFKSession *session);
FFK_API long ffk_session_get_duration(const FFKSession *session);
FFK_API FFKStringList *ffk_session_get_arguments(const FFKSession *session);
FFK_API char *ffk_session_get_command(const FFKSession *session);
FFK_API FFKLogList *ffk_session_get_all_logs_with_timeout(const FFKSession *session, int wait_timeout);
FFK_API FFKLogList *ffk_session_get_all_logs(const FFKSession *session);
FFK_API FFKLogList *ffk_session_get_logs(const FFKSession *session);
FFK_API char *ffk_session_get_all_logs_as_string_with_timeout(const FFKSession *session, int wait_timeout);
FFK_API char *ffk_session_get_all_logs_as_string(const FFKSession *session);
FFK_API char *ffk_session_get_logs_as_string(const FFKSession *session);
FFK_API char *ffk_session_get_output(const FFKSession *session);
FFK_API int ffk_session_get_state(const FFKSession *session);

/**
 * @param value receives the return code value when one exists
 * @return 1 when the session has a return code, 0 otherwise
 */
FFK_API int ffk_session_get_return_code(const FFKSession *session, int *value);

/**
 * @return the description of the failure, or NULL when the session has not
 * failed. Despite the name it is not always a stack trace: the format is
 * platform specific.
 */
FFK_API char *ffk_session_get_fail_stack_trace(const FFKSession *session);
FFK_API int ffk_session_get_log_redirection_strategy(const FFKSession *session);
FFK_API int ffk_session_there_are_asynchronous_messages_in_transmit(const FFKSession *session);
FFK_API void ffk_session_wait_for_asynchronous_messages_in_transmit(const FFKSession *session, int timeout);
FFK_API void ffk_session_add_log(FFKSession *session, long log_session_id, int level, const char *message);
FFK_API void ffk_session_start_running(FFKSession *session);
FFK_API void ffk_session_complete(FFKSession *session, int return_code);

/**
 * Marks the session as failed. The text becomes the reason of an NSException.
 * ffk_session_get_fail_stack_trace() describes the failure and always contains
 * the text; its format is platform specific, and on macOS it is that
 * exception's user info followed by its call stack.
 */
FFK_API void ffk_session_fail(FFKSession *session, const char *error);
FFK_API int ffk_session_is_ffmpeg(const FFKSession *session);
FFK_API int ffk_session_is_ffprobe(const FFKSession *session);
FFK_API int ffk_session_is_media_information(const FFKSession *session);
/** Cancels this session, as ffk_ffmpegkit_cancel_session() does by id. */
FFK_API void ffk_session_cancel(FFKSession *session);

/**
 * Reads back the log callback registered for this session.
 *
 * Objective-C blocks cannot be inspected, so only callbacks registered through
 * this C API can be read back; a callback set through the Objective-C API
 * reports 0. The returned user_data is borrowed and stays valid for as long as
 * the session holds the callback.
 *
 * @return 1 when a callback registered through this API is present, 0 otherwise
 */
FFK_API int ffk_session_get_log_callback(const FFKSession *session, ffk_log_cb *callback, void **user_data);

/** Same rules as ffk_session_get_log_callback(). */
FFK_API int ffk_session_get_complete_callback(const FFKSession *session, ffk_session_cb *callback, void **user_data);

/* ---- FFmpeg session specific -------------------------------------------- */

/** Statistics functions return NULL for a session that is not an FFmpeg session. */
FFK_API FFKStatisticsList *ffk_ffmpeg_session_get_all_statistics_with_timeout(FFKSession *session, int wait_timeout);
FFK_API FFKStatisticsList *ffk_ffmpeg_session_get_all_statistics(FFKSession *session);
FFK_API FFKStatisticsList *ffk_ffmpeg_session_get_statistics(FFKSession *session);
FFK_API FFKStatistics *ffk_ffmpeg_session_get_last_received_statistics(FFKSession *session);
FFK_API void ffk_ffmpeg_session_add_statistics(FFKSession *session, const FFKStatistics *statistics);
/** Same rules as ffk_session_get_log_callback(). */
FFK_API int ffk_ffmpeg_session_get_statistics_callback(const FFKSession *session, ffk_statistics_cb *callback, void **user_data);

/* ---- media information session specific --------------------------------- */

FFK_API FFKMediaInformation *ffk_media_information_session_get_media_information(FFKSession *session);
FFK_API void ffk_media_information_session_set_media_information(FFKSession *session, FFKMediaInformation *media_information);

/* ------------------------------------------------------------------------ */
/* Chapter                                                                   */
/* ------------------------------------------------------------------------ */

/**
 * @param value_json chapter properties as a JSON object; anything else is
 * treated as no properties
 */
FFK_API FFKChapter *ffk_chapter_create(const char *value_json);
FFK_API void ffk_chapter_free(FFKChapter *chapter);

/**
 * @param value receives the property, and is left alone when there is none
 * @return 1 when the property is a JSON integer that fits in 64 bits, 0
 * otherwise
 */
FFK_API int ffk_chapter_get_number_property(FFKChapter *chapter, const char *key, int64_t *value);
FFK_API char *ffk_chapter_get_string_property(FFKChapter *chapter, const char *key);
/** @return the property as JSON text, or NULL when it does not exist */
FFK_API char *ffk_chapter_get_property_json(FFKChapter *chapter, const char *key);
/** @return every property as JSON text, or NULL */
FFK_API char *ffk_chapter_get_all_properties_json(FFKChapter *chapter);

/* ------------------------------------------------------------------------ */
/* Stream information                                                        */
/* ------------------------------------------------------------------------ */

/**
 * @param value_json stream properties as a JSON object; anything else is
 * treated as no properties
 */
FFK_API FFKStreamInformation *ffk_stream_information_create(const char *value_json);
FFK_API void ffk_stream_information_free(FFKStreamInformation *stream);

/**
 * @param value receives the property, and is left alone when there is none
 * @return 1 when the property is a JSON integer that fits in 64 bits, 0
 * otherwise
 */
FFK_API int ffk_stream_information_get_number_property(FFKStreamInformation *stream, const char *key, int64_t *value);
FFK_API char *ffk_stream_information_get_string_property(FFKStreamInformation *stream, const char *key);
/** @return the property as JSON text, or NULL when it does not exist */
FFK_API char *ffk_stream_information_get_property_json(FFKStreamInformation *stream, const char *key);
/** @return every property as JSON text, or NULL */
FFK_API char *ffk_stream_information_get_all_properties_json(FFKStreamInformation *stream);

/* ------------------------------------------------------------------------ */
/* Media information                                                         */
/* ------------------------------------------------------------------------ */

/**
 * @param value_json the ffprobe JSON object; its "format" object holds the
 * format properties. Anything that is not a JSON object is treated as no
 * properties.
 * @param stream_json per stream properties as JSON text
 * @param chapter_json per chapter properties as JSON text
 */
FFK_API FFKMediaInformation *ffk_media_information_create(const char *value_json, const char *const *stream_json, size_t stream_count, const char *const *chapter_json, size_t chapter_count);
FFK_API void ffk_media_information_free(FFKMediaInformation *media_information);
FFK_API FFKStreamInformationList *ffk_media_information_get_streams(FFKMediaInformation *media_information);
FFK_API FFKChapterList *ffk_media_information_get_chapters(FFKMediaInformation *media_information);

/**
 * @param value receives the property, and is left alone when there is none
 * @return 1 when the property is a JSON integer that fits in 64 bits, 0
 * otherwise
 */
FFK_API int ffk_media_information_get_number_property(FFKMediaInformation *media_information, const char *key, int64_t *value);
FFK_API char *ffk_media_information_get_string_property(FFKMediaInformation *media_information, const char *key);
/** @return the property as JSON text, or NULL when it does not exist */
FFK_API char *ffk_media_information_get_property_json(FFKMediaInformation *media_information, const char *key);

/**
 * @param value receives the property, and is left alone when there is none
 * @return 1 when the format property is a JSON integer that fits in 64 bits, 0
 * otherwise
 */
FFK_API int ffk_media_information_get_number_format_property(FFKMediaInformation *media_information, const char *key, int64_t *value);
FFK_API char *ffk_media_information_get_string_format_property(FFKMediaInformation *media_information, const char *key);
/** @return the format property as JSON text, or NULL when it does not exist */
FFK_API char *ffk_media_information_get_format_property_json(FFKMediaInformation *media_information, const char *key);
/** @return the format properties as JSON text, or NULL */
FFK_API char *ffk_media_information_get_format_properties_json(FFKMediaInformation *media_information);
/** @return every property as JSON text, or NULL */
FFK_API char *ffk_media_information_get_all_properties_json(FFKMediaInformation *media_information);

/** @return the parsed ffprobe output, or NULL when it cannot be parsed */
FFK_API FFKMediaInformation *ffk_media_information_parser_from(const char *ffprobe_json_output);

/**
 * Like ffk_media_information_parser_from(), but a parse failure also fills the
 * error slot with the reason.
 */
FFK_API FFKMediaInformation *ffk_media_information_parser_from_with_error(const char *ffprobe_json_output);

/* ------------------------------------------------------------------------ */
/* FFmpegKit                                                                 */
/* ------------------------------------------------------------------------ */

/**
 * Synchronously executes FFmpeg with the given arguments.
 *
 * @return the session of this execution, to release with ffk_session_free(),
 * or NULL with the error slot set when an argument is not valid UTF-8
 */
FFK_API FFKSession *ffk_ffmpegkit_execute_with_arguments(const char *const *arguments, size_t argument_count);

/**
 * Starts an asynchronous FFmpeg execution and returns immediately. Each
 * callback may be NULL.
 */
FFK_API FFKSession *ffk_ffmpegkit_execute_with_arguments_async(const char *const *arguments, size_t argument_count, ffk_session_cb complete_callback, void *complete_user_data, ffk_free_cb complete_free, ffk_log_cb log_callback, void *log_user_data, ffk_free_cb log_free,
                                                               ffk_statistics_cb statistics_callback, void *statistics_user_data, ffk_free_cb statistics_free);

/**
 * Synchronously executes an FFmpeg command. Spaces split the command into
 * arguments; single or double quotes group them.
 */
FFK_API FFKSession *ffk_ffmpegkit_execute(const char *command);
FFK_API FFKSession *ffk_ffmpegkit_execute_async(const char *command, ffk_session_cb complete_callback, void *complete_user_data, ffk_free_cb complete_free, ffk_log_cb log_callback, void *log_user_data, ffk_free_cb log_free, ffk_statistics_cb statistics_callback, void *statistics_user_data,
                                                ffk_free_cb statistics_free);

/**
 * Cancels all submitted sessions that have not ended, running or not. An FFmpeg
 * session that waits ends as cancelled when its turn comes.
 *
 * FFprobe and media information sessions react to a cancel only while they wait
 * for stream data. A cancel covers all pending runs of a session that was
 * submitted more than once.
 */
FFK_API void ffk_ffmpegkit_cancel(void);
/**
 * Cancels the session with this id, as ffk_ffmpegkit_cancel() does for all. Has
 * no effect unless that session was submitted and has not ended.
 */
FFK_API void ffk_ffmpegkit_cancel_session(long session_id);
FFK_API FFKSessionList *ffk_ffmpegkit_list_sessions(void);

/* ------------------------------------------------------------------------ */
/* FFprobeKit                                                                */
/* ------------------------------------------------------------------------ */

FFK_API FFKSession *ffk_ffprobekit_execute_with_arguments(const char *const *arguments, size_t argument_count);
FFK_API FFKSession *ffk_ffprobekit_execute_with_arguments_async(const char *const *arguments, size_t argument_count, ffk_session_cb complete_callback, void *complete_user_data, ffk_free_cb complete_free, ffk_log_cb log_callback, void *log_user_data, ffk_free_cb log_free);
FFK_API FFKSession *ffk_ffprobekit_execute(const char *command);
FFK_API FFKSession *ffk_ffprobekit_execute_async(const char *command, ffk_session_cb complete_callback, void *complete_user_data, ffk_free_cb complete_free, ffk_log_cb log_callback, void *log_user_data, ffk_free_cb log_free);
FFK_API FFKSession *ffk_ffprobekit_get_media_information(const char *path, int wait_timeout);
FFK_API FFKSession *ffk_ffprobekit_get_media_information_async(const char *path, ffk_session_cb complete_callback, void *complete_user_data, ffk_free_cb complete_free, ffk_log_cb log_callback, void *log_user_data, ffk_free_cb log_free, int wait_timeout);
FFK_API FFKSession *ffk_ffprobekit_get_media_information_from_command(const char *command);

/**
 * Starts asynchronous media information extraction with a command that emits
 * JSON. The returned session handle is owned by the caller; execution may still
 * be running.
 */
FFK_API FFKSession *ffk_ffprobekit_get_media_information_from_command_async(const char *command, ffk_session_cb complete_callback, void *complete_user_data, ffk_free_cb complete_free, ffk_log_cb log_callback, void *log_user_data, ffk_free_cb log_free, int wait_timeout);

/**
 * Extracts media information synchronously using arguments that emit JSON.
 * Arguments are copied without command parsing. The caller owns the returned
 * handle.
 */
FFK_API FFKSession *ffk_ffprobekit_get_media_information_from_command_arguments(const char *const *arguments, size_t argument_count, int wait_timeout);

/**
 * Starts asynchronous media information extraction using arguments that emit
 * JSON. Arguments are copied without command parsing. The caller owns the
 * returned handle. Callback cookies follow the ownership rules documented at
 * the top of this header.
 */
FFK_API FFKSession *ffk_ffprobekit_get_media_information_from_command_arguments_async(const char *const *arguments, size_t argument_count, ffk_session_cb complete_callback, void *complete_user_data, ffk_free_cb complete_free, ffk_log_cb log_callback, void *log_user_data, ffk_free_cb log_free,
                                                                                      int wait_timeout);

FFK_API FFKSessionList *ffk_ffprobekit_list_ffprobe_sessions(void);
FFK_API FFKSessionList *ffk_ffprobekit_list_media_information_sessions(void);

/* ------------------------------------------------------------------------ */
/* FFmpegKitConfig                                                           */
/* ------------------------------------------------------------------------ */

FFK_API void ffk_config_enable_redirection(void);
FFK_API void ffk_config_disable_redirection(void);

/**
 * Permanently shuts down the library: requests FFmpeg cancellation, closes
 * streams, disables redirection and drops pending messages and delete
 * notifications. New executions fail without completion callbacks. Running
 * ffprobe and media information executions cannot be cancelled.
 *
 * Within timeout_ms, the first call allows up to two seconds of completion
 * callback grace, then up to one second before clearing history. Queued blocks
 * stay on their queues and fail without execution when served; callbacks may
 * run there during grace and are dropped afterwards. Admitted callbacks may
 * continue. After a return of 0, call again to wait longer; retries never restart
 * grace or callback delivery.
 *
 * In-flight results, full output and callbacks are not guaranteed. For
 * predictable results, cancel and wait for execution and output delivery first.
 * Even after 1, queued blocks and handles may retain sessions and invoke cookie
 * free functions later; keep cleanup code/state valid until those owners release.
 * Stop submissions and stream writers first. Do not wait while holding a lock
 * or thread that active work needs.
 *
 * @param timeout_ms total wait budget in milliseconds; 0 does not wait,
 * a negative value waits indefinitely for counted work and history cleanup
 * @return 1 when running executions, admitted callbacks, message delivery and
 * history cleanup have finished; 0 at the deadline or from counted library work
 * that cannot wait for itself. Queued blocks are excluded after grace.
 */
FFK_API int ffk_config_shutdown(int timeout_ms);
/** @return 1 after ffk_config_shutdown() was called, 0 before */
FFK_API int ffk_config_is_shutdown(void);

/**
 * Points fontconfig at a configuration directory by setting the
 * FONTCONFIG_PATH environment variable.
 *
 * @return 0 on success, non-zero on failure
 */
FFK_API int ffk_config_set_fontconfig_configuration_path(const char *path);
FFK_API void ffk_config_set_font_directory(const char *font_directory_path, const char *const *mapping_keys, const char *const *mapping_values, size_t mapping_count);
FFK_API void ffk_config_set_font_directory_list(const char *const *font_directories, size_t font_directory_count, const char *const *mapping_keys, const char *const *mapping_values, size_t mapping_count);

/**
 * Creates a named pipe (FIFO) in the "pipes" folder of the user's caches
 * directory.
 *
 * @return the path of the pipe to release with ffk_string_free(), or NULL
 * @deprecated Named pipes are deprecated. Use FFmpegKit input/output buffers and streams instead.
 */
FFK_API FFMPEGKIT_DEPRECATED("Named pipes are deprecated. Use FFmpegKit input/output buffers and streams instead.") char *ffk_config_register_new_ffmpeg_pipe(void);

/**
 * Deletes a named pipe created by ffk_config_register_new_ffmpeg_pipe().
 *
 * @deprecated Named pipes are deprecated. Use FFmpegKit input/output buffers and streams instead.
 */
FFK_API FFMPEGKIT_DEPRECATED("Named pipes are deprecated. Use FFmpegKit input/output buffers and streams instead.") void ffk_config_close_ffmpeg_pipe(const char *ffmpeg_pipe_path);

/**
 * Registers a copy of the data as a seekable input that ffmpeg reads through
 * an ffkitmem: url.
 *
 * @return the buffer id, or 0 when it could not be registered
 */
FFK_API long ffk_config_register_ffmpegkit_input_buffer(const uint8_t *data, size_t size);

/**
 * Registers a seekable output that ffmpeg writes through an ffkitmem: url.
 * A capacity of 0 selects the default.
 *
 * @return the buffer id, or 0 when it could not be registered
 */
FFK_API long ffk_config_register_ffmpegkit_output_buffer(long initial_capacity, long max_capacity);
/** @return the number of bytes in the buffer, or -1 when there is no such buffer */
FFK_API long ffk_config_get_ffmpegkit_buffer_size(long buffer_id);

/**
 * @param data receives a copy to release with ffk_bytes_free()
 * @param size receives the buffer size
 * @return 1 when a buffer was returned, 0 otherwise
 */
FFK_API int ffk_config_get_ffmpegkit_output_buffer(long buffer_id, uint8_t **data, size_t *size);
FFK_API void ffk_config_unregister_ffmpegkit_buffer(long buffer_id);

/**
 * Registers a non-seekable stream that ffmpeg reads or writes through an
 * ffkitstream: url.
 *
 * @param type 1 for an input stream, 2 for an output stream
 * @return the stream id, or 0 when it could not be registered
 */
FFK_API long ffk_config_register_ffmpegkit_stream(long capacity, int type);

/**
 * @param timeout_ms how long to wait for room, or a negative value to wait
 * without limit
 * @return the number of bytes written, or a negative FFmpeg error code
 */
FFK_API int ffk_config_write_ffmpegkit_stream(long stream_id, const uint8_t *data, size_t length, int timeout_ms);

/**
 * Reads the next chunk of an output stream. An empty chunk means the stream
 * has ended; no chunk means nothing arrived before the timeout.
 *
 * @param data receives a buffer to release with ffk_bytes_free()
 * @param size receives the buffer size
 * @return 1 when a chunk was returned, 0 otherwise
 */
FFK_API int ffk_config_read_ffmpegkit_stream(long stream_id, int max_bytes, int timeout_ms, uint8_t **data, size_t *size);
FFK_API void ffk_config_close_ffmpegkit_stream_input(long stream_id);
FFK_API void ffk_config_unregister_ffmpegkit_stream(long stream_id);

/**
 * Builds the url that addresses a registered buffer or stream.
 *
 * The ffkitmem and ffkitstream protocol handlers inside the library parse this
 * url, so it is built here rather than in the caller: one spelling, no drift.
 *
 * @param protocol "ffkitmem" or "ffkitstream"
 * @param id buffer or stream id
 * @param extension file extension hint, normalised by the library
 * @return url to release with ffk_string_free()
 */
FFK_API char *ffk_protocol_build_url(const char *protocol, long id, const char *extension);

FFK_API char *ffk_config_get_ffmpeg_version(void);
FFK_API char *ffk_config_get_version(void);
/** Apple builds have no LTS build concept: always 0. */
FFK_API int ffk_config_is_lts_build(void);
FFK_API char *ffk_config_get_build_date(void);
/** @return 0 on success, non-zero on failure */
FFK_API int ffk_config_set_environment_variable(const char *variable_name, const char *variable_value);
FFK_API void ffk_config_ignore_signal(int signal);

FFK_API void ffk_config_ffmpeg_execute(FFKSession *session);
FFK_API void ffk_config_ffprobe_execute(FFKSession *session);
FFK_API void ffk_config_get_media_information_execute(FFKSession *session, int wait_timeout);
FFK_API void ffk_config_async_ffmpeg_execute(FFKSession *session);
FFK_API void ffk_config_async_ffprobe_execute(FFKSession *session);
FFK_API void ffk_config_async_get_media_information_execute(FFKSession *session, int wait_timeout);

FFK_API void ffk_config_enable_log_callback(ffk_log_cb callback, void *user_data, ffk_free_cb free_user_data);
FFK_API void ffk_config_enable_statistics_callback(ffk_statistics_cb callback, void *user_data, ffk_free_cb free_user_data);
FFK_API void ffk_config_enable_ffmpeg_session_complete_callback(ffk_session_cb callback, void *user_data, ffk_free_cb free_user_data);
/** Same rules as ffk_session_get_log_callback(). */
FFK_API int ffk_config_get_ffmpeg_session_complete_callback(ffk_session_cb *callback, void **user_data);
FFK_API void ffk_config_enable_ffprobe_session_complete_callback(ffk_session_cb callback, void *user_data, ffk_free_cb free_user_data);
/** Same rules as ffk_session_get_log_callback(). */
FFK_API int ffk_config_get_ffprobe_session_complete_callback(ffk_session_cb *callback, void **user_data);
FFK_API void ffk_config_enable_media_information_session_complete_callback(ffk_session_cb callback, void *user_data, ffk_free_cb free_user_data);
/** Same rules as ffk_session_get_log_callback(). */
FFK_API int ffk_config_get_media_information_session_complete_callback(ffk_session_cb *callback, void **user_data);

FFK_API int ffk_config_get_log_level(void);
FFK_API void ffk_config_set_log_level(int level);
FFK_API char *ffk_config_log_level_to_string(int level);

FFK_API int ffk_config_get_session_history_size(void);
FFK_API void ffk_config_set_session_history_size(int session_history_size);
FFK_API FFKSession *ffk_config_get_session(long session_id);
FFK_API void ffk_config_delete_session(long session_id);

/**
 * Registers a session delete listener.
 *
 * @return token to pass to ffk_config_remove_session_delete_listener(), or 0
 * when the listener could not be registered
 */
FFK_API long ffk_config_add_session_delete_listener(ffk_session_delete_cb callback, void *user_data, ffk_free_cb free_user_data);
FFK_API void ffk_config_remove_session_delete_listener(long token);

FFK_API FFKSession *ffk_config_get_last_session(void);
FFK_API FFKSession *ffk_config_get_last_completed_session(void);
FFK_API FFKSessionList *ffk_config_get_sessions(void);
FFK_API void ffk_config_clear_sessions(void);
FFK_API FFKSessionList *ffk_config_get_ffmpeg_sessions(void);
FFK_API FFKSessionList *ffk_config_get_ffprobe_sessions(void);
FFK_API FFKSessionList *ffk_config_get_media_information_sessions(void);
FFK_API FFKSessionList *ffk_config_get_sessions_by_state(int state);

FFK_API int ffk_config_get_log_redirection_strategy(void);
FFK_API void ffk_config_set_log_redirection_strategy(int strategy);
FFK_API int ffk_config_messages_in_transmit(long session_id);
FFK_API char *ffk_config_session_state_to_string(int state);
/** @return the arguments a command splits into, to release with ffk_string_list_free() */
FFK_API FFKStringList *ffk_config_parse_arguments(const char *command);
FFK_API char *ffk_config_arguments_to_string(const char *const *arguments, size_t argument_count);

/* ------------------------------------------------------------------------ */
/* Packages and architecture                                                 */
/* ------------------------------------------------------------------------ */

FFK_API char *ffk_packages_get_package_name(void);
FFK_API FFKStringList *ffk_packages_get_external_libraries(void);
FFK_API char *ffk_arch_detect_get_arch(void);

#ifdef __cplusplus
} /* extern "C" */
#endif

#endif /* FFMPEG_KIT_C_H */
