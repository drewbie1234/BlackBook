package uk.demo.fix_it

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class HatDpadTest {
    @Test fun thresholdAndDiagonals() {
        assertEquals(0, HatDpad.dirs(0f, 0f))
        assertEquals(0, HatDpad.dirs(.49f, -.49f))
        assertEquals(HatDpad.UP, HatDpad.dirs(0f, -1f))
        assertEquals(HatDpad.RIGHT, HatDpad.dirs(.5f, 0f))
        assertEquals(HatDpad.UP or HatDpad.LEFT, HatDpad.dirs(-1f, -1f))
        assertEquals(HatDpad.DOWN or HatDpad.RIGHT, HatDpad.dirs(1f, 1f))
    }
    @Test fun pressesAndReleases() {
        val s = HatDpad.State()
        assertEquals(listOf(19 to true), s.hat(7, 0f, -1f))
        assertEquals(listOf(22 to true), s.hat(7, 1f, -1f))          // up → up-right: only right is new
        assertEquals(listOf(19 to false), s.hat(7, 1f, 0f))          // up-right → right: up released
        assertEquals(listOf(22 to false, 21 to true), s.hat(7, -1f, 0f)) // right → left: release first
        assertEquals(listOf(21 to false), s.hat(7, 0f, 0f))
        assertEquals(emptyList<Pair<Int, Boolean>>(), s.hat(7, 0f, 0f))
    }
    @Test fun noDoubleFire() {
        val s = HatDpad.State()
        assertEquals(listOf(20 to true), s.hat(3, 0f, 1f))
        assertFalse(s.key(3, 20, true))   // the same press as a key: dropped
        assertFalse(s.key(3, 20, true))
        assertEquals(listOf(20 to false), s.hat(3, 0f, 0f))
        assertFalse(s.key(3, 20, false))
        assertTrue(s.key(4, 19, true))    // a pad that only sends keys works as before
        assertEquals(emptyList<Pair<Int, Boolean>>(), s.hat(4, 0f, -1f)) // and a hat that agrees adds nothing
        assertTrue(s.key(4, 99, true))    // other buttons always pass
    }
}
