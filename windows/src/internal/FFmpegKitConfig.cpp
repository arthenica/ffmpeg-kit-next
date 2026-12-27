/*
 * Copyright (c) 2022, 2026 Taner Sener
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

#include <pthread.h>
#include <sys/time.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <direct.h>
#include <stdlib.h>
extern "C" {
#include "fftools/cmdutils.h"
#include "libavformat/avio.h"
#include "libavutil/bprint.h"
#include "libavutil/common.h"
#include "libavutil/error.h"
#include "libavutil/ffversion.h"
#include "libavutil/mem.h"
}
#include "ArchDetect.h"
#include "FFmpegKit.h"
#include "FFmpegKitConfig.h"
#include "FFmpegSession.h"
#include "FFprobeKit.h"
#include "FFprobeSession.h"
#include "Level.h"
#include "LogRedirectionStrategy.h"
#include "MediaInformationSession.h"
#include "Packages.h"
#include "SessionState.h"
#include <algorithm>
#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cerrno>
#include <cstring>
#include <cstdint>
#include <fstream>
#include <future>
#include <limits>
#include <iostream>
#include <memory>
#include <mutex>
#include <thread>
#include <utility>

// INCLUDED LAST SO ITS MACROS DO NOT REACH THE HEADERS ABOVE. NOMINMAX KEEPS
// THE min/max MACROS FROM BREAKING std::min AND std::max
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <shlobj.h>
// INITGUID MAKES knownfolders.h DEFINE THE FOLDERID GUIDS IN THIS UNIT. LINKING
// THEM FROM THE STATIC libuuid.a MAKES LIBTOOL REFUSE TO BUILD THE DLL
#include <initguid.h>
#include <knownfolders.h>

extern "C" {
void set_report_callback(void (*callback)(int, float, float, int64_t, double, double, double));
void cancel_operation(long id);
}

/*
 * The session history and the global callbacks below own whatever the consumer
 * registered, and through the C API that includes cookies released by the
 * consumer's own free functions when the owning object is destroyed. They are
 * created on the heap and never destroyed, so that static destruction at
 * process exit cannot call into consumer code that is already gone.
 */

/* Session history variables */
static int sessionHistorySize;
static auto &sessionHistoryMap = *new std::map<long, std::shared_ptr<ffmpegkit::internal::Session>>();
static auto &sessionHistoryList = *new std::list<std::shared_ptr<ffmpegkit::internal::Session>>();
static auto &sessionMutex = *new std::recursive_mutex();
static std::list<std::weak_ptr<ffmpegkit::internal::SessionDeleteListener>> sessionDeleteListeners;
static auto &sessionDeleteListenerMutex = *new std::recursive_mutex();

/** Session control variables */
#define SESSION_MAP_SIZE 1000
static std::atomic<short> sessionMap[SESSION_MAP_SIZE];
/**
 * The session that owns each slot of sessionMap and the number of its
 * registrations not yet released. Both are guarded by sessionMapMutex, which is
 * the innermost lock: nothing is locked or called while it is held. It is never
 * destroyed, because workers may still release sessions at process exit.
 */
static long sessionMapIds[SESSION_MAP_SIZE];
static int sessionMapCounts[SESSION_MAP_SIZE];
static auto &sessionMapMutex = *new std::mutex();
static std::atomic<int> sessionInTransitMessageCountMap[SESSION_MAP_SIZE];

/** Holds callback defined to redirect logs */
static auto &logCallback = *new std::shared_ptr<const ffmpegkit::internal::LogCallback>();

/** Holds callback defined to redirect statistics */
static auto &statisticsCallback = *new std::shared_ptr<const ffmpegkit::internal::StatisticsCallback>();

/** Holds complete callbacks defined to redirect asynchronous execution results */
static auto &ffmpegSessionCompleteCallback = *new std::shared_ptr<const ffmpegkit::internal::FFmpegSessionCompleteCallback>();
static auto &ffprobeSessionCompleteCallback = *new std::shared_ptr<const ffmpegkit::internal::FFprobeSessionCompleteCallback>();
static auto &mediaInformationSessionCompleteCallback = *new std::shared_ptr<const ffmpegkit::internal::MediaInformationSessionCompleteCallback>();

/**
 * Guards the five global callbacks above. A consumer can replace them from any
 * thread while the log and statistics delivery thread and the session worker
 * threads read them. Readers retain the shared callback under the lock, then
 * copy and invoke it outside the lock. Writers construct replacements before
 * locking and release replaced callbacks after unlocking. Consumer copy
 * constructors and cookie cleanup can therefore re-enter the API.
 */
static auto &globalCallbackMutex = *new std::mutex();

/** Retains a global callback under the lock and copies it after unlocking. */
template <typename CallbackFunction> static CallbackFunction readGlobalCallback(const std::shared_ptr<const CallbackFunction> &slot) {
    std::shared_ptr<const CallbackFunction> snapshot;
    {
        std::lock_guard<std::mutex> lock(globalCallbackMutex);
        snapshot = slot;
    }
    return snapshot == nullptr ? CallbackFunction() : *snapshot;
}

/** Constructs and releases consumer callback objects outside the lock. */
template <typename CallbackFunction> static void exchangeGlobalCallback(std::shared_ptr<const CallbackFunction> &slot, const CallbackFunction &callback) {
    std::shared_ptr<const CallbackFunction> replacement;
    if (callback != nullptr) {
        replacement = std::make_shared<const CallbackFunction>(callback);
    }
    {
        std::lock_guard<std::mutex> lock(globalCallbackMutex);
        slot.swap(replacement);
    }
}

/**
 * Atomic, like the other settings below that the delivery thread and the
 * worker threads read while a consumer can change them.
 */
static std::atomic<ffmpegkit::internal::LogRedirectionStrategy> globalLogRedirectionStrategy;

/** Redirection control variables */
static std::atomic<int> redirectionEnabled(0);
static_assert(ATOMIC_INT_LOCK_FREE == 2, "DLL shutdown requires a lock-free redirection flag.");

/**
 * Counts the loops that deliver the asynchronous messages. A loop belongs to
 * the redirection that started it, so once the redirection is switched off and
 * on again, the loop of the earlier one ends instead of running next to the new
 * one.
 */
static std::atomic<int> redirectionGenerationId(0);

/*
 * Never destroyed: Windows terminates other threads before process-exit DLL
 * teardown, potentially leaving their synchronization state locked. The CRT
 * destroys DLL statics under the loader lock, where locking, notifying, or
 * joining another thread can deadlock. The session and global callback mutexes
 * above have the same lifetime for this reason. Let the OS reclaim this state.
 */
static auto &callbackDataMutex = *new std::recursive_mutex();
static auto &callbackMutex = *new std::mutex();
static auto &callbackMonitor = *new std::condition_variable();
/**
 * Serializes enabling and disabling the redirection. The flag, the callback
 * thread with its handle and the log and statistics hooks of FFmpeg change
 * together, so threads that enable and disable at the same time cannot detach
 * the wrong thread or leave the hooks out of step with the flag. It is not the
 * lock of the message queue, so threads that log do not wait while a thread is
 * created. Like the state above, it is never destroyed.
 */
static auto &redirectionMutex = *new std::mutex();
class CallbackData;
static auto &callbackDataList = *new std::list<std::unique_ptr<CallbackData>>();

/** Lifecycle and admissions share executionMutex. Synchronization outlives workers. */
enum LibraryState { LibraryRunning, LibraryTerminating, LibraryTerminated };
static std::atomic<LibraryState> shutdownState(LibraryRunning);
static auto &executionMutex = *new std::mutex();
static auto &executionMonitor = *new std::condition_variable();
static int pendingExecutions = 0;
/** Submitted threads that have not claimed their sessions; counted during grace only. */
static int queuedExecutionCount = 0;
static int activeCallbacks = 0;
static int activeDeliveryLoops = 0;
static bool queuedMessagesDiscarded = false;
static bool shutdownCleanupPending = false;
static std::chrono::steady_clock::time_point shutdownGraceDeadline;
/** Prevent self-wait in synchronous execution, callbacks and history cleanup too. */
static thread_local int libraryWorkDepth = 0;
static const char *const ShutdownReason = "FFmpegKit has been shut down";

static bool beginCallback(bool completion);
static void endCallback();
struct CallbackEnd {
    ~CallbackEnd() { endCallback(); }
};

/** Fields that control the handling of SIGNALs */
volatile int handleSIGQUIT = 1;
volatile int handleSIGINT = 1;
volatile int handleSIGTERM = 1;
volatile int handleSIGXCPU = 1;
volatile int handleSIGPIPE = 1;

/** Holds the id of the current execution */
__thread long globalSessionId = 0;

/** Holds the default log level */
std::atomic<int> configuredLogLevel(ffmpegkit::internal::LevelAVLogInfo);

#define FFKIT_RESOURCE_INPUT 1
#define FFKIT_RESOURCE_OUTPUT 2
#define FFKIT_DEFAULT_OUTPUT_CAPACITY 4096
#define FFKIT_DEFAULT_STREAM_CAPACITY 1048576

/*
 * The two helpers below (ffkit_max_alloc_size and ffkit_int64_add_overflow)
 * are duplicated verbatim in the Android, Apple and Linux FFmpegKit sources
 * because there is no shared native layer between the platforms. Keep all
 * three copies in sync: any change here must be mirrored in the others.
 */
static int64_t ffkit_max_alloc_size() {
    const uint64_t maxSize = (uint64_t)std::numeric_limits<size_t>::max();
    const uint64_t maxInt64 = (uint64_t)std::numeric_limits<int64_t>::max();
    return (int64_t)std::min(maxSize, maxInt64);
}

static bool ffkit_int64_add_overflow(const int64_t left, const int64_t right, int64_t *result) {
    if ((right > 0 && left > std::numeric_limits<int64_t>::max() - right) || (right < 0 && left < std::numeric_limits<int64_t>::min() - right)) {
        return true;
    }

    *result = left + right;
    return false;
}

typedef struct FFKitMemoryResource {
    int64_t id;
    int type;
    uint8_t *data;
    int64_t size;
    int64_t capacity;
    int64_t maxCapacity;
    int ownsData;
    int unregistered;
    int openCount;
    pthread_mutex_t mutex;
    struct FFKitMemoryResource *next;
} FFKitMemoryResource;

typedef struct FFKitMemoryHandle {
    FFKitMemoryResource *resource;
    int64_t position;
    int flags;
} FFKitMemoryHandle;

typedef struct FFKitStreamResource {
    int64_t id;
    int type;
    uint8_t *data;
    int64_t capacity;
    int64_t size;
    int64_t readPosition;
    int64_t writePosition;
    int closed;
    int writeClosed;
    int unregistered;
    int openCount;
    pthread_mutex_t mutex;
    pthread_cond_t canRead;
    pthread_cond_t canWrite;
    struct FFKitStreamResource *next;
} FFKitStreamResource;

typedef struct FFKitStreamHandle {
    FFKitStreamResource *resource;
    int flags;
    long sessionId;
} FFKitStreamHandle;

static pthread_mutex_t ffkitMemoryRegistryMutex = PTHREAD_MUTEX_INITIALIZER;
static pthread_mutex_t ffkitStreamRegistryMutex = PTHREAD_MUTEX_INITIALIZER;
static FFKitMemoryResource *ffkitMemoryResources = NULL;
static FFKitStreamResource *ffkitStreamResources = NULL;
static std::atomic<long long> ffkitNextResourceId(1);

#ifdef USES_FFMPEG_KIT_PROTOCOLS
typedef int (*ffkit_local_protocol_open_function)(int64_t, int, void **);
typedef int (*ffkit_local_protocol_read_function)(void *, unsigned char *, int);
typedef int (*ffkit_local_protocol_write_function)(void *, const unsigned char *, int);
typedef int64_t (*ffkit_local_protocol_seek_function)(void *, int64_t, int);
typedef int (*ffkit_local_protocol_close_function)(void *);

extern "C" void av_set_ffkitmem_functions(ffkit_local_protocol_open_function open_function, ffkit_local_protocol_read_function read_function, ffkit_local_protocol_write_function write_function, ffkit_local_protocol_seek_function seek_function, ffkit_local_protocol_close_function close_function);

extern "C" void av_set_ffkitstream_functions(ffkit_local_protocol_open_function open_function, ffkit_local_protocol_read_function read_function, ffkit_local_protocol_write_function write_function, ffkit_local_protocol_seek_function seek_function, ffkit_local_protocol_close_function close_function);
#endif

#ifdef __cplusplus
extern "C" {
#endif

/** Forward declaration for function defined in fftools/ffmpeg.c */
int ffmpeg_execute(int argc, char **argv);

/** Forward declaration for function defined in fftools/ffprobe.c */
int ffprobe_execute(int argc, char **argv);

/** Forward declaration for function defined in fftools/ffprobe.c */
void ffprobe_set_media_information_buffer(AVBPrint *buffer);

void ffmpegkit_log_callback_function(void *ptr, int level, const char *format, va_list vargs);

/* Per-session log duties defined in the fftools (fftools/opt_common.c and
 * fftools/ffprobe.c) plus the FFmpegKit callbacks that invoke them. Declared with
 * C linkage so they resolve against the C-compiled fftools objects. */
void ffmpegkit_report_write(void *ptr, int level, const char *fmt, va_list vl);
void ffmpegkit_show_log_capture(void *ptr, int level, const char *fmt, va_list vl);
int ffmpegkit_redirection_enabled(void);
void ffmpegkit_log_callback_default(void *ptr, int level, const char *format, va_list vargs);

#ifdef __cplusplus
}
#endif

static std::once_flag ffmpegKitInitializerFlag;
static pthread_t callbackThread;

void *ffmpegKitInitialize();

/**
 * Starts the callback thread after the state it uses has been constructed.
 */
const void *_ffmpegKitConfigInitializer{ffmpegKitInitialize()};

/**
 * Disables redirection before the remaining DLL statics are destroyed. Unlike
 * the Linux guard, this must not lock, notify, detach, or join: Windows runs DLL
 * destructors under the loader lock and has already terminated other threads
 * at process exit. Callback state stays alive until the OS reclaims it.
 * This is a process-exit guard, not a way to unload a DLL with active workers.
 */
static struct CallbackThreadShutdown {
    ~CallbackThreadShutdown() {
        redirectionEnabled.store(0, std::memory_order_relaxed);
    }
} callbackThreadShutdown;

enum CallbackType { LogType, StatisticsType };

static bool fs_exists(const std::string &s, const bool isFile, const bool isDirectory) {
    struct stat dir_info;

    if (stat(s.c_str(), &dir_info) == 0) {
        if (isFile && S_ISREG(dir_info.st_mode)) {
            return true;
        }
        if (isDirectory && S_ISDIR(dir_info.st_mode)) {
            return true;
        }
    }

    return false;
}

static bool fs_create_dir(const std::string &s) {
    if (!fs_exists(s, false, true)) {
        if (_mkdir(s.c_str()) != 0) {
            std::cout << "Failed to create directory: " << s << ". Operation failed with " << errno << "." << std::endl;
            return false;
        }
    }
    return true;
}

static bool fs_is_ascii(const std::wstring &path) {
    for (const wchar_t c : path) {
        if (c > 0x7F) {
            return false;
        }
    }
    return true;
}

