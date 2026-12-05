package uk.demo.fix_it

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import android.view.Surface
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry
import org.json.JSONObject
import java.io.File

/** v2.19 generic libretro host (Android side). Cores are lib<id>.so files in nativeLibraryDir; the Dart core
 *  registry (lib/emu_cores.dart) names them. Video goes to a Flutter Texture, audio to an AudioTrack thread. */
object EmuHost {
    init { System.loadLibrary("bbemu") }
    @JvmStatic external fun nLoadCore(so: String): String
    @JvmStatic external fun nOptions(): String
    @JvmStatic external fun nSetOption(key: String, value: String)
    @JvmStatic external fun nStart(rom: String, sys: String, save: String, sram: String, surface: Surface): String
    @JvmStatic external fun nStop(sram: String)
    @JvmStatic external fun nPause(p: Boolean)
    @JvmStatic external fun nSpeed(s: Int)
    @JvmStatic external fun nInput(port: Int, mask: Int)
    @JvmStatic external fun nAnalog(port: Int, packed: Int)
    @JvmStatic external fun nPortDevice(port: Int, dev: Int)
    @JvmStatic external fun nReset()
    @JvmStatic external fun nSaveSram(path: String): Int
    @JvmStatic external fun nSaveState(path: String): Int
    @JvmStatic external fun nLoadState(path: String): Int
    @JvmStatic external fun nAudio(buf: ShortArray): Int
    @JvmStatic external fun nLinkSupported(): Int
    @JvmStatic external fun nLinkAttach(role: Int, mode: Int): Int
    @JvmStatic external fun nLinkDetach()
    @JvmStatic external fun nLinkRx(b: ByteArray)
    @JvmStatic external fun nLinkTake(waitMs: Int): ByteArray?
    @JvmStatic external fun nLinkStats(): IntArray

    private var tex: TextureRegistry.SurfaceTextureEntry? = null
    private var surface: Surface? = null
    private var audio: Thread? = null
    @Volatile private var audioOn = false
    @Volatile private var muted = false
    private var sram = ""
    private var channel: MethodChannel? = null
    private var linkThread: Thread? = null
    @Volatile private var linkOn = false
    private val main = android.os.Handler(android.os.Looper.getMainLooper())

