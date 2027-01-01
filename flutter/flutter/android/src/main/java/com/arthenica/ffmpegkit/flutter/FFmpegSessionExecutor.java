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

package com.arthenica.ffmpegkit.flutter;

import java.util.Collections;
import java.util.List;
import java.util.concurrent.AbstractExecutorService;
import java.util.concurrent.Executor;
import java.util.concurrent.TimeUnit;

/**
 * Runs one FFmpeg execution that the application waits for. FFmpegKitNext submits the session here, so a cancel
 * reaches it while it still waits for a worker of the plugin.
 */
final class FFmpegSessionExecutor extends AbstractExecutorService {
    private static final ThreadLocal<Boolean> RUNNING = new ThreadLocal<>();

    private final Executor workers;
    private final Runnable onEnd;
    private boolean submitted;

    FFmpegSessionExecutor(final Executor workers, final Runnable onEnd) {
        this.workers = workers;
        this.onEnd = onEnd;
    }

    /**
     * Returns whether the calling thread runs such an execution. The library calls the completion callbacks on that
     * thread, but an application that waits for the execution must not get a completion event for it.
     */
    static boolean isRunning() {
        return RUNNING.get() != null;
    }

    @Override
    public void execute(final Runnable command) {
        workers.execute(() -> {
            RUNNING.set(Boolean.TRUE);
            try {
                command.run();
            } finally {
                RUNNING.remove();
                onEnd.run();
            }
        });
        submitted = true;
    }

    /** Called after the submission. A session that the library rejected has already ended and never gets here. */
    void endIfRejected() {
        if (!submitted) {
            onEnd.run();
        }
    }

    // The workers belong to the plugin, so there is nothing to shut down here.

    @Override
    public void shutdown() {
    }

    @Override
    public List<Runnable> shutdownNow() {
        return Collections.emptyList();
    }

    @Override
    public boolean isShutdown() {
        return false;
    }

    @Override
    public boolean isTerminated() {
        return false;
    }

    @Override
    public boolean awaitTermination(final long timeout, final TimeUnit unit) {
        return false;
    }
}
