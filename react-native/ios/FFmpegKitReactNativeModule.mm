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

#import "FFmpegKitReactNativeModule.h"
#import <React/RCTLog.h>
#include <cmath>
#include <climits>
#import <React/RCTBridge.h>
#import <React/RCTEventDispatcher.h>

#import <ffmpegkit/FFmpegKit.h>
#import <ffmpegkit/FFprobeKit.h>
#import <ffmpegkit/ArchDetect.h>
#import <ffmpegkit/MediaInformation.h>
#import <ffmpegkit/Packages.h>
#import <ffmpegkit/FFmpegKitInputBuffer.h>
#import <ffmpegkit/FFmpegKitOutputBuffer.h>
#import <ffmpegkit/FFmpegKitStreamInput.h>
#import <ffmpegkit/FFmpegKitStreamOutput.h>

static NSString *const PLATFORM_NAME = @"ios";

// LOG CLASS
static NSString *const KEY_LOG_SESSION_ID = @"sessionId";
static NSString *const KEY_LOG_LEVEL = @"level";
static NSString *const KEY_LOG_MESSAGE = @"message";

// STATISTICS CLASS
static NSString *const KEY_STATISTICS_SESSION_ID = @"sessionId";
static NSString *const KEY_STATISTICS_VIDEO_FRAME_NUMBER = @"videoFrameNumber";
static NSString *const KEY_STATISTICS_VIDEO_FPS = @"videoFps";
static NSString *const KEY_STATISTICS_VIDEO_QUALITY = @"videoQuality";
static NSString *const KEY_STATISTICS_SIZE = @"size";
static NSString *const KEY_STATISTICS_TIME = @"time";
static NSString *const KEY_STATISTICS_BITRATE = @"bitrate";
static NSString *const KEY_STATISTICS_SPEED = @"speed";

// SESSION CLASS
static NSString *const KEY_SESSION_ID = @"sessionId";
static NSString *const KEY_SESSION_CREATE_TIME = @"createTime";
static NSString *const KEY_SESSION_START_TIME = @"startTime";
static NSString *const KEY_SESSION_COMMAND = @"command";
static NSString *const KEY_SESSION_TYPE = @"type";
static NSString *const KEY_SESSION_MEDIA_INFORMATION = @"mediaInformation";

// SESSION TYPE
static int const SESSION_TYPE_FFMPEG = 1;
static int const SESSION_TYPE_FFPROBE = 2;
static int const SESSION_TYPE_MEDIA_INFORMATION = 3;

// EVENTS
static NSString *const EVENT_LOG_CALLBACK_EVENT = @"FFmpegKitLogCallbackEvent";
static NSString *const EVENT_STATISTICS_CALLBACK_EVENT = @"FFmpegKitStatisticsCallbackEvent";
static NSString *const EVENT_COMPLETE_CALLBACK_EVENT = @"FFmpegKitCompleteCallbackEvent";
static NSString *const EVENT_SESSION_DELETED_CALLBACK_EVENT = @"FFmpegKitSessionDeletedCallbackEvent";

extern int const AbstractSessionDefaultTimeoutForAsynchronousMessagesInTransmit;

// Set on the queue of an execution that the application waits for. The library calls the completion callbacks on that
// queue, but the application must not get a completion event for such an execution.
static char ExecuteQueueKey;

@implementation FFmpegKitReactNativeModule {
  BOOL logsEnabled;
  BOOL statisticsEnabled;
  dispatch_queue_t asyncDispatchQueue;
  NSMutableDictionary<NSNumber *, id<Session>> *shutdownSessions;
  BOOL retainShutdownSessions;

  // FFKIT PROTOCOL REGISTRIES (keyed by generated protocol url)
  NSMutableDictionary* inputBufferRegistry;
  NSMutableDictionary* outputBufferRegistry;
  NSMutableDictionary* streamInputRegistry;
  NSMutableDictionary* streamOutputRegistry;
}

RCT_EXPORT_MODULE(FFmpegKitReactNativeModule);

- (instancetype)init {
    self = [super init];
    if (self) {
        logsEnabled = false;
        statisticsEnabled = false;
        asyncDispatchQueue = dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0);

        shutdownSessions = [[NSMutableDictionary alloc] init];
        inputBufferRegistry = [[NSMutableDictionary alloc] init];
        outputBufferRegistry = [[NSMutableDictionary alloc] init];
        streamInputRegistry = [[NSMutableDictionary alloc] init];
        streamOutputRegistry = [[NSMutableDictionary alloc] init];

        [self registerSessionDeleteListener];
    }

    return self;
}

- (void)invalidate {
    @synchronized(shutdownSessions) {
        [shutdownSessions removeAllObjects];
    }
    [self unregisterSessionDeleteListener];
    [super invalidate];
}

- (void)dealloc {
    [self unregisterSessionDeleteListener];
}

- (NSArray<NSString*>*)supportedEvents {
    NSMutableArray *array = [NSMutableArray array];

    [array addObject:EVENT_LOG_CALLBACK_EVENT];
    [array addObject:EVENT_STATISTICS_CALLBACK_EVENT];
    [array addObject:EVENT_COMPLETE_CALLBACK_EVENT];
    [array addObject:EVENT_SESSION_DELETED_CALLBACK_EVENT];

    return array;
}

// A mutex protects this registry across TurboModule calls; never hold it while executing or waiting.
- (AbstractSession *)findSession:(long)sessionId {
    AbstractSession *session = (AbstractSession *)[FFmpegKitConfig getSession:sessionId];
    if (session != nil)
        return session;
    @synchronized(shutdownSessions) {
        return (AbstractSession *)shutdownSessions[@(sessionId)];
    }
}

- (void)retainSessionForShutdown:(id<Session>)session {
    @synchronized(shutdownSessions) {
        if (retainShutdownSessions || [FFmpegKitConfig isShutdown]) {
            shutdownSessions[@([session getSessionId])] = session;
        }
    }
}