/**
 * Returns an ASCII spelling of an existing path, or an empty string. fontconfig
 * on Windows only handles ASCII paths reliably.
 */
static std::string fs_to_ascii_path(std::wstring path) {
    while (path.size() > 3 && (path.back() == L'\\' || path.back() == L'/')) {
        path.pop_back();
    }
    if (path.empty()) {
        return "";
    }

    if (!fs_is_ascii(path)) {
        DWORD length = GetShortPathNameW(path.c_str(), NULL, 0);
        if (length == 0) {
            return "";
        }
        std::wstring shortPath(length, L'\0');
        length = GetShortPathNameW(path.c_str(), &shortPath[0], length);
        if (length == 0 || length >= shortPath.size()) {
            return "";
        }
        shortPath.resize(length);

        // 8.3 NAMES CAN BE DISABLED PER VOLUME, IN WHICH CASE THE LONG NAME
        // COMES BACK UNCHANGED
        if (!fs_is_ascii(shortPath)) {
            return "";
        }
        path = shortPath;
    }

    std::string asciiPath;
    asciiPath.reserve(path.size());
    for (const wchar_t c : path) {
        asciiPath.push_back(static_cast<char>(c));
    }
    return asciiPath;
}

/**
 * Returns the per-user local application data directory, falling back to the
 * user's temp directory. The path is ASCII, using its 8.3 short name when the
 * long name is not ASCII, because fontconfig opens files with the narrow ANSI
 * CRT functions and parses fonts.conf as UTF-8. Returns an empty string when
 * neither directory has an ASCII spelling.
 */
static std::string fs_local_cache_directory() {
    PWSTR localAppData = NULL;
    const HRESULT result = SHGetKnownFolderPath(FOLDERID_LocalAppData, KF_FLAG_CREATE, NULL, &localAppData);
    std::wstring localAppDataPath;
    if (SUCCEEDED(result) && localAppData != NULL) {
        localAppDataPath = localAppData;
    }
    // THE BUFFER MUST BE FREED EVEN WHEN THE CALL FAILS
    CoTaskMemFree(localAppData);

    std::string directory = fs_to_ascii_path(localAppDataPath);
    if (!directory.empty()) {
        return directory;
    }

    wchar_t tempPath[MAX_PATH + 1];
    const DWORD length = GetTempPathW(MAX_PATH + 1, tempPath);
    if (length == 0 || length > MAX_PATH) {
        return "";
    }
    return fs_to_ascii_path(std::wstring(tempPath, length));
}

/** Removes expired entries without destroying sessions while locked. */
std::list<long> deleteExpiredSessionsLocked(std::list<std::shared_ptr<ffmpegkit::internal::Session>> &retiredSessions) {
    std::list<long> deletedSessionIds;

    while (sessionHistoryList.size() > sessionHistorySize) {
        auto first = sessionHistoryList.begin();
        const long sessionId = (*first)->getSessionId();
        deletedSessionIds.push_back(sessionId);
        retiredSessions.splice(retiredSessions.end(), sessionHistoryList, first);
        sessionHistoryMap.erase(sessionId);
    }

    return deletedSessionIds;
}

void notifySessionDeleted(const long sessionId) {
    std::list<std::shared_ptr<ffmpegkit::internal::SessionDeleteListener>> listeners;

    std::unique_lock<std::recursive_mutex> listenerLock(sessionDeleteListenerMutex, std::defer_lock);
    listenerLock.lock();

    for (auto it = sessionDeleteListeners.begin(); it != sessionDeleteListeners.end();) {
        auto listener = it->lock();
        if (listener == nullptr) {
            it = sessionDeleteListeners.erase(it);
        } else {
            listeners.push_back(listener);
            ++it;
        }
    }

    listenerLock.unlock();

    for (auto it = listeners.begin(); it != listeners.end() && beginCallback(false); ++it) {
        CallbackEnd callbackEnd;
        try {
            (*it)->sessionDeleted(sessionId);
        } catch (const std::exception &exception) {
            std::cout << "Exception thrown inside session delete listener. " << exception.what() << std::endl;
        } catch (...) {
            std::cout << "Exception thrown inside session delete listener." << std::endl;
        }
    }
}

void notifySessionsDeleted(const std::list<long> &sessionIds) {
    for (auto it = sessionIds.begin(); it != sessionIds.end(); ++it) {
        notifySessionDeleted(*it);
    }
}

void addSessionToSessionHistory(const std::shared_ptr<ffmpegkit::internal::Session> session) {
    std::list<std::shared_ptr<ffmpegkit::internal::Session>> retiredSessions;
    std::unique_lock<std::recursive_mutex> lock(sessionMutex, std::defer_lock);
    std::list<long> deletedSessionIds;

    const long sessionId = session->getSessionId();

    lock.lock();

    /*
     * ASYNC SESSIONS CALL THIS METHOD TWICE
     * THIS CHECK PREVENTS ADDING THE SAME SESSION AGAIN
     */
    if (shutdownState == LibraryRunning && sessionHistoryMap.count(sessionId) == 0) {
        sessionHistoryMap.insert({sessionId, session});
        sessionHistoryList.push_back(session);
        deletedSessionIds = deleteExpiredSessionsLocked(retiredSessions);
    }

    lock.unlock();

    retiredSessions.clear();
    notifySessionsDeleted(deletedSessionIds);
}

/**
 * Callback data class.
 */
class CallbackData {
  public:
    CallbackData(const long sessionId, const int logLevel, const AVBPrint *data) : _type{LogType}, _sessionId{sessionId}, _logLevel{logLevel} {
        av_bprint_init(&_logData, 0, AV_BPRINT_SIZE_UNLIMITED);
        av_bprintf(&_logData, "%s", data->str);
    }

    CallbackData(const long sessionId, const int videoFrameNumber, const float videoFps, const float videoQuality, const int64_t size, const double time, const double bitrate, const double speed)
        : _type{StatisticsType}, _sessionId{sessionId}, _statisticsFrameNumber{videoFrameNumber}, _statisticsFps{videoFps}, _statisticsQuality{videoQuality}, _statisticsSize{size}, _statisticsTime{time}, _statisticsBitrate{bitrate}, _statisticsSpeed{speed} {}

    // DISABLE COPYING. THE COPY THE COMPILER WOULD GENERATE DUPLICATES THE
    // POINTER INSIDE _logData, NOT THE LOG LINE: FOR A SHORT LINE THE COPY
    // POINTS INTO THE ORIGINAL OBJECT, FOR A LONG ONE BOTH DESTRUCTORS FREE THE
    // SAME BUFFER. DELETING THE COPY CONSTRUCTOR AND COPY ASSIGNMENT MAKES ANY
    // COPY A BUILD ERROR
    CallbackData(const CallbackData &) = delete;
    CallbackData &operator=(const CallbackData &) = delete;

    ~CallbackData() {
        if (_type == LogType) {
            av_bprint_finalize(&_logData, nullptr);
        }
    }

    CallbackType getType() { return _type; }

    long getSessionId() { return _sessionId; }

    int getLogLevel() { return _logLevel; }

    AVBPrint *getLogData() { return &_logData; }

    int getStatisticsFrameNumber() { return _statisticsFrameNumber; }

    float getStatisticsFps() { return _statisticsFps; }

    float getStatisticsQuality() { return _statisticsQuality; }

    int64_t getStatisticsSize() { return _statisticsSize; }

    double getStatisticsTime() { return _statisticsTime; }

    double getStatisticsBitrate() { return _statisticsBitrate; }

    double getStatisticsSpeed() { return _statisticsSpeed; }

  private:
    CallbackType _type;
    long _sessionId; // session id

    int _logLevel;     // log level
    AVBPrint _logData; // log data

    int _statisticsFrameNumber; // statistics frame number
    float _statisticsFps;       // statistics fps
    float _statisticsQuality;   // statistics quality
    int64_t _statisticsSize;    // statistics size
    double _statisticsTime;     // statistics time
    double _statisticsBitrate;  // statistics bitrate
    double _statisticsSpeed;    // statistics speed
};

/**
 * Waits on the callback semaphore for the given time.
 *
 * @param milliSeconds wait time in milliseconds
 */
static void callbackWait(int milliSeconds) {
    std::unique_lock<std::mutex> callbackLock{callbackMutex};
    callbackMonitor.wait_for(callbackLock, std::chrono::milliseconds(milliSeconds));
}

/**
 * Notifies threads waiting on callback semaphore.
 */
static void callbackNotify() { callbackMonitor.notify_one(); }

static const char *avutil_log_get_level_str(int level) {
    switch (level) {
    case AV_LOG_STDERR:
        return "stderr";
    case AV_LOG_QUIET:
        return "quiet";
    case AV_LOG_DEBUG:
        return "debug";
    case AV_LOG_VERBOSE:
        return "verbose";
    case AV_LOG_INFO:
        return "info";
    case AV_LOG_WARNING:
        return "warning";
    case AV_LOG_ERROR:
        return "error";
    case AV_LOG_FATAL:
        return "fatal";
    case AV_LOG_PANIC:
        return "panic";
    default:
        return "";
    }
}

static void avutil_log_format_line(void *avcl, int level, const char *fmt, va_list vl, AVBPrint part[4], int *print_prefix) {
    int flags = av_log_get_flags();
    AVClass *avc = avcl ? *(AVClass **)avcl : NULL;
    av_bprint_init(part + 0, 0, 1);
    av_bprint_init(part + 1, 0, 1);
    av_bprint_init(part + 2, 0, 1);
    av_bprint_init(part + 3, 0, 65536);

    if (*print_prefix && avc) {
        // FFmpeg permits classes without a custom item_name callback.
        if (avc->parent_log_context_offset) {
            AVClass **parent = *(AVClass ***)(((uint8_t *)avcl) + avc->parent_log_context_offset);
            if (parent && *parent) {
                av_bprintf(part + 0, "[%s @ %p] ",
                           (*parent)->item_name ? (*parent)->item_name(parent) : av_default_item_name(parent),
                           parent);
            }
        }
        av_bprintf(part + 1, "[%s @ %p] ",
                   avc->item_name ? avc->item_name(avcl) : av_default_item_name(avcl), avcl);
    }

    if (*print_prefix && (level > AV_LOG_QUIET) && (flags & AV_LOG_PRINT_LEVEL))
        av_bprintf(part + 2, "[%s] ", avutil_log_get_level_str(level));

    av_vbprintf(part + 3, fmt, vl);

    if (*part[0].str || *part[1].str || *part[2].str || *part[3].str) {
        char lastc = part[3].len && part[3].len <= part[3].size ? part[3].str[part[3].len - 1] : 0;
        *print_prefix = lastc == '\n' || lastc == '\r';
    }
}

static void avutil_log_sanitize(char *line) {
    while (*line) {
        const unsigned char c = static_cast<unsigned char>(*line);
        if (c < 0x08 || (c > 0x0D && c < 0x20))
            *line = '?';
        line++;
    }
}

/**
 * Queues a message for the delivery thread and counts it as in transit for
 * its session. The count is raised before the lock is released, so the
 * discard at shutdown cannot reset it before it is raised. After shutdown the
 * message is dropped.
 */
static void enqueueCallbackData(std::unique_ptr<CallbackData> callbackData) {
    std::unique_lock<std::recursive_mutex> lock(callbackDataMutex);
    if (shutdownState != LibraryRunning) {
        lock.unlock();
        return;
    }
    const long sessionId = callbackData->getSessionId();
    callbackDataList.push_back(std::move(callbackData));
    std::atomic_fetch_add(&sessionInTransitMessageCountMap[sessionId % SESSION_MAP_SIZE], 1);
    lock.unlock();

    callbackNotify();
}

/**
 * Adds log data to the end of callback data list.
 *
 * @param level log level
 * @param data log data
 */
static void logCallbackDataAdd(int level, AVBPrint *data) { enqueueCallbackData(std::unique_ptr<CallbackData>(new CallbackData(globalSessionId, level, data))); }

/**
 * Adds statistics data to the end of callback data list.
 */
static void statisticsCallbackDataAdd(int frameNumber, float fps, float quality, int64_t size, double time, double bitrate, double speed) { enqueueCallbackData(std::unique_ptr<CallbackData>(new CallbackData(globalSessionId, frameNumber, fps, quality, size, time, bitrate, speed))); }

/**
 * Removes head of callback data list.
 */
static std::unique_ptr<CallbackData> callbackDataRemove() {
    std::unique_lock<std::recursive_mutex> lock(callbackDataMutex, std::defer_lock);
    std::unique_ptr<CallbackData> newData;

    lock.lock();
    if (callbackDataList.size() > 0) {
        newData = std::move(callbackDataList.front());
        callbackDataList.pop_front();
    }
    lock.unlock();

    return newData;
}

static void ffkit_stream_wake_sessions();

/**
 * Registers one pending run of a session id to the session map. A session that
 * already has a registration only gets its count raised, which keeps a cancel
 * already sent to it: a cancel covers every pending run of a session. Otherwise
 * the session takes its slot over.
 *
 * The caller of an execution registers it when it is submitted, not when its
 * execution thread starts, so a cancel or cancel-all sent in between is kept.
 * The execute functions register once more around the run itself.
 *
 * The fence makes the registration visible to a thread that afterwards sees the
 * session running, whose state is a plain field, and then cancels it.
 *
 * @param sessionId session id
 */
static void registerSessionId(long sessionId) {
    const long slot = sessionId % SESSION_MAP_SIZE;
    {
        std::lock_guard<std::mutex> lock(sessionMapMutex);
        if (sessionMapIds[slot] == sessionId && sessionMapCounts[slot] > 0) {
            sessionMapCounts[slot]++;
        } else {
            sessionMapIds[slot] = sessionId;
            sessionMapCounts[slot] = 1;
            std::atomic_store(&sessionMap[slot], (short)1);
        }
    }
    std::atomic_thread_fence(std::memory_order_seq_cst);
}

/**
 * Releases one registration of a session id. The slot is freed with the last
 * one. A session that no longer owns its slot changes nothing.
 *
 * @param sessionId session id
 */
static void removeSession(long sessionId) {
    const long slot = sessionId % SESSION_MAP_SIZE;
    std::lock_guard<std::mutex> lock(sessionMapMutex);
    if (sessionMapIds[slot] == sessionId && sessionMapCounts[slot] > 0 && --sessionMapCounts[slot] == 0) {
        std::atomic_store(&sessionMap[slot], (short)0);
    }
}

namespace {

/**
 * Releases a registration that its creator has just made with registerSessionId,
 * once: when release() is called, or else when it goes out of scope.
 */
class SessionRegistration {
  public:
    explicit SessionRegistration(long sessionId) : sessionId(sessionId), held(true) {}
    ~SessionRegistration() { release(); }
    SessionRegistration(const SessionRegistration &) = delete;
    SessionRegistration &operator=(const SessionRegistration &) = delete;

    void release() {
        if (held) {
            held = false;
            removeSession(sessionId);
        }
    }

  private:
    const long sessionId;
    bool held;
};

} // namespace

