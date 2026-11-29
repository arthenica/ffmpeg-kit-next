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

#ifndef FFMPEG_KIT_INTERNAL_FFMPEG_KIT_CONFIG_H
#define FFMPEG_KIT_INTERNAL_FFMPEG_KIT_CONFIG_H

#include "FFmpegSession.h"
#include "FFprobeSession.h"
#include "Level.h"
#include "LogCallback.h"
#include "MediaInformationSession.h"
#include "SessionDeleteListener.h"
#include "StatisticsCallback.h"
#include <cstddef>
#include <cstdint>
#include <map>
#include <memory>
#include <pthread.h>
#include <stdio.h>
#include <unistd.h>
#include <vector>

namespace ffmpegkit {
namespace internal {

enum Signal {
    SignalInt = 2,
    SignalQuit = 3,
    SignalPipe = 13,
    SignalTerm = 15,
    SignalXcpu = 24
};

/**
 * <p>Configuration class of <code>FFmpegKit</code> library. Allows customizing
 * the global library options. Provides helper methods to support additional
 * resources.
 */
class FFmpegKitConfig {
  public:
    /** Global library version */
    static constexpr const char *FFmpegKitVersion = "9.1.0";

    /**
     * Prefix of named pipes created by ffmpeg-kit.
     */
    static constexpr const char *FFmpegKitNamedPipePrefix = "fk_pipe_";

    /**
     * <p>Enables log and statistics redirection.
     *
     * <p>When redirection is enabled FFmpeg/FFprobe sessions collect log and
     * statistics entries for the executions. It is possible to define global or
     * session specific log/statistics callbacks as well.
     *
     * <p>Note that redirection is enabled by default. If you do not want to use
     * its functionality please use disableRedirection method to disable it.
     *
     * <p>Does nothing after shutdown.
     */
    static void enableRedirection();

    /**
     * <p>Disables log and statistics redirection.
     *
     * <p>When redirection is disabled logs are printed to stderr, all logs and
     * statistics callbacks are disabled and <code>FFprobe</code>'s
     * <code>getMediaInformation</code> methods do not work.
     */
    static void disableRedirection();

    /**
     * <p>Permanently shuts down FFmpegKit: requests FFmpeg cancellation, closes
     * streams, disables redirection and drops pending messages and delete
     * notifications. New executions fail without completion callbacks. Running
     * FFprobe and media information executions cannot be cancelled.
     *
     * <p>Within waitTimeout, the first call allows up to two seconds of completion
     * callback grace, then up to one second before clearing history. Queued workers
     * stay on their original threads and fail without execution when served;
     * their callbacks may run during grace and are dropped afterwards. Admitted
     * callbacks may continue.
     * Call again after false to wait longer; retries never restart grace or callbacks.
     *
     * <p>In-flight results, full output and callbacks are not guaranteed. For
     * predictable results, cancel and wait for execution and output delivery first.
     * Even after true, queued workers and handles may retain sessions and invoke
     * cleanup functions later; keep their code and state valid until released.
     * Stop submissions and stream writers first. Do not wait while holding a lock
     * or thread that active work needs.
     *
     * <p>Never call shutdown from DllMain or a DLL static destructor: the loader
     * lock prevents other library threads from finishing.
     *
     * @param waitTimeout total wait budget in milliseconds; zero does not wait,
     * a negative value waits indefinitely for counted work and history cleanup
     * @return true when running executions, admitted callbacks, message delivery
     * and history cleanup have finished; false at the deadline or from counted library
     * work that cannot wait for itself. Queued workers are excluded after grace.
     */
    static bool shutdown(const int waitTimeout);

    /**
     * <p>Returns whether shutdown was called.
     *
     * @return true after shutdown, false before
     */
    static bool isShutdown();

    /**
     * <p>Sets and overrides <code>fontconfig</code> configuration directory.
     *
     * @param path directory that contains fontconfig configuration (fonts.conf)
     * @return zero on success, non-zero on error
     */
    static int setFontconfigConfigurationPath(const std::string &path);