RCT_EXPORT_METHOD(shutdown : (double)waitTimeout resolve : (RCTPromiseResolveBlock)resolve reject : (RCTPromiseRejectBlock)reject) {
    if (!std::isfinite(waitTimeout) || waitTimeout != std::trunc(waitTimeout) || waitTimeout < INT_MIN || waitTimeout > INT_MAX) {
        reject(@"INVALID_ARGUMENTS", @"waitTimeout must be a signed 32-bit integer in milliseconds.", nil);
        return;
    }
    @synchronized(shutdownSessions) {
        retainShutdownSessions = YES;
    }
    NSArray *sessions = [FFmpegKitConfig getSessions];
    @synchronized(shutdownSessions) {
        for (id<Session> session in sessions)
            shutdownSessions[@([session getSessionId])] = session;
    }
    dispatch_async(asyncDispatchQueue, ^{
      @try {
          resolve(@([FFmpegKitConfig shutdownWithTimeout:(int)waitTimeout]));
      } @catch (NSException *exception) {
          reject(@"SHUTDOWN_FAILED", [exception reason], nil);
      }
    });
}

RCT_EXPORT_METHOD(isShutdown : (RCTPromiseResolveBlock)resolve reject : (RCTPromiseRejectBlock)reject) { resolve(@([FFmpegKitConfig isShutdown])); }

// AbstractSession

RCT_EXPORT_METHOD(abstractSessionGetEndTime:(double)sessionId resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    AbstractSession *session = [self findSession:(long)sessionId];
    if (session == nil) {
      reject(@"SESSION_NOT_FOUND", @"Session not found.", nil);
    } else {
      NSDate* endTime = [session getEndTime];
      if (endTime == nil) {
        resolve(nil);
      } else {
        resolve([NSNumber numberWithDouble:[endTime timeIntervalSince1970]*1000]);
      }
    }
}

RCT_EXPORT_METHOD(abstractSessionGetDuration:(double)sessionId resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    AbstractSession *session = [self findSession:(long)sessionId];
    if (session == nil) {
      reject(@"SESSION_NOT_FOUND", @"Session not found.", nil);
    } else {
      resolve([NSNumber numberWithLong:[session getDuration]]);
    }
}

RCT_EXPORT_METHOD(abstractSessionGetAllLogs:(double)sessionId waitTimeout:(NSNumber*)waitTimeout resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    AbstractSession *session = [self findSession:(long)sessionId];
    if (session == nil) {
      reject(@"SESSION_NOT_FOUND", @"Session not found.", nil);
    } else {
      int timeout;
      if (waitTimeout != nil && [FFmpegKitReactNativeModule isValidPositiveNumber:[waitTimeout intValue]]) {
        timeout = [waitTimeout intValue];
      } else {
        timeout = AbstractSessionDefaultTimeoutForAsynchronousMessagesInTransmit;
      }
      NSArray* allLogs = [session getAllLogsWithTimeout:timeout];
      resolve([FFmpegKitReactNativeModule toLogArray:allLogs]);
    }
}

RCT_EXPORT_METHOD(abstractSessionGetLogs:(double)sessionId resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    AbstractSession *session = [self findSession:(long)sessionId];
    if (session == nil) {
      reject(@"SESSION_NOT_FOUND", @"Session not found.", nil);
    } else {
      NSArray* logs = [session getLogs];
      resolve([FFmpegKitReactNativeModule toLogArray:logs]);
    }
}

RCT_EXPORT_METHOD(abstractSessionGetAllLogsAsString:(double)sessionId waitTimeout:(NSNumber*)waitTimeout resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    AbstractSession *session = [self findSession:(long)sessionId];
    if (session == nil) {
      reject(@"SESSION_NOT_FOUND", @"Session not found.", nil);
    } else {
      int timeout;
      if (waitTimeout != nil && [FFmpegKitReactNativeModule isValidPositiveNumber:[waitTimeout intValue]]) {
        timeout = [waitTimeout intValue];
      } else {
        timeout = AbstractSessionDefaultTimeoutForAsynchronousMessagesInTransmit;
      }
      NSString* allLogsAsString = [session getAllLogsAsStringWithTimeout:timeout];
      resolve(allLogsAsString);
    }
}

RCT_EXPORT_METHOD(abstractSessionGetState:(double)sessionId resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    AbstractSession *session = [self findSession:(long)sessionId];
    if (session == nil) {
      reject(@"SESSION_NOT_FOUND", @"Session not found.", nil);
    } else {
      resolve([FFmpegKitReactNativeModule sessionStateToNumber:[session getState]]);
    }
}

RCT_EXPORT_METHOD(abstractSessionGetReturnCode:(double)sessionId resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    AbstractSession *session = [self findSession:(long)sessionId];
    if (session == nil) {
      reject(@"SESSION_NOT_FOUND", @"Session not found.", nil);
    } else {
      ReturnCode* returnCode = [session getReturnCode];
      if (returnCode == nil) {
        resolve(nil);
      } else {
        resolve([NSNumber numberWithInt:[returnCode getValue]]);
      }
    }
}

RCT_EXPORT_METHOD(abstractSessionGetFailStackTrace:(double)sessionId resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    AbstractSession *session = [self findSession:(long)sessionId];
    if (session == nil) {
      reject(@"SESSION_NOT_FOUND", @"Session not found.", nil);
    } else {
      resolve([session getFailStackTrace]);
    }
}

RCT_EXPORT_METHOD(thereAreAsynchronousMessagesInTransmit:(double)sessionId resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    AbstractSession *session = [self findSession:(long)sessionId];
    if (session == nil) {
      reject(@"SESSION_NOT_FOUND", @"Session not found.", nil);
    } else {
      resolve([NSNumber numberWithBool:[session thereAreAsynchronousMessagesInTransmit]]);
    }
}

// ArchDetect

RCT_EXPORT_METHOD(getArch:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    resolve([ArchDetect getArch]);
}

// FFmpegSession

RCT_EXPORT_METHOD(ffmpegSession:(NSArray*)arguments resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    __weak FFmpegKitReactNativeModule *weakSelf = self;
    FFmpegSession *session = [FFmpegSession create:arguments
        withCompleteCallback:^(FFmpegSession *completedSession) {
          [weakSelf emitSession:completedSession];
        }
        withLogCallback:^(Log *log) {
          [weakSelf emitLog:log];
        }
        withStatisticsCallback:^(Statistics *statistics) {
          [weakSelf emitStatistics:statistics];
        }
        withLogRedirectionStrategy:LogRedirectionStrategyNeverPrintLogs];
    [self retainSessionForShutdown:session];
    resolve([FFmpegKitReactNativeModule toSessionDictionary:session]);
}

