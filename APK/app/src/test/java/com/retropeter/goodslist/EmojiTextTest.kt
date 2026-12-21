package com.retropeter.goodslist

import org.junit.Assert.assertEquals
import org.junit.Test

/** Same cases as the server's split_emoji: both sides must agree. */
class EmojiTextTest {
    @Test fun theFirstEmojiAnywhereBecomesThePicture() {
        assertEquals("🥛" to "Milch", EmojiText.split("Milch 🥛"))
        assertEquals("🍞" to "Brot", EmojiText.split("Brot🍞"))
        assertEquals("🧀" to "Käse", EmojiText.split("🧀 Käse"))
        assertEquals("🎉" to "Party Deko 🎈", EmojiText.split("Party 🎉 Deko 🎈"))
    }

    @Test fun sequencesStayTogether() {
        assertEquals("👍🏽" to "Gut", EmojiText.split("Gut 👍🏽"))
        assertEquals("👨‍👩‍👧" to "Familie", EmojiText.split("Familie 👨‍👩‍👧"))
        assertEquals("🇩🇪" to "Bier", EmojiText.split("🇩🇪 Bier"))
        assertEquals("☕️" to "Kaffee", EmojiText.split("Kaffee ☕️"))
    }

    @Test fun textWithoutEmojiStaysAsItIs() {
        assertEquals(null to "Hafermilch", EmojiText.split("Hafermilch"))
    }

    @Test fun anUnsentItemShowsItsEmojiAsPicture() {
        val view = PendingOps.apply(OfflineSnapshot("Food", emptyList()), listOf(PendingOp.Add(-1, "Milch 🥛", "Pat")))
        assertEquals("Milch", view.items.single().text)
        assertEquals("🥛", view.items.single().emoji)
    }
}
