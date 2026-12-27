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

package com.arthenica.ffmpegkit

import java.util.concurrent.Future
import java.util.concurrent.atomic.AtomicInteger

/**
 * The registration for cancellation that the caller of one run of a session holds for it. It is
 * released exactly once: by the run itself after it started, or, when it never starts, by a failed
 * submission or by the next registration of the same session.
 *
 * The state decides between a task that starts and a submission that discards it, so only one of
 * them ever owns the registration.
 */
internal class SessionRegistration(private val sessionId: Long, submitted: Boolean) {

    private val state = AtomicInteger(if (submitted) WAITING else STARTED)

    /** Future of the submitted task, set once its executor returned it. */
    @Volatile
    var future: Future<*>? = null

    /** Claims the registration for the submitted task. Returns false if it was discarded before. */
    fun start(): Boolean = state.compareAndSet(WAITING, STARTED)

    /** Releases the registration of a run that started. Further calls do nothing. */
    fun release() {
        if (state.getAndSet(RELEASED) != RELEASED) {
            FFmpegKitConfig.deregisterSession(sessionId)
        }
    }

    /** Releases the registration if its task has not started. The task does not run the session then. */
    fun discard() {
        if (state.compareAndSet(WAITING, RELEASED)) {
            FFmpegKitConfig.deregisterSession(sessionId)
        }
    }

    /**
     * Discards the registration if the Future of its task was cancelled before the task started.
     *
     * @return whether the task still waits on its executor
     */
    fun stillWaiting(): Boolean {
        if (future?.isCancelled == true) {
            discard()
        }
        return state.get() == WAITING
    }

    private companion object {
        const val WAITING = 0
        const val STARTED = 1
        const val RELEASED = 2
    }
}