RCT_EXPORT_METHOD(ffmpegSessionGetAllStatistics:(double)sessionId waitTimeout:(NSNumber*)waitTimeout resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    AbstractSession *session = [self findSession:(long)sessionId];
    if (session == nil) {
      reject(@"SESSION_NOT_FOUND", @"Session not found.", nil);
    } else {
        if ([session isFFmpeg]) {
            int timeout;
            if (waitTimeout != nil && [FFmpegKitReactNativeModule isValidPositiveNumber:[waitTimeout intValue]]) {
              timeout = [waitTimeout intValue];
            } else {
              timeout = AbstractSessionDefaultTimeoutForAsynchronousMessagesInTransmit;
            }
            NSArray* allStatistics = [(FFmpegSession*)session getAllStatisticsWithTimeout:timeout];
            resolve([FFmpegKitReactNativeModule toStatisticsArray:allStatistics]);
        } else {
            reject(@"NOT_FFMPEG_SESSION", @"A session is found but it does not have the correct type.", nil);
        }
    }
}

RCT_EXPORT_METHOD(ffmpegSessionGetStatistics:(double)sessionId resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    AbstractSession *session = [self findSession:(long)sessionId];
    if (session == nil) {
      reject(@"SESSION_NOT_FOUND", @"Session not found.", nil);
    } else {
        if ([session isFFmpeg]) {
            NSArray* statistics = [(FFmpegSession*)session getStatistics];
            resolve([FFmpegKitReactNativeModule toStatisticsArray:statistics]);
        } else {
            reject(@"NOT_FFMPEG_SESSION", @"A session is found but it does not have the correct type.", nil);
        }
    }
}

// FFprobeSession

RCT_EXPORT_METHOD(ffprobeSession:(NSArray*)arguments resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    __weak FFmpegKitReactNativeModule *weakSelf = self;
    FFprobeSession *session = [FFprobeSession create:arguments
        withCompleteCallback:^(FFprobeSession *completedSession) {
          [weakSelf emitSession:completedSession];
        }
        withLogCallback:^(Log *log) {
          [weakSelf emitLog:log];
        }
        withLogRedirectionStrategy:LogRedirectionStrategyNeverPrintLogs];
    [self retainSessionForShutdown:session];
    resolve([FFmpegKitReactNativeModule toSessionDictionary:session]);
}

// MediaInformationSession

RCT_EXPORT_METHOD(mediaInformationSession:(NSArray*)arguments resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    __weak FFmpegKitReactNativeModule *weakSelf = self;
    MediaInformationSession *session = [MediaInformationSession create:arguments
        withCompleteCallback:^(MediaInformationSession *completedSession) {
          [weakSelf emitSession:completedSession];
        }
        withLogCallback:^(Log *log) {
          [weakSelf emitLog:log];
        }];
    [self retainSessionForShutdown:session];
    resolve([FFmpegKitReactNativeModule toSessionDictionary:session]);
}

// MediaInformationJsonParser

RCT_EXPORT_METHOD(mediaInformationJsonParserFrom:(NSString*)ffprobeJsonOutput resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    @try {
        MediaInformation* mediaInformation = [MediaInformationJsonParser fromWithError:ffprobeJsonOutput];
        resolve([FFmpegKitReactNativeModule toMediaInformationDictionary:mediaInformation]);
    } @catch (NSException *exception) {
        NSLog(@"Parsing MediaInformation failed: %@.\n", [NSString stringWithFormat:@"%@\n%@", [exception userInfo], [exception callStackSymbols]]);
        resolve(nil);
    }
}

RCT_EXPORT_METHOD(mediaInformationJsonParserFromWithError:(NSString*)ffprobeJsonOutput resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    @try {
        MediaInformation* mediaInformation = [MediaInformationJsonParser fromWithError:ffprobeJsonOutput];
        resolve([FFmpegKitReactNativeModule toMediaInformationDictionary:mediaInformation]);
    } @catch (NSException *exception) {
        NSLog(@"Parsing MediaInformation failed: %@.\n", [NSString stringWithFormat:@"%@\n%@", [exception userInfo], [exception callStackSymbols]]);
        reject(@"PARSE_FAILED", @"Parsing MediaInformation failed with JSON error.", nil);
    }
}

// FFmpegKitConfig

RCT_EXPORT_METHOD(enableRedirection:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    [self enableLogs];
    [self enableStatistics];
    [FFmpegKitConfig enableRedirection];

    resolve(nil);
}

RCT_EXPORT_METHOD(disableRedirection:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    [FFmpegKitConfig disableRedirection];

    resolve(nil);
}

RCT_EXPORT_METHOD(enableLogs:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    [self enableLogs];

    resolve(nil);
}

RCT_EXPORT_METHOD(disableLogs:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    [self disableLogs];

    resolve(nil);
}

RCT_EXPORT_METHOD(enableStatistics:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    [self enableStatistics];

    resolve(nil);
}

RCT_EXPORT_METHOD(disableStatistics:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    [self disableStatistics];

    resolve(nil);
}

RCT_EXPORT_METHOD(setFontconfigConfigurationPath:(NSString*)path resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    [FFmpegKitConfig setFontconfigConfigurationPath:path];

    resolve(nil);
}

RCT_EXPORT_METHOD(setFontDirectory:(NSString*)fontDirectoryPath fontNameMap:(NSDictionary*)fontNameMap resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    [FFmpegKitConfig setFontDirectory:fontDirectoryPath with:fontNameMap];

    resolve(nil);
}

RCT_EXPORT_METHOD(setFontDirectoryList:(NSArray*)fontDirectoryList fontNameMap:(NSDictionary*)fontNameMap resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    [FFmpegKitConfig setFontDirectoryList:fontDirectoryList with:fontNameMap];

    resolve(nil);
}

RCT_EXPORT_METHOD(registerNewFFmpegPipe:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    resolve([FFmpegKitConfig registerNewFFmpegPipe]);
#pragma clang diagnostic pop
}

RCT_EXPORT_METHOD(closeFFmpegPipe:(NSString*)ffmpegPipePath resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    [FFmpegKitConfig closeFFmpegPipe:ffmpegPipePath];
#pragma clang diagnostic pop

    resolve(nil);
}

RCT_EXPORT_METHOD(getFFmpegVersion:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    resolve([FFmpegKitConfig getFFmpegVersion]);
}

RCT_EXPORT_METHOD(isLTSBuild:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    resolve([NSNumber numberWithInt:[FFmpegKitConfig isLTSBuild]]);
#pragma clang diagnostic pop
}

RCT_EXPORT_METHOD(getBuildDate:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    resolve([FFmpegKitConfig getBuildDate]);
}