    /**
     * <p>Registers the fonts inside the given path, so they become available to
     * use in FFmpeg filters.
     *
     * <p>Note that you need to build <code>FFmpegKit</code> with
     * <code>fontconfig</code> enabled or use a prebuilt package with
     * <code>fontconfig</code> inside to be able to use fonts in
     * <code>FFmpeg</code>.
     *
     * @param fontDirectoryPath directory that contains fonts (.ttf and .otf
     * files)
     * @param fontNameMapping   custom font name mappings, useful to access your
     * fonts with more friendly names
     */
    static void setFontDirectory(const std::string &fontDirectoryPath, const std::map<std::string, std::string> &fontNameMapping);

    /**
     * <p>Registers the fonts inside the given list of font directories, so they
     * become available to use in FFmpeg filters.
     *
     * <p>Note that you need to build <code>FFmpegKit</code> with
     * <code>fontconfig</code> enabled or use a prebuilt package with
     * <code>fontconfig</code> inside to be able to use fonts in
     * <code>FFmpeg</code>.
     *
     * @param fontDirectoryList list of directories that contain fonts (.ttf and
     * .otf files)
     * @param fontNameMapping   custom font name mappings, useful to access your
     * fonts with more friendly names
     */
    static void setFontDirectoryList(const std::list<std::string> &fontDirectoryList, const std::map<std::string, std::string> &fontNameMapping);

    /**
     * <p>Creates a new named pipe to use in <code>FFmpeg</code> operations.
     *
     * <p>Please note that creator is responsible of closing created pipes.
     *
     * <p>Deprecated on Windows: named pipes are not supported and this method
     * always fails.
     *
     * @deprecated Named pipes are deprecated. Use FFmpegKit input/output buffers and streams instead.
     * @return the full path of the named pipe
     */
    __attribute__((deprecated("Named pipes are deprecated. Use FFmpegKit input/output buffers and streams instead."))) static std::shared_ptr<std::string> registerNewFFmpegPipe();

    /**
     * <p>Closes a previously created <code>FFmpeg</code> pipe.
     *
     * <p>Deprecated on Windows: named pipes are not supported and this method
     * does nothing.
     *
     * @deprecated Named pipes are deprecated. Use FFmpegKit input/output buffers and streams instead.
     * @param ffmpegPipePath full path of the FFmpeg pipe
     */
    __attribute__((deprecated("Named pipes are deprecated. Use FFmpegKit input/output buffers and streams instead."))) static void closeFFmpegPipe(const std::string &ffmpegPipePath);

    static long registerFFmpegKitInputBuffer(const std::vector<uint8_t> &data);

    static long registerFFmpegKitInputBuffer(const uint8_t *data, const size_t size);

    static long registerFFmpegKitOutputBuffer(const long initialCapacity, const long maxCapacity);

    static long getFFmpegKitBufferSize(const long bufferId);

    static std::shared_ptr<std::vector<uint8_t>> getFFmpegKitOutputBuffer(const long bufferId);

    static void unregisterFFmpegKitBuffer(const long bufferId);

    static long registerFFmpegKitStream(const long capacity, const int type);

    static int writeFFmpegKitStream(const long streamId, const std::vector<uint8_t> &data, const size_t offset, const size_t length, const int timeoutMs);

    static int writeFFmpegKitStream(const long streamId, const uint8_t *data, const size_t length, const int timeoutMs);

    static std::shared_ptr<std::vector<uint8_t>> readFFmpegKitStream(const long streamId, const int maxBytes, const int timeoutMs);

    static void closeFFmpegKitStreamInput(const long streamId);

    static void unregisterFFmpegKitStream(const long streamId);

    /**
     * <p>Returns the version of FFmpeg bundled within <code>FFmpegKit</code>
     * library.
     *
     * @return the version of FFmpeg
     */
    static std::string getFFmpegVersion();

    /**
     * Returns FFmpegKit library version.
     *
     * @return FFmpegKit version
     */
    static std::string getVersion();