    fun register(engine: FlutterEngine, ctx: Context) {
        val ch = MethodChannel(engine.dartExecutor.binaryMessenger, "blackbook/emu"); channel = ch
        appCtx = ctx
        // v2.31: tell Dart when a controller connects or goes (auto-reconnect, disconnect warnings)
        try {
            (ctx.getSystemService(Context.INPUT_SERVICE) as android.hardware.input.InputManager).registerInputDeviceListener(object : android.hardware.input.InputManager.InputDeviceListener {
                override fun onInputDeviceAdded(id: Int) { val d = android.view.InputDevice.getDevice(id) ?: return; if (!d.isVirtual && isPad(d.sources)) channel?.invokeMethod("padsChanged", mapOf("event" to "added", "id" to d.descriptor, "name" to d.name)) }
                override fun onInputDeviceRemoved(id: Int) { hat.clear(id); val desc = known.remove(id) ?: return; portKeys.fill(0); portHat.fill(0); for (p in 0..3) send(p); channel?.invokeMethod("padsChanged", mapOf("event" to "removed", "id" to desc)) }
                override fun onInputDeviceChanged(id: Int) {}
            }, main)
        } catch (_: Throwable) {}
        ch.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "available" -> result.success(File(ctx.applicationInfo.nativeLibraryDir).list()?.filter { it.endsWith("_libretro.so") } ?: listOf<String>())
                    "loadCore" -> {
                        val so = File(ctx.applicationInfo.nativeLibraryDir, "lib${call.argument<String>("core")}.so")
                        if (!so.exists()) result.error("core", "Core not installed", null)
                        else result.success(nLoadCore(so.path).ifEmpty { null })
                    }
                    "options" -> result.success(nOptions())
                    "setOption" -> { nSetOption(call.argument<String>("key")!!, call.argument<String>("value")!!); result.success(true) }
                    "start" -> {
                        stop()
                        val t = engine.renderer.createSurfaceTexture()
                        t.surfaceTexture().setDefaultBufferSize(call.argument<Int>("w") ?: 240, call.argument<Int>("h") ?: 160)
                        val s = Surface(t.surfaceTexture())
                        sram = call.argument<String>("sram")!!
                        val av = nStart(call.argument<String>("rom")!!, call.argument<String>("sys")!!, call.argument<String>("saveDir")!!, sram, s)
                        if (av.isEmpty()) { s.release(); t.release(); result.error("start", "Could not start this game", null) }
                        else {
                            tex = t; surface = s
                            startAudio(JSONObject(av).optDouble("sampleRate", 32768.0).toInt())
                            result.success(mapOf("texture" to t.id(), "av" to av))
                        }
                    }
                    "stop" -> { stop(); result.success(true) }
                    "pause" -> { val p = call.argument<Boolean>("on") == true; nPause(p); muted = p; result.success(p) }
                    "speed" -> { nSpeed(call.argument<Int>("x") ?: 1); result.success(true) }
                    "analog" -> { nAnalog(call.argument<Int>("port") ?: 0, call.argument<Int>("v") ?: 0x80808080.toInt()); result.success(null) }
                    "portDevice" -> { nPortDevice(call.argument<Int>("port") ?: 0, call.argument<Int>("dev") ?: 1); result.success(null) }
                    "input" -> { val pt = (call.argument<Int>("port") ?: 0).coerceIn(0, 3); dartMask[pt] = call.argument<Int>("mask") ?: 0; send(pt); result.success(null) }
                    "reset" -> { nReset(); result.success(true) }
                    "saveSram" -> result.success(nSaveSram(sram))
                    "saveState" -> result.success(nSaveState(call.argument<String>("path")!!))
                    "loadState" -> result.success(nLoadState(call.argument<String>("path")!!))
                    "linkSupported" -> result.success(nLinkSupported())
                    "pads" -> result.success(pads())
                    // v2.31 controller system
                    "padProfiles" -> {
                        val m = call.argument<Map<String, Map<String, Any?>>>("p") ?: emptyMap()
                        profiles = m.mapValues { (_, v) -> Profile.of(v) }
                        kbPort = call.argument<Int>("kbPort") ?: -1
                        kbMap = (call.argument<Map<String, Int>>("kb") ?: emptyMap()).mapKeys { it.key.toInt() }
                        joinMode = call.argument<Boolean>("join") == true
                        result.success(null)
                    }
                    "padRaw" -> { padRaw = call.argument<Boolean>("on") == true; result.success(padRaw) }
                    "padBattery" -> result.success(battery())
                    "btSettings" -> result.success(try { ctx.startActivity(android.content.Intent(android.provider.Settings.ACTION_BLUETOOTH_SETTINGS).addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)); true } catch (_: Exception) { false })
                    "padPorts" -> { padPorts = (call.argument<Map<String, Int>>("ports") ?: emptyMap()).filterValues { it in 0..3 }; result.success(null) }
                    "padTest" -> { padTesting = call.argument<Boolean>("on") == true; result.success(padTesting) }
                    "twoPlayers" -> { twoPlayers = call.argument<Boolean>("on") == true; result.success(twoPlayers) }
                    "linkAttach" -> { val r = nLinkAttach(call.argument<Int>("role") ?: 0, call.argument<Int>("mode") ?: 0); if (r == 0) startLinkPump(); result.success(r) }
                    "linkDetach" -> { stopLinkPump(); nLinkDetach(); result.success(true) }
                    "linkRx" -> { nLinkRx(call.argument<ByteArray>("b")!!); result.success(null) }
                    "linkStats" -> result.success(nLinkStats().toList())
                    else -> result.notImplemented()
                }
            } catch (e: Throwable) { result.error("emu", e.message, null) }
        }
    }

    private fun startAudio(rate: Int) {
        audioOn = true; muted = false
        audio = Thread {
          try {
            val min = AudioTrack.getMinBufferSize(rate, AudioFormat.CHANNEL_OUT_STEREO, AudioFormat.ENCODING_PCM_16BIT)
            val track = AudioTrack.Builder()
                .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_GAME).setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build())
                .setAudioFormat(AudioFormat.Builder().setSampleRate(rate).setChannelMask(AudioFormat.CHANNEL_OUT_STEREO).setEncoding(AudioFormat.ENCODING_PCM_16BIT).build())
                .setBufferSizeInBytes(maxOf(min, rate / 10 * 4)).setTransferMode(AudioTrack.MODE_STREAM).build()
            track.play()
            val buf = ShortArray(1024)
            while (audioOn) {
                val n = nAudio(buf)
                if (n > 0 && !muted) track.write(buf, 0, n) else Thread.sleep(4)
            }
            track.stop(); track.release()
          } catch (e: Throwable) {
            // No audio device: keep draining so the ring buffer never matters, game still plays silently.
            android.util.Log.w("bbemu", "audio off: ${e.message}")
            val buf = ShortArray(1024)
            while (audioOn) { if (nAudio(buf) == 0) Thread.sleep(8) }
          }
        }.apply { name = "bbemu-audio"; start() }
    }

    /** Moves the core's outgoing link records to Dart (which sends them over Crew Link). */
    private fun startLinkPump() {
        stopLinkPump(); linkOn = true
        linkThread = Thread {
            while (linkOn) {
                val b = nLinkTake(50) ?: continue
                main.post { channel?.invokeMethod("linkTx", b) }
            }
        }.apply { name = "bbemu-link"; start() }
    }
    private fun stopLinkPump() { linkOn = false; linkThread?.join(200); linkThread = null }

    // ---- v2.22 local player 2: the second gamepad's buttons go straight to port 1 ----
    @Volatile var twoPlayers = false
    private var p1Device = -1
    private var p2Device = -1
    private var p2Keys = 0
    private var p2Hat = 0
    private val padMap = mapOf(
        // v2.31: by position like player 1 (bottom face button = B, right = A, left = Y, top = X); before, players 2-4 had A/B swapped
        android.view.KeyEvent.KEYCODE_BUTTON_A to 0, android.view.KeyEvent.KEYCODE_BUTTON_B to 8, android.view.KeyEvent.KEYCODE_BUTTON_X to 1,
        android.view.KeyEvent.KEYCODE_BUTTON_Y to 9, android.view.KeyEvent.KEYCODE_BUTTON_L1 to 10, android.view.KeyEvent.KEYCODE_BUTTON_R1 to 11,
        android.view.KeyEvent.KEYCODE_BUTTON_L2 to 12, android.view.KeyEvent.KEYCODE_BUTTON_R2 to 13, android.view.KeyEvent.KEYCODE_BUTTON_START to 3,
        android.view.KeyEvent.KEYCODE_BUTTON_SELECT to 2, android.view.KeyEvent.KEYCODE_DPAD_UP to 4, android.view.KeyEvent.KEYCODE_DPAD_DOWN to 5,
        android.view.KeyEvent.KEYCODE_DPAD_LEFT to 6, android.view.KeyEvent.KEYCODE_DPAD_RIGHT to 7,
        android.view.KeyEvent.KEYCODE_BUTTON_THUMBL to 14, android.view.KeyEvent.KEYCODE_BUTTON_THUMBR to 15)
    private fun isPad(src: Int) = (src and android.view.InputDevice.SOURCE_GAMEPAD) == android.view.InputDevice.SOURCE_GAMEPAD ||
        (src and android.view.InputDevice.SOURCE_JOYSTICK) == android.view.InputDevice.SOURCE_JOYSTICK
    // ---- v2.28 up to four local players: each pad (by its stable InputDevice descriptor) is given a port 0..3 by Dart.
    // Port 0 keeps going through Flutter (on-screen mapping, pause button); ports 1-3 go straight to the core.
    @Volatile var padPorts: Map<String, Int> = emptyMap()
    @Volatile var padTesting = false
    private val portKeys = IntArray(4)
    private val portHat = IntArray(4)
    private fun pads(): List<Map<String, Any>> = android.view.InputDevice.getDeviceIds().toList().mapNotNull { id ->
        val d = android.view.InputDevice.getDevice(id) ?: return@mapNotNull null
        if (d.isVirtual || !isPad(d.sources)) return@mapNotNull null
        known[id] = d.descriptor
        mapOf("id" to d.descriptor, "name" to d.name, "external" to (if (android.os.Build.VERSION.SDK_INT >= 29) d.isExternal else true), "vendor" to d.vendorId, "product" to d.productId, "bus" to bus(d))
    }.distinctBy { it["id"] }.take(8)

    // ---- v2.31: profiles (mapping, deadzone, stick fixes), keyboard player, press to join, raw input, battery ----
    class Profile(val keys: Map<Int, Int>, val dead: Float, val invLY: Boolean, val invRY: Boolean, val rsRx: Boolean, val stickDpad: Boolean) {
        companion object {
            fun of(v: Map<String, Any?>) = Profile(
                ((v["keys"] as? Map<*, *>) ?: emptyMap<Any, Any>()).entries.associate { (it.key.toString().toInt()) to (it.value as Number).toInt() },
                ((v["dead"] as? Number)?.toFloat() ?: .15f).coerceIn(0f, .6f), v["invLY"] == true, v["invRY"] == true, v["rsRx"] == true, v["stickDpad"] != false)
        }
    }
    @Volatile var profiles: Map<String, Profile> = emptyMap()
    @Volatile var kbPort = -1
    @Volatile var kbMap: Map<Int, Int> = emptyMap()
    @Volatile var joinMode = false
    @Volatile var padRaw = false
    private val dartMask = IntArray(4)
    private val known = HashMap<Int, String>()
    private var appCtx: Context? = null
    private var lastAxes = 0L
    private val joinAsked = HashSet<String>()
    private fun send(port: Int) { if (tex != null) nInput(port, dartMask[port] or portKeys[port] or portHat[port]) }
    private fun bus(d: android.view.InputDevice): String {
        val usb = try { (appCtx?.getSystemService(Context.USB_SERVICE) as? android.hardware.usb.UsbManager)?.deviceList?.values?.any { it.vendorId == d.vendorId && it.productId == d.productId } == true } catch (_: Throwable) { false }
        return if (usb) "usb" else if (android.os.Build.VERSION.SDK_INT >= 29 && !d.isExternal) "built-in" else "bluetooth"
    }
    private fun battery(): List<Map<String, Any>> = android.view.InputDevice.getDeviceIds().toList().mapNotNull { id ->
        val d = android.view.InputDevice.getDevice(id) ?: return@mapNotNull null
        if (d.isVirtual || !isPad(d.sources) || android.os.Build.VERSION.SDK_INT < 31) return@mapNotNull null
        val b = d.batteryState
        if (!b.isPresent) null else mapOf("id" to d.descriptor, "level" to b.capacity.toDouble(), "charging" to (b.status == android.hardware.BatteryState.STATUS_CHARGING))
    }.distinctBy { it["id"] }
    private fun keyFor(e: android.view.KeyEvent): Int? = (e.device?.descriptor?.let { profiles[it] }?.keys ?: padMap)[e.keyCode]
    private fun portOf(dev: android.view.InputDevice?): Int? = dev?.let { padPorts[it.descriptor] }

    // ---- v2.31.1 hat D-pad → key presses ----
    const val SYNTH = 0x7f31 // scan code marking our own D-pad / touchpad key events
    val hat = HatDpad.State()
    private fun synth(dev: android.view.InputDevice?, devId: Int, code: Int, down: Boolean, src: Int): android.view.KeyEvent {
        val t = android.os.SystemClock.uptimeMillis()
        return android.view.KeyEvent(t, t, if (down) android.view.KeyEvent.ACTION_DOWN else android.view.KeyEvent.ACTION_UP, code, 0, 0, devId, SYNTH, 0, src)
    }
    /** Hat axes of a joystick motion event as D-pad key events (diagonals, releases); empty if nothing changed. */
    fun hatKeys(e: android.view.MotionEvent): List<android.view.KeyEvent> {
        if ((e.source and android.view.InputDevice.SOURCE_JOYSTICK) != android.view.InputDevice.SOURCE_JOYSTICK || e.action != android.view.MotionEvent.ACTION_MOVE) return emptyList()
        val d = e.device ?: return emptyList()
        if (d.getMotionRange(android.view.MotionEvent.AXIS_HAT_X) == null && d.getMotionRange(android.view.MotionEvent.AXIS_HAT_Y) == null) return emptyList()
        return hat.hat(e.deviceId, e.getAxisValue(android.view.MotionEvent.AXIS_HAT_X), e.getAxisValue(android.view.MotionEvent.AXIS_HAT_Y))
            .map { (c, down) -> synth(d, e.deviceId, c, down, android.view.InputDevice.SOURCE_GAMEPAD or android.view.InputDevice.SOURCE_DPAD or android.view.InputDevice.SOURCE_JOYSTICK) }
    }
    /** DualSense / DualShock 4 touch-pad click: Android makes the touch pad its own device; its click becomes
     *  KEYCODE_BUTTON_16 from the controller itself (Select by default for these pads). */
    private var touchDown = false
    fun touchpadClick(e: android.view.MotionEvent): android.view.KeyEvent? {
        if ((e.source and android.view.InputDevice.SOURCE_TOUCHPAD) != android.view.InputDevice.SOURCE_TOUCHPAD && (e.source and android.view.InputDevice.SOURCE_MOUSE) != android.view.InputDevice.SOURCE_MOUSE) return null
        val d = e.device ?: return null
        if (d.vendorId != 0x054c || !d.name.contains("Touchpad", ignoreCase = true)) return null
        val down = when (e.actionMasked) { android.view.MotionEvent.ACTION_BUTTON_PRESS -> true; android.view.MotionEvent.ACTION_BUTTON_RELEASE -> false; else -> return null }
        if (down == touchDown) return null
        touchDown = down
        val padName = d.name.replace(Regex("\\s*Touchpad", RegexOption.IGNORE_CASE), "")
        val pad = android.view.InputDevice.getDeviceIds().toList().mapNotNull { android.view.InputDevice.getDevice(it) }.firstOrNull { it.id != d.id && it.vendorId == 0x054c && isPad(it.sources) && (it.name == padName || it.productId == d.productId) } ?: return null
        return synth(pad, pad.id, android.view.KeyEvent.KEYCODE_BUTTON_16, down, android.view.InputDevice.SOURCE_GAMEPAD)
    }

    /** All controller keys come here first. True = handled natively (raw / test mode, a player's pad or the keyboard player). */
    fun padKey(e: android.view.KeyEvent): Boolean {
        val down = e.action == android.view.KeyEvent.ACTION_DOWN
        // v2.31.1: a pad that sends both hat motion and D-pad keys: the second copy of a press is dropped
        if (e.scanCode != SYNTH && e.repeatCount == 0 && isPad(e.source) && !hat.key(e.deviceId, e.keyCode, down)) return true
        if (!isPad(e.source)) {
            // v2.31 keyboard player
            if (kbPort < 0 || tex == null || (e.source and android.view.InputDevice.SOURCE_KEYBOARD) == 0) return false
            val id = kbMap[e.keyCode] ?: return false
            portKeys[kbPort] = if (down) portKeys[kbPort] or (1 shl id) else portKeys[kbPort] and (1 shl id).inv()
            send(kbPort); return true
        }
        if (padRaw) {
            if (e.repeatCount == 0) main.post { channel?.invokeMethod("padRawKey", mapOf("id" to (e.device?.descriptor ?: ""), "code" to e.keyCode, "down" to down)) }
            return true
        }
        if (padTesting) {
            if (e.repeatCount == 0) main.post { channel?.invokeMethod("padKey", mapOf("id" to (e.device?.descriptor ?: ""), "k" to (keyFor(e) ?: -1), "down" to down)) }
            return true
        }
        if (tex == null) return false
        // the Home / Mode button opens the pause panel in the app
        if (e.keyCode == android.view.KeyEvent.KEYCODE_BUTTON_MODE || e.keyCode == android.view.KeyEvent.KEYCODE_BACK) return false
        val desc = e.device?.descriptor ?: ""
        val port = portOf(e.device)
        if (port == null) {
            // v2.31 press to join: a pad without a player asks once, on a button press
            if (joinMode) { if (down && joinAsked.add(desc)) main.post { channel?.invokeMethod("padJoin", mapOf("id" to desc, "name" to (e.device?.name ?: "Controller"))) }; return true }
            return player2Key(e)
        }
        val id = keyFor(e) ?: return true
        portKeys[port] = if (down) portKeys[port] or (1 shl id) else portKeys[port] and (1 shl id).inv()
        // Start + Select together: pause panel
        if (down && (portKeys[port] and 0xC) == 0xC) main.post { channel?.invokeMethod("padMenu", null) }
        send(port); return true
    }
    fun padMotion(e: android.view.MotionEvent): Boolean {
        if (!isPad(e.source)) return false
        if (padRaw) {
            val now = android.os.SystemClock.uptimeMillis()
            if (now - lastAxes > 33) { lastAxes = now
                val ax = HashMap<String, Double>()
                for (r in e.device?.motionRanges ?: emptyList()) ax[android.view.MotionEvent.axisToString(r.axis).removePrefix("AXIS_")] = e.getAxisValue(r.axis).toDouble()
                main.post { channel?.invokeMethod("padRawAxes", mapOf("id" to (e.device?.descriptor ?: ""), "axes" to ax)) }
            }
            return true
        }
        if (tex == null) return false
        val port = portOf(e.device) ?: return player2Motion(e)
        val pr = e.device?.descriptor?.let { profiles[it] }
        val dz = maxOf(pr?.dead ?: .15f, .35f)
        // v2.31.1: the hat D-pad now arrives as D-pad keys (hatKeys); only the left stick moves like a D-pad here
        val stick = pr?.stickDpad != false
        val x = if (!stick) 0f else e.getAxisValue(android.view.MotionEvent.AXIS_X)
        val y = if (!stick) 0f else e.getAxisValue(android.view.MotionEvent.AXIS_Y) * (if (pr?.invLY == true) -1f else 1f)
        val t = maxOf(dz, .5f)
        portHat[port] = (if (y < -t) 1 shl 4 else 0) or (if (y > t) 1 shl 5 else 0) or (if (x < -t) 1 shl 6 else 0) or (if (x > t) 1 shl 7 else 0)
        // analogue triggers as L2 / R2 for pads that report them as axes
        val lt = maxOf(e.getAxisValue(android.view.MotionEvent.AXIS_LTRIGGER), e.getAxisValue(android.view.MotionEvent.AXIS_BRAKE))
        val rt = maxOf(e.getAxisValue(android.view.MotionEvent.AXIS_RTRIGGER), e.getAxisValue(android.view.MotionEvent.AXIS_GAS))
        portHat[port] = portHat[port] or (if (lt > .5f) 1 shl 12 else 0) or (if (rt > .5f) 1 shl 13 else 0)
        send(port); return true
    }

    /** True if the event belonged to player 2 and was handled here. */
    fun player2Key(e: android.view.KeyEvent): Boolean {
        if (!twoPlayers || tex == null || !isPad(e.source)) return false
        if (p1Device == -1 || p1Device == e.deviceId) { p1Device = e.deviceId; return false }
        if (p2Device == -1) p2Device = e.deviceId
        if (e.deviceId != p2Device) return false
        val id = padMap[e.keyCode] ?: return true
        p2Keys = if (e.action == android.view.KeyEvent.ACTION_DOWN) p2Keys or (1 shl id) else p2Keys and (1 shl id).inv()
        nInput(1, p2Keys or p2Hat); return true
    }
    /// v2.23: controller sticks → libretro analogue (PS1 DualShock). Player 2's controller when two players are on.
    /// Never consumes the event, so Flutter still sees player 1's d-pad / stick for the on-screen mapping.
    fun analogMotion(e: android.view.MotionEvent) {
        if (tex == null || padRaw || !isPad(e.source) || e.action != android.view.MotionEvent.ACTION_MOVE) return
        val port = portOf(e.device) ?: if (twoPlayers && p2Device != -1 && e.deviceId == p2Device) 1 else 0
        nAnalog(port, packSticks(e, e.device?.descriptor?.let { profiles[it] }))
    }
    /// v2.31: radial deadzone, rescaled so small moves still register past it; Y inverts; right stick on Z/RZ or RX/RY.
    private fun packSticks(e: android.view.MotionEvent, pr: Profile?): Int {
        val dz = pr?.dead ?: .15f
        fun stick(ax: Int, ay: Int, inv: Boolean): Pair<Int, Int> {
            var x = e.getAxisValue(ax).coerceIn(-1f, 1f); var y = e.getAxisValue(ay).coerceIn(-1f, 1f) * (if (inv) -1f else 1f)
            val m = kotlin.math.sqrt(x * x + y * y)
            if (m < dz) { x = 0f; y = 0f } else { val k = ((m - dz) / (1f - dz)).coerceAtMost(1f) / m; x *= k; y *= k }
            fun b(v: Float) = ((v * 127f).toInt() + 128).coerceIn(0, 255)
            return b(x) to b(y)
        }
        val (lx, ly) = stick(android.view.MotionEvent.AXIS_X, android.view.MotionEvent.AXIS_Y, pr?.invLY == true)
        val rx0 = if (pr?.rsRx == true) android.view.MotionEvent.AXIS_RX else android.view.MotionEvent.AXIS_Z
        val ry0 = if (pr?.rsRx == true) android.view.MotionEvent.AXIS_RY else android.view.MotionEvent.AXIS_RZ
        val (rx, ry) = stick(rx0, ry0, pr?.invRY == true)
        return lx or (ly shl 8) or (rx shl 16) or (ry shl 24)
    }

    fun player2Motion(e: android.view.MotionEvent): Boolean {
        if (!twoPlayers || tex == null || !isPad(e.source) || p1Device == -1 || e.deviceId == p1Device) return false
        if (p2Device == -1) p2Device = e.deviceId
        if (e.deviceId != p2Device) return false
        // v2.31.1: hat D-pad arrives as keys (hatKeys → player2Key); the stick still steers
        val x = e.getAxisValue(android.view.MotionEvent.AXIS_X)
        val y = e.getAxisValue(android.view.MotionEvent.AXIS_Y)
        p2Hat = (if (y < -.5f) 1 shl 4 else 0) or (if (y > .5f) 1 shl 5 else 0) or (if (x < -.5f) 1 shl 6 else 0) or (if (x > .5f) 1 shl 7 else 0)
        nInput(1, p2Keys or p2Hat); return true
    }

    private fun stop() {
        stopLinkPump()
        p1Device = -1; p2Device = -1; p2Keys = 0; p2Hat = 0; portKeys.fill(0); portHat.fill(0); dartMask.fill(0); joinAsked.clear()
        audioOn = false; audio?.join(500); audio = null
        if (tex != null) nStop(sram)
        surface?.release(); surface = null
        tex?.release(); tex = null
    }
}