RCT_EXPORT_METHOD(setEnvironmentVariable:(NSString*)variableName variableValue:(NSString*)variableValue resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    [FFmpegKitConfig setEnvironmentVariable:variableName value:variableValue];

    resolve(nil);
}

RCT_EXPORT_METHOD(ignoreSignal:(double)signalValue resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    if ((signalValue == SignalInt) || (signalValue == SignalQuit) || (signalValue == SignalPipe) || (signalValue == SignalTerm) || (signalValue == SignalXcpu)) {
        resolve(nil);
    } else {
        reject(@"INVALID_SIGNAL", @"Signal value not supported.", nil);
    }
}

// Returns a queue for one execution that the application waits for. The library submits the session on it, so a cancel
// reaches the session while it still waits, and a block added after that runs when the execution has ended.
- (dispatch_queue_t)createExecuteQueue {
    dispatch_queue_t queue = dispatch_queue_create("com.arthenica.ffmpegkit.reactnative.execute", DISPATCH_QUEUE_SERIAL);
    dispatch_set_target_queue(queue, asyncDispatchQueue);
    dispatch_queue_set_specific(queue, &ExecuteQueueKey, &ExecuteQueueKey, NULL);
    return queue;
}

RCT_EXPORT_METHOD(ffmpegSessionExecute:(double)sessionId resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    AbstractSession *session = [self findSession:(long)sessionId];
    if (session == nil) {
      reject(@"SESSION_NOT_FOUND", @"Session not found.", nil);
    } else {
        if ([session isFFmpeg]) {
            dispatch_queue_t queue = [self createExecuteQueue];
            [FFmpegKitConfig asyncFFmpegExecute:(FFmpegSession*)session onDispatchQueue:queue];
            dispatch_async(queue, ^{
                resolve(nil);
            });
        } else {
            reject(@"NOT_FFMPEG_SESSION", @"A session is found but it does not have the correct type.", nil);
        }
    }
}

RCT_EXPORT_METHOD(ffprobeSessionExecute:(double)sessionId resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    AbstractSession *session = [self findSession:(long)sessionId];
    if (session == nil) {
      reject(@"SESSION_NOT_FOUND", @"Session not found.", nil);
    } else {
        if ([session isFFprobe]) {
            dispatch_async(asyncDispatchQueue, ^{
                [FFmpegKitConfig ffprobeExecute:(FFprobeSession*)session];
                resolve(nil);
            });
        } else {
            reject(@"NOT_FFPROBE_SESSION", @"A session is found but it does not have the correct type.", nil);
        }
    }
}

RCT_EXPORT_METHOD(mediaInformationSessionExecute:(double)sessionId waitTimeout:(NSNumber*)waitTimeout resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    AbstractSession *session = [self findSession:(long)sessionId];
    if (session == nil) {
      reject(@"SESSION_NOT_FOUND", @"Session not found.", nil);
    } else {
        if ([session isMediaInformation]) {
            int timeout;
            if (waitTimeout != nil && [FFmpegKitReactNativeModule isValidPositiveNumber:[waitTimeout intValue]]) {
              timeout = [waitTimeout intValue];
            } else {
              timeout = AbstractSessionDefaultTimeoutForAsynchronousMessagesInTransmit;
            }
            dispatch_async(asyncDispatchQueue, ^{
                [FFmpegKitConfig getMediaInformationExecute:(MediaInformationSession*)session withTimeout:timeout];
                resolve(nil);
            });
        } else {
            reject(@"NOT_MEDIA_INFORMATION_SESSION", @"A session is found but it does not have the correct type.", nil);
        }
    }
}
RCT_EXPORT_METHOD(asyncFFmpegSessionExecute:(double)sessionId resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    AbstractSession *session = [self findSession:(long)sessionId];
    if (session == nil) {
      reject(@"SESSION_NOT_FOUND", @"Session not found.", nil);
    } else {
        if ([session isFFmpeg]) {
            [FFmpegKitConfig asyncFFmpegExecute:(FFmpegSession*)session];
            resolve(nil);
        } else {
            reject(@"NOT_FFMPEG_SESSION", @"A session is found but it does not have the correct type.", nil);
        }
    }
}

RCT_EXPORT_METHOD(asyncFFprobeSessionExecute:(double)sessionId resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    AbstractSession *session = [self findSession:(long)sessionId];
    if (session == nil) {
      reject(@"SESSION_NOT_FOUND", @"Session not found.", nil);
    } else {
        if ([session isFFprobe]) {
            [FFmpegKitConfig asyncFFprobeExecute:(FFprobeSession*)session];
            resolve(nil);
        } else {
            reject(@"NOT_FFPROBE_SESSION", @"A session is found but it does not have the correct type.", nil);
        }
    }
}

RCT_EXPORT_METHOD(asyncMediaInformationSessionExecute:(double)sessionId waitTimeout:(NSNumber*)waitTimeout resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    AbstractSession *session = [self findSession:(long)sessionId];
    if (session == nil) {
      reject(@"SESSION_NOT_FOUND", @"Session not found.", nil);
    } else {
        if ([session isMediaInformation]) {
            int timeout;
            if (waitTimeout != nil && [FFmpegKitReactNativeModule isValidPositiveNumber:[waitTimeout intValue]]) {
              timeout = [waitTimeout intValue];
            } else {
              timeout = AbstractSessionDefaultTimeoutForAsynchronousMessagesInTransmit;
            }
            [FFmpegKitConfig asyncGetMediaInformationExecute:(MediaInformationSession*)session withTimeout:timeout];
            resolve(nil);
        } else {
            reject(@"NOT_MEDIA_INFORMATION_SESSION", @"A session is found but it does not have the correct type.", nil);
        }
    }
}

RCT_EXPORT_METHOD(getLogLevel:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    resolve([NSNumber numberWithInt:[FFmpegKitConfig getLogLevel]]);
}

RCT_EXPORT_METHOD(printLoadConfirmation : (NSString *)version resolve : (RCTPromiseResolveBlock)resolve reject : (RCTPromiseRejectBlock)reject) {
    static dispatch_once_t loadedLoggedToken;
    dispatch_once(&loadedLoggedToken, ^{
        NSString* packageName = [Packages getPackageName];
        NSString* packageNamePart = [packageName length] > 0 ? [NSString stringWithFormat:@"%@-", packageName] : @"";
        NSString *versionPart = [version length] > 0 ? version : @"unknown";
        #if TARGET_OS_MACCATALYST
            NSString *osType = @"maccatalyst";
        #else
            NSString *osType = PLATFORM_NAME;
        #endif
        NSLog(@"Loaded ffmpeg-kit-next-react-native-%@%@%@-%@-%@-%@.", packageNamePart, osType, [ArchDetect getMinSdk], [ArchDetect getArch], versionPart, [FFmpegKitConfig getBuildDate]);
    });

    resolve(nil);
}

