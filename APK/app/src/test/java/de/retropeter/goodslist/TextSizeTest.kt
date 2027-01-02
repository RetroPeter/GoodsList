package de.retropeter.goodslist

import de.retropeter.goodslist.ui.eased
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class TextSizeTest {
    @Test
    fun `large text is off at first and keeps the size while it is off`() = runTest {
        val store = MemorySettings()
        val vm = GoodsListViewModel(store, io = StandardTestDispatcher(testScheduler)) { _, _ -> error("no server needed") }
        assertFalse(vm.state.value.largeText)
        assertEquals(1f, vm.state.value.textScale)

        vm.setLargeText(true)
        assertEquals(1.25f, vm.state.value.textScale)
        vm.setTextSize(TextSize.HUGE)
        assertEquals(1.75f, vm.state.value.textScale)
        vm.setLargeText(false)
        assertEquals(1f, vm.state.value.textScale)
        assertEquals(TextSize.HUGE, store.textSize)

        // A restart reads both values back.
        store.largeText = true
        val restarted = GoodsListViewModel(store, io = StandardTestDispatcher(testScheduler)) { _, _ -> error("no server needed") }
        assertEquals(1.75f, restarted.state.value.textScale)
    }

    @Test
    fun `buttons and titles take only a share of the growth`() {
        assertEquals(1f, 1f.eased(0.5f))
        assertEquals(1.375f, TextSize.HUGE.factor.eased(0.5f))
        assertEquals(1.25f, TextSize.HUGE.factor.eased(1 / 3f), 0.0001f)
    }
}