#ifdef __cplusplus
extern "C" {
#endif

/**
 * Adds a cancel session request to the session map. Only a registered session is
 * cancelled: a cancel for a completed, unknown or not yet submitted session
 * writes nothing, so it has no effect on a later session.
 *
 * @param sessionId session id
 */
void cancelSession(long sessionId) {
    std::atomic_thread_fence(std::memory_order_seq_cst);
    short running = 1;
    std::atomic_compare_exchange_strong(&sessionMap[sessionId % SESSION_MAP_SIZE], &running, (short)2);
    ffkit_stream_wake_sessions();
}

/**
 * Adds a cancel session request for every registered session to the session
 * map. This includes sessions submitted whose execution thread has not started
 * yet. Only slots marked registered (1) are switched to cancel (2); slots that
 * are idle (0) or already cancelling (2) are left untouched, and a session
 * submitted after this call claims its own slot and is therefore unaffected.
 */
void cancelAllSessions(void) {
    std::atomic_thread_fence(std::memory_order_seq_cst);
    for (int i = 0; i < SESSION_MAP_SIZE; i++) {
        short running = 1;
        std::atomic_compare_exchange_strong(&sessionMap[i], &running, (short)2);
    }
    ffkit_stream_wake_sessions();
}

/**
 * Checks whether a cancel request for the given session id exists in the
 * session map.
 *
 * @param sessionId session id
 * @return 1 if exists, false otherwise
 */
int cancelRequested(long sessionId) {
    if (std::atomic_load(&sessionMap[sessionId % SESSION_MAP_SIZE]) == 2) {
        return 1;
    } else {
        return 0;
    }
}

#ifdef __cplusplus
}
#endif

/**
 * Lowers the in-transit count of a message taken from the queue when it goes
 * out of scope, so a delivery that throws does not leave its session waiting
 * for a message that will never arrive.
 */
struct MessageInTransit {
    const long sessionId;
    ~MessageInTransit() { std::atomic_fetch_sub(&sessionInTransitMessageCountMap[sessionId % SESSION_MAP_SIZE], 1); }
};

/**
 * Counts an execution unless shutdown was requested.
 *
 * @return true when the execution may run, false when it has to be rejected
 */
static bool beginExecution() {
    std::lock_guard<std::mutex> lock(executionMutex);
    if (shutdownState != LibraryRunning) {
        return false;
    }
    pendingExecutions++;
    libraryWorkDepth++;
    return true;
}

/** Ends a claimed execution, after releasing its worker's session reference. */
static void endExecution() {
    std::lock_guard<std::mutex> lock(executionMutex);
    pendingExecutions--;
    executionMonitor.notify_all();
    libraryWorkDepth--;
}

/** Admit each invocation separately, atomically with the shutdown transition. */
static bool beginCallback(bool completion) {
    std::lock_guard<std::mutex> lock(executionMutex);
    const LibraryState state = shutdownState;
    if (state != LibraryRunning && !(completion && state == LibraryTerminating && std::chrono::steady_clock::now() < shutdownGraceDeadline)) {
        return false;
    }
    activeCallbacks++;
    libraryWorkDepth++;
    return true;
}

static void endCallback() {
    std::lock_guard<std::mutex> lock(executionMutex);
    activeCallbacks--;
    executionMonitor.notify_all();
    libraryWorkDepth--;
}

/** Fails a session that shutdown does not let run. */
static void rejectSession(const std::shared_ptr<ffmpegkit::internal::Session> &session) { session->fail(ShutdownReason); }

/**
 * Drops the messages waiting for delivery and resets the in-transit counts,
 * once, after shutdown, when no delivery thread is left that could be between
 * taking a message and lowering its count. Called by shutdown and by every
 * delivery thread on its way out (threadExited true). A leaving thread stops
 * being counted here, together with the discard, so a shutdown that waits for
 * the delivery threads finds the queue already empty.
 */
static void discardQueuedMessagesWhenIdle(const bool threadExited) {
    std::lock_guard<std::recursive_mutex> dataLock(callbackDataMutex);
    std::lock_guard<std::mutex> lock(executionMutex);
    if (threadExited) {
        activeDeliveryLoops--;
    }
    if (shutdownState != LibraryRunning && activeDeliveryLoops == 0 && !queuedMessagesDiscarded) {
        queuedMessagesDiscarded = true;
        callbackDataList.clear();
        for (int i = 0; i < SESSION_MAP_SIZE; i++) {
            std::atomic_store(&sessionInTransitMessageCountMap[i], 0);
        }
    }
    executionMonitor.notify_all();
}

static int ffkit_cond_wait(pthread_cond_t *condition, pthread_mutex_t *mutex, int timeoutMs) {
    if (timeoutMs < 0) {
        return pthread_cond_wait(condition, mutex);
    }

    if (timeoutMs == 0) {
        return ETIMEDOUT;
    }

    struct timeval tv;
    struct timespec ts;
    gettimeofday(&tv, NULL);
    ts.tv_sec = tv.tv_sec + timeoutMs / 1000;
    ts.tv_nsec = (tv.tv_usec * 1000) + ((timeoutMs % 1000) * 1000000);
    ts.tv_sec += ts.tv_nsec / 1000000000L;
    ts.tv_nsec %= 1000000000L;

    return pthread_cond_timedwait(condition, mutex, &ts);
}

static int64_t ffkit_next_resource_id() {
    return ffkitNextResourceId.fetch_add(1);
}

static FFKitMemoryResource *ffkit_memory_find_locked(int64_t id) {
    FFKitMemoryResource *current = ffkitMemoryResources;

    while (current != NULL) {
        if (current->id == id) {
            return current;
        }
        current = current->next;
    }

    return NULL;
}

static void ffkit_memory_free(FFKitMemoryResource *resource) {
    if (resource == NULL) {
        return;
    }

    if (resource->ownsData && resource->data != NULL) {
        av_free(resource->data);
    }

    pthread_mutex_destroy(&resource->mutex);
    av_free(resource);
}

static void ffkit_memory_add(FFKitMemoryResource *resource) {
    pthread_mutex_lock(&ffkitMemoryRegistryMutex);
    resource->next = ffkitMemoryResources;
    ffkitMemoryResources = resource;
    pthread_mutex_unlock(&ffkitMemoryRegistryMutex);
}

static FFKitStreamResource *ffkit_stream_find_locked(int64_t id) {
    FFKitStreamResource *current = ffkitStreamResources;

    while (current != NULL) {
        if (current->id == id) {
            return current;
        }
        current = current->next;
    }

    return NULL;
}

static void ffkit_stream_free(FFKitStreamResource *resource) {
    if (resource == NULL) {
        return;
    }

    if (resource->data != NULL) {
        av_free(resource->data);
    }

    pthread_cond_destroy(&resource->canRead);
    pthread_cond_destroy(&resource->canWrite);
    pthread_mutex_destroy(&resource->mutex);
    av_free(resource);
}

static void ffkit_stream_add(FFKitStreamResource *resource) {
    pthread_mutex_lock(&ffkitStreamRegistryMutex);
    resource->next = ffkitStreamResources;
    ffkitStreamResources = resource;
    pthread_mutex_unlock(&ffkitStreamRegistryMutex);
}

static int ffkit_memory_open(int64_t id, int flags, void **opaque) {
    FFKitMemoryResource *resource = NULL;
    FFKitMemoryHandle *handle = NULL;

    pthread_mutex_lock(&ffkitMemoryRegistryMutex);
    resource = ffkit_memory_find_locked(id);
    if (resource != NULL) {
        pthread_mutex_lock(&resource->mutex);
        if (resource->unregistered || ((flags & AVIO_FLAG_WRITE) && resource->type != FFKIT_RESOURCE_OUTPUT) || (!(flags & AVIO_FLAG_WRITE) && resource->type != FFKIT_RESOURCE_INPUT)) {
            pthread_mutex_unlock(&resource->mutex);
            pthread_mutex_unlock(&ffkitMemoryRegistryMutex);
            return AVERROR(ENOENT);
        }
        resource->openCount++;
        pthread_mutex_unlock(&resource->mutex);
    }
    pthread_mutex_unlock(&ffkitMemoryRegistryMutex);

    if (resource == NULL) {
        return AVERROR(ENOENT);
    }

    handle = (FFKitMemoryHandle *)av_mallocz(sizeof(FFKitMemoryHandle));
    if (handle == NULL) {
        pthread_mutex_lock(&resource->mutex);
        resource->openCount--;
        pthread_mutex_unlock(&resource->mutex);
        return AVERROR(ENOMEM);
    }

    handle->resource = resource;
    handle->flags = flags;
    handle->position = 0;
    *opaque = handle;
    return 0;
}

static int ffkit_memory_read(void *opaque, unsigned char *buf, int size) {
    FFKitMemoryHandle *handle = (FFKitMemoryHandle *)opaque;
    FFKitMemoryResource *resource;
    int bytesToRead;

    if (handle == NULL || buf == NULL || size < 0) {
        return AVERROR(EINVAL);
    }

    resource = handle->resource;
    pthread_mutex_lock(&resource->mutex);
    if (resource->type != FFKIT_RESOURCE_INPUT) {
        pthread_mutex_unlock(&resource->mutex);
        return AVERROR(EBADF);
    }

    if (handle->position >= resource->size) {
        pthread_mutex_unlock(&resource->mutex);
        return AVERROR_EOF;
    }

    bytesToRead = (int)FFMIN((int64_t)size, resource->size - handle->position);
    memcpy(buf, resource->data + handle->position, bytesToRead);
    handle->position += bytesToRead;
    pthread_mutex_unlock(&resource->mutex);

    return bytesToRead;
}

static int ffkit_memory_ensure_capacity(FFKitMemoryResource *resource, int64_t requiredCapacity) {
    int64_t newCapacity;
    uint8_t *newData;

    if (requiredCapacity <= resource->capacity) {
        return 0;
    }

    if (requiredCapacity > resource->maxCapacity) {
        return AVERROR(ENOSPC);
    }

    newCapacity = resource->capacity > 0 ? resource->capacity : FFKIT_DEFAULT_OUTPUT_CAPACITY;
    while (newCapacity < requiredCapacity) {
        if (newCapacity > resource->maxCapacity / 2) {
            newCapacity = resource->maxCapacity;
        } else {
            newCapacity *= 2;
        }
    }

    newData = (uint8_t *)av_realloc(resource->data, newCapacity);
    if (newData == NULL) {
        return AVERROR(ENOMEM);
    }

    resource->data = newData;
    resource->capacity = newCapacity;
    return 0;
}

static int ffkit_memory_write(void *opaque, const unsigned char *buf, int size) {
    FFKitMemoryHandle *handle = (FFKitMemoryHandle *)opaque;
    FFKitMemoryResource *resource;
    int ret;
    int64_t requiredSize;

    if (handle == NULL || buf == NULL || size < 0) {
        return AVERROR(EINVAL);
    }

    resource = handle->resource;
    pthread_mutex_lock(&resource->mutex);
    if (resource->type != FFKIT_RESOURCE_OUTPUT) {
        pthread_mutex_unlock(&resource->mutex);
        return AVERROR(EBADF);
    }

    if (ffkit_int64_add_overflow(handle->position, size, &requiredSize)) {
        pthread_mutex_unlock(&resource->mutex);
        return AVERROR(EOVERFLOW);
    }

    ret = ffkit_memory_ensure_capacity(resource, requiredSize);
    if (ret < 0) {
        pthread_mutex_unlock(&resource->mutex);
        return ret;
    }

    if (handle->position > resource->size) {
        memset(resource->data + resource->size, 0, handle->position - resource->size);
    }

    memcpy(resource->data + handle->position, buf, size);
    handle->position = requiredSize;
    if (requiredSize > resource->size) {
        resource->size = requiredSize;
    }
    pthread_mutex_unlock(&resource->mutex);

    return size;
}

static int64_t ffkit_memory_seek(void *opaque, int64_t pos, int whence) {
    FFKitMemoryHandle *handle = (FFKitMemoryHandle *)opaque;
    FFKitMemoryResource *resource;
    int64_t newPosition;

    if (handle == NULL) {
        return AVERROR(EINVAL);
    }

    resource = handle->resource;
    pthread_mutex_lock(&resource->mutex);

    if (whence == AVSEEK_SIZE) {
        int64_t size = resource->size;
        pthread_mutex_unlock(&resource->mutex);
        return size;
    }

    if (whence == SEEK_SET) {
        newPosition = pos;
    } else if (whence == SEEK_CUR) {
        if (ffkit_int64_add_overflow(handle->position, pos, &newPosition)) {
            pthread_mutex_unlock(&resource->mutex);
            return AVERROR(EOVERFLOW);
        }
    } else if (whence == SEEK_END) {
        if (ffkit_int64_add_overflow(resource->size, pos, &newPosition)) {
            pthread_mutex_unlock(&resource->mutex);
            return AVERROR(EOVERFLOW);
        }
    } else {
        pthread_mutex_unlock(&resource->mutex);
        return AVERROR(EINVAL);
    }

    if (newPosition < 0) {
        pthread_mutex_unlock(&resource->mutex);
        return AVERROR(EINVAL);
    }

    handle->position = newPosition;
    pthread_mutex_unlock(&resource->mutex);

    return newPosition;
}

static int ffkit_memory_close(void *opaque) {
    FFKitMemoryHandle *handle = (FFKitMemoryHandle *)opaque;
    FFKitMemoryResource *resource;
    int freeResource = 0;

    if (handle == NULL) {
        return 0;
    }

    resource = handle->resource;
    pthread_mutex_lock(&resource->mutex);
    if (resource->openCount > 0) {
        resource->openCount--;
    }
    freeResource = resource->unregistered && resource->openCount == 0;
    pthread_mutex_unlock(&resource->mutex);

    av_free(handle);

    if (freeResource) {
        ffkit_memory_free(resource);
    }

    return 0;
}

static int ffkit_stream_open(int64_t id, int flags, void **opaque) {
    FFKitStreamResource *resource = NULL;
    FFKitStreamHandle *handle = NULL;

    pthread_mutex_lock(&ffkitStreamRegistryMutex);
    resource = ffkit_stream_find_locked(id);
    if (resource != NULL) {
        pthread_mutex_lock(&resource->mutex);
        if (resource->unregistered || ((flags & AVIO_FLAG_WRITE) && resource->type != FFKIT_RESOURCE_OUTPUT) || (!(flags & AVIO_FLAG_WRITE) && resource->type != FFKIT_RESOURCE_INPUT)) {
            pthread_mutex_unlock(&resource->mutex);
            pthread_mutex_unlock(&ffkitStreamRegistryMutex);
            return AVERROR(ENOENT);
        }
        resource->openCount++;
        pthread_mutex_unlock(&resource->mutex);
    }
    pthread_mutex_unlock(&ffkitStreamRegistryMutex);

    if (resource == NULL) {
        return AVERROR(ENOENT);
    }

    handle = (FFKitStreamHandle *)av_mallocz(sizeof(FFKitStreamHandle));
    if (handle == NULL) {
        pthread_mutex_lock(&resource->mutex);
        resource->openCount--;
        pthread_mutex_unlock(&resource->mutex);
        return AVERROR(ENOMEM);
    }

    handle->resource = resource;
    handle->flags = flags;
    handle->sessionId = globalSessionId;
    *opaque = handle;
    return 0;
}

/**
 * Checks whether the session that waits on a stream was cancelled. A session
 * id of 0 means the app itself waits, through the read and write methods, and
 * cancel never stops it.
 */
static int ffkit_stream_cancelled(long sessionId) { return sessionId != 0 && cancelRequested(sessionId); }