    /**
     * <p>Returns whether FFmpegKit release is a Long Term Release or not.
     *
     * @deprecated Deprecated. Linux builds do not have an LTS build concept.
     * @return true/yes or false/no
     */
    static bool isLTSBuild() __attribute__((deprecated("Deprecated. Linux builds do not have an LTS build concept.")));

    /**
     * Returns FFmpegKit library build date.
     *
     * @return FFmpegKit library build date
     */
    static std::string getBuildDate();

    /**
     * <p>Sets an environment variable.
     *
     * @param variableName  environment variable name
     * @param variableValue environment variable value
     * @return zero on success, non-zero on error
     */
    static int setEnvironmentVariable(const std::string &variableName, const std::string &variableValue);

    /**
     * <p>Registers a new ignored signal. Ignored signals are not handled by
     * <code>FFmpegKit</code> library.
     *
     * @param signal signal to be ignored
     */
    static void ignoreSignal(const ffmpegkit::internal::Signal signal);

    /**
     * <p>Synchronously executes the FFmpeg session provided.
     *
     * <p>After shutdown the session fails with the reason "FFmpegKit has been
     * shut down" and does not run.
     *
     * @param ffmpegSession FFmpeg session which includes command
     * options/arguments
     */
    static void ffmpegExecute(const std::shared_ptr<ffmpegkit::internal::FFmpegSession> ffmpegSession);

    /**
     * <p>Synchronously executes the FFprobe session provided.
     *
     * <p>After shutdown the session fails with the reason "FFmpegKit has been
     * shut down" and does not run.
     *
     * @param ffprobeSession FFprobe session which includes command
     * options/arguments
     */
    static void ffprobeExecute(const std::shared_ptr<ffmpegkit::internal::FFprobeSession> ffprobeSession);

    /**
     * <p>Synchronously executes the media information session provided.
     *
     * <p>After shutdown the session fails with the reason "FFmpegKit has been
     * shut down" and does not run.
     *
     * @param mediaInformationSession media information session which includes
     * command options/arguments
     * @param waitTimeout             max time to wait until media information
     * is transmitted
     */
    static void getMediaInformationExecute(const std::shared_ptr<ffmpegkit::internal::MediaInformationSession> mediaInformationSession, const int waitTimeout);

    /**
     * <p>Starts an asynchronous FFmpeg execution for the given session.
     *
     * <p>Note that this method returns immediately and does not wait the
     * execution to complete. You must use an FFmpegSessionCompleteCallback if
     * you want to be notified about the result.
     *
     * <p>After shutdown the session fails with the reason "FFmpegKit has been
     * shut down" without native execution or completion callbacks. A worker
     * submitted earlier but not yet served fails on its original thread;
     * completion callbacks may run during shutdown grace and are dropped after it.
     *
     * @param ffmpegSession FFmpeg session which includes command
     * options/arguments
     */
    static void asyncFFmpegExecute(const std::shared_ptr<ffmpegkit::internal::FFmpegSession> ffmpegSession);

    /**
     * <p>Starts an asynchronous FFprobe execution for the given session.
     *
     * <p>Note that this method returns immediately and does not wait the
     * execution to complete. You must use an FFprobeSessionCompleteCallback if
     * you want to be notified about the result.
     *
     * <p>After shutdown the session fails with the reason "FFmpegKit has been
     * shut down" without native execution or completion callbacks. A worker
     * submitted earlier but not yet served fails on its original thread;
     * completion callbacks may run during shutdown grace and are dropped after it.
     *
     * @param ffprobeSession FFprobe session which includes command
     * options/arguments
     */
    static void asyncFFprobeExecute(const std::shared_ptr<ffmpegkit::internal::FFprobeSession> ffprobeSession);

