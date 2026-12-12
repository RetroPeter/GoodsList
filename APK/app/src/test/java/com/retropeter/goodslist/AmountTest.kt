package com.retropeter.goodslist

import org.junit.Assert.assertEquals
import org.junit.Test

class AmountTest {
    @Test fun aUnitIsAppendedAndASecondOneReplacesIt() {
        assertEquals("2 kg", Amount.withUnit("2", "kg"))
        assertEquals("2 g", Amount.withUnit("2 kg", "g"))
        assertEquals("1,5 l", Amount.withUnit("1,5kg", "l"))
        assertEquals("3 Pck.", Amount.withUnit("3 Stück", "Pck."))
        assertEquals("ml", Amount.withUnit("", "ml"))
        assertEquals("1 Bündel kg", Amount.withUnit("1 Bündel", "kg"))
    }

    @Test fun editsSendOnlyAChange() {
        assertEquals(null, Amount.change(" 2  kg ", "2 kg"))
        assertEquals("", Amount.change(" ", "2 kg"))
        assertEquals("3 kg", Amount.change("3 kg", null))
        assertEquals(null, Amount.change("", null))
    }
}
