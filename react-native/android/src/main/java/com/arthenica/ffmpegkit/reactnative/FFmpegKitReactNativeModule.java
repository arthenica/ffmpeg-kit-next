/*
 * Copyright (c) 2021-2022, 2026 Taner Sener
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

package com.arthenica.ffmpegkit.reactnative;

import android.app.Activity;
import android.content.Intent;
import android.net.Uri;
import android.util.Base64;
import android.util.Log;

import androidx.annotation.Nullable;

import com.arthenica.ffmpegkit.AbiDetect;
import com.arthenica.ffmpegkit.AbstractSession;
import com.arthenica.ffmpegkit.FFmpegKit;
import com.arthenica.ffmpegkit.FFmpegKitConfig;
import com.arthenica.ffmpegkit.FFmpegKitInputBuffer;
import com.arthenica.ffmpegkit.FFmpegKitOutputBuffer;
import com.arthenica.ffmpegkit.FFmpegKitStreamInput;
import com.arthenica.ffmpegkit.FFmpegKitStreamOutput;
import com.arthenica.ffmpegkit.FFmpegSession;
import com.arthenica.ffmpegkit.FFprobeKit;
import com.arthenica.ffmpegkit.FFprobeSession;
import com.arthenica.ffmpegkit.Level;
import com.arthenica.ffmpegkit.LogRedirectionStrategy;
import com.arthenica.ffmpegkit.MediaInformation;
import com.arthenica.ffmpegkit.MediaInformationJsonParser;
import com.arthenica.ffmpegkit.MediaInformationSession;
import com.arthenica.ffmpegkit.Packages;
import com.arthenica.ffmpegkit.ReturnCode;
import com.arthenica.ffmpegkit.Session;
import com.arthenica.ffmpegkit.SessionState;
import com.arthenica.ffmpegkit.Signal;
import com.arthenica.ffmpegkit.Statistics;
import com.facebook.react.bridge.Arguments;
import com.facebook.react.bridge.BaseActivityEventListener;
import com.facebook.react.bridge.Promise;
import com.facebook.react.bridge.ReactApplicationContext;
import com.facebook.react.bridge.ReactMethod;
import com.facebook.react.bridge.ReadableArray;
import com.facebook.react.bridge.ReadableMap;
import com.facebook.react.bridge.ReadableMapKeySetIterator;
import com.facebook.react.bridge.ReadableType;
import com.facebook.react.bridge.WritableArray;
import com.facebook.react.bridge.WritableMap;
import com.facebook.react.modules.core.DeviceEventManagerModule;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.lang.reflect.InvocationHandler;
import java.lang.reflect.Method;
import java.lang.reflect.Proxy;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Date;
import java.util.HashMap;
import java.util.Iterator;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.atomic.AtomicBoolean;

public class FFmpegKitReactNativeModule extends NativeFFmpegKitReactNativeModuleSpec {

  public static final String LIBRARY_NAME = "ffmpeg-kit-react-native";
  public static final String PLATFORM_NAME = "android";

  // LOG CLASS
  public static final String KEY_LOG_SESSION_ID = "sessionId";
  public static final String KEY_LOG_LEVEL = "level";
  public static final String KEY_LOG_MESSAGE = "message";

  // STATISTICS CLASS
  public static final String KEY_STATISTICS_SESSION_ID = "sessionId";
  public static final String KEY_STATISTICS_VIDEO_FRAME_NUMBER = "videoFrameNumber";
  public static final String KEY_STATISTICS_VIDEO_FPS = "videoFps";
  public static final String KEY_STATISTICS_VIDEO_QUALITY = "videoQuality";
  public static final String KEY_STATISTICS_SIZE = "size";
  public static final String KEY_STATISTICS_TIME = "time";
  public static final String KEY_STATISTICS_BITRATE = "bitrate";
  public static final String KEY_STATISTICS_SPEED = "speed";

  // SESSION CLASS
  public static final String KEY_SESSION_ID = "sessionId";
  public static final String KEY_SESSION_CREATE_TIME = "createTime";
  public static final String KEY_SESSION_START_TIME = "startTime";
  public static final String KEY_SESSION_COMMAND = "command";
  public static final String KEY_SESSION_TYPE = "type";
  public static final String KEY_SESSION_MEDIA_INFORMATION = "mediaInformation";

  // SESSION TYPE
  public static final int SESSION_TYPE_FFMPEG = 1;
  public static final int SESSION_TYPE_FFPROBE = 2;
  public static final int SESSION_TYPE_MEDIA_INFORMATION = 3;

  // EVENTS
  public static final String EVENT_LOG_CALLBACK_EVENT = "FFmpegKitLogCallbackEvent";
  public static final String EVENT_STATISTICS_CALLBACK_EVENT = "FFmpegKitStatisticsCallbackEvent";
  public static final String EVENT_COMPLETE_CALLBACK_EVENT = "FFmpegKitCompleteCallbackEvent";
  public static final String EVENT_SESSION_DELETED_CALLBACK_EVENT = "FFmpegKitSessionDeletedCallbackEvent";

  // REQUEST CODES
  public static final int READABLE_REQUEST_CODE = 10000;
  public static final int WRITABLE_REQUEST_CODE = 20000;

  private static final int asyncWriteToPipeConcurrencyLimit = 10;
  private static final AtomicBoolean loadedLogged = new AtomicBoolean(false);

  private final AtomicBoolean logsEnabled;
  private final AtomicBoolean statisticsEnabled;
  private final ExecutorService asyncExecutorService;
  @Nullable
  private final Object sessionDeleteListener;

  // Binding references survive native history cleanup; public history still uses native state.
  private final Map<Long, Session> shutdownSessions = new ConcurrentHashMap<>();
  private volatile boolean retainShutdownSessions;

  private Session findSession(long id) {
      Session session = FFmpegKitConfig.getSession(id);
      return session != null ? session : shutdownSessions.get(id);
  }

  private Session retainSessionForShutdown(Session session) {
      if (retainShutdownSessions || FFmpegKitConfig.isShutdown()) {
          shutdownSessions.put(session.getSessionId(), session);
      }
      return session;
  }

  @ReactMethod
  public void shutdown(final double waitTimeout, final Promise promise) {
      if (!Double.isFinite(waitTimeout) || waitTimeout != Math.rint(waitTimeout) || waitTimeout < Integer.MIN_VALUE || waitTimeout > Integer.MAX_VALUE) {
          promise.reject("INVALID_ARGUMENTS", "waitTimeout must be a signed 32-bit integer in milliseconds.");
          return;
      }
      retainShutdownSessions = true;
      for (Session session : FFmpegKitConfig.getSessions()) {
          shutdownSessions.put(session.getSessionId(), session);
      }
      // Execution and stream IO may occupy every fixed-pool worker. Never queue this wait there.
      try {
          new Thread(() -> {
              try {
                  promise.resolve(FFmpegKitConfig.shutdown((int)waitTimeout));
              } catch (final Exception exception) {
                  promise.reject("SHUTDOWN_FAILED", exception.getMessage(), exception);
              }
          }, "ffmpeg-kit-react-native-shutdown").start();
      } catch (final Exception exception) {
          promise.reject("SHUTDOWN_FAILED", exception.getMessage(), exception);
      }
  }

  @ReactMethod
  public void isShutdown(final Promise promise) {
      promise.resolve(FFmpegKitConfig.isShutdown());
  }

  // FFKIT PROTOCOL REGISTRIES (keyed by generated protocol url)
  private final Map<String, FFmpegKitInputBuffer> inputBufferRegistry = new ConcurrentHashMap<>();
  private final Map<String, FFmpegKitOutputBuffer> outputBufferRegistry = new ConcurrentHashMap<>();
  private final Map<String, FFmpegKitStreamInput> streamInputRegistry = new ConcurrentHashMap<>();
  private final Map<String, FFmpegKitStreamOutput> streamOutputRegistry = new ConcurrentHashMap<>();

  public FFmpegKitReactNativeModule(@Nullable ReactApplicationContext reactContext) {
    super(reactContext);

    this.logsEnabled = new AtomicBoolean(false);
    this.statisticsEnabled = new AtomicBoolean(false);
    this.asyncExecutorService = Executors.newFixedThreadPool(asyncWriteToPipeConcurrencyLimit);
    this.sessionDeleteListener = registerSessionDeleteListener();
  }

  @Override
  public void invalidate() {
      shutdownSessions.clear();
      unregisterSessionDeleteListener();
      super.invalidate();
  }

  @ReactMethod
  public void addListener(final String eventName) {
    Log.i(LIBRARY_NAME, String.format("Listener added for %s event.", eventName));
  }

  @ReactMethod
  public void removeListeners(double count) {
  }

  // AbstractSession

  @ReactMethod
  public void abstractSessionGetEndTime(final double sessionId, final Promise promise) {
      Session session = findSession((long)sessionId);
      if (session == null) {
          promise.reject("SESSION_NOT_FOUND", "Session not found.");
      } else {
          final Date endTime = session.getEndTime();
          if (endTime == null) {
              promise.resolve(null);
          } else {
              promise.resolve(endTime.getTime());
          }
    }
  }

  @ReactMethod
  public void abstractSessionGetDuration(final double sessionId, final Promise promise) {
      Session session = findSession((long)sessionId);
      if (session == null) {
          promise.reject("SESSION_NOT_FOUND", "Session not found.");
      } else {
          promise.resolve((double)session.getDuration());
      }
  }

  @ReactMethod
  public void abstractSessionGetAllLogs(final double sessionId, final Double waitTimeout, final Promise promise) {
      Session session = findSession((long)sessionId);
      if (session == null) {
          promise.reject("SESSION_NOT_FOUND", "Session not found.");
      } else {
          final int timeout;
          if (isValidPositiveNumber(waitTimeout)) {
              timeout = waitTimeout.intValue();
          } else {
              timeout = AbstractSession.DEFAULT_TIMEOUT_FOR_ASYNCHRONOUS_MESSAGES_IN_TRANSMIT;
          }
          final List<com.arthenica.ffmpegkit.Log> allLogs = session.getAllLogs(timeout);
          promise.resolve(toLogArray(allLogs));
      }
  }

  @ReactMethod
  public void abstractSessionGetLogs(final double sessionId, final Promise promise) {
      Session session = findSession((long)sessionId);
      if (session == null) {
          promise.reject("SESSION_NOT_FOUND", "Session not found.");
      } else {
          final List<com.arthenica.ffmpegkit.Log> allLogs = session.getLogs();
          promise.resolve(toLogArray(allLogs));
      }
  }

  @ReactMethod
  public void abstractSessionGetAllLogsAsString(final double sessionId, final Double waitTimeout, final Promise promise) {
      Session session = findSession((long)sessionId);
      if (session == null) {
          promise.reject("SESSION_NOT_FOUND", "Session not found.");
      } else {
          final int timeout;
          if (isValidPositiveNumber(waitTimeout)) {
              timeout = waitTimeout.intValue();
          } else {
              timeout = AbstractSession.DEFAULT_TIMEOUT_FOR_ASYNCHRONOUS_MESSAGES_IN_TRANSMIT;
          }
          final String allLogsAsString = session.getAllLogsAsString(timeout);
          promise.resolve(allLogsAsString);
      }
  }

  @ReactMethod
  public void abstractSessionGetState(final double sessionId, final Promise promise) {
      Session session = findSession((long)sessionId);
      if (session == null) {
          promise.reject("SESSION_NOT_FOUND", "Session not found.");
      } else {
          promise.resolve(session.getState().ordinal());
      }
  }

  @ReactMethod
  public void abstractSessionGetReturnCode(final double sessionId, final Promise promise) {
      Session session = findSession((long)sessionId);
      if (session == null) {
          promise.reject("SESSION_NOT_FOUND", "Session not found.");
      } else {
          final ReturnCode returnCode = session.getReturnCode();
          if (returnCode == null) {
              promise.resolve(null);
          } else {
              promise.resolve(returnCode.getValue());
          }
    }
  }

  @ReactMethod
  public void abstractSessionGetFailStackTrace(final double sessionId, final Promise promise) {
      Session session = findSession((long)sessionId);
      if (session == null) {
          promise.reject("SESSION_NOT_FOUND", "Session not found.");
      } else {
          promise.resolve(session.getFailStackTrace());
      }
  }

  @ReactMethod
  public void thereAreAsynchronousMessagesInTransmit(final double sessionId, final Promise promise) {
      Session session = findSession((long)sessionId);
      if (session == null) {
          promise.reject("SESSION_NOT_FOUND", "Session not found.");
      } else {
          promise.resolve(session.thereAreAsynchronousMessagesInTransmit());
      }
  }

  // ArchDetect

  @ReactMethod
  public void getArch(final Promise promise) {
    promise.resolve(AbiDetect.getAbi());
  }

  // FFmpegSession

  @ReactMethod
  public void ffmpegSession(final ReadableArray readableArray, final Promise promise) {
      promise.resolve(toMap(retainSessionForShutdown(FFmpegSession.create(toArgumentsArray(readableArray), this::emitSession, this::emitLogIfEnabled, this::emitStatisticsIfEnabled, LogRedirectionStrategy.NEVER_PRINT_LOGS))));
  }

  @ReactMethod
  public void ffmpegSessionGetAllStatistics(final double sessionId, final Double waitTimeout, final Promise promise) {
      Session session = findSession((long)sessionId);
      if (session == null) {
          promise.reject("SESSION_NOT_FOUND", "Session not found.");
      } else {
          if (session.isFFmpeg()) {
              final int timeout;
              if (isValidPositiveNumber(waitTimeout)) {
                  timeout = waitTimeout.intValue();
              } else {
                  timeout = AbstractSession.DEFAULT_TIMEOUT_FOR_ASYNCHRONOUS_MESSAGES_IN_TRANSMIT;
              }
              final List<Statistics> allStatistics = ((FFmpegSession)session).getAllStatistics(timeout);
              promise.resolve(toStatisticsArray(allStatistics));
          } else {
              promise.reject("NOT_FFMPEG_SESSION", "A session is found but it does not have the correct type.");
          }
    }
  }

  @ReactMethod
  public void ffmpegSessionGetStatistics(final double sessionId, final Promise promise) {
      Session session = findSession((long)sessionId);
      if (session == null) {
          promise.reject("SESSION_NOT_FOUND", "Session not found.");
      } else {
          if (session.isFFmpeg()) {
              final List<Statistics> statistics = ((FFmpegSession)session).getStatistics();
              promise.resolve(toStatisticsArray(statistics));
          } else {
              promise.reject("NOT_FFMPEG_SESSION", "A session is found but it does not have the correct type.");
          }
    }
  }

  // FFprobeSession

  @ReactMethod
  public void ffprobeSession(final ReadableArray readableArray, final Promise promise) {
      promise.resolve(toMap(retainSessionForShutdown(FFprobeSession.create(toArgumentsArray(readableArray), this::emitSession, this::emitLogIfEnabled, LogRedirectionStrategy.NEVER_PRINT_LOGS))));
  }

  // MediaInformationSession

  @ReactMethod
  public void mediaInformationSession(final ReadableArray readableArray, final Promise promise) {
      promise.resolve(toMap(retainSessionForShutdown(MediaInformationSession.create(toArgumentsArray(readableArray), this::emitSession, this::emitLogIfEnabled))));
  }

  // MediaInformationJsonParser

  @ReactMethod
  public void mediaInformationJsonParserFrom(final String ffprobeJsonOutput, final Promise promise) {
    try {
      final MediaInformation mediaInformation = MediaInformationJsonParser.fromWithError(ffprobeJsonOutput);
      promise.resolve(toMap(mediaInformation));
    } catch (JSONException e) {
      Log.i(LIBRARY_NAME, "Parsing MediaInformation failed.", e);
      promise.resolve(null);
    }
  }

  @ReactMethod
  public void mediaInformationJsonParserFromWithError(final String ffprobeJsonOutput, final Promise promise) {
    try {
      final MediaInformation mediaInformation = MediaInformationJsonParser.fromWithError(ffprobeJsonOutput);
      promise.resolve(toMap(mediaInformation));
    } catch (JSONException e) {
      Log.i(LIBRARY_NAME, "Parsing MediaInformation failed.", e);
      promise.reject("PARSE_FAILED", "Parsing MediaInformation failed with JSON error.");
    }
  }

  // FFmpegKitConfig

  @ReactMethod
  public void enableRedirection(final Promise promise) {
    enableLogs();
    enableStatistics();
    FFmpegKitConfig.enableRedirection();

    promise.resolve(null);
  }

  @ReactMethod
  public void disableRedirection(final Promise promise) {
    FFmpegKitConfig.disableRedirection();

    promise.resolve(null);
  }

  @ReactMethod
  public void enableLogs(final Promise promise) {
    enableLogs();

    promise.resolve(null);
  }

  @ReactMethod
  public void disableLogs(final Promise promise) {
    disableLogs();

    promise.resolve(null);
  }

  @ReactMethod
  public void enableStatistics(final Promise promise) {
    enableStatistics();

    promise.resolve(null);
  }

  @ReactMethod
  public void disableStatistics(final Promise promise) {
    disableStatistics();

    promise.resolve(null);
  }

  @ReactMethod
  public void setFontconfigConfigurationPath(final String path, final Promise promise) {
    FFmpegKitConfig.setFontconfigConfigurationPath(path);

    promise.resolve(null);
  }

  @ReactMethod
  public void setFontDirectory(final String fontDirectoryPath, final ReadableMap fontNameMap, final Promise promise) {
    final ReactApplicationContext reactContext = getReactApplicationContext();
    if (reactContext != null) {
      FFmpegKitConfig.setFontDirectory(reactContext, fontDirectoryPath, toMap(fontNameMap));
      promise.resolve(null);
    } else {
      promise.reject("INVALID_CONTEXT", "React context is not initialized.");
    }
  }

  @ReactMethod
  public void setFontDirectoryList(final ReadableArray readableArray, final ReadableMap fontNameMap, final Promise promise) {
    final ReactApplicationContext reactContext = getReactApplicationContext();
    if (reactContext != null) {
      FFmpegKitConfig.setFontDirectoryList(reactContext, Arrays.asList(toArgumentsArray(readableArray)), toMap(fontNameMap));
      promise.resolve(null);
    } else {
      promise.reject("INVALID_CONTEXT", "React context is not initialized.");
    }
  }

  @ReactMethod
  @SuppressWarnings("deprecation")
  public void registerNewFFmpegPipe(final Promise promise) {
    final ReactApplicationContext reactContext = getReactApplicationContext();
    if (reactContext != null) {
      promise.resolve(FFmpegKitConfig.registerNewFFmpegPipe(reactContext));
    } else {
      promise.reject("INVALID_CONTEXT", "React context is not initialized.");
    }
  }

  @ReactMethod
  @SuppressWarnings("deprecation")
  public void closeFFmpegPipe(final String ffmpegPipePath, final Promise promise) {
    FFmpegKitConfig.closeFFmpegPipe(ffmpegPipePath);

    promise.resolve(null);
  }

  @ReactMethod
  public void getFFmpegVersion(final Promise promise) {
    promise.resolve(FFmpegKitConfig.getFFmpegVersion());
  }

  @ReactMethod
  public void isLTSBuild(final Promise promise) {
    promise.resolve(FFmpegKitConfig.isLTSBuild());
  }

  @ReactMethod
  public void getBuildDate(final Promise promise) {
    promise.resolve(FFmpegKitConfig.getBuildDate());
  }

  @ReactMethod
  public void setEnvironmentVariable(final String variableName, final String variableValue, final Promise promise) {
    FFmpegKitConfig.setEnvironmentVariable(variableName, variableValue);

    promise.resolve(null);
  }

  @ReactMethod
  public void ignoreSignal(final double signalValue, final Promise promise) {
    Signal signal = null;

    if ((int) signalValue == Signal.SIGINT.getValue()) {
      signal = Signal.SIGINT;
    } else if ((int) signalValue == Signal.SIGQUIT.getValue()) {
      signal = Signal.SIGQUIT;
    } else if ((int) signalValue == Signal.SIGPIPE.getValue()) {
      signal = Signal.SIGPIPE;
    } else if ((int) signalValue == Signal.SIGTERM.getValue()) {
      signal = Signal.SIGTERM;
    } else if ((int) signalValue == Signal.SIGXCPU.getValue()) {
      signal = Signal.SIGXCPU;
    }

    if (signal != null) {
      FFmpegKitConfig.ignoreSignal(signal);

      promise.resolve(null);
    } else {
      promise.reject("INVALID_SIGNAL", "Signal value not supported.");
    }
  }

  @ReactMethod
  public void ffmpegSessionExecute(final double sessionId, final Promise promise) {
      Session session = findSession((long)sessionId);
      if (session == null) {
          promise.reject("SESSION_NOT_FOUND", "Session not found.");
      } else {
          if (session.isFFmpeg()) {
              final FFmpegSessionExecutor executor = new FFmpegSessionExecutor(asyncExecutorService, () -> promise.resolve(null));
              FFmpegKitConfig.asyncFFmpegExecute((FFmpegSession)session, executor);
              executor.endIfRejected();
          } else {
              promise.reject("NOT_FFMPEG_SESSION", "A session is found but it does not have the correct type.");
          }
    }
  }

  @ReactMethod
  public void ffprobeSessionExecute(final double sessionId, final Promise promise) {
      Session session = findSession((long)sessionId);
      if (session == null) {
          promise.reject("SESSION_NOT_FOUND", "Session not found.");
      } else {
          if (session.isFFprobe()) {
              final FFprobeSessionExecuteTask ffprobeSessionExecuteTask = new FFprobeSessionExecuteTask((FFprobeSession)session, promise);
              asyncExecutorService.submit(ffprobeSessionExecuteTask);
          } else {
              promise.reject("NOT_FFPROBE_SESSION", "A session is found but it does not have the correct type.");
          }
    }
  }

  @ReactMethod
  public void mediaInformationSessionExecute(final double sessionId, final Double waitTimeout, final Promise promise) {
      Session session = findSession((long)sessionId);
      if (session == null) {
          promise.reject("SESSION_NOT_FOUND", "Session not found.");
      } else {
          if (session.isMediaInformation()) {
              final int timeout;
              if (isValidPositiveNumber(waitTimeout)) {
                  timeout = waitTimeout.intValue();
              } else {
                  timeout = AbstractSession.DEFAULT_TIMEOUT_FOR_ASYNCHRONOUS_MESSAGES_IN_TRANSMIT;
              }
              final MediaInformationSessionExecuteTask mediaInformationSessionExecuteTask = new MediaInformationSessionExecuteTask((MediaInformationSession)session, timeout, promise);
              asyncExecutorService.submit(mediaInformationSessionExecuteTask);
          } else {
              promise.reject("NOT_MEDIA_INFORMATION_SESSION", "A session is found but it does not have the correct type.");
          }
    }
  }

  @ReactMethod
  public void asyncFFmpegSessionExecute(final double sessionId, final Promise promise) {
      Session session = findSession((long)sessionId);
      if (session == null) {
          promise.reject("SESSION_NOT_FOUND", "Session not found.");
      } else {
          if (session.isFFmpeg()) {
              FFmpegKitConfig.asyncFFmpegExecute((FFmpegSession)session);
              promise.resolve(null);
          } else {
              promise.reject("NOT_FFMPEG_SESSION", "A session is found but it does not have the correct type.");
          }
    }
  }

  @ReactMethod
  public void asyncFFprobeSessionExecute(final double sessionId, final Promise promise) {
      Session session = findSession((long)sessionId);
      if (session == null) {
          promise.reject("SESSION_NOT_FOUND", "Session not found.");
      } else {
          if (session.isFFprobe()) {
              FFmpegKitConfig.asyncFFprobeExecute((FFprobeSession)session);
              promise.resolve(null);
          } else {
              promise.reject("NOT_FFPROBE_SESSION", "A session is found but it does not have the correct type.");
          }
    }
  }

  @ReactMethod
  public void asyncMediaInformationSessionExecute(final double sessionId, final Double waitTimeout, final Promise promise) {
      Session session = findSession((long)sessionId);
      if (session == null) {
          promise.reject("SESSION_NOT_FOUND", "Session not found.");
      } else {
          if (session.isMediaInformation()) {
              final int timeout;
              if (isValidPositiveNumber(waitTimeout)) {
                  timeout = waitTimeout.intValue();
              } else {
                  timeout = AbstractSession.DEFAULT_TIMEOUT_FOR_ASYNCHRONOUS_MESSAGES_IN_TRANSMIT;
              }
              FFmpegKitConfig.asyncGetMediaInformationExecute((MediaInformationSession)session, timeout);
              promise.resolve(null);
          } else {
              promise.reject("NOT_MEDIA_INFORMATION_SESSION", "A session is found but it does not have the correct type.");
          }
    }
  }

  @ReactMethod
  public void getLogLevel(final Promise promise) {
    promise.resolve(toInt(FFmpegKitConfig.getLogLevel()));
  }

  @ReactMethod
  public void printLoadConfirmation(final String version, final Promise promise) {
      if (loadedLogged.compareAndSet(false, true)) {
          final String packageName = Packages.getPackageName();
          final String packageNamePart = packageName.isEmpty() ? "" : packageName + "-";
          final String versionPart = version != null && !version.isEmpty() ? version : "unknown";
          Log.i(LIBRARY_NAME, String.format("Loaded ffmpeg-kit-next-react-native-%s%s%s-%s-%s-%s.", packageNamePart, PLATFORM_NAME, AbiDetect.getNativeMinSdk(), AbiDetect.getAbi(), versionPart, FFmpegKitConfig.getBuildDate()));
      }

      promise.resolve(null);
  }

  @ReactMethod
  public void setLogLevel(final double level, final Promise promise) {
    FFmpegKitConfig.setLogLevel(Level.from((int) level));
    promise.resolve(null);
  }

  @ReactMethod
  public void getSessionHistorySize(final Promise promise) {
    promise.resolve(FFmpegKitConfig.getSessionHistorySize());
  }

  @ReactMethod
  public void setSessionHistorySize(final double sessionHistorySize, final Promise promise) {
    FFmpegKitConfig.setSessionHistorySize((int) sessionHistorySize);
    promise.resolve(null);
  }

  @ReactMethod
  public void getSession(final double sessionId, final Promise promise) {
    final Session session = FFmpegKitConfig.getSession((long) sessionId);
    if (session == null) {
      promise.reject("SESSION_NOT_FOUND", "Session not found.");
    } else {
      promise.resolve(toMap(session));
    }
  }

  @ReactMethod
  public void getLastSession(final Promise promise) {
    final Session session = FFmpegKitConfig.getLastSession();
    promise.resolve(toMap(session));
  }

  @ReactMethod
  public void getLastCompletedSession(final Promise promise) {
    final Session session = FFmpegKitConfig.getLastCompletedSession();
    promise.resolve(toMap(session));
  }

  @ReactMethod
  public void getSessions(final Promise promise) {
    promise.resolve(toSessionArray(FFmpegKitConfig.getSessions()));
  }

  @ReactMethod
  public void clearSessions(final Promise promise) {
    FFmpegKitConfig.clearSessions();
    shutdownSessions.clear();
    promise.resolve(null);
  }

  @ReactMethod
  public void deleteSession(final double sessionId, final Promise promise) {
    FFmpegKitConfig.deleteSession((long) sessionId);
    shutdownSessions.remove((long)sessionId);
    promise.resolve(null);
  }

  @ReactMethod
  public void getSessionsByState(final double sessionState, final Promise promise) {
    promise.resolve(toSessionArray(FFmpegKitConfig.getSessionsByState(toSessionState((int) sessionState))));
  }

  @ReactMethod
  public void getLogRedirectionStrategy(final Promise promise) {
    promise.resolve(toInt(FFmpegKitConfig.getLogRedirectionStrategy()));
  }

  @ReactMethod
  public void setLogRedirectionStrategy(final double logRedirectionStrategy, final Promise promise) {
    FFmpegKitConfig.setLogRedirectionStrategy(toLogRedirectionStrategy((int) logRedirectionStrategy));
    promise.resolve(null);
  }

  @ReactMethod
  public void messagesInTransmit(final double sessionId, final Promise promise) {
    promise.resolve(FFmpegKitConfig.messagesInTransmit((long) sessionId));
  }

  @ReactMethod
  public void getPlatform(final Promise promise) {
    promise.resolve(PLATFORM_NAME);
  }

  @ReactMethod
  public void writeToPipe(final String inputPath, final String namedPipePath, final Promise promise) {
    final WriteToPipeTask asyncTask = new WriteToPipeTask(inputPath, namedPipePath, promise);
    asyncExecutorService.submit(asyncTask);
  }

  @ReactMethod
  public void selectDocument(final boolean writable, final String title, final String type, final ReadableArray extraTypes, final Promise promise) {
    final ReactApplicationContext reactContext = getReactApplicationContext();

    final Intent intent;
    if (writable) {
      intent = new Intent(Intent.ACTION_CREATE_DOCUMENT);
      intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_GRANT_WRITE_URI_PERMISSION);
    } else {
      intent = new Intent(Intent.ACTION_GET_CONTENT);
      intent.addCategory(Intent.CATEGORY_OPENABLE);
      intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
    }

    if (type != null) {
      intent.setType(type);
    } else {
      intent.setType("*/*");
    }

    if (title != null) {
      intent.putExtra(Intent.EXTRA_TITLE, title);
    }

    if (extraTypes != null) {
      intent.putExtra(Intent.EXTRA_MIME_TYPES, toArgumentsArray(extraTypes));
    }

    if (reactContext != null) {
      final Activity currentActivity = reactContext.getCurrentActivity();

      if (currentActivity != null) {
        reactContext.addActivityEventListener(new BaseActivityEventListener() {

          @Override
          public void onActivityResult(Activity activity, int requestCode, int resultCode, Intent data) {
            reactContext.removeActivityEventListener(this);

            Log.d(LIBRARY_NAME, String.format("selectDocument using parameters writable: %s, type: %s, title: %s and extra types: %s completed with requestCode: %d, resultCode: %d, data: %s.", writable, type, title, extraTypes == null ? null : Arrays.toString(toArgumentsArray(extraTypes)), requestCode, resultCode, data == null ? null : data.toString()));

            if (requestCode == READABLE_REQUEST_CODE || requestCode == WRITABLE_REQUEST_CODE) {
              if (resultCode == Activity.RESULT_OK) {
                if (data == null) {
                  promise.resolve(null);
                } else {
                  final Uri uri = data.getData();
                  promise.resolve(uri == null ? null : uri.toString());
                }
              } else {
                promise.reject("SELECT_CANCELLED", String.valueOf(resultCode));
              }
            } else {
              super.onActivityResult(activity, requestCode, resultCode, data);
            }
          }
        });

        try {
          currentActivity.startActivityForResult(intent, writable ? WRITABLE_REQUEST_CODE : READABLE_REQUEST_CODE);
        } catch (final Exception e) {
          Log.i(LIBRARY_NAME, String.format("Failed to selectDocument using parameters writable: %s, type: %s, title: %s and extra types: %s!", writable, type, title, extraTypes == null ? null : Arrays.toString(toArgumentsArray(extraTypes))), e);
          promise.reject("SELECT_FAILED", e.getMessage());
        }
      } else {
        Log.w(LIBRARY_NAME, String.format("Cannot selectDocument using parameters writable: %s, type: %s, title: %s and extra types: %s. Current activity is null.", writable, type, title, extraTypes == null ? null : Arrays.toString(toArgumentsArray(extraTypes))));
        promise.reject("INVALID_ACTIVITY", "Activity is null.");
      }
    } else {
      Log.w(LIBRARY_NAME, String.format("Cannot selectDocument using parameters writable: %s, type: %s, title: %s and extra types: %s. React context is null.", writable, type, title, extraTypes == null ? null : Arrays.toString(toArgumentsArray(extraTypes))));
      promise.reject("INVALID_CONTEXT", "Context is null.");
    }
  }

  @ReactMethod
  public void getSafParameter(final String uriString, final String openMode, final Boolean reusable, final Promise promise) {
    final ReactApplicationContext reactContext = getReactApplicationContext();

    final Uri uri = Uri.parse(uriString);
    if (uri == null) {
      Log.w(LIBRARY_NAME, String.format("Cannot getSafParameter using parameters uriString: %s, openMode: %s. Uri string cannot be parsed.", uriString, openMode));
      promise.reject("GET_SAF_PARAMETER_FAILED", "Uri string cannot be parsed.");
    } else {
      final String safParameter;
      if (reusable != null) {
        safParameter = FFmpegKitConfig.getSafParameter(reactContext, uri, openMode, reusable);
      } else {
        safParameter = FFmpegKitConfig.getSafParameter(reactContext, uri, openMode);
      }

      Log.d(LIBRARY_NAME, String.format("getSafParameter using parameters uriString: %s, openMode: %s, reusable: %s completed with saf parameter: %s.", uriString, openMode, reusable, safParameter));

      promise.resolve(safParameter);
    }
  }

  @ReactMethod
  public void unregisterSafProtocolUrl(final String safUrl, final Promise promise) {
    FFmpegKitConfig.unregisterSafProtocolUrl(safUrl);

    Log.d(LIBRARY_NAME, String.format("unregisterSafProtocolUrl using parameter safUrl: %s completed.", safUrl));

    promise.resolve(null);
  }

  @ReactMethod
  public void getSupportedCameraIds(final Promise promise) {
    final ReactApplicationContext reactContext = getReactApplicationContext();

    if (reactContext != null) {
      promise.resolve(toStringArray(FFmpegKitConfig.getSupportedCameraIds(reactContext)));
    } else {
      Log.w(LIBRARY_NAME, "Cannot getSupportedCameraIds. React context is null.");
      promise.reject("INVALID_CONTEXT", "React context is null.");
    }
  }

  // FFmpegKit

  @ReactMethod
  public void cancel(final Promise promise) {
    FFmpegKit.cancel();
    promise.resolve(null);
  }

  @ReactMethod
  public void cancelSession(final double sessionId, final Promise promise) {
    FFmpegKit.cancel((long) sessionId);
    promise.resolve(null);
  }

  @ReactMethod
  public void getFFmpegSessions(final Promise promise) {
    promise.resolve(toSessionArray(FFmpegKit.listSessions()));
  }

  // FFprobeKit

  @ReactMethod
  public void getFFprobeSessions(final Promise promise) {
    promise.resolve(toSessionArray(FFprobeKit.listFFprobeSessions()));
  }

  @ReactMethod
  public void getMediaInformationSessions(final Promise promise) {
    promise.resolve(toSessionArray(FFprobeKit.listMediaInformationSessions()));
  }

  // MediaInformationSession

  @ReactMethod
  public void getMediaInformation(final double sessionId, final Promise promise) {
      final Session session = findSession((long)sessionId);
      if (session == null) {
          promise.reject("SESSION_NOT_FOUND", "Session not found.");
      } else {
          if (session.isMediaInformation()) {
              final MediaInformationSession mediaInformationSession = (MediaInformationSession)session;
              final MediaInformation mediaInformation = mediaInformationSession.getMediaInformation();
              if (mediaInformation != null) {
                  promise.resolve(toMap(mediaInformation));
              } else {
                  promise.resolve(null);
              }
          } else {
              promise.reject("NOT_MEDIA_INFORMATION_SESSION", "A session is found but it does not have the correct type.");
          }
    }
  }

  // Packages

  @ReactMethod
  public void getPackageName(final Promise promise) {
    promise.resolve(Packages.getPackageName());
  }

  @ReactMethod
  public void getExternalLibraries(final Promise promise) {
    promise.resolve(toStringArray(Packages.getExternalLibraries()));
  }

  // FFmpegKitInputBuffer

  @ReactMethod
  public void inputBufferFromByteArray(final String data, final String extension, final Promise promise) {
    if (data == null) {
      promise.reject("INVALID_DATA", "Invalid input buffer data.");
      return;
    }
    final FFmpegKitInputBuffer inputBuffer = FFmpegKitInputBuffer.fromByteArray(Base64.decode(data, Base64.NO_WRAP), extension);
    final String url = inputBuffer.getUrl();
    inputBufferRegistry.put(url, inputBuffer);
    promise.resolve(url);
  }

  @ReactMethod
  public void inputBufferClose(final String url, final Promise promise) {
    if (url == null) {
      promise.reject("INVALID_URL", "Invalid input buffer url.");
      return;
    }
    final FFmpegKitInputBuffer inputBuffer = inputBufferRegistry.remove(url);
    if (inputBuffer != null) {
      inputBuffer.close();
    }
    promise.resolve(null);
  }

  // FFmpegKitOutputBuffer

  @ReactMethod
  public void outputBufferCreate(final String extension, final Double initialCapacity, final Double maxCapacity, final Promise promise) {
    final FFmpegKitOutputBuffer outputBuffer;
    if (initialCapacity != null && maxCapacity != null) {
      outputBuffer = FFmpegKitOutputBuffer.create(extension, initialCapacity.longValue(), maxCapacity.longValue());
    } else {
      outputBuffer = FFmpegKitOutputBuffer.create(extension);
    }
    final String url = outputBuffer.getUrl();
    outputBufferRegistry.put(url, outputBuffer);
    promise.resolve(url);
  }

  @ReactMethod
  public void outputBufferGetSize(final String url, final Promise promise) {
    if (url == null) {
      promise.reject("INVALID_URL", "Invalid output buffer url.");
      return;
    }
    final FFmpegKitOutputBuffer outputBuffer = outputBufferRegistry.get(url);
    if (outputBuffer != null) {
      promise.resolve((double) outputBuffer.getSize());
    } else {
      promise.reject("NOT_FOUND", "Output buffer not found.");
    }
  }

  @ReactMethod
  public void outputBufferToByteArray(final String url, final Promise promise) {
    if (url == null) {
      promise.reject("INVALID_URL", "Invalid output buffer url.");
      return;
    }
    final FFmpegKitOutputBuffer outputBuffer = outputBufferRegistry.get(url);
    if (outputBuffer != null) {
      promise.resolve(Base64.encodeToString(outputBuffer.toByteArray(), Base64.NO_WRAP));
    } else {
      promise.reject("NOT_FOUND", "Output buffer not found.");
    }
  }

  @ReactMethod
  public void outputBufferClose(final String url, final Promise promise) {
    if (url == null) {
      promise.reject("INVALID_URL", "Invalid output buffer url.");
      return;
    }
    final FFmpegKitOutputBuffer outputBuffer = outputBufferRegistry.remove(url);
    if (outputBuffer != null) {
      outputBuffer.close();
    }
    promise.resolve(null);
  }

  // FFmpegKitStreamInput

  @ReactMethod
  public void streamInputCreate(final String extension, final Double capacity, final Promise promise) {
    final FFmpegKitStreamInput streamInput;
    if (capacity != null) {
      streamInput = FFmpegKitStreamInput.create(extension, capacity.longValue());
    } else {
      streamInput = FFmpegKitStreamInput.create(extension);
    }
    final String url = streamInput.getUrl();
    streamInputRegistry.put(url, streamInput);
    promise.resolve(url);
  }

  @ReactMethod
  public void streamInputWrite(final String url, final String data, final Double timeoutMs, final Promise promise) {
    if (url == null || data == null) {
      promise.reject("INVALID_ARGUMENTS", "Invalid stream input arguments.");
      return;
    }
    final FFmpegKitStreamInput streamInput = streamInputRegistry.get(url);
    if (streamInput == null) {
      promise.reject("NOT_FOUND", "Stream input not found.");
      return;
    }
    final byte[] bytes = Base64.decode(data, Base64.NO_WRAP);
    asyncExecutorService.submit(() -> {
      try {
        final int written = (timeoutMs != null) ? streamInput.write(bytes, timeoutMs.intValue()) : streamInput.write(bytes);
        promise.resolve(written);
      } catch (final Exception e) {
        promise.reject("STREAM_INPUT_WRITE_FAILED", e.getMessage());
      }
    });
  }

  @ReactMethod
  public void streamInputCloseInput(final String url, final Promise promise) {
    if (url == null) {
      promise.reject("INVALID_URL", "Invalid stream input url.");
      return;
    }
    final FFmpegKitStreamInput streamInput = streamInputRegistry.get(url);
    if (streamInput != null) {
      streamInput.closeInput();
    }
    promise.resolve(null);
  }

  @ReactMethod
  public void streamInputClose(final String url, final Promise promise) {
    if (url == null) {
      promise.reject("INVALID_URL", "Invalid stream input url.");
      return;
    }
    final FFmpegKitStreamInput streamInput = streamInputRegistry.remove(url);
    if (streamInput != null) {
      streamInput.close();
    }
    promise.resolve(null);
  }

  // FFmpegKitStreamOutput

  @ReactMethod
  public void streamOutputCreate(final String extension, final Double capacity, final Promise promise) {
    final FFmpegKitStreamOutput streamOutput;
    if (capacity != null) {
      streamOutput = FFmpegKitStreamOutput.create(extension, capacity.longValue());
    } else {
      streamOutput = FFmpegKitStreamOutput.create(extension);
    }
    final String url = streamOutput.getUrl();
    streamOutputRegistry.put(url, streamOutput);
    promise.resolve(url);
  }

  @ReactMethod
  public void streamOutputRead(final String url, final double maxBytes, final Double timeoutMs, final Promise promise) {
    if (url == null) {
      promise.reject("INVALID_ARGUMENTS", "Invalid stream output arguments.");
      return;
    }
    final FFmpegKitStreamOutput streamOutput = streamOutputRegistry.get(url);
    if (streamOutput == null) {
      promise.reject("NOT_FOUND", "Stream output not found.");
      return;
    }
    asyncExecutorService.submit(() -> {
      try {
        final byte[] data = (timeoutMs != null) ? streamOutput.read((int) maxBytes, timeoutMs.intValue()) : streamOutput.read((int) maxBytes);
        promise.resolve((data != null) ? Base64.encodeToString(data, Base64.NO_WRAP) : null);
      } catch (final Exception e) {
        promise.reject("STREAM_OUTPUT_READ_FAILED", e.getMessage());
      }
    });
  }

  @ReactMethod
  public void streamOutputClose(final String url, final Promise promise) {
    if (url == null) {
      promise.reject("INVALID_URL", "Invalid stream output url.");
      return;
    }
    final FFmpegKitStreamOutput streamOutput = streamOutputRegistry.remove(url);
    if (streamOutput != null) {
      streamOutput.close();
    }
    promise.resolve(null);
  }

  @ReactMethod
  public void uninit(final Promise promise) {
      shutdownSessions.clear();
      this.asyncExecutorService.shutdown();
      promise.resolve(null);
  }

  protected void enableLogs() {
    logsEnabled.compareAndSet(false, true);
  }

  protected void disableLogs() {
    logsEnabled.compareAndSet(true, false);
  }

  protected void enableStatistics() {
    statisticsEnabled.compareAndSet(false, true);
  }

  protected void disableStatistics() {
    statisticsEnabled.compareAndSet(true, false);
  }

  protected static int toInt(final Level level) {
    return (level == null) ? Level.AV_LOG_TRACE.getValue() : level.getValue();
  }

  protected static WritableMap toMap(final Session session) {
    if (session == null) {
      return null;
    }

    final WritableMap sessionMap = Arguments.createMap();

    sessionMap.putDouble(KEY_SESSION_ID, session.getSessionId());
    sessionMap.putDouble(KEY_SESSION_CREATE_TIME, toLong(session.getCreateTime()));
    sessionMap.putDouble(KEY_SESSION_START_TIME, toLong(session.getStartTime()));
    sessionMap.putString(KEY_SESSION_COMMAND, session.getCommand());

    if (session.isFFmpeg()) {
      sessionMap.putDouble(KEY_SESSION_TYPE, SESSION_TYPE_FFMPEG);
    } else if (session.isFFprobe()) {
      sessionMap.putDouble(KEY_SESSION_TYPE, SESSION_TYPE_FFPROBE);
    } else if (session.isMediaInformation()) {
      final MediaInformationSession mediaInformationSession = (MediaInformationSession) session;
      final MediaInformation mediaInformation = mediaInformationSession.getMediaInformation();
      if (mediaInformation != null) {
        sessionMap.putMap(KEY_SESSION_MEDIA_INFORMATION, toMap(mediaInformation));
      }
      sessionMap.putDouble(KEY_SESSION_TYPE, SESSION_TYPE_MEDIA_INFORMATION);
    }

    return sessionMap;
  }

  protected static long toLong(final Date date) {
    if (date != null) {
      return date.getTime();
    } else {
      return 0;
    }
  }

  protected static int toInt(final LogRedirectionStrategy logRedirectionStrategy) {
    switch (logRedirectionStrategy) {
      case ALWAYS_PRINT_LOGS:
        return 0;
      case PRINT_LOGS_WHEN_NO_CALLBACKS_DEFINED:
        return 1;
      case PRINT_LOGS_WHEN_GLOBAL_CALLBACK_NOT_DEFINED:
        return 2;
      case PRINT_LOGS_WHEN_SESSION_CALLBACK_NOT_DEFINED:
        return 3;
      case NEVER_PRINT_LOGS:
      default:
        return 4;
    }
  }

  protected static LogRedirectionStrategy toLogRedirectionStrategy(final int value) {
    switch (value) {
      case 0:
        return LogRedirectionStrategy.ALWAYS_PRINT_LOGS;
      case 1:
        return LogRedirectionStrategy.PRINT_LOGS_WHEN_NO_CALLBACKS_DEFINED;
      case 2:
        return LogRedirectionStrategy.PRINT_LOGS_WHEN_GLOBAL_CALLBACK_NOT_DEFINED;
      case 3:
        return LogRedirectionStrategy.PRINT_LOGS_WHEN_SESSION_CALLBACK_NOT_DEFINED;
      case 4:
      default:
        return LogRedirectionStrategy.NEVER_PRINT_LOGS;
    }
  }

  protected static SessionState toSessionState(final int value) {
    switch (value) {
      case 0:
        return SessionState.CREATED;
      case 1:
        return SessionState.RUNNING;
      case 2:
        return SessionState.FAILED;
      case 3:
      default:
        return SessionState.COMPLETED;
    }
  }

  protected static WritableArray toStringArray(final List<String> list) {
    final WritableArray array = Arguments.createArray();

    if (list != null) {
      for (String item : list) {
        array.pushString(item);
      }
    }

    return array;
  }

  protected static Map<String, String> toMap(final ReadableMap readableMap) {
    final Map<String, String> map = new HashMap<>();

    if (readableMap != null) {
      final ReadableMapKeySetIterator iterator = readableMap.keySetIterator();
      while (iterator.hasNextKey()) {
        final String key = iterator.nextKey();
        final ReadableType type = readableMap.getType(key);

        if (type == ReadableType.String) {
          map.put(key, readableMap.getString(key));
        }
      }
    }

    return map;
  }

  protected static WritableMap toMap(final com.arthenica.ffmpegkit.Log log) {
    final WritableMap logMap = Arguments.createMap();

    logMap.putDouble(KEY_LOG_SESSION_ID, log.getSessionId());
    logMap.putDouble(KEY_LOG_LEVEL, toInt(log.getLevel()));
    logMap.putString(KEY_LOG_MESSAGE, log.getMessage());

    return logMap;
  }

  protected static WritableMap toMap(final Statistics statistics) {
    final WritableMap statisticsMap = Arguments.createMap();

    if (statistics != null) {
      statisticsMap.putDouble(KEY_STATISTICS_SESSION_ID, statistics.getSessionId());
      statisticsMap.putDouble(KEY_STATISTICS_VIDEO_FRAME_NUMBER, statistics.getVideoFrameNumber());
      statisticsMap.putDouble(KEY_STATISTICS_VIDEO_FPS, statistics.getVideoFps());
      statisticsMap.putDouble(KEY_STATISTICS_VIDEO_QUALITY, statistics.getVideoQuality());
      statisticsMap.putDouble(KEY_STATISTICS_SIZE, statistics.getSize());
      statisticsMap.putDouble(KEY_STATISTICS_TIME, statistics.getTime());
      statisticsMap.putDouble(KEY_STATISTICS_BITRATE, statistics.getBitrate());
      statisticsMap.putDouble(KEY_STATISTICS_SPEED, statistics.getSpeed());
    }

    return statisticsMap;
  }

  protected static WritableMap toMap(final MediaInformation mediaInformation) {
    if (mediaInformation != null) {
      WritableMap map = Arguments.createMap();

      JSONObject allProperties = mediaInformation.getAllProperties();
      if (allProperties != null) {
        map = toMap(allProperties);
      }

      return map;
    } else {
      return null;
    }
  }

  protected static WritableMap toMap(final JSONObject jsonObject) {
    final WritableMap map = Arguments.createMap();

    if (jsonObject != null) {
      Iterator<String> keys = jsonObject.keys();
      while (keys.hasNext()) {
        String key = keys.next();
        Object value = jsonObject.opt(key);
        if (value != null) {
          if (value instanceof JSONArray) {
            map.putArray(key, toList((JSONArray) value));
          } else if (value instanceof JSONObject) {
            map.putMap(key, toMap((JSONObject) value));
          } else if (value instanceof String) {
            map.putString(key, (String) value);
          } else if (value instanceof Number) {
            if (value instanceof Integer) {
              map.putInt(key, (Integer) value);
            } else {
              map.putDouble(key, ((Number) value).doubleValue());
            }
          } else if (value instanceof Boolean) {
            map.putBoolean(key, (Boolean) value);
          } else {
            Log.i(LIBRARY_NAME, String.format("Cannot map json key %s using value %s:%s", key, value.toString(), value.getClass().toString()));
          }
        }
      }
    }

    return map;
  }

  protected static WritableArray toList(final JSONArray array) {
    final WritableArray list = Arguments.createArray();

    for (int i = 0; i < array.length(); i++) {
      Object value = array.opt(i);
      if (value != null) {
        if (value instanceof JSONArray) {
          list.pushArray(toList((JSONArray) value));
        } else if (value instanceof JSONObject) {
          list.pushMap(toMap((JSONObject) value));
        } else if (value instanceof String) {
          list.pushString((String) value);
        } else if (value instanceof Number) {
          if (value instanceof Integer) {
            list.pushInt((Integer) value);
          } else {
            list.pushDouble(((Number) value).doubleValue());
          }
        } else if (value instanceof Boolean) {
          list.pushBoolean((Boolean) value);
        } else {
          Log.i(LIBRARY_NAME, String.format("Cannot map json value %s:%s", value.toString(), value.getClass().toString()));
        }
      }
    }

    return list;
  }

  protected static String[] toArgumentsArray(final ReadableArray readableArray) {
    final List<String> arguments = new ArrayList<>();
    for (int i = 0; i < readableArray.size(); i++) {
      final ReadableType type = readableArray.getType(i);

      if (type == ReadableType.String) {
        arguments.add(readableArray.getString(i));
      }
    }

    return arguments.toArray(new String[0]);
  }

  protected static WritableArray toSessionArray(final List<? extends Session> sessionList) {
    final WritableArray sessionArray = Arguments.createArray();

    for (int i = 0; i < sessionList.size(); i++) {
      sessionArray.pushMap(toMap(sessionList.get(i)));
    }

    return sessionArray;
  }

  protected static WritableArray toLogArray(final List<com.arthenica.ffmpegkit.Log> logList) {
    final WritableArray logArray = Arguments.createArray();

    for (int i = 0; i < logList.size(); i++) {
      logArray.pushMap(toMap(logList.get(i)));
    }

    return logArray;
  }

  protected static WritableArray toStatisticsArray(final List<com.arthenica.ffmpegkit.Statistics> statisticsList) {
    final WritableArray statisticsArray = Arguments.createArray();

    for (int i = 0; i < statisticsList.size(); i++) {
      statisticsArray.pushMap(toMap(statisticsList.get(i)));
    }

    return statisticsArray;
  }

  protected static boolean isValidPositiveNumber(final Double value) {
    return (value != null) && (value.intValue() >= 0);
  }

  protected void emitLogIfEnabled(final com.arthenica.ffmpegkit.Log log) {
    if (logsEnabled.get()) {
      emitLog(log);
    }
  }

  protected void emitStatisticsIfEnabled(final Statistics statistics) {
    if (statisticsEnabled.get()) {
      emitStatistics(statistics);
    }
  }

  protected void emitLog(final com.arthenica.ffmpegkit.Log log) {
    final DeviceEventManagerModule.RCTDeviceEventEmitter jsModule = getReactApplicationContext().getJSModule(DeviceEventManagerModule.RCTDeviceEventEmitter.class);
    jsModule.emit(EVENT_LOG_CALLBACK_EVENT, toMap(log));
  }

  protected void emitStatistics(final Statistics statistics) {
    final DeviceEventManagerModule.RCTDeviceEventEmitter jsModule = getReactApplicationContext().getJSModule(DeviceEventManagerModule.RCTDeviceEventEmitter.class);
    jsModule.emit(EVENT_STATISTICS_CALLBACK_EVENT, toMap(statistics));
  }

  protected void emitSession(final Session session) {
    if (FFmpegSessionExecutor.isRunning()) {
      return;
    }
    final DeviceEventManagerModule.RCTDeviceEventEmitter jsModule = getReactApplicationContext().getJSModule(DeviceEventManagerModule.RCTDeviceEventEmitter.class);
    jsModule.emit(EVENT_COMPLETE_CALLBACK_EVENT, toMap(session));
  }

  protected void emitSessionDeleted(final long sessionId) {
    final DeviceEventManagerModule.RCTDeviceEventEmitter jsModule = getReactApplicationContext().getJSModule(DeviceEventManagerModule.RCTDeviceEventEmitter.class);
    final WritableMap sessionDeletedEvent = Arguments.createMap();
    sessionDeletedEvent.putDouble(KEY_SESSION_ID, (double) sessionId);
    jsModule.emit(EVENT_SESSION_DELETED_CALLBACK_EVENT, sessionDeletedEvent);
  }

  @Nullable
  private Object registerSessionDeleteListener() {
    try {
      final Class<?> sessionDeleteListenerClass = Class.forName("com.arthenica.ffmpegkit.SessionDeleteListener");
      final Object listener = Proxy.newProxyInstance(
          sessionDeleteListenerClass.getClassLoader(),
          new Class<?>[]{sessionDeleteListenerClass},
          new InvocationHandler() {
            @Override
            public Object invoke(final Object proxy, final Method method, final Object[] args) {
              if (method.getDeclaringClass() == Object.class) {
                switch (method.getName()) {
                  case "equals":
                    return proxy == args[0];
                  case "hashCode":
                    return System.identityHashCode(proxy);
                  case "toString":
                    return "FFmpegKitReactNativeSessionDeleteListener";
                  default:
                    return null;
                }
              }

              if ("sessionDeleted".equals(method.getName()) && args != null && args.length == 1 && args[0] instanceof Number) {
                emitSessionDeleted(((Number) args[0]).longValue());
              }

              return null;
            }
          });

      FFmpegKitConfig.class.getMethod("addSessionDeleteListener", sessionDeleteListenerClass).invoke(null, listener);
      return listener;
    } catch (final ClassNotFoundException | NoSuchMethodException ignored) {
      return null;
    } catch (final Exception exception) {
      Log.w(LIBRARY_NAME, "Failed to register session delete listener.", exception);
      return null;
    }
  }

  private void unregisterSessionDeleteListener() {
    if (sessionDeleteListener == null) {
      return;
    }

    try {
      final Class<?> sessionDeleteListenerClass = Class.forName("com.arthenica.ffmpegkit.SessionDeleteListener");
      FFmpegKitConfig.class.getMethod("removeSessionDeleteListener", sessionDeleteListenerClass).invoke(null, sessionDeleteListener);
    } catch (final ClassNotFoundException | NoSuchMethodException ignored) {
      // The native listener API is optional for compatibility with older native binaries.
    } catch (final Exception exception) {
      Log.w(LIBRARY_NAME, "Failed to unregister session delete listener.", exception);
    }
  }

}