    /**
     * <p>Starts an asynchronous FFprobe execution for the given media
     * information session.
     *
     * <p>Note that this method returns immediately and does not wait the
     * execution to complete. You must use an
     * MediaInformationSessionCompleteCallback if you want to be notified about
     * the result.
     *
     * <p>After shutdown the session fails with the reason "FFmpegKit has been
     * shut down" without native execution or completion callbacks. A worker
     * submitted earlier but not yet served fails on its original thread;
     * completion callbacks may run during shutdown grace and are dropped after it.
     *
     * @param mediaInformationSession media information session which includes
     * command options/arguments
     * @param waitTimeout             max time to wait until media information
     * is transmitted
     */
    static void asyncGetMediaInformationExecute(const std::shared_ptr<ffmpegkit::internal::MediaInformationSession> mediaInformationSession, int waitTimeout);

    /**
     * <p>Sets a global log callback to redirect FFmpeg/FFprobe logs.
     *
     * @param logCallback log callback or nullptr to disable a previously
     * defined log callback
     */
    static void enableLogCallback(const ffmpegkit::internal::LogCallback logCallback);

    /**
     * <p>Sets a global statistics callback to redirect FFmpeg statistics.
     *
     * @param statisticsCallback statistics callback or nullptr to disable a
     * previously defined statistics callback
     */
    static void enableStatisticsCallback(const ffmpegkit::internal::StatisticsCallback statisticsCallback);

    /**
     * <p>Sets a global FFmpegSessionCompleteCallback to receive execution
     * results for FFmpeg sessions.
     *
     * @param ffmpegSessionCompleteCallback complete callback or nullptr to
     * disable a previously defined callback
     */
    static void enableFFmpegSessionCompleteCallback(const FFmpegSessionCompleteCallback ffmpegSessionCompleteCallback);

    /**
     * <p>Returns the global FFmpegSessionCompleteCallback set.
     *
     * @return global FFmpegSessionCompleteCallback or nullptr if it is not set
     */
    static FFmpegSessionCompleteCallback getFFmpegSessionCompleteCallback();

    /**
     * <p>Sets a global FFprobeSessionCompleteCallback to receive execution
     * results for FFprobe sessions.
     *
     * @param ffprobeSessionCompleteCallback complete callback or nullptr to
     * disable a previously defined callback
     */
    static void enableFFprobeSessionCompleteCallback(const FFprobeSessionCompleteCallback ffprobeSessionCompleteCallback);

    /**
     * <p>Returns the global FFprobeSessionCompleteCallback set.
     *
     * @return global FFprobeSessionCompleteCallback or nullptr if it is not set
     */
    static FFprobeSessionCompleteCallback getFFprobeSessionCompleteCallback();

    /**
     * <p>Sets a global MediaInformationSessionCompleteCallback to receive
     * execution results for MediaInformation sessions.
     *
     * @param mediaInformationSessionCompleteCallback complete callback or
     * nullptr to disable a previously defined callback
     */
    static void enableMediaInformationSessionCompleteCallback(const MediaInformationSessionCompleteCallback mediaInformationSessionCompleteCallback);

    /**
     * <p>Returns the global MediaInformationSessionCompleteCallback set.
     *
     * @return global MediaInformationSessionCompleteCallback or nullptr if it
     * is not set
     */
    static MediaInformationSessionCompleteCallback getMediaInformationSessionCompleteCallback();

    /**
     * Returns the current log level.
     *
     * @return current log level
     */
    static ffmpegkit::internal::Level getLogLevel();

    /**
     * Sets the log level.
     *
     * @param level new log level
     */
    static void setLogLevel(const ffmpegkit::internal::Level level);

    /**
     * Converts log level to string.
     *
     * @param level value
     * @return string value
     */
    static std::string logLevelToString(const ffmpegkit::internal::Level level);

    /**
     * Returns the session history size.
     *
     * @return session history size
     */
    static int getSessionHistorySize();

    /**
     * Sets the session history size.
     *
     * @param sessionHistorySize session history size, should be smaller than
     * 1000
     */
    static void setSessionHistorySize(const int sessionHistorySize);

    /**
     * Returns the session specified with <code>sessionId</code> from the
     * session history.
     *
     * @param sessionId session identifier
     * @return session specified with sessionId or nullptr if it is not found in
     * the history
     */
    static std::shared_ptr<ffmpegkit::internal::Session> getSession(const long sessionId);

