package com.retropeter.goodslist

/** A generation rejects callbacks even after switching A → B → A. */
class ListSession {
    private var generation = 0L
    fun activate(): Long {
        generation += 1
        return generation
    }
    fun isCurrent(session: Long): Boolean = session == generation
}