RCT_EXPORT_METHOD(setLogLevel:(double)level resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    [FFmpegKitConfig setLogLevel:level];
    resolve(nil);
}

RCT_EXPORT_METHOD(getSessionHistorySize:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    resolve([NSNumber numberWithInt:[FFmpegKitConfig getSessionHistorySize]]);
}

RCT_EXPORT_METHOD(setSessionHistorySize:(double)sessionHistorySize resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    [FFmpegKitConfig setSessionHistorySize:sessionHistorySize];
    resolve(nil);
}

RCT_EXPORT_METHOD(getSession:(double)sessionId resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    AbstractSession* session = (AbstractSession*)[FFmpegKitConfig getSession:sessionId];
    if (session == nil) {
        reject(@"SESSION_NOT_FOUND", @"Session not found.", nil);
    } else {
        resolve([FFmpegKitReactNativeModule toSessionDictionary:session]);
    }
}

RCT_EXPORT_METHOD(getLastSession:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    resolve([FFmpegKitReactNativeModule toSessionDictionary:[FFmpegKitConfig getLastSession]]);
}

RCT_EXPORT_METHOD(getLastCompletedSession:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    resolve([FFmpegKitReactNativeModule toSessionDictionary:[FFmpegKitConfig getLastCompletedSession]]);
}

RCT_EXPORT_METHOD(getSessions:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    resolve([FFmpegKitReactNativeModule toSessionArray:[FFmpegKitConfig getSessions]]);
}

RCT_EXPORT_METHOD(clearSessions:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    [FFmpegKitConfig clearSessions];
    @synchronized(shutdownSessions) {
        [shutdownSessions removeAllObjects];
    }
    resolve(nil);
}

RCT_EXPORT_METHOD(deleteSession:(double)sessionId resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    [FFmpegKitConfig deleteSession:(long)sessionId];
    @synchronized(shutdownSessions) {
        [shutdownSessions removeObjectForKey:@((long)sessionId)];
    }
    resolve(nil);
}

RCT_EXPORT_METHOD(getSessionsByState:(double)sessionState resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    resolve([FFmpegKitReactNativeModule toSessionArray:[FFmpegKitConfig getSessionsByState:(SessionState)sessionState]]);
}

RCT_EXPORT_METHOD(getLogRedirectionStrategy:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    resolve([FFmpegKitReactNativeModule logRedirectionStrategyToNumber:[FFmpegKitConfig getLogRedirectionStrategy]]);
}

RCT_EXPORT_METHOD(setLogRedirectionStrategy:(double)logRedirectionStrategy resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    [FFmpegKitConfig setLogRedirectionStrategy:(LogRedirectionStrategy)logRedirectionStrategy];
    resolve(nil);
}

RCT_EXPORT_METHOD(messagesInTransmit:(double)sessionId resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    resolve([NSNumber numberWithInt:[FFmpegKitConfig messagesInTransmit:sessionId]]);
}

RCT_EXPORT_METHOD(getPlatform:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    resolve(PLATFORM_NAME);
}

RCT_EXPORT_METHOD(writeToPipe:(NSString*)inputPath namedPipePath:(NSString*)namedPipePath resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    dispatch_async(asyncDispatchQueue, ^{

        NSLog(@"Starting copy %@ to pipe %@ operation.\n", inputPath, namedPipePath);

        NSFileHandle *fileHandle = [NSFileHandle fileHandleForReadingAtPath: inputPath];
        if (fileHandle == nil) {
            NSLog(@"Failed to open file %@.\n", inputPath);
            reject(@"Copy failed", [NSString stringWithFormat:@"Failed to open file %@.", inputPath], nil);
            return;
        }

        NSFileHandle *pipeHandle = [NSFileHandle fileHandleForWritingAtPath: namedPipePath];
        if (pipeHandle == nil) {
            NSLog(@"Failed to open pipe %@.\n", namedPipePath);
            reject(@"Copy failed", [NSString stringWithFormat:@"Failed to open pipe %@.", namedPipePath], nil);
            [fileHandle closeFile];
            return;
        }

        int BUFFER_SIZE = 4096;
        unsigned long readBytes = 0;
        unsigned long totalBytes = 0;
        double startTime = CACurrentMediaTime();

        @try {
            [fileHandle seekToFileOffset: 0];

            do {
                NSData *data = [fileHandle readDataOfLength:BUFFER_SIZE];
                readBytes = [data length];
                if (readBytes > 0) {
                    totalBytes += readBytes;
                    [pipeHandle writeData:data];
                }
            } while (readBytes > 0);

            double endTime = CACurrentMediaTime();

            NSLog(@"Copying %@ to pipe %@ operation completed successfully. %lu bytes copied in %f seconds.\n", inputPath, namedPipePath, totalBytes, (endTime - startTime)/1000);

            resolve(0);

        } @catch (NSException *e) {
            NSLog(@"Copy failed %@.\n", [e reason]);
            reject(@"Copy failed", [NSString stringWithFormat:@"Copy %@ to %@ failed with error %@.", inputPath, namedPipePath, [e reason]], nil);
        } @finally {
            [fileHandle closeFile];
            [pipeHandle closeFile];
        }
    });
}

RCT_EXPORT_METHOD(selectDocument:(BOOL)writable title:(NSString*)title type:(NSString*)type extraTypes:(NSArray*)extraTypes resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
  reject(@"Not Supported", @"Not supported on iOS platform.", nil);
}

RCT_EXPORT_METHOD(getSafParameter:(NSString*)uriString openMode:(NSString*)openMode reusable:(NSNumber*)reusable resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
  reject(@"Not Supported", @"Not supported on iOS platform.", nil);
}

RCT_EXPORT_METHOD(unregisterSafProtocolUrl:(NSString*)safUrl resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
  reject(@"Not Supported", @"Not supported on iOS platform.", nil);
}

RCT_EXPORT_METHOD(getSupportedCameraIds:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
  reject(@"Not Supported", @"Not supported on iOS platform.", nil);
}

// FFmpegKit

RCT_EXPORT_METHOD(cancel:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    [FFmpegKit cancel];

    resolve(nil);
}