static int ffkit_stream_write_bytes(FFKitStreamResource *resource, const uint8_t *buf, int size, int timeoutMs, long sessionId) {
    int written = 0;

    if (resource == NULL || (buf == NULL && size > 0) || size < 0) {
        return AVERROR(EINVAL);
    }

    pthread_mutex_lock(&resource->mutex);
    while (written < size) {
        while (resource->size == resource->capacity && !resource->closed && !resource->writeClosed && !ffkit_stream_cancelled(sessionId)) {
            int waitRc = ffkit_cond_wait(&resource->canWrite, &resource->mutex, timeoutMs);
            if (waitRc == ETIMEDOUT) {
                pthread_mutex_unlock(&resource->mutex);
                return written;
            }
        }

        if (resource->closed || resource->writeClosed) {
            pthread_mutex_unlock(&resource->mutex);
            return written > 0 ? written : AVERROR(EPIPE);
        }

        if (resource->size == resource->capacity) {
            pthread_mutex_unlock(&resource->mutex);
            return written > 0 ? written : AVERROR_EXIT;
        }

        int64_t freeSize = resource->capacity - resource->size;
        int chunkSize = (int)FFMIN((int64_t)(size - written), freeSize);
        chunkSize = (int)FFMIN((int64_t)chunkSize, resource->capacity - resource->writePosition);

        memcpy(resource->data + resource->writePosition, buf + written, chunkSize);
        resource->writePosition = (resource->writePosition + chunkSize) % resource->capacity;
        resource->size += chunkSize;
        written += chunkSize;
        pthread_cond_broadcast(&resource->canRead);
    }
    pthread_mutex_unlock(&resource->mutex);

    return written;
}

static int ffkit_stream_read_bytes(FFKitStreamResource *resource, uint8_t *buf, int size, int timeoutMs, long sessionId, int *timedOut, int *eof) {
    int bytesRead = 0;

    if (timedOut != NULL) {
        *timedOut = 0;
    }
    if (eof != NULL) {
        *eof = 0;
    }

    if (resource == NULL || buf == NULL || size < 0) {
        return AVERROR(EINVAL);
    }

    pthread_mutex_lock(&resource->mutex);
    while (resource->size == 0 && !resource->writeClosed && !resource->closed && !ffkit_stream_cancelled(sessionId)) {
        int waitRc = ffkit_cond_wait(&resource->canRead, &resource->mutex, timeoutMs);
        if (waitRc == ETIMEDOUT) {
            if (timedOut != NULL) {
                *timedOut = 1;
            }
            pthread_mutex_unlock(&resource->mutex);
            return 0;
        }
    }

    if (resource->size == 0 && resource->writeClosed) {
        if (eof != NULL) {
            *eof = 1;
        }
        pthread_mutex_unlock(&resource->mutex);
        return 0;
    }

    if (resource->size == 0 && resource->closed) {
        pthread_mutex_unlock(&resource->mutex);
        return AVERROR(EPIPE);
    }

    if (resource->size == 0) {
        pthread_mutex_unlock(&resource->mutex);
        return AVERROR_EXIT;
    }

    while (bytesRead < size && resource->size > 0) {
        int chunkSize = (int)FFMIN((int64_t)(size - bytesRead), resource->size);
        chunkSize = (int)FFMIN((int64_t)chunkSize, resource->capacity - resource->readPosition);

        memcpy(buf + bytesRead, resource->data + resource->readPosition, chunkSize);
        resource->readPosition = (resource->readPosition + chunkSize) % resource->capacity;
        resource->size -= chunkSize;
        bytesRead += chunkSize;
        pthread_cond_broadcast(&resource->canWrite);
    }
    pthread_mutex_unlock(&resource->mutex);

    return bytesRead;
}

static int ffkit_stream_read(void *opaque, unsigned char *buf, int size) {
    FFKitStreamHandle *handle = (FFKitStreamHandle *)opaque;
    int eof = 0;
    int ret;

    if (handle == NULL) {
        return AVERROR(EINVAL);
    }

    ret = ffkit_stream_read_bytes(handle->resource, buf, size, -1, handle->sessionId, NULL, &eof);
    return eof ? AVERROR_EOF : ret;
}

static int ffkit_stream_write(void *opaque, const unsigned char *buf, int size) {
    FFKitStreamHandle *handle = (FFKitStreamHandle *)opaque;

    if (handle == NULL) {
        return AVERROR(EINVAL);
    }

    return ffkit_stream_write_bytes(handle->resource, buf, size, -1, handle->sessionId);
}

static int64_t ffkit_stream_seek(void *opaque, int64_t pos, int whence) {
    return AVERROR(ESPIPE);
}

static int ffkit_stream_close(void *opaque) {
    FFKitStreamHandle *handle = (FFKitStreamHandle *)opaque;
    FFKitStreamResource *resource;
    int freeResource = 0;

    if (handle == NULL) {
        return 0;
    }

    resource = handle->resource;
    pthread_mutex_lock(&resource->mutex);
    if (resource->type == FFKIT_RESOURCE_OUTPUT) {
        resource->writeClosed = 1;
    } else {
        resource->closed = 1;
    }
    if (resource->openCount > 0) {
        resource->openCount--;
    }
    freeResource = resource->unregistered && resource->openCount == 0;
    pthread_cond_broadcast(&resource->canRead);
    pthread_cond_broadcast(&resource->canWrite);
    pthread_mutex_unlock(&resource->mutex);

    av_free(handle);

    if (freeResource) {
        ffkit_stream_free(resource);
    }

    return 0;
}

/**
 * Wakes the sessions that wait on a stream, so that one cancelled while blocked
 * reading an input or writing an output sees the request and fails with
 * AVERROR_EXIT. Nothing is closed: the sessions that were not cancelled go back
 * to waiting. Only the condition a session waits on is signalled, an input's
 * canRead and an output's canWrite, so the app's timed reads and writes, which
 * wait on the other one, never restart their timeout.
 */
static void ffkit_stream_wake_sessions() {
    pthread_mutex_lock(&ffkitStreamRegistryMutex);
    for (FFKitStreamResource *resource = ffkitStreamResources; resource != NULL; resource = resource->next) {
        pthread_mutex_lock(&resource->mutex);
        if (resource->type == FFKIT_RESOURCE_OUTPUT) {
            pthread_cond_broadcast(&resource->canWrite);
        } else {
            pthread_cond_broadcast(&resource->canRead);
        }
        pthread_mutex_unlock(&resource->mutex);
    }
    pthread_mutex_unlock(&ffkitStreamRegistryMutex);
}

/**
 * Closes every registered stream and wakes the threads that wait on one.
 * Shutdown uses it so that neither a session nor the app stays blocked on a
 * stream after it. An output stream is also ended for writing, as when ffmpeg
 * closes it, so its reader drains what is buffered and then gets the end of the
 * stream. Closed alone, it would get no chunk, which reads as a timeout.
 */
static void ffkit_stream_close_all() {
    pthread_mutex_lock(&ffkitStreamRegistryMutex);
    for (FFKitStreamResource *resource = ffkitStreamResources; resource != NULL; resource = resource->next) {
        pthread_mutex_lock(&resource->mutex);
        resource->closed = 1;
        if (resource->type == FFKIT_RESOURCE_OUTPUT) {
            resource->writeClosed = 1;
        }
        pthread_cond_broadcast(&resource->canRead);
        pthread_cond_broadcast(&resource->canWrite);
        pthread_mutex_unlock(&resource->mutex);
    }
    pthread_mutex_unlock(&ffkitStreamRegistryMutex);
}

/**
 * Callback function for FFmpeg/FFprobe logs.
 *
 * @param ptr pointer to AVClass struct
 * @param level log level
 * @param format format string
 * @param vargs arguments
 */
/*
 * FFmpegKitNext per-session log "duties".
 *
 * -report (ffmpeg) and -show_log (ffprobe) used to each install their own global
 * av_log callback, hijacking redirection and (for ffprobe) needing a manual
 * restore. Instead they now just leave a signal in place (report_file != NULL,
 * do_show_log != 0) and the single, always-installed FFmpegKit callback invokes
 * these passive duty routines for every log line. Each duty self-guards, so both
 * are cheap no-ops when their feature is inactive. A va_list is consumed once, so
 * each duty gets its own va_copy. Neither duty may call av_log() (it would recurse
 * back into the callback).
 */
static void run_duties(void *ptr, int level, const char *format, va_list vargs) {
    va_list copy;

    va_copy(copy, vargs);
    ffmpegkit_report_write(ptr, level, format, copy);
    va_end(copy);

    va_copy(copy, vargs);
    ffmpegkit_show_log_capture(ptr, level, format, copy);
    va_end(copy);
}

void ffmpegkit_log_callback_function(void *ptr, int level, const char *format, va_list vargs) {
    AVBPrint fullLine;
    AVBPrint part[4];
    int print_prefix = 1;

    // DO NOT PROCESS UNWANTED LOGS
    if (level >= 0) {
        level &= 0xff;
    }

    // Run -report / -show_log capture for every line, independent of the console
    // log-level filter below (the report keeps its own report_file_level threshold).
    run_duties(ptr, level, format, vargs);

    int activeLogLevel = av_log_get_level();

    // LevelAVLogStdErr logs are always redirected
    if ((activeLogLevel == ffmpegkit::internal::LevelAVLogQuiet && level != ffmpegkit::internal::LevelAVLogStdErr) || (level > activeLogLevel)) {
        return;
    }

    av_bprint_init(&fullLine, 0, AV_BPRINT_SIZE_UNLIMITED);

    avutil_log_format_line(ptr, level, format, vargs, part, &print_prefix);
    avutil_log_sanitize(part[0].str);
    avutil_log_sanitize(part[1].str);
    avutil_log_sanitize(part[2].str);
    avutil_log_sanitize(part[3].str);

    // COMBINE ALL 4 LOG PARTS
    av_bprintf(&fullLine, "%s%s%s%s", part[0].str, part[1].str, part[2].str, part[3].str);

    if (fullLine.len > 0) {
        logCallbackDataAdd(level, &fullLine);
    }

    av_bprint_finalize(part, NULL);
    av_bprint_finalize(part + 1, NULL);
    av_bprint_finalize(part + 2, NULL);
    av_bprint_finalize(part + 3, NULL);
    av_bprint_finalize(&fullLine, NULL);
}

int ffmpegkit_redirection_enabled(void) { return redirectionEnabled; }

/*
 * FFmpegKitNext: av_log callback installed when redirection is DISABLED.
 * Reproduces stock ffmpeg logging (stderr) while still running the per-session
 * duties, so -report / -show_log keep working even with redirection off.
 */
void ffmpegkit_log_callback_default(void *ptr, int level, const char *format, va_list vargs) {
    va_list copy;

    va_copy(copy, vargs);
    av_log_default_callback(ptr, level, format, copy);
    va_end(copy);

    run_duties(ptr, level, format, vargs);
}

/**
 * Callback function for FFmpeg statistics.
 *
 * @param frameNumber last processed frame number
 * @param fps frames processed per second
 * @param quality quality of the output stream (video only)
 * @param size size in bytes
 * @param time processed output duration
 * @param bitrate output bit rate in kbits/s
 * @param speed processing speed = processed duration / operation duration
 */
void ffmpegkit_statistics_callback_function(int frameNumber, float fps, float quality, int64_t size, double time, double bitrate, double speed) { statisticsCallbackDataAdd(frameNumber, fps, quality, size, time, bitrate, speed); }

static void process_log(long sessionId, int levelValueInt, AVBPrint *logMessage) {
    int activeLogLevel = configuredLogLevel;
    ffmpegkit::internal::Level levelValue = static_cast<ffmpegkit::internal::Level>(levelValueInt);
    std::shared_ptr<ffmpegkit::internal::Log> log = std::make_shared<ffmpegkit::internal::Log>(sessionId, levelValue, logMessage->str);
    bool globalCallbackDefined = false;
    bool sessionCallbackDefined = false;
    ffmpegkit::internal::LogRedirectionStrategy activeLogRedirectionStrategy = globalLogRedirectionStrategy;

    // LevelAVLogStdErr logs are always redirected
    if ((activeLogLevel == ffmpegkit::internal::LevelAVLogQuiet && levelValue != ffmpegkit::internal::LevelAVLogStdErr) || (levelValue > activeLogLevel)) {
        // LOG NEITHER PRINTED NOR FORWARDED
        return;
    }

    auto session = ffmpegkit::internal::FFmpegKitConfig::getSession(sessionId);
    if (session != nullptr) {
        activeLogRedirectionStrategy = session->getLogRedirectionStrategy();
        session->addLog(log);

        ffmpegkit::internal::LogCallback sessionLogCallback = session->getLogCallback();
        if (sessionLogCallback != nullptr && beginCallback(false)) {
            CallbackEnd callbackEnd;
            sessionCallbackDefined = true;

            try {
                // NOTIFY SESSION CALLBACK DEFINED
                sessionLogCallback(log);
            } catch (const std::exception &exception) {
                std::cout << "Exception thrown inside session log callback. " << exception.what() << std::endl;
            }
        }
    }

    ffmpegkit::internal::LogCallback globalLogCallback = readGlobalCallback(logCallback);
    if (globalLogCallback != nullptr && beginCallback(false)) {
        CallbackEnd callbackEnd;
        globalCallbackDefined = true;

        try {
            // NOTIFY GLOBAL CALLBACK DEFINED
            globalLogCallback(log);
        } catch (const std::exception &exception) {
            std::cout << "Exception thrown inside global log callback. " << exception.what() << std::endl;
        }
    }

    // EXECUTE THE LOG STRATEGY
    switch (activeLogRedirectionStrategy) {
    case ffmpegkit::internal::LogRedirectionStrategyNeverPrintLogs: {
        return;
    }
    case ffmpegkit::internal::LogRedirectionStrategyPrintLogsWhenGlobalCallbackNotDefined: {
        if (globalCallbackDefined) {
            return;
        }
    } break;
    case ffmpegkit::internal::LogRedirectionStrategyPrintLogsWhenSessionCallbackNotDefined: {
        if (sessionCallbackDefined) {
            return;
        }
    } break;
    case ffmpegkit::internal::LogRedirectionStrategyPrintLogsWhenNoCallbacksDefined: {
        if (globalCallbackDefined || sessionCallbackDefined) {
            return;
        }
    } break;
    case ffmpegkit::internal::LogRedirectionStrategyAlwaysPrintLogs: {
    } break;
    }

    // PRINT LOGS
    switch (levelValue) {
    case ffmpegkit::internal::LevelAVLogQuiet:
        // PRINT NO OUTPUT
        break;
    default:
        // WRITE TO STDOUT
        std::cout << ffmpegkit::internal::FFmpegKitConfig::logLevelToString(levelValue) << ": " << logMessage->str;
        break;
    }
}

