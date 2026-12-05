package uk.demo.fix_it

/**
 * v2.31.1: D-pads reported as hat axes (DualSense, DualShock 4 and many Bluetooth pads send AXIS_HAT_X / AXIS_HAT_Y,
 * not KEYCODE_DPAD_*). Pure logic, no Android types, so it is unit-tested.
 * Bits: 1 up, 2 down, 4 left, 8 right.
 */
object HatDpad {
    const val UP = 1; const val DOWN = 2; const val LEFT = 4; const val RIGHT = 8
    const val THRESHOLD = .5f
    /** Android key codes for each bit (KEYCODE_DPAD_UP 19, DOWN 20, LEFT 21, RIGHT 22). */
    val codes = linkedMapOf(UP to 19, DOWN to 20, LEFT to 21, RIGHT to 22)
    fun bitOf(code: Int): Int = codes.entries.firstOrNull { it.value == code }?.key ?: 0

    /** Hat position → held directions (diagonals give two bits). */
    fun dirs(hx: Float, hy: Float): Int =
        (if (hy <= -THRESHOLD) UP else 0) or (if (hy >= THRESHOLD) DOWN else 0) or (if (hx <= -THRESHOLD) LEFT else 0) or (if (hx >= THRESHOLD) RIGHT else 0)

    /** Changes from [old] to [new] as (key code, down) presses: releases first, then new presses. */
    fun diff(old: Int, new: Int): List<Pair<Int, Boolean>> {
        val out = ArrayList<Pair<Int, Boolean>>()
        for ((b, c) in codes) if (old and b != 0 && new and b == 0) out.add(c to false)
        for ((b, c) in codes) if (new and b != 0 && old and b == 0) out.add(c to true)
        return out
    }

    /** Per-device held D-pad state shared by hat motion and real D-pad keys, so a pad that sends both never fires twice. */
    class State {
        private val held = HashMap<Int, Int>()
        fun get(dev: Int) = held[dev] ?: 0
        /** Hat moved: the presses to send. */
        fun hat(dev: Int, hx: Float, hy: Float): List<Pair<Int, Boolean>> { val o = get(dev); val n = dirs(hx, hy); held[dev] = n; return diff(o, n) }
        /** A real D-pad key: true if it changes something (pass it on), false if the hat already did it (drop it). */
        fun key(dev: Int, code: Int, down: Boolean): Boolean {
            val b = bitOf(code); if (b == 0) return true
            val o = get(dev); val n = if (down) o or b else o and b.inv()
            if (n == o) return false
            held[dev] = n; return true
        }
        fun clear(dev: Int) { held.remove(dev) }
    }
}