RCT_EXPORT_METHOD(cancelSession:(double)sessionId resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    [FFmpegKit cancel:sessionId];

    resolve(nil);
}

RCT_EXPORT_METHOD(getFFmpegSessions:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    resolve([FFmpegKitReactNativeModule toSessionArray:[FFmpegKit listSessions]]);
}

// FFprobeKit

RCT_EXPORT_METHOD(getFFprobeSessions:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    resolve([FFmpegKitReactNativeModule toSessionArray:[FFprobeKit listFFprobeSessions]]);
}

RCT_EXPORT_METHOD(getMediaInformationSessions:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    resolve([FFmpegKitReactNativeModule toSessionArray:[FFprobeKit listMediaInformationSessions]]);
}

// MediaInformationSession

RCT_EXPORT_METHOD(getMediaInformation:(double)sessionId resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    AbstractSession *session = [self findSession:(long)sessionId];
    if (session == nil) {
        reject(@"SESSION_NOT_FOUND", @"Session not found.", nil);
    } else {
        if ([session isMediaInformation]) {
            MediaInformationSession *mediaInformationSession = (MediaInformationSession*)session;
            resolve([FFmpegKitReactNativeModule toMediaInformationDictionary:[mediaInformationSession getMediaInformation]]);
        } else {
            reject(@"NOT_MEDIA_INFORMATION_SESSION", @"A session is found but it does not have the correct type.", nil);
        }
    }
}

// Packages

RCT_EXPORT_METHOD(getPackageName:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    resolve([Packages getPackageName]);
}

RCT_EXPORT_METHOD(getExternalLibraries:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    resolve([Packages getExternalLibraries]);
}

// FFmpegKitInputBuffer

RCT_EXPORT_METHOD(inputBufferFromByteArray:(NSString*)data extension:(NSString*)extension resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    if (data == nil) {
        reject(@"INVALID_DATA", @"Invalid input buffer data.", nil);
        return;
    }
    NSData* bytes = [[NSData alloc] initWithBase64EncodedString:data options:0];
    FFmpegKitInputBuffer* inputBuffer = [FFmpegKitInputBuffer fromData:bytes extension:extension];
    NSString* url = [inputBuffer getUrl];
    [inputBufferRegistry setObject:inputBuffer forKey:url];
    resolve(url);
}

RCT_EXPORT_METHOD(inputBufferClose:(NSString*)url resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    if (url == nil) {
        reject(@"INVALID_URL", @"Invalid input buffer url.", nil);
        return;
    }
    FFmpegKitInputBuffer* inputBuffer = [inputBufferRegistry objectForKey:url];
    if (inputBuffer != nil) {
        [inputBuffer close];
        [inputBufferRegistry removeObjectForKey:url];
    }
    resolve(nil);
}

// FFmpegKitOutputBuffer

RCT_EXPORT_METHOD(outputBufferCreate:(NSString*)extension initialCapacity:(NSNumber*)initialCapacity maxCapacity:(NSNumber*)maxCapacity resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    FFmpegKitOutputBuffer* outputBuffer;
    if (initialCapacity != nil && maxCapacity != nil) {
        outputBuffer = [FFmpegKitOutputBuffer create:extension initialCapacity:[initialCapacity longValue] maxCapacity:[maxCapacity longValue]];
    } else {
        outputBuffer = [FFmpegKitOutputBuffer create:extension];
    }
    NSString* url = [outputBuffer getUrl];
    [outputBufferRegistry setObject:outputBuffer forKey:url];
    resolve(url);
}

RCT_EXPORT_METHOD(outputBufferGetSize:(NSString*)url resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    if (url == nil) {
        reject(@"INVALID_URL", @"Invalid output buffer url.", nil);
        return;
    }
    FFmpegKitOutputBuffer* outputBuffer = [outputBufferRegistry objectForKey:url];
    if (outputBuffer != nil) {
        resolve([NSNumber numberWithLong:[outputBuffer getSize]]);
    } else {
        reject(@"NOT_FOUND", @"Output buffer not found.", nil);
    }
}

RCT_EXPORT_METHOD(outputBufferToByteArray:(NSString*)url resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    if (url == nil) {
        reject(@"INVALID_URL", @"Invalid output buffer url.", nil);
        return;
    }
    FFmpegKitOutputBuffer* outputBuffer = [outputBufferRegistry objectForKey:url];
    if (outputBuffer != nil) {
        resolve([[outputBuffer toData] base64EncodedStringWithOptions:0]);
    } else {
        reject(@"NOT_FOUND", @"Output buffer not found.", nil);
    }
}

RCT_EXPORT_METHOD(outputBufferClose:(NSString*)url resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    if (url == nil) {
        reject(@"INVALID_URL", @"Invalid output buffer url.", nil);
        return;
    }
    FFmpegKitOutputBuffer* outputBuffer = [outputBufferRegistry objectForKey:url];
    if (outputBuffer != nil) {
        [outputBuffer close];
        [outputBufferRegistry removeObjectForKey:url];
    }
    resolve(nil);
}

// FFmpegKitStreamInput

RCT_EXPORT_METHOD(streamInputCreate:(NSString*)extension capacity:(NSNumber*)capacity resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    FFmpegKitStreamInput* streamInput;
    if (capacity != nil) {
        streamInput = [FFmpegKitStreamInput create:extension capacity:[capacity longValue]];
    } else {
        streamInput = [FFmpegKitStreamInput create:extension];
    }
    NSString* url = [streamInput getUrl];
    [streamInputRegistry setObject:streamInput forKey:url];
    resolve(url);
}

RCT_EXPORT_METHOD(streamInputWrite:(NSString*)url data:(NSString*)data timeoutMs:(NSNumber*)timeoutMs resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    if (url == nil || data == nil) {
        reject(@"INVALID_ARGUMENTS", @"Invalid stream input arguments.", nil);
        return;
    }
    FFmpegKitStreamInput* streamInput = [streamInputRegistry objectForKey:url];
    if (streamInput == nil) {
        reject(@"NOT_FOUND", @"Stream input not found.", nil);
        return;
    }
    NSData* bytes = [[NSData alloc] initWithBase64EncodedString:data options:0];
    dispatch_async(asyncDispatchQueue, ^{
      @try {
          int written;
          if (timeoutMs != nil) {
              written = [streamInput write:bytes timeout:[timeoutMs intValue]];
          } else {
              written = [streamInput write:bytes];
          }
          resolve([NSNumber numberWithInt:written]);
      } @catch (NSException *exception) {
          reject(@"STREAM_INPUT_WRITE_FAILED", [exception reason], nil);
      }
    });
}