void process_statistics(long sessionId, int videoFrameNumber, float videoFps, float videoQuality, int64_t size, double time, double bitrate, double speed) {
    std::shared_ptr<ffmpegkit::internal::Statistics> statistics = std::make_shared<ffmpegkit::internal::Statistics>(sessionId, videoFrameNumber, videoFps, videoQuality, size, time, bitrate, speed);

    auto session = ffmpegkit::internal::FFmpegKitConfig::getSession(sessionId);
    if (session != nullptr && session->isFFmpeg()) {
        std::shared_ptr<ffmpegkit::internal::FFmpegSession> ffmpegSession = std::static_pointer_cast<ffmpegkit::internal::FFmpegSession>(session);
        ffmpegSession->addStatistics(statistics);

        ffmpegkit::internal::StatisticsCallback sessionStatisticsCallback = ffmpegSession->getStatisticsCallback();
        if (sessionStatisticsCallback != nullptr && beginCallback(false)) {
            CallbackEnd callbackEnd;
            try {
                sessionStatisticsCallback(statistics);
            } catch (const std::exception &exception) {
                std::cout << "Exception thrown inside session statistics callback. " << exception.what() << std::endl;
            }
        }
    }

    ffmpegkit::internal::StatisticsCallback globalStatisticsCallback = readGlobalCallback(statisticsCallback);
    if (globalStatisticsCallback != nullptr && beginCallback(false)) {
        CallbackEnd callbackEnd;
        try {
            globalStatisticsCallback(statistics);
        } catch (const std::exception &exception) {
            std::cout << "Exception thrown inside global statistics callback. " << exception.what() << std::endl;
        }
    }
}

/**
 * Forwards asynchronous messages to Callbacks.
 *
 * The messages of this loop are about the library, so they follow the log level
 * that was configured. The log level of FFmpeg is thread local and is not the
 * one of this thread's session.
 *
 * @param pointer the number of the redirection that started this loop, as an
 * integer. The loop ends when that redirection is switched off, or replaced by
 * a newer one.
 */
void *callbackThreadFunction(void *pointer) {
    const int generationId = static_cast<int>(reinterpret_cast<intptr_t>(pointer));
    libraryWorkDepth++;
    int activeLogLevel = configuredLogLevel;
    if ((activeLogLevel != ffmpegkit::internal::LevelAVLogQuiet) && (ffmpegkit::internal::LevelAVLogDebug <= activeLogLevel)) {
        std::cout << "Async callback block started." << std::endl;
    }

    while (redirectionEnabled && generationId == std::atomic_load(&redirectionGenerationId)) {
        try {
            std::unique_ptr<CallbackData> callbackData = callbackDataRemove();

            if (callbackData != nullptr) {
                MessageInTransit inTransit{callbackData->getSessionId()};

                if (callbackData->getType() == LogType) {
                    process_log(callbackData->getSessionId(), callbackData->getLogLevel(), callbackData->getLogData());
                } else {
                    process_statistics(callbackData->getSessionId(), callbackData->getStatisticsFrameNumber(), callbackData->getStatisticsFps(), callbackData->getStatisticsQuality(), callbackData->getStatisticsSize(), callbackData->getStatisticsTime(), callbackData->getStatisticsBitrate(),
                                       callbackData->getStatisticsSpeed());
                }

            } else {
                callbackWait(100);
            }

        } catch (const std::exception &exception) {
            activeLogLevel = configuredLogLevel;
            if ((activeLogLevel != ffmpegkit::internal::LevelAVLogQuiet) && (ffmpegkit::internal::LevelAVLogWarning <= activeLogLevel)) {
                std::cout << "Async callback block received error: " << exception.what() << std::endl;
            }
        }
    }

    activeLogLevel = configuredLogLevel;
    if ((activeLogLevel != ffmpegkit::internal::LevelAVLogQuiet) && (ffmpegkit::internal::LevelAVLogDebug <= activeLogLevel)) {
        std::cout << "Async callback block stopped." << std::endl;
    }

    libraryWorkDepth--;

    // THE THREAD STOPS BEING COUNTED; AFTER SHUTDOWN THE LAST ONE DROPS WHAT IS
    // LEFT IN THE QUEUE
    discardQueuedMessagesWhenIdle(true);

    return NULL;
}

static int executeFFmpeg(const long sessionId, const std::shared_ptr<std::list<std::string>> arguments) {
    const char *LIB_NAME = "ffmpeg";

    // SETS DEFAULT LOG LEVEL BEFORE STARTING A NEW RUN
    av_log_set_level(configuredLogLevel);

    char **commandCharPArray = (char **)av_malloc(sizeof(char *) * (arguments->size() + 2));

    /* PRESERVE USAGE FORMAT
     *
     * ffmpeg <arguments>
     */
    commandCharPArray[0] = (char *)av_malloc(sizeof(char) * (strlen(LIB_NAME) + 1));
    strcpy(commandCharPArray[0], LIB_NAME);

    // PREPARE ARRAY ELEMENTS
    int i = 0;
    for (auto it = arguments->begin(); it != arguments->end(); it++, i++) {
        commandCharPArray[i + 1] = (char *)it->c_str();
    }
    commandCharPArray[arguments->size() + 1] = NULL;

    // REGISTER THE RUN, IN ADDITION TO THE REGISTRATION OF THE CALLER
    globalSessionId = sessionId;
    registerSessionId(sessionId);
    SessionRegistration registration(sessionId);

    // A SHUTDOWN THAT CANCELLED ALL SESSIONS JUST BEFORE THIS ONE REGISTERED
    // STILL STOPS IT
    if (shutdownState != LibraryRunning) {
        cancelSession(sessionId);
    }

    // RUN
    int returnCode = ffmpeg_execute((arguments->size() + 1), commandCharPArray);

    // CLEANUP
    av_free(commandCharPArray[0]);
    av_free(commandCharPArray);

    return returnCode;
}

int executeFFprobeToBuffer(const long sessionId, const std::shared_ptr<std::list<std::string>> arguments, AVBPrint *outputBuffer) {
    const char *LIB_NAME = "ffprobe";

    // SETS DEFAULT LOG LEVEL BEFORE STARTING A NEW RUN
    av_log_set_level(configuredLogLevel);

    char **commandCharPArray = (char **)av_malloc(sizeof(char *) * (arguments->size() + 2));

    /* PRESERVE USAGE FORMAT
     *
     * ffprobe <arguments>
     */
    commandCharPArray[0] = (char *)av_malloc(sizeof(char) * (strlen(LIB_NAME) + 1));
    strcpy(commandCharPArray[0], LIB_NAME);

    // PREPARE ARRAY ELEMENTS
    int i = 0;
    for (auto it = arguments->begin(); it != arguments->end(); it++, i++) {
        commandCharPArray[i + 1] = (char *)it->c_str();
    }
    commandCharPArray[arguments->size() + 1] = NULL;

    // REGISTER THE RUN, IN ADDITION TO THE REGISTRATION OF THE CALLER
    globalSessionId = sessionId;
    registerSessionId(sessionId);
    SessionRegistration registration(sessionId);

    // WHEN A BUFFER IS PROVIDED, ffprobe WRITES ITS FORMATTED OUTPUT THERE
    // INSTEAD OF THE av_log/stdout PATH. THE POINTER IS THREAD-LOCAL INSIDE
    // ffprobe AND IS CLEARED IMMEDIATELY AFTER THE RUN SO A REUSED THREAD NEVER
    // SEES A STALE (FINALIZED) BUFFER ON A LATER ffprobe EXECUTION.
    ffprobe_set_media_information_buffer(outputBuffer);

    // RUN
    int returnCode = ffprobe_execute((arguments->size() + 1), commandCharPArray);

    ffprobe_set_media_information_buffer(NULL);

    // CLEANUP
    av_free(commandCharPArray[0]);
    av_free(commandCharPArray);

    return returnCode;
}

int executeFFprobe(const long sessionId, const std::shared_ptr<std::list<std::string>> arguments) { return executeFFprobeToBuffer(sessionId, arguments, nullptr); }

void *ffmpegKitInitialize() {
    std::call_once(ffmpegKitInitializerFlag, []() {
        sessionHistorySize = 10;

        for (int i = 0; i < SESSION_MAP_SIZE; i++) {
            std::atomic_init(&sessionMap[i], (short)0);
            std::atomic_init(&sessionInTransitMessageCountMap[i], 0);
        }

        logCallback = nullptr;
        statisticsCallback = nullptr;
        ffmpegSessionCompleteCallback = nullptr;
        ffprobeSessionCompleteCallback = nullptr;
        mediaInformationSessionCompleteCallback = nullptr;

        globalLogRedirectionStrategy = ffmpegkit::internal::LogRedirectionStrategyPrintLogsWhenNoCallbacksDefined;

        redirectionEnabled = 0;

#ifdef USES_FFMPEG_KIT_PROTOCOLS
        av_set_ffkitmem_functions(ffkit_memory_open, ffkit_memory_read, ffkit_memory_write, ffkit_memory_seek, ffkit_memory_close);
        av_set_ffkitstream_functions(ffkit_stream_open, ffkit_stream_read, ffkit_stream_write, ffkit_stream_seek, ffkit_stream_close);
#endif

        ffmpegkit::internal::FFmpegKitConfig::enableRedirection();

        const std::string packageName = ffmpegkit::internal::Packages::getPackageName();
        const std::string packageNamePart = packageName.empty() ? "" : packageName + "-";

        std::cout << "Loaded ffmpeg-kit-next-" << packageNamePart << "windows-" << ffmpegkit::internal::ArchDetect::getArch() << "-" << ffmpegkit::internal::FFmpegKitConfig::getVersion() << "-" << ffmpegkit::internal::FFmpegKitConfig::getBuildDate() << "." << std::endl;
    });

    return NULL;
}

void ffmpegkit::internal::FFmpegKitConfig::enableRedirection() {
    std::lock_guard<std::mutex> lock(redirectionMutex);

    if (redirectionEnabled != 0 || shutdownState != LibraryRunning) {
        return;
    }
    redirectionEnabled = 1;

    // THE LOOP OF AN EARLIER REDIRECTION, IF IT IS STILL ON ITS WAY OUT, ENDS
    // INSTEAD OF RUNNING NEXT TO THE NEW ONE
    const int generationId = std::atomic_fetch_add(&redirectionGenerationId, 1) + 1;

    {
        // THE THREAD IS COUNTED BEFORE IT STARTS, SO SHUTDOWN WAITS FOR IT
        std::lock_guard<std::mutex> executionLock(executionMutex);
        activeDeliveryLoops++;
    }
    int rc = pthread_create(&callbackThread, NULL, callbackThreadFunction, reinterpret_cast<void *>(static_cast<intptr_t>(generationId)));
    if (rc != 0) {
        std::cout << "Failed to create async callback block: " << rc << std::endl;

        // NO THREAD WAS STARTED, SO THE REDIRECTION MUST NOT STAY ENABLED.
        // OTHERWISE disableRedirection() WOULD DETACH A THREAD THAT DOES NOT
        // EXIST
        redirectionEnabled = 0;
        {
            std::lock_guard<std::mutex> executionLock(executionMutex);
            activeDeliveryLoops--;
            executionMonitor.notify_all();
        }
        return;
    }

    av_log_set_callback(ffmpegkit_log_callback_function);
    set_report_callback(ffmpegkit_statistics_callback_function);
}

void ffmpegkit::internal::FFmpegKitConfig::disableRedirection() {
    {
        std::lock_guard<std::mutex> lock(redirectionMutex);

        if (redirectionEnabled != 1) {
            return;
        }
        redirectionEnabled = 0;

        pthread_detach(callbackThread);

        av_log_set_callback(ffmpegkit_log_callback_default);
        set_report_callback(NULL);
    }

    callbackNotify();
}

/** Close callback admission after grace, then release history outside the locks. */
static void finishShutdown(std::chrono::steady_clock::time_point cleanupDeadline) {
    libraryWorkDepth++;
    {
        std::unique_lock<std::mutex> lock(executionMutex);
        executionMonitor.wait_until(lock, std::min(shutdownGraceDeadline, cleanupDeadline), [] { return pendingExecutions == 0 && queuedExecutionCount == 0 && activeDeliveryLoops == 0 && activeCallbacks == 0; });
        shutdownState = LibraryTerminated;
        executionMonitor.notify_all();
        executionMonitor.wait_until(lock, cleanupDeadline, [] { return pendingExecutions == 0 && activeDeliveryLoops == 0 && activeCallbacks == 0; });
    }

    // Active workers, not-yet-served threads and consumer handles retain their
    // own references. Cookie free functions may re-enter shutdown here.
    ffmpegkit::internal::FFmpegKitConfig::clearSessions();
    {
        std::lock_guard<std::mutex> lock(executionMutex);
        shutdownCleanupPending = false;
        executionMonitor.notify_all();
    }
    libraryWorkDepth--;
}

bool ffmpegkit::internal::FFmpegKitConfig::shutdown(const int waitTimeout) {
    const auto now = std::chrono::steady_clock::now();
    const auto deadline = waitTimeout < 0 ? std::chrono::steady_clock::time_point::max() : now + std::chrono::milliseconds(waitTimeout);
    bool initiate;
    std::chrono::steady_clock::time_point cleanupDeadline;
    {
        std::lock_guard<std::mutex> lock(executionMutex);
        initiate = shutdownState == LibraryRunning;
        if (initiate) {
            shutdownState = LibraryTerminating;
            shutdownCleanupPending = true;
            shutdownGraceDeadline = std::min(now + std::chrono::seconds(2), deadline);
            cleanupDeadline = std::min(shutdownGraceDeadline + std::chrono::seconds(1), deadline);
        }
    }
    if (initiate) {
        cancelAllSessions();
        ffkit_stream_close_all();
        disableRedirection();
        discardQueuedMessagesWhenIdle(false);
        // Retries only wait; cancellation and the first-call deadlines stay fixed.
        try {
            std::thread(finishShutdown, cleanupDeadline).detach();
        } catch (...) {
            // If the coordinator cannot start, do not leave cleanup pending
            // forever. Close admission and release history without a grace wait.
            finishShutdown(now);
            throw;
        }
    }
    if (libraryWorkDepth > 0) {
        return false;
    }

    std::unique_lock<std::mutex> lock(executionMutex);
    const auto stopped = [] { return !shutdownCleanupPending && pendingExecutions == 0 && activeDeliveryLoops == 0 && activeCallbacks == 0; };
    if (waitTimeout < 0) {
        executionMonitor.wait(lock, stopped);
    } else {
        executionMonitor.wait_until(lock, deadline, stopped);
    }
    return stopped();
}

bool ffmpegkit::internal::FFmpegKitConfig::isShutdown() { return shutdownState != LibraryRunning; }

int ffmpegkit::internal::FFmpegKitConfig::setFontconfigConfigurationPath(const std::string &path) { return ffmpegkit::internal::FFmpegKitConfig::setEnvironmentVariable("FONTCONFIG_PATH", path); }

void ffmpegkit::internal::FFmpegKitConfig::setFontDirectory(const std::string &fontDirectoryPath, const std::map<std::string, std::string> &fontNameMapping) { ffmpegkit::internal::FFmpegKitConfig::setFontDirectoryList(std::list<std::string>{fontDirectoryPath}, fontNameMapping); }

