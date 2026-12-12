package com.retropeter.goodslist

import org.junit.Assert.*
import org.junit.Test

class ListSessionTest {
    @Test fun returningToTheSameListDoesNotReviveOldCallbacks() {
        val sessions = ListSession()
        val first = sessions.activate()
        sessions.activate()
        val current = sessions.activate()
        assertFalse(sessions.isCurrent(first))
        assertTrue(sessions.isCurrent(current))
    }
    @Test fun leavingRejectsPendingPhotoAndUndoResults() {
        val sessions = ListSession()
        val source = sessions.activate()
        sessions.activate()
        assertFalse(sessions.isCurrent(source))
    }
}