RCT_EXPORT_METHOD(streamInputCloseInput:(NSString*)url resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    if (url == nil) {
        reject(@"INVALID_URL", @"Invalid stream input url.", nil);
        return;
    }
    FFmpegKitStreamInput* streamInput = [streamInputRegistry objectForKey:url];
    if (streamInput != nil) {
        [streamInput closeInput];
    }
    resolve(nil);
}

RCT_EXPORT_METHOD(streamInputClose:(NSString*)url resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    if (url == nil) {
        reject(@"INVALID_URL", @"Invalid stream input url.", nil);
        return;
    }
    FFmpegKitStreamInput* streamInput = [streamInputRegistry objectForKey:url];
    if (streamInput != nil) {
        [streamInput close];
        [streamInputRegistry removeObjectForKey:url];
    }
    resolve(nil);
}

// FFmpegKitStreamOutput

RCT_EXPORT_METHOD(streamOutputCreate:(NSString*)extension capacity:(NSNumber*)capacity resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    FFmpegKitStreamOutput* streamOutput;
    if (capacity != nil) {
        streamOutput = [FFmpegKitStreamOutput create:extension capacity:[capacity longValue]];
    } else {
        streamOutput = [FFmpegKitStreamOutput create:extension];
    }
    NSString* url = [streamOutput getUrl];
    [streamOutputRegistry setObject:streamOutput forKey:url];
    resolve(url);
}

RCT_EXPORT_METHOD(streamOutputRead:(NSString*)url maxBytes:(double)maxBytes timeoutMs:(NSNumber*)timeoutMs resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    if (url == nil) {
        reject(@"INVALID_ARGUMENTS", @"Invalid stream output arguments.", nil);
        return;
    }
    FFmpegKitStreamOutput* streamOutput = [streamOutputRegistry objectForKey:url];
    if (streamOutput == nil) {
        reject(@"NOT_FOUND", @"Stream output not found.", nil);
        return;
    }
    dispatch_async(asyncDispatchQueue, ^{
        NSData* data;
        if (timeoutMs != nil) {
            data = [streamOutput read:(int)maxBytes timeout:[timeoutMs intValue]];
        } else {
            data = [streamOutput read:(int)maxBytes];
        }
        if (data != nil) {
            resolve([data base64EncodedStringWithOptions:0]);
        } else {
            resolve(nil);
        }
    });
}

RCT_EXPORT_METHOD(streamOutputClose:(NSString*)url resolve:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    if (url == nil) {
        reject(@"INVALID_URL", @"Invalid stream output url.", nil);
        return;
    }
    FFmpegKitStreamOutput* streamOutput = [streamOutputRegistry objectForKey:url];
    if (streamOutput != nil) {
        [streamOutput close];
        [streamOutputRegistry removeObjectForKey:url];
    }
    resolve(nil);
}

RCT_EXPORT_METHOD(uninit:(RCTPromiseResolveBlock)resolve reject:(RCTPromiseRejectBlock)reject) {
    @synchronized(shutdownSessions) {
        [shutdownSessions removeAllObjects];
    }
    resolve(nil);
}

- (void)enableLogs {
    logsEnabled = true;
}

- (void)disableLogs {
    logsEnabled = false;
}

- (void)enableStatistics {
    statisticsEnabled = true;
}

- (void)disableStatistics {
    statisticsEnabled = false;
}

- (void)emitLog:(Log*)log {
    if (!self->logsEnabled) {
        return;
    }

    NSDictionary *dictionary = [FFmpegKitReactNativeModule toLogDictionary:log];
    dispatch_async(dispatch_get_main_queue(), ^() {
        [self sendEventWithName:EVENT_LOG_CALLBACK_EVENT body:dictionary];
    });
}

- (void)emitStatistics:(Statistics*)statistics {
    if (!self->statisticsEnabled) {
        return;
    }

    NSDictionary *dictionary = [FFmpegKitReactNativeModule toStatisticsDictionary:statistics];
    dispatch_async(dispatch_get_main_queue(), ^() {
        [self sendEventWithName:EVENT_STATISTICS_CALLBACK_EVENT body:dictionary];
    });
}

- (void)emitSession:(id<Session>)session {
    if (dispatch_get_specific(&ExecuteQueueKey) != NULL) {
        return;
    }
    NSDictionary *dictionary = [FFmpegKitReactNativeModule toSessionDictionary:session];
    dispatch_async(dispatch_get_main_queue(), ^() {
        [self sendEventWithName:EVENT_COMPLETE_CALLBACK_EVENT body:dictionary];
    });
}

- (void)emitSessionDeleted:(long)sessionId {
    NSDictionary *dictionary = @{KEY_SESSION_ID: [NSNumber numberWithLong:sessionId]};
    dispatch_async(dispatch_get_main_queue(), ^() {
        [self sendEventWithName:EVENT_SESSION_DELETED_CALLBACK_EVENT body:dictionary];
    });
}

- (void)sessionDeleted:(long)sessionId {
    [self emitSessionDeleted:sessionId];
}

- (void)registerSessionDeleteListener {
    SEL selector = NSSelectorFromString(@"addSessionDeleteListener:");
    if ([FFmpegKitConfig respondsToSelector:selector]) {
        void (*registerListener)(id, SEL, id) = (void (*)(id, SEL, id))[FFmpegKitConfig methodForSelector:selector];
        registerListener([FFmpegKitConfig class], selector, self);
    }
}

- (void)unregisterSessionDeleteListener {
    SEL selector = NSSelectorFromString(@"removeSessionDeleteListener:");
    if ([FFmpegKitConfig respondsToSelector:selector]) {
        void (*unregisterListener)(id, SEL, id) = (void (*)(id, SEL, id))[FFmpegKitConfig methodForSelector:selector];
        unregisterListener([FFmpegKitConfig class], selector, self);
    }
}

+ (BOOL)requiresMainQueueSetup {
  return NO;
}