void ffmpegkit::internal::FFmpegKitConfig::setFontDirectoryList(const std::list<std::string> &fontDirectoryList, const std::map<std::string, std::string> &fontNameMapping) {
    int validFontNameMappingCount = 0;

    const std::string parentDirectory = fs_local_cache_directory();
    if (parentDirectory.empty()) {
        std::cout << "Failed to set font directory. Local application data "
                     "and temp directories have no ASCII path."
                  << std::endl;
        return;
    }

    std::string ffmpegKitDir = parentDirectory + "\\ffmpegkit";
    auto tempConfigurationDirectory = ffmpegKitDir + "\\fontconfig";
    auto fontConfigurationFile = tempConfigurationDirectory + "\\fonts.conf";
    auto fontConfigurationCacheDirectory = tempConfigurationDirectory + "\\cache";

    if (!fs_create_dir(ffmpegKitDir) || !fs_create_dir(tempConfigurationDirectory) || !fs_create_dir(fontConfigurationCacheDirectory)) {
        return;
    }
    std::cout << "Created temporary font conf directory: TRUE." << std::endl;

    if (fs_exists(fontConfigurationFile, true, false)) {
        bool fontConfigurationDeleted = std::remove(fontConfigurationFile.c_str());
        std::cout << "Deleted old temporary font configuration: " << (fontConfigurationDeleted == 0 ? "TRUE" : "FALSE") << "." << std::endl;
    }

    /* PROCESS MAPPINGS FIRST */
    std::string fontNameMappingBlock = "";
    for (auto const &pair : fontNameMapping) {
        if ((pair.first.size() > 0) && (pair.second.size() > 0)) {

            fontNameMappingBlock += "    <match target=\"pattern\">\n";
            fontNameMappingBlock += "        <test qual=\"any\" name=\"family\">\n";
            fontNameMappingBlock += "                <string>";
            fontNameMappingBlock += pair.first;
            fontNameMappingBlock += "</string>\n";
            fontNameMappingBlock += "        </test>\n";
            fontNameMappingBlock += "        <edit name=\"family\" "
                                    "mode=\"assign\" binding=\"same\">\n";
            fontNameMappingBlock += "            <string>";
            fontNameMappingBlock += pair.second;
            fontNameMappingBlock += "</string>\n";
            fontNameMappingBlock += "        </edit>\n";
            fontNameMappingBlock += "    </match>\n";

            validFontNameMappingCount++;
        }
    }

    std::string fontConfiguration;
    fontConfiguration += "<?xml version=\"1.0\"?>\n";
    fontConfiguration += "<!DOCTYPE fontconfig SYSTEM \"fonts.dtd\">\n";
    fontConfiguration += "<fontconfig>\n";
    fontConfiguration += "    <dir prefix=\"cwd\">.</dir>\n";

    for (const auto &fontDirectoryPath : fontDirectoryList) {
        fontConfiguration += "    <dir>";
        fontConfiguration += fontDirectoryPath;
        fontConfiguration += "</dir>\n";
    }
    fontConfiguration += "    <cachedir>";
    fontConfiguration += fontConfigurationCacheDirectory;
    fontConfiguration += "</cachedir>\n";
    fontConfiguration += fontNameMappingBlock;
    fontConfiguration += "</fontconfig>\n";

    std::ofstream fontConfigurationStream(fontConfigurationFile, std::ios::out | std::ios::trunc);
    if (!fontConfigurationStream) {
        std::cout << "Failed to set font directory. Error received while "
                     "opening font configuration file for writing."
                  << std::endl;
        return;
    }
    fontConfigurationStream << fontConfiguration;

    fontConfigurationStream.close();
    if (fontConfigurationStream.fail()) {
        std::cout << "Failed to set font directory. Error received while "
                     "saving font configuration."
                  << std::endl;
        return;
    }

    std::cout << "Saved new temporary font configuration with " << validFontNameMappingCount << " font name mappings." << std::endl;

    ffmpegkit::internal::FFmpegKitConfig::setFontconfigConfigurationPath(tempConfigurationDirectory.c_str());

    for (const auto &fontDirectoryPath : fontDirectoryList) {
        std::cout << "Font directory " << fontDirectoryPath << " registered successfully." << std::endl;
    }
}

std::shared_ptr<std::string> ffmpegkit::internal::FFmpegKitConfig::registerNewFFmpegPipe() {
    // Named pipes are not supported on Windows. The FFmpeg pipe family of
    // methods is deprecated on this platform and always fails.
    std::cout << "Named pipes are not supported on Windows." << std::endl;
    return nullptr;
}

void ffmpegkit::internal::FFmpegKitConfig::closeFFmpegPipe(const std::string &ffmpegPipePath) {
    // Named pipes are not supported on Windows. See registerNewFFmpegPipe.
}

long ffmpegkit::internal::FFmpegKitConfig::registerFFmpegKitInputBuffer(const std::vector<uint8_t> &data) { return ffmpegkit::internal::FFmpegKitConfig::registerFFmpegKitInputBuffer(data.empty() ? NULL : data.data(), data.size()); }

long ffmpegkit::internal::FFmpegKitConfig::registerFFmpegKitInputBuffer(const uint8_t *data, const size_t size) {
    int64_t id;
    FFKitMemoryResource *resource;

    if (data == NULL && size > 0) {
        return 0;
    }
    if (size > (size_t)ffkit_max_alloc_size()) {
        return 0;
    }

    resource = (FFKitMemoryResource *)av_mallocz(sizeof(FFKitMemoryResource));
    if (resource == NULL) {
        return 0;
    }

    resource->data = (uint8_t *)av_malloc(size > 0 ? size : 1);
    if (resource->data == NULL) {
        av_free(resource);
        return 0;
    }

    if (size > 0) {
        memcpy(resource->data, data, size);
    }

    id = ffkit_next_resource_id();
    resource->id = id;
    resource->type = FFKIT_RESOURCE_INPUT;
    resource->size = (int64_t)size;
    resource->capacity = (int64_t)size;
    resource->maxCapacity = (int64_t)size;
    resource->ownsData = 1;
    pthread_mutex_init(&resource->mutex, NULL);
    ffkit_memory_add(resource);

    return (long)id;
}

long ffmpegkit::internal::FFmpegKitConfig::registerFFmpegKitOutputBuffer(const long initialCapacity, const long maxCapacity) {
    int64_t id;
    FFKitMemoryResource *resource;
    int64_t capacity = initialCapacity > 0 ? initialCapacity : FFKIT_DEFAULT_OUTPUT_CAPACITY;
    int64_t maximumCapacity = maxCapacity > 0 ? maxCapacity : ffkit_max_alloc_size();

    if (initialCapacity < 0 || maxCapacity < 0 || capacity > maximumCapacity || capacity > ffkit_max_alloc_size() || maximumCapacity > ffkit_max_alloc_size()) {
        return 0;
    }

    resource = (FFKitMemoryResource *)av_mallocz(sizeof(FFKitMemoryResource));
    if (resource == NULL) {
        return 0;
    }

    resource->data = (uint8_t *)av_malloc(capacity);
    if (resource->data == NULL) {
        av_free(resource);
        return 0;
    }

    id = ffkit_next_resource_id();
    resource->id = id;
    resource->type = FFKIT_RESOURCE_OUTPUT;
    resource->capacity = capacity;
    resource->maxCapacity = maximumCapacity;
    resource->ownsData = 1;
    pthread_mutex_init(&resource->mutex, NULL);
    ffkit_memory_add(resource);

    return (long)id;
}

long ffmpegkit::internal::FFmpegKitConfig::getFFmpegKitBufferSize(const long bufferId) {
    FFKitMemoryResource *resource;
    int64_t size = -1;

    pthread_mutex_lock(&ffkitMemoryRegistryMutex);
    resource = ffkit_memory_find_locked(bufferId);
    if (resource != NULL) {
        pthread_mutex_lock(&resource->mutex);
        size = resource->size;
        pthread_mutex_unlock(&resource->mutex);
    }
    pthread_mutex_unlock(&ffkitMemoryRegistryMutex);

    return (long)size;
}

std::shared_ptr<std::vector<uint8_t>> ffmpegkit::internal::FFmpegKitConfig::getFFmpegKitOutputBuffer(const long bufferId) {
    FFKitMemoryResource *resource;
    std::shared_ptr<std::vector<uint8_t>> result = nullptr;

    pthread_mutex_lock(&ffkitMemoryRegistryMutex);
    resource = ffkit_memory_find_locked(bufferId);
    if (resource != NULL) {
        pthread_mutex_lock(&resource->mutex);
        if (resource->type == FFKIT_RESOURCE_OUTPUT && resource->size >= 0 && (uint64_t)resource->size <= (uint64_t)std::numeric_limits<size_t>::max()) {
            result = std::make_shared<std::vector<uint8_t>>(resource->data, resource->data + resource->size);
        }
        pthread_mutex_unlock(&resource->mutex);
    }
    pthread_mutex_unlock(&ffkitMemoryRegistryMutex);

    return result;
}

void ffmpegkit::internal::FFmpegKitConfig::unregisterFFmpegKitBuffer(const long bufferId) {
    FFKitMemoryResource *current;
    FFKitMemoryResource *previous = NULL;
    FFKitMemoryResource *resource = NULL;
    int freeResource = 0;

    pthread_mutex_lock(&ffkitMemoryRegistryMutex);
    current = ffkitMemoryResources;
    while (current != NULL) {
        if (current->id == bufferId) {
            resource = current;
            if (previous == NULL) {
                ffkitMemoryResources = current->next;
            } else {
                previous->next = current->next;
            }
            break;
        }
        previous = current;
        current = current->next;
    }
    pthread_mutex_unlock(&ffkitMemoryRegistryMutex);

    if (resource != NULL) {
        pthread_mutex_lock(&resource->mutex);
        resource->unregistered = 1;
        freeResource = resource->openCount == 0;
        pthread_mutex_unlock(&resource->mutex);

        if (freeResource) {
            ffkit_memory_free(resource);
        }
    }
}

long ffmpegkit::internal::FFmpegKitConfig::registerFFmpegKitStream(const long capacity, const int type) {
    int64_t id;
    FFKitStreamResource *resource;
    int64_t streamCapacity = capacity > 0 ? capacity : FFKIT_DEFAULT_STREAM_CAPACITY;

    if (capacity < 0 || streamCapacity > ffkit_max_alloc_size() || (type != FFKIT_RESOURCE_INPUT && type != FFKIT_RESOURCE_OUTPUT)) {
        return 0;
    }

    resource = (FFKitStreamResource *)av_mallocz(sizeof(FFKitStreamResource));
    if (resource == NULL) {
        return 0;
    }

    resource->data = (uint8_t *)av_malloc(streamCapacity);
    if (resource->data == NULL) {
        av_free(resource);
        return 0;
    }

    id = ffkit_next_resource_id();
    resource->id = id;
    resource->type = type;
    resource->capacity = streamCapacity;
    pthread_mutex_init(&resource->mutex, NULL);
    pthread_cond_init(&resource->canRead, NULL);
    pthread_cond_init(&resource->canWrite, NULL);
    ffkit_stream_add(resource);

    return (long)id;
}

int ffmpegkit::internal::FFmpegKitConfig::writeFFmpegKitStream(const long streamId, const std::vector<uint8_t> &data, const size_t offset, const size_t length, const int timeoutMs) {
    if (offset > data.size() || length > (data.size() - offset)) {
        return AVERROR(EINVAL);
    }

    return ffmpegkit::internal::FFmpegKitConfig::writeFFmpegKitStream(streamId, data.empty() ? NULL : data.data() + offset, length, timeoutMs);
}

int ffmpegkit::internal::FFmpegKitConfig::writeFFmpegKitStream(const long streamId, const uint8_t *data, const size_t length, const int timeoutMs) {
    FFKitStreamResource *resource;
    int ret = AVERROR(ENOENT);
    int freeResource = 0;

    if ((data == NULL && length > 0) || length > (size_t)std::numeric_limits<int>::max()) {
        return AVERROR(EINVAL);
    }

    pthread_mutex_lock(&ffkitStreamRegistryMutex);
    resource = ffkit_stream_find_locked(streamId);
    if (resource != NULL && resource->type == FFKIT_RESOURCE_INPUT) {
        pthread_mutex_lock(&resource->mutex);
        if (!resource->unregistered) {
            resource->openCount++;
            ret = 0;
        }
        pthread_mutex_unlock(&resource->mutex);
    }
    pthread_mutex_unlock(&ffkitStreamRegistryMutex);

    if (ret == 0) {
        ret = ffkit_stream_write_bytes(resource, data, (int)length, timeoutMs, 0);

        pthread_mutex_lock(&resource->mutex);
        if (resource->openCount > 0) {
            resource->openCount--;
        }
        freeResource = resource->unregistered && resource->openCount == 0;
        pthread_mutex_unlock(&resource->mutex);

        if (freeResource) {
            ffkit_stream_free(resource);
        }
    }

    return ret;
}

std::shared_ptr<std::vector<uint8_t>> ffmpegkit::internal::FFmpegKitConfig::readFFmpegKitStream(const long streamId, const int maxBytes, const int timeoutMs) {
    FFKitStreamResource *resource;
    int ret = AVERROR(ENOENT);
    int timedOut = 0;
    int eof = 0;
    int freeResource = 0;
    std::shared_ptr<std::vector<uint8_t>> result = nullptr;

    if (maxBytes < 0) {
        return nullptr;
    }

    // FREED ON EVERY PATH, ALSO WHEN COPYING THE RESULT THROWS
    std::unique_ptr<uint8_t, decltype(&av_free)> buffer((uint8_t *)av_malloc(maxBytes > 0 ? maxBytes : 1), &av_free);
    if (buffer == nullptr) {
        return nullptr;
    }

    pthread_mutex_lock(&ffkitStreamRegistryMutex);
    resource = ffkit_stream_find_locked(streamId);
    if (resource != NULL && resource->type == FFKIT_RESOURCE_OUTPUT) {
        pthread_mutex_lock(&resource->mutex);
        if (!resource->unregistered) {
            resource->openCount++;
            ret = 0;
        }
        pthread_mutex_unlock(&resource->mutex);
    }
    pthread_mutex_unlock(&ffkitStreamRegistryMutex);

    if (ret == 0) {
        ret = ffkit_stream_read_bytes(resource, buffer.get(), maxBytes, timeoutMs, 0, &timedOut, &eof);

        pthread_mutex_lock(&resource->mutex);
        if (resource->openCount > 0) {
            resource->openCount--;
        }
        freeResource = resource->unregistered && resource->openCount == 0;
        pthread_mutex_unlock(&resource->mutex);

        if (freeResource) {
            ffkit_stream_free(resource);
        }
    }

    if (ret > 0 || eof) {
        result = std::make_shared<std::vector<uint8_t>>(buffer.get(), buffer.get() + ret);
    } else if (timedOut) {
        result = nullptr;
    }

    return result;
}

void ffmpegkit::internal::FFmpegKitConfig::closeFFmpegKitStreamInput(const long streamId) {
    FFKitStreamResource *resource;

    pthread_mutex_lock(&ffkitStreamRegistryMutex);
    resource = ffkit_stream_find_locked(streamId);
    if (resource != NULL) {
        pthread_mutex_lock(&resource->mutex);
        resource->writeClosed = 1;
        pthread_cond_broadcast(&resource->canRead);
        pthread_cond_broadcast(&resource->canWrite);
        pthread_mutex_unlock(&resource->mutex);
    }
    pthread_mutex_unlock(&ffkitStreamRegistryMutex);
}