    /**
     * Deletes the session specified with <code>sessionId</code> from the session
     * history.
     *
     * @param sessionId session identifier
     */
    static void deleteSession(const long sessionId);

    /**
     * Adds a listener that is notified when sessions are deleted from session
     * history. Listeners are held weakly.
     *
     * @param listener listener to add
     */
    static void addSessionDeleteListener(const std::shared_ptr<ffmpegkit::internal::SessionDeleteListener> listener);

    /**
     * Removes a session delete listener.
     *
     * @param listener listener to remove
     */
    static void removeSessionDeleteListener(const std::shared_ptr<ffmpegkit::internal::SessionDeleteListener> listener);

    /**
     * Returns the last session created from the session history.
     *
     * @return the last session created or nullptr if session history is empty
     */
    static std::shared_ptr<ffmpegkit::internal::Session> getLastSession();

    /**
     * Returns the last session completed from the session history.
     *
     * @return the last session completed. If there are no completed sessions in
     * the history this method will return nullptr
     */
    static std::shared_ptr<ffmpegkit::internal::Session> getLastCompletedSession();

    /**
     * <p>Returns all sessions in the session history.
     *
     * @return all sessions in the session history
     */
    static std::shared_ptr<std::list<std::shared_ptr<ffmpegkit::internal::Session>>> getSessions();

    /**
     * <p>Clears all, including ongoing, sessions in the session history.
     * <p>Note that callbacks cannot be triggered for deleted sessions.
     */
    static void clearSessions();

    /**
     * <p>Returns all FFmpeg sessions in the session history.
     *
     * @return all FFmpeg sessions in the session history
     */
    static std::shared_ptr<std::list<std::shared_ptr<ffmpegkit::internal::FFmpegSession>>> getFFmpegSessions();

    /**
     * <p>Returns all FFprobe sessions in the session history.
     *
     * @return all FFprobe sessions in the session history
     */
    static std::shared_ptr<std::list<std::shared_ptr<ffmpegkit::internal::FFprobeSession>>> getFFprobeSessions();

    /**
     * <p>Returns all MediaInformation sessions in the session history.
     *
     * @return all MediaInformation sessions in the session history
     */
    static std::shared_ptr<std::list<std::shared_ptr<ffmpegkit::internal::MediaInformationSession>>> getMediaInformationSessions();

    /**
     * <p>Returns sessions that have the given state.
     *
     * @return sessions that have the given state from the session history
     */
    static std::shared_ptr<std::list<std::shared_ptr<ffmpegkit::internal::Session>>> getSessionsByState(const SessionState state);

    /**
     * Returns the active log redirection strategy.
     *
     * @return log redirection strategy
     */
    static LogRedirectionStrategy getLogRedirectionStrategy();

    /**
     * <p>Sets the log redirection strategy
     *
     * @param logRedirectionStrategy log redirection strategy
     */
    static void setLogRedirectionStrategy(const LogRedirectionStrategy logRedirectionStrategy);

    /**
     * <p>Returns the number of async messages that are not transmitted to the
     * callbacks for this session.
     *
     * @param sessionId id of the session
     * @return number of async messages that are not transmitted to the
     * callbacks for this session
     */
    static int messagesInTransmit(const long sessionId);

    /**
     * Converts session state to string.
     *
     * @param state session state
     * @return string value
     */
    static std::string sessionStateToString(SessionState state);

    /**
     * <p>Parses the given command into arguments. Uses space character to split
     * the arguments. Supports single and double quote characters.
     *
     * @param command string command
     * @return list of arguments
     */
    static std::list<std::string> parseArguments(const std::string &command);

    /**
     * <p>Concatenates arguments into a string adding a space character between
     * two arguments.
     *
     * @param arguments arguments
     * @return concatenated string containing all arguments
     */
    static std::string argumentsToString(std::shared_ptr<std::list<std::string>> arguments);
};

} // namespace internal
} // namespace ffmpegkit

#endif // FFMPEG_KIT_INTERNAL_FFMPEG_KIT_CONFIG_H