+ (NSDictionary*)toSessionDictionary:(id<Session>) session {
    if (session != nil) {
        NSMutableDictionary *dictionary = [[NSMutableDictionary alloc] init];

        dictionary[KEY_SESSION_ID] = [NSNumber numberWithLong: [session getSessionId]];
        dictionary[KEY_SESSION_CREATE_TIME] = [NSNumber numberWithDouble:[[session getCreateTime] timeIntervalSince1970]*1000];
        dictionary[KEY_SESSION_START_TIME] = [NSNumber numberWithDouble:[[session getStartTime] timeIntervalSince1970]*1000];
        dictionary[KEY_SESSION_COMMAND] = [session getCommand];

        if ([session isFFmpeg]) {
          dictionary[KEY_SESSION_TYPE] = [NSNumber numberWithInt:SESSION_TYPE_FFMPEG];
        } else if ([session isFFprobe]) {
          dictionary[KEY_SESSION_TYPE] = [NSNumber numberWithInt:SESSION_TYPE_FFPROBE];
        } else if ([session isMediaInformation]) {
          MediaInformationSession *mediaInformationSession = (MediaInformationSession*)session;
          dictionary[KEY_SESSION_MEDIA_INFORMATION] = [FFmpegKitReactNativeModule toMediaInformationDictionary:[mediaInformationSession getMediaInformation]];
          dictionary[KEY_SESSION_TYPE] = [NSNumber numberWithInt:SESSION_TYPE_MEDIA_INFORMATION];
        }

        return dictionary;
    } else {
        return nil;
    }
}

+ (NSDictionary*)toLogDictionary:(Log*)log {
    if (log != nil) {
        NSMutableDictionary *dictionary = [[NSMutableDictionary alloc] init];

        dictionary[KEY_LOG_SESSION_ID] = [NSNumber numberWithLong: [log getSessionId]];
        dictionary[KEY_LOG_LEVEL] = [NSNumber numberWithInt: [log getLevel]];
        dictionary[KEY_LOG_MESSAGE] = [log getMessage];

        return dictionary;
    } else {
        return nil;
    }
}

+ (NSDictionary*)toStatisticsDictionary:(Statistics*)statistics {
    if (statistics != nil) {
        NSMutableDictionary *dictionary = [[NSMutableDictionary alloc] init];

        dictionary[KEY_STATISTICS_SESSION_ID] = [NSNumber numberWithLong: [statistics getSessionId]];
        dictionary[KEY_STATISTICS_VIDEO_FRAME_NUMBER] = [NSNumber numberWithInt: [statistics getVideoFrameNumber]];
        dictionary[KEY_STATISTICS_VIDEO_FPS] = [NSNumber numberWithFloat: [statistics getVideoFps]];
        dictionary[KEY_STATISTICS_VIDEO_QUALITY] = [NSNumber numberWithFloat: [statistics getVideoQuality]];
        dictionary[KEY_STATISTICS_SIZE] = [NSNumber numberWithLong: [statistics getSize]];
        dictionary[KEY_STATISTICS_TIME] = [NSNumber numberWithDouble: [statistics getTime]];
        dictionary[KEY_STATISTICS_BITRATE] = [NSNumber numberWithDouble: [statistics getBitrate]];
        dictionary[KEY_STATISTICS_SPEED] = [NSNumber numberWithDouble: [statistics getSpeed]];

        return dictionary;
    } else {
        return nil;
    }
}

+ (NSDictionary*)toMediaInformationDictionary:(MediaInformation*)mediaInformation {
    if (mediaInformation != nil) {
        NSMutableDictionary *dictionary = [[NSMutableDictionary alloc] init];

        NSDictionary* allProperties = [mediaInformation getAllProperties];
        if (allProperties != nil) {
            for(NSString *key in [allProperties allKeys]) {
                dictionary[key] = [allProperties objectForKey:key];
            }
        }

        return dictionary;
    } else {
        return nil;
    }
}

+ (NSArray*)toLogArray:(NSArray*)logs {
    NSMutableArray *array = [[NSMutableArray alloc] init];

    for (int i = 0; i < [logs count]; i++) {
        Log* log = [logs objectAtIndex:i];
        [array addObject: [FFmpegKitReactNativeModule toLogDictionary:log]];
    }

    return array;
}

+ (NSArray*)toStatisticsArray:(NSArray*)statisticsArray {
    NSMutableArray *array = [[NSMutableArray alloc] init];

    for (int i = 0; i < [statisticsArray count]; i++) {
        Statistics* statistics = [statisticsArray objectAtIndex:i];
        [array addObject: [FFmpegKitReactNativeModule toStatisticsDictionary:statistics]];
    }

    return array;
}

+ (NSArray*)toSessionArray:(NSArray*)sessions {
    NSMutableArray *array = [[NSMutableArray alloc] init];

    for (int i = 0; i < [sessions count]; i++) {
        AbstractSession* session = (AbstractSession*)[sessions objectAtIndex:i];
        [array addObject: [FFmpegKitReactNativeModule toSessionDictionary:session]];
    }

    return array;
}

+ (NSNumber*)sessionStateToNumber:(SessionState)sessionState {
  switch (sessionState) {
    case SessionStateCreated:
      return [NSNumber numberWithInt:0];
    case SessionStateRunning:
      return [NSNumber numberWithInt:1];
    case SessionStateFailed:
      return [NSNumber numberWithInt:2];
    case SessionStateCompleted:
    default:
      return [NSNumber numberWithInt:3];
  }
}

+ (NSNumber*)logRedirectionStrategyToNumber:(LogRedirectionStrategy)logRedirectionStrategy {
  switch (logRedirectionStrategy) {
    case LogRedirectionStrategyAlwaysPrintLogs:
      return [NSNumber numberWithInt:0];
    case LogRedirectionStrategyPrintLogsWhenNoCallbacksDefined:
      return [NSNumber numberWithInt:1];
    case LogRedirectionStrategyPrintLogsWhenGlobalCallbackNotDefined:
      return [NSNumber numberWithInt:2];
    case LogRedirectionStrategyPrintLogsWhenSessionCallbackNotDefined:
      return [NSNumber numberWithInt:3];
    case LogRedirectionStrategyNeverPrintLogs:
    default:
      return [NSNumber numberWithInt:4];
  }
}

+ (BOOL)isValidPositiveNumber:(int)value {
    if (value >= 0) {
        return true;
    } else {
        return false;
    }
}

#ifdef RCT_NEW_ARCH_ENABLED
- (std::shared_ptr<facebook::react::TurboModule>)getTurboModule:
    (const facebook::react::ObjCTurboModule::InitParams &)params {
  return std::make_shared<facebook::react::NativeFFmpegKitReactNativeModuleSpecJSI>(params);
}
#endif

@end