void ffmpegkit::internal::FFmpegKitConfig::unregisterFFmpegKitStream(const long streamId) {
    FFKitStreamResource *current;
    FFKitStreamResource *previous = NULL;
    FFKitStreamResource *resource = NULL;
    int freeResource = 0;

    pthread_mutex_lock(&ffkitStreamRegistryMutex);
    current = ffkitStreamResources;
    while (current != NULL) {
        if (current->id == streamId) {
            resource = current;
            if (previous == NULL) {
                ffkitStreamResources = current->next;
            } else {
                previous->next = current->next;
            }
            break;
        }
        previous = current;
        current = current->next;
    }
    pthread_mutex_unlock(&ffkitStreamRegistryMutex);

    if (resource != NULL) {
        pthread_mutex_lock(&resource->mutex);
        resource->unregistered = 1;
        resource->closed = 1;
        resource->writeClosed = 1;
        freeResource = resource->openCount == 0;
        pthread_cond_broadcast(&resource->canRead);
        pthread_cond_broadcast(&resource->canWrite);
        pthread_mutex_unlock(&resource->mutex);

        if (freeResource) {
            ffkit_stream_free(resource);
        }
    }
}

std::string ffmpegkit::internal::FFmpegKitConfig::getFFmpegVersion() {
    return FFMPEG_VERSION;
}

std::string ffmpegkit::internal::FFmpegKitConfig::getVersion() {
    return FFmpegKitVersion;
}

bool ffmpegkit::internal::FFmpegKitConfig::isLTSBuild() {
    return false;
}

std::string ffmpegkit::internal::FFmpegKitConfig::getBuildDate() {
    char buildDate[10];
    sprintf(buildDate, "%d", FFMPEG_KIT_BUILD_DATE);
    return std::string(buildDate);
}

int ffmpegkit::internal::FFmpegKitConfig::setEnvironmentVariable(const std::string &variableName, const std::string &variableValue) { return _putenv_s(variableName.c_str(), variableValue.c_str()); }

void ffmpegkit::internal::FFmpegKitConfig::ignoreSignal(const ffmpegkit::internal::Signal signal) {
    if (signal == ffmpegkit::internal::SignalQuit) {
        handleSIGQUIT = 0;
    } else if (signal == ffmpegkit::internal::SignalInt) {
        handleSIGINT = 0;
    } else if (signal == ffmpegkit::internal::SignalTerm) {
        handleSIGTERM = 0;
    } else if (signal == ffmpegkit::internal::SignalXcpu) {
        handleSIGXCPU = 0;
    } else if (signal == ffmpegkit::internal::SignalPipe) {
        handleSIGPIPE = 0;
    }
}

static void runFFmpegSession(const std::shared_ptr<ffmpegkit::internal::FFmpegSession> ffmpegSession, SessionRegistration &registration) {
    ffmpegSession->startRunning();

    try {
        int returnCode = executeFFmpeg(ffmpegSession->getSessionId(), ffmpegSession->getArguments());
        // Released before the session is seen as ended, so that it can be submitted afresh.
        registration.release();
        ffmpegSession->complete(std::make_shared<ffmpegkit::internal::ReturnCode>(returnCode));
    } catch (const std::exception &exception) {
        registration.release();
        ffmpegSession->fail(exception.what());
        std::cout << "FFmpeg execute failed: " << ffmpegkit::internal::FFmpegKitConfig::argumentsToString(ffmpegSession->getArguments()) << "." << exception.what() << std::endl;
    }
}

static void runFFprobeSession(const std::shared_ptr<ffmpegkit::internal::FFprobeSession> ffprobeSession, SessionRegistration &registration) {
    ffprobeSession->startRunning();

    try {
        int returnCode = executeFFprobe(ffprobeSession->getSessionId(), ffprobeSession->getArguments());
        // Released before the session is seen as ended, so that it can be submitted afresh.
        registration.release();
        ffprobeSession->complete(std::make_shared<ffmpegkit::internal::ReturnCode>(returnCode));
    } catch (const std::exception &exception) {
        registration.release();
        ffprobeSession->fail(exception.what());
        std::cout << "FFprobe execute failed: " << ffmpegkit::internal::FFmpegKitConfig::argumentsToString(ffprobeSession->getArguments()) << "." << exception.what() << std::endl;
    }
}

static void runMediaInformationSession(const std::shared_ptr<ffmpegkit::internal::MediaInformationSession> mediaInformationSession, const int waitTimeout, SessionRegistration &registration) {
    mediaInformationSession->startRunning();

    AVBPrint mediaInformationBuffer;
    av_bprint_init(&mediaInformationBuffer, 0, AV_BPRINT_SIZE_UNLIMITED);
    try {
        int returnCodeValue = executeFFprobeToBuffer(mediaInformationSession->getSessionId(), mediaInformationSession->getArguments(), &mediaInformationBuffer);
        auto returnCode = std::make_shared<ffmpegkit::internal::ReturnCode>(returnCodeValue);
        registration.release();
        mediaInformationSession->complete(returnCode);

        // NOTE: waitTimeout is retained for API compatibility but is no longer
        // used here. ffprobe writes the JSON synchronously into the buffer
        // below, so it is already complete and does not depend on async log
        // delivery. Callers that read the session logs afterwards still get the
        // wait, because getAllLogs applies the timeout itself.
        if (returnCode->isValueSuccess()) {
            auto mediaInformation = ffmpegkit::internal::MediaInformationJsonParser::fromWithError(mediaInformationBuffer.str);
            mediaInformationSession->setMediaInformation(mediaInformation);
        }
        av_bprint_finalize(&mediaInformationBuffer, NULL);
    } catch (const std::exception &exception) {
        av_bprint_finalize(&mediaInformationBuffer, NULL);
        registration.release();
        mediaInformationSession->fail(exception.what());
        std::cout << "Get media information execute failed: " << ffmpegkit::internal::FFmpegKitConfig::argumentsToString(mediaInformationSession->getArguments()) << "." << exception.what() << std::endl;
    }
}

/** Calls the session's complete callback, then the global one. */
static void notifyFFmpegSessionComplete(const std::shared_ptr<ffmpegkit::internal::FFmpegSession> &ffmpegSession) {
    ffmpegkit::internal::FFmpegSessionCompleteCallback completeCallback = ffmpegSession->getCompleteCallback();
    if (completeCallback != nullptr && beginCallback(true)) {
        CallbackEnd callbackEnd;
        try {
            // NOTIFY SESSION CALLBACK DEFINED
            completeCallback(ffmpegSession);
        } catch (const std::exception &exception) {
            std::cout << "Exception thrown inside session complete callback. " << exception.what() << std::endl;
        }
    }

    ffmpegkit::internal::FFmpegSessionCompleteCallback globalFFmpegSessionCompleteCallback = ffmpegkit::internal::FFmpegKitConfig::getFFmpegSessionCompleteCallback();
    if (globalFFmpegSessionCompleteCallback != nullptr && beginCallback(true)) {
        CallbackEnd callbackEnd;
        try {
            // NOTIFY SESSION CALLBACK DEFINED
            globalFFmpegSessionCompleteCallback(ffmpegSession);
        } catch (const std::exception &exception) {
            std::cout << "Exception thrown inside global complete callback. " << exception.what() << std::endl;
        }
    }
}

/** Calls the session's complete callback, then the global one. */
static void notifyFFprobeSessionComplete(const std::shared_ptr<ffmpegkit::internal::FFprobeSession> &ffprobeSession) {
    ffmpegkit::internal::FFprobeSessionCompleteCallback completeCallback = ffprobeSession->getCompleteCallback();
    if (completeCallback != nullptr && beginCallback(true)) {
        CallbackEnd callbackEnd;
        try {
            // NOTIFY SESSION CALLBACK DEFINED
            completeCallback(ffprobeSession);
        } catch (const std::exception &exception) {
            std::cout << "Exception thrown inside session complete callback. " << exception.what() << std::endl;
        }
    }

    ffmpegkit::internal::FFprobeSessionCompleteCallback globalFFprobeSessionCompleteCallback = ffmpegkit::internal::FFmpegKitConfig::getFFprobeSessionCompleteCallback();
    if (globalFFprobeSessionCompleteCallback != nullptr && beginCallback(true)) {
        CallbackEnd callbackEnd;
        try {
            // NOTIFY SESSION CALLBACK DEFINED
            globalFFprobeSessionCompleteCallback(ffprobeSession);
        } catch (const std::exception &exception) {
            std::cout << "Exception thrown inside global complete callback. " << exception.what() << std::endl;
        }
    }
}

/** Calls the session's complete callback, then the global one. */
static void notifyMediaInformationSessionComplete(const std::shared_ptr<ffmpegkit::internal::MediaInformationSession> &mediaInformationSession) {
    ffmpegkit::internal::MediaInformationSessionCompleteCallback completeCallback = mediaInformationSession->getCompleteCallback();
    if (completeCallback != nullptr && beginCallback(true)) {
        CallbackEnd callbackEnd;
        try {
            // NOTIFY SESSION CALLBACK DEFINED
            completeCallback(mediaInformationSession);
        } catch (const std::exception &exception) {
            std::cout << "Exception thrown inside session complete callback. " << exception.what() << std::endl;
        }
    }

    ffmpegkit::internal::MediaInformationSessionCompleteCallback globalMediaInformationSessionCompleteCallback = ffmpegkit::internal::FFmpegKitConfig::getMediaInformationSessionCompleteCallback();
    if (globalMediaInformationSessionCompleteCallback != nullptr && beginCallback(true)) {
        CallbackEnd callbackEnd;
        try {
            // NOTIFY SESSION CALLBACK DEFINED
            globalMediaInformationSessionCompleteCallback(mediaInformationSession);
        } catch (const std::exception &exception) {
            std::cout << "Exception thrown inside global complete callback. " << exception.what() << std::endl;
        }
    }
}

/** Calls the complete callbacks of a session of any type. */
static void notifySessionComplete(const std::shared_ptr<ffmpegkit::internal::Session> &session) {
    if (session->isFFmpeg()) {
        notifyFFmpegSessionComplete(std::static_pointer_cast<ffmpegkit::internal::FFmpegSession>(session));
    } else if (session->isFFprobe()) {
        notifyFFprobeSessionComplete(std::static_pointer_cast<ffmpegkit::internal::FFprobeSession>(session));
    } else if (session->isMediaInformation()) {
        notifyMediaInformationSessionComplete(std::static_pointer_cast<ffmpegkit::internal::MediaInformationSession>(session));
    }
}

/** Ends a synchronous execution when it goes out of scope. */
struct ExecutionEnd {
    ~ExecutionEnd() { endExecution(); }
};

void ffmpegkit::internal::FFmpegKitConfig::ffmpegExecute(const std::shared_ptr<ffmpegkit::internal::FFmpegSession> ffmpegSession) {
    if (!beginExecution()) {
        rejectSession(ffmpegSession);
        return;
    }
    ExecutionEnd executionEnd;
    registerSessionId(ffmpegSession->getSessionId());
    SessionRegistration registration(ffmpegSession->getSessionId());
    runFFmpegSession(ffmpegSession, registration);
}

void ffmpegkit::internal::FFmpegKitConfig::ffprobeExecute(const std::shared_ptr<ffmpegkit::internal::FFprobeSession> ffprobeSession) {
    if (!beginExecution()) {
        rejectSession(ffprobeSession);
        return;
    }
    ExecutionEnd executionEnd;
    registerSessionId(ffprobeSession->getSessionId());
    SessionRegistration registration(ffprobeSession->getSessionId());
    runFFprobeSession(ffprobeSession, registration);
}

void ffmpegkit::internal::FFmpegKitConfig::getMediaInformationExecute(const std::shared_ptr<ffmpegkit::internal::MediaInformationSession> mediaInformationSession, const int waitTimeout) {
    if (!beginExecution()) {
        rejectSession(mediaInformationSession);
        return;
    }
    ExecutionEnd executionEnd;
    registerSessionId(mediaInformationSession->getSessionId());
    SessionRegistration registration(mediaInformationSession->getSessionId());
    runMediaInformationSession(mediaInformationSession, waitTimeout, registration);
}

/**
 * Keep each submission on its original detached worker. A worker claims its
 * session under the shutdown lock; one served late only rejects and releases.
 *
 * The session is registered for cancellation here, when it is submitted, under
 * the same lock that admits it, so a cancel or cancel-all sent before the worker
 * thread starts still reaches it.
 *
 * Every submission holds one registration until its run has ended. It is released
 * before the session is marked ended, and so before the complete callbacks: a
 * session seen as ended, or submitted again from its own callback, starts fresh.
 */
template <typename SessionType, typename Execute> static void submitAsyncExecution(const std::shared_ptr<SessionType> &session, Execute execute) {
    const long sessionId = session->getSessionId();
    bool accepted;
    {
        std::lock_guard<std::mutex> lock(executionMutex);
        accepted = shutdownState == LibraryRunning;
        if (accepted) {
            queuedExecutionCount++;
            registerSessionId(sessionId);
        }
    }
    if (!accepted) {
        rejectSession(session);
        return;
    }
    std::shared_ptr<SessionType> workerSession = session;
    try {
        std::thread([workerSession, execute, sessionId]() mutable {
            LibraryState state;
            bool counted;
            {
                std::lock_guard<std::mutex> lock(executionMutex);
                queuedExecutionCount--;
                state = shutdownState;
                counted = state != LibraryTerminated;
                if (counted) {
                    pendingExecutions++;
                    libraryWorkDepth++;
                }
                executionMonitor.notify_all();
            }
            struct WorkEnd {
                bool counted;
                ~WorkEnd() {
                    if (counted)
                        endExecution();
                }
            } work{counted};
            // Release before the counted execution ends, including on exception.
            std::shared_ptr<SessionType> heldSession = std::move(workerSession);
            {
                // Released by the run before it ends the session, and here at
                // the latest, before the complete callbacks.
                SessionRegistration registration(sessionId);
                if (state == LibraryRunning) {
                    execute(heldSession, registration);
                } else {
                    registration.release();
                    rejectSession(heldSession);
                }
            }
            if (counted) {
                notifySessionComplete(heldSession);
            }
        }).detach();
    } catch (...) {
        removeSession(sessionId);
        std::lock_guard<std::mutex> lock(executionMutex);
        queuedExecutionCount--;
        executionMonitor.notify_all();
        throw;
    }
}

void ffmpegkit::internal::FFmpegKitConfig::asyncFFmpegExecute(const std::shared_ptr<ffmpegkit::internal::FFmpegSession> ffmpegSession) { submitAsyncExecution(ffmpegSession, runFFmpegSession); }

void ffmpegkit::internal::FFmpegKitConfig::asyncFFprobeExecute(const std::shared_ptr<ffmpegkit::internal::FFprobeSession> ffprobeSession) { submitAsyncExecution(ffprobeSession, runFFprobeSession); }

void ffmpegkit::internal::FFmpegKitConfig::asyncGetMediaInformationExecute(const std::shared_ptr<ffmpegkit::internal::MediaInformationSession> mediaInformationSession, const int waitTimeout) {
    submitAsyncExecution(mediaInformationSession, [waitTimeout](std::shared_ptr<ffmpegkit::internal::MediaInformationSession> session, SessionRegistration &registration) { runMediaInformationSession(session, waitTimeout, registration); });
}

