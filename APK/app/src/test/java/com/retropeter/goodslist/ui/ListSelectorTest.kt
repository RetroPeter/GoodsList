package com.retropeter.goodslist.ui

import com.retropeter.goodslist.FollowedList
import com.retropeter.goodslist.ListIdentity
import org.junit.Assert.*
import org.junit.Test

class ListSelectorTest {
    private val food = FollowedList(ListIdentity("https://one.example/api", "one"), "Food")
    @Test fun duplicateNamesShowTheirServers() {
        val other = food.copy(identity = ListIdentity("https://two.example:8443/api", "one"))
        assertTrue(needsServerSubtitle(food, listOf(food, other)))
        assertTrue(needsServerSubtitle(other, listOf(food, other)))
        assertNotEquals(food.identity, other.identity)
    }
    @Test fun uniqueNamesNeedNoSubtitle() {
        val clothes = food.copy(identity = ListIdentity("https://two.example", "two"), name = "Clothes")
        assertFalse(needsServerSubtitle(food, listOf(food, clothes)))
    }
}