void ffmpegkit::internal::FFmpegKitConfig::enableLogCallback(const ffmpegkit::internal::LogCallback callback) {
    exchangeGlobalCallback(logCallback, callback);
}

void ffmpegkit::internal::FFmpegKitConfig::enableStatisticsCallback(const ffmpegkit::internal::StatisticsCallback callback) {
    exchangeGlobalCallback(statisticsCallback, callback);
}

void ffmpegkit::internal::FFmpegKitConfig::enableFFmpegSessionCompleteCallback(const FFmpegSessionCompleteCallback completeCallback) {
    exchangeGlobalCallback(ffmpegSessionCompleteCallback, completeCallback);
}

ffmpegkit::internal::FFmpegSessionCompleteCallback ffmpegkit::internal::FFmpegKitConfig::getFFmpegSessionCompleteCallback() {
    return readGlobalCallback(ffmpegSessionCompleteCallback);
}

void ffmpegkit::internal::FFmpegKitConfig::enableFFprobeSessionCompleteCallback(const FFprobeSessionCompleteCallback completeCallback) {
    exchangeGlobalCallback(ffprobeSessionCompleteCallback, completeCallback);
}

ffmpegkit::internal::FFprobeSessionCompleteCallback ffmpegkit::internal::FFmpegKitConfig::getFFprobeSessionCompleteCallback() {
    return readGlobalCallback(ffprobeSessionCompleteCallback);
}

void ffmpegkit::internal::FFmpegKitConfig::enableMediaInformationSessionCompleteCallback(const MediaInformationSessionCompleteCallback completeCallback) {
    exchangeGlobalCallback(mediaInformationSessionCompleteCallback, completeCallback);
}

ffmpegkit::internal::MediaInformationSessionCompleteCallback ffmpegkit::internal::FFmpegKitConfig::getMediaInformationSessionCompleteCallback() {
    return readGlobalCallback(mediaInformationSessionCompleteCallback);
}

ffmpegkit::internal::Level ffmpegkit::internal::FFmpegKitConfig::getLogLevel() {
    return static_cast<ffmpegkit::internal::Level>(configuredLogLevel.load());
}

void ffmpegkit::internal::FFmpegKitConfig::setLogLevel(const ffmpegkit::internal::Level level) {
    configuredLogLevel = level;
}

std::string ffmpegkit::internal::FFmpegKitConfig::logLevelToString(const ffmpegkit::internal::Level level) {
    switch (level) {
    case ffmpegkit::internal::LevelAVLogStdErr:
        return "STDERR";
    case ffmpegkit::internal::LevelAVLogTrace:
        return "TRACE";
    case ffmpegkit::internal::LevelAVLogDebug:
        return "DEBUG";
    case ffmpegkit::internal::LevelAVLogVerbose:
        return "VERBOSE";
    case ffmpegkit::internal::LevelAVLogInfo:
        return "INFO";
    case ffmpegkit::internal::LevelAVLogWarning:
        return "WARNING";
    case ffmpegkit::internal::LevelAVLogError:
        return "ERROR";
    case ffmpegkit::internal::LevelAVLogFatal:
        return "FATAL";
    case ffmpegkit::internal::LevelAVLogPanic:
        return "PANIC";
    case ffmpegkit::internal::LevelAVLogQuiet:
        return "QUIET";
    default:
        return "";
    }
}

int ffmpegkit::internal::FFmpegKitConfig::getSessionHistorySize() {
    std::lock_guard<std::recursive_mutex> lock(sessionMutex);
    return sessionHistorySize;
}

void ffmpegkit::internal::FFmpegKitConfig::setSessionHistorySize(const int newSessionHistorySize) {
    if (newSessionHistorySize >= SESSION_MAP_SIZE) {

        /*
         * THERE IS A HARD LIMIT ON THE NATIVE SIDE. HISTORY SIZE MUST BE
         * SMALLER THAN SESSION_MAP_SIZE
         */
        throw std::runtime_error("Session history size must not exceed the hard limit!");
    } else if (newSessionHistorySize > 0) {
        std::list<std::shared_ptr<ffmpegkit::internal::Session>> retiredSessions;
        std::list<long> deletedSessionIds;
        std::unique_lock<std::recursive_mutex> lock(sessionMutex, std::defer_lock);
        lock.lock();

        sessionHistorySize = newSessionHistorySize;
        deletedSessionIds = deleteExpiredSessionsLocked(retiredSessions);

        lock.unlock();

        retiredSessions.clear();
        notifySessionsDeleted(deletedSessionIds);
    }
}

std::shared_ptr<ffmpegkit::internal::Session> ffmpegkit::internal::FFmpegKitConfig::getSession(const long sessionId) {
    std::unique_lock<std::recursive_mutex> lock(sessionMutex, std::defer_lock);
    lock.lock();

    auto session = sessionHistoryMap.find(sessionId);
    if (session != sessionHistoryMap.end()) {
        return session->second;
    } else {
        return nullptr;
    }
}

void ffmpegkit::internal::FFmpegKitConfig::deleteSession(const long sessionId) {
    std::shared_ptr<ffmpegkit::internal::Session> retiredSession;
    std::unique_lock<std::recursive_mutex> lock(sessionMutex, std::defer_lock);
    bool deleted = false;

    lock.lock();

    auto entry = sessionHistoryMap.find(sessionId);
    deleted = entry != sessionHistoryMap.end();
    if (deleted) {
        retiredSession = entry->second;
        sessionHistoryMap.erase(entry);
        auto it = std::remove_if(sessionHistoryList.begin(), sessionHistoryList.end(), [sessionId](std::shared_ptr<ffmpegkit::internal::Session> session) { return session->getSessionId() == sessionId; });
        sessionHistoryList.erase(it, sessionHistoryList.end());
    }

    lock.unlock();

    retiredSession.reset();
    if (deleted) {
        notifySessionDeleted(sessionId);
    }
}

void ffmpegkit::internal::FFmpegKitConfig::addSessionDeleteListener(const std::shared_ptr<ffmpegkit::internal::SessionDeleteListener> listener) {
    if (listener == nullptr) {
        return;
    }

    std::unique_lock<std::recursive_mutex> listenerLock(sessionDeleteListenerMutex, std::defer_lock);
    listenerLock.lock();

    for (auto it = sessionDeleteListeners.begin(); it != sessionDeleteListeners.end();) {
        auto existingListener = it->lock();
        if (existingListener == nullptr || existingListener == listener) {
            it = sessionDeleteListeners.erase(it);
        } else {
            ++it;
        }
    }

    sessionDeleteListeners.push_back(listener);

    listenerLock.unlock();
}

void ffmpegkit::internal::FFmpegKitConfig::removeSessionDeleteListener(const std::shared_ptr<ffmpegkit::internal::SessionDeleteListener> listener) {
    if (listener == nullptr) {
        return;
    }

    std::unique_lock<std::recursive_mutex> listenerLock(sessionDeleteListenerMutex, std::defer_lock);
    listenerLock.lock();

    for (auto it = sessionDeleteListeners.begin(); it != sessionDeleteListeners.end();) {
        auto existingListener = it->lock();
        if (existingListener == nullptr || existingListener == listener) {
            it = sessionDeleteListeners.erase(it);
        } else {
            ++it;
        }
    }

    listenerLock.unlock();
}

std::shared_ptr<ffmpegkit::internal::Session> ffmpegkit::internal::FFmpegKitConfig::getLastSession() {
    std::unique_lock<std::recursive_mutex> lock(sessionMutex, std::defer_lock);
    lock.lock();

    if (sessionHistoryList.empty()) {
        return nullptr;
    }

    return sessionHistoryList.back();
}

std::shared_ptr<ffmpegkit::internal::Session> ffmpegkit::internal::FFmpegKitConfig::getLastCompletedSession() {
    std::unique_lock<std::recursive_mutex> lock(sessionMutex, std::defer_lock);

    lock.lock();

    for (auto rit = sessionHistoryList.rbegin(); rit != sessionHistoryList.rend(); ++rit) {
        auto session = *rit;
        if (session->getState() == SessionStateCompleted) {
            return session;
        }
    }

    return nullptr;
}

std::shared_ptr<std::list<std::shared_ptr<ffmpegkit::internal::Session>>> ffmpegkit::internal::FFmpegKitConfig::getSessions() {
    std::unique_lock<std::recursive_mutex> lock(sessionMutex, std::defer_lock);
    lock.lock();

    auto sessionHistoryListCopy = std::make_shared<std::list<std::shared_ptr<ffmpegkit::internal::Session>>>(sessionHistoryList);

    lock.unlock();

    return sessionHistoryListCopy;
}

void ffmpegkit::internal::FFmpegKitConfig::clearSessions() {
    std::map<long, std::shared_ptr<ffmpegkit::internal::Session>> retiredMap;
    std::list<std::shared_ptr<ffmpegkit::internal::Session>> retiredList;
    std::unique_lock<std::recursive_mutex> lock(sessionMutex, std::defer_lock);
    std::list<long> deletedSessionIds;

    lock.lock();

    for (auto it = sessionHistoryList.begin(); it != sessionHistoryList.end(); ++it) {
        auto session = *it;
        if (session != nullptr) {
            deletedSessionIds.push_back(session->getSessionId());
        }
    }

    sessionHistoryList.swap(retiredList);
    sessionHistoryMap.swap(retiredMap);

    lock.unlock();

    // Cookie cleanup can re-enter the API after the live history is consistent.
    retiredList.clear();
    retiredMap.clear();
    notifySessionsDeleted(deletedSessionIds);
}

std::shared_ptr<std::list<std::shared_ptr<ffmpegkit::internal::FFmpegSession>>> ffmpegkit::internal::FFmpegKitConfig::getFFmpegSessions() {
    std::unique_lock<std::recursive_mutex> lock(sessionMutex, std::defer_lock);
    const auto ffmpegSessions = std::make_shared<std::list<std::shared_ptr<ffmpegkit::internal::FFmpegSession>>>();

    lock.lock();

    for (auto it = sessionHistoryList.begin(); it != sessionHistoryList.end(); ++it) {
        auto session = *it;
        if (session->isFFmpeg()) {
            ffmpegSessions->push_back(std::static_pointer_cast<ffmpegkit::internal::FFmpegSession>(session));
        }
    }

    lock.unlock();

    return ffmpegSessions;
}

std::shared_ptr<std::list<std::shared_ptr<ffmpegkit::internal::FFprobeSession>>> ffmpegkit::internal::FFmpegKitConfig::getFFprobeSessions() {
    std::unique_lock<std::recursive_mutex> lock(sessionMutex, std::defer_lock);
    const auto ffprobeSessions = std::make_shared<std::list<std::shared_ptr<ffmpegkit::internal::FFprobeSession>>>();

    lock.lock();

    for (auto it = sessionHistoryList.begin(); it != sessionHistoryList.end(); ++it) {
        auto session = *it;
        if (session->isFFprobe()) {
            ffprobeSessions->push_back(std::static_pointer_cast<ffmpegkit::internal::FFprobeSession>(session));
        }
    }

    lock.unlock();

    return ffprobeSessions;
}

std::shared_ptr<std::list<std::shared_ptr<ffmpegkit::internal::MediaInformationSession>>> ffmpegkit::internal::FFmpegKitConfig::getMediaInformationSessions() {
    std::unique_lock<std::recursive_mutex> lock(sessionMutex, std::defer_lock);
    const auto mediaInformationSessions = std::make_shared<std::list<std::shared_ptr<ffmpegkit::internal::MediaInformationSession>>>();

    lock.lock();

    for (auto it = sessionHistoryList.begin(); it != sessionHistoryList.end(); ++it) {
        auto session = *it;
        if (session->isMediaInformation()) {
            mediaInformationSessions->push_back(std::static_pointer_cast<ffmpegkit::internal::MediaInformationSession>(session));
        }
    }

    lock.unlock();

    return mediaInformationSessions;
}

std::shared_ptr<std::list<std::shared_ptr<ffmpegkit::internal::Session>>> ffmpegkit::internal::FFmpegKitConfig::getSessionsByState(const SessionState state) {
    std::unique_lock<std::recursive_mutex> lock(sessionMutex, std::defer_lock);
    auto sessions = std::make_shared<std::list<std::shared_ptr<ffmpegkit::internal::Session>>>();

    lock.lock();

    for (auto it = sessionHistoryList.begin(); it != sessionHistoryList.end(); ++it) {
        auto session = *it;
        if (session->getState() == state) {
            sessions->push_back(session);
        }
    }

    lock.unlock();

    return sessions;
}

ffmpegkit::internal::LogRedirectionStrategy ffmpegkit::internal::FFmpegKitConfig::getLogRedirectionStrategy() { return globalLogRedirectionStrategy; }

void ffmpegkit::internal::FFmpegKitConfig::setLogRedirectionStrategy(const LogRedirectionStrategy logRedirectionStrategy) { globalLogRedirectionStrategy = logRedirectionStrategy; }

int ffmpegkit::internal::FFmpegKitConfig::messagesInTransmit(const long sessionId) { return std::atomic_load(&sessionInTransitMessageCountMap[sessionId % SESSION_MAP_SIZE]); }

std::string ffmpegkit::internal::FFmpegKitConfig::sessionStateToString(SessionState state) {
    switch (state) {
    case SessionStateCreated:
        return "CREATED";
    case SessionStateRunning:
        return "RUNNING";
    case SessionStateFailed:
        return "FAILED";
    case SessionStateCompleted:
        return "COMPLETED";
    default:
        return "";
    }
}

std::list<std::string> ffmpegkit::internal::FFmpegKitConfig::parseArguments(const std::string &command) {
    std::list<std::string> argumentList;
    std::string currentArgument;

    bool singleQuoteStarted = false;
    bool doubleQuoteStarted = false;

    for (int i = 0; i < command.size(); i++) {
        char previousChar;
        if (i > 0) {
            previousChar = command[i - 1];
        } else {
            previousChar = 0;
        }
        char currentChar = command[i];

        if (currentChar == ' ') {
            if (singleQuoteStarted || doubleQuoteStarted) {
                currentArgument += currentChar;
            } else if (currentArgument.size() > 0) {
                argumentList.push_back(currentArgument);
                currentArgument = "";
            }
        } else if (currentChar == '\'' && (previousChar == 0 || previousChar != '\\')) {
            if (singleQuoteStarted) {
                singleQuoteStarted = false;
            } else if (doubleQuoteStarted) {
                currentArgument += currentChar;
            } else {
                singleQuoteStarted = true;
            }
        } else if (currentChar == '\"' && (previousChar == 0 || previousChar != '\\')) {
            if (doubleQuoteStarted) {
                doubleQuoteStarted = false;
            } else if (singleQuoteStarted) {
                currentArgument += currentChar;
            } else {
                doubleQuoteStarted = true;
            }
        } else {
            currentArgument += currentChar;
        }
    }

    if (currentArgument.size() > 0) {
        argumentList.push_back(currentArgument);
    }

    return argumentList;
}

std::string ffmpegkit::internal::FFmpegKitConfig::argumentsToString(std::shared_ptr<std::list<std::string>> arguments) {
    if (arguments == nullptr) {
        return "null";
    }

    std::string string;
    for (auto it = arguments->begin(); it != arguments->end(); ++it) {
        auto argument = *it;
        if (it != arguments->begin()) {
            string += " ";
        }
        string += argument;
    }

    return string;
}
