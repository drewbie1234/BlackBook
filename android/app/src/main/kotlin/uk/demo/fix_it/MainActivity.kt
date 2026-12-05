package uk.demo.fix_it

import android.app.DownloadManager
import android.content.ContentValues
import android.content.Intent
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

// FragmentActivity is required by local_auth (biometric prompt).
class MainActivity : FlutterFragmentActivity() {
    private var mcLock: android.net.wifi.WifiManager.MulticastLock? = null
    private var pendingSaveAs: android.util.Pair<String, MethodChannel.Result>? = null
    private val CREATE_DOC = 7710
    // v2.22: a second game controller drives player 2 directly (local two-player); the first stays with Flutter.
    override fun dispatchKeyEvent(event: android.view.KeyEvent): Boolean =
        if (EmuHost.padKey(event)) true else super.dispatchKeyEvent(event)
    // v2.31.1: hat D-pads (DualSense / DualShock 4) become D-pad key presses here, so they reach the native players,
    // Test input, the mapping wizard and Flutter (player 1) exactly like a pad that sends KEYCODE_DPAD_*.
    override fun dispatchGenericMotionEvent(event: android.view.MotionEvent): Boolean {
        for (k in EmuHost.hatKeys(event)) dispatchKeyEvent(k)
        EmuHost.touchpadClick(event)?.let { dispatchKeyEvent(it); return true }
        return if (EmuHost.padMotion(event.also { EmuHost.analogMotion(it) })) true else super.dispatchGenericMotionEvent(event)
    }
    @Deprecated("Activity result for the external-game picker")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == CREATE_DOC) {
            val pending = pendingSaveAs
            pendingSaveAs = null
            if (pending == null) return
            if (resultCode != RESULT_OK || data?.data == null) { pending.second.success(null); return }
            val uri = data.data!!
            val src = pending.first
            Thread {
                try {
                    contentResolver.openOutputStream(uri)!!.use { out ->
                        java.io.FileInputStream(src).use { inp -> inp.copyTo(out, 1 shl 16) }
                    }
                    runOnUiThread { pending.second.success(uri.lastPathSegment ?: "file") }
                } catch (e: Exception) {
                    runOnUiThread { pending.second.error("save_failed", e.message ?: "Downloads write failed", null) }
                }
            }.start()
            return
        }
        if (ExtEmu.onResult(this, requestCode, resultCode, data)) return
        super.onActivityResult(requestCode, resultCode, data)
    }
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        EmuHost.register(flutterEngine, applicationContext) // v2.19 libretro host
        ExtEmu.register(flutterEngine, this) // v2.26 external emulators
        // v2.10: vault key bound to biometrics. A Keystore AES-GCM key that only works after a strong biometric
        // (BiometricPrompt + CryptoObject) wraps the vault data key; enrolling a new fingerprint invalidates it.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fixit/biokey").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "wrap" -> bioCipher(true, null, result) { c -> val ct = c.doFinal(call.argument<ByteArray>("key")!!); c.iv + ct }
                    "unwrap" -> {
                        val blob = call.argument<ByteArray>("blob")!!
                        bioCipher(false, blob.copyOfRange(0, 12), result) { c -> c.doFinal(blob.copyOfRange(12, blob.size)) }
                    }
                    "clear" -> { java.security.KeyStore.getInstance("AndroidKeyStore").apply { load(null) }.deleteEntry(BIO_ALIAS); result.success(true) }
                    else -> result.notImplemented()
                }
            } catch (e: android.security.keystore.KeyPermanentlyInvalidatedException) {
                result.error("invalidated", "Fingerprints changed. Use your passcode", null)
            } catch (e: Exception) {
                result.error("biokey", e.message, null)
            }
        }
        // v2.10: FLAG_SECURE while the vault is unlocked: no screenshots / screen recording, and a blank recent-apps preview.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fixit/secure").setMethodCallHandler { call, result ->
            if (call.method == "set") {
                val on = call.argument<Boolean>("on") == true
                runOnUiThread {
                    if (on) window.addFlags(android.view.WindowManager.LayoutParams.FLAG_SECURE)
                    else window.clearFlags(android.view.WindowManager.LayoutParams.FLAG_SECURE)
                    if (Build.VERSION.SDK_INT >= 33) setRecentsScreenshotEnabled(!on)
                }
                result.success(on)
            } else result.notImplemented()
        }
        // v2.37 Team Link: Android version + switches for the checks, a multicast lock so Wi-Fi discovery packets
        // aren't dropped (Samsung drops them in power saving), the battery settings page (a link only, no exemption
        // request) and keep-screen-on while a join is in progress.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fixit/teamlink").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "status" -> {
                        val pm = getSystemService(POWER_SERVICE) as android.os.PowerManager
                        val wm = applicationContext.getSystemService(WIFI_SERVICE) as android.net.wifi.WifiManager
                        val lm = getSystemService(LOCATION_SERVICE) as android.location.LocationManager
                        val loc = if (Build.VERSION.SDK_INT >= 28) lm.isLocationEnabled else lm.isProviderEnabled(android.location.LocationManager.GPS_PROVIDER)
                        result.success(mapOf("sdk" to Build.VERSION.SDK_INT, "maker" to Build.MANUFACTURER,
                            "batteryFree" to pm.isIgnoringBatteryOptimizations(packageName),
                            "wifiOn" to wm.isWifiEnabled, "locationOn" to loc, "powerSave" to pm.isPowerSaveMode))
                    }
                    // v2.38.2: each Nearby permission as Android itself reports it (an "Approximate" Location grant is a grant).
                    "perms" -> {
                        fun ok(p: String) = checkSelfPermission(p) == android.content.pm.PackageManager.PERMISSION_GRANTED
                        val m = HashMap<String, Boolean>()
                        m["coarse"] = ok(android.Manifest.permission.ACCESS_COARSE_LOCATION)
                        m["fine"] = ok(android.Manifest.permission.ACCESS_FINE_LOCATION)
                        if (Build.VERSION.SDK_INT >= 31) {
                            m["scan"] = ok(android.Manifest.permission.BLUETOOTH_SCAN)
                            m["advertise"] = ok(android.Manifest.permission.BLUETOOTH_ADVERTISE)
                            m["connect"] = ok(android.Manifest.permission.BLUETOOTH_CONNECT)
                        }
                        if (Build.VERSION.SDK_INT >= 33) m["wifi"] = ok(android.Manifest.permission.NEARBY_WIFI_DEVICES)
                        result.success(m)
                    }
                    // v2.38.2: keep the app, CPU and Wi-Fi radio awake while a team link is open (foreground service).
                    "hold" -> {
                        val on = call.argument<Boolean>("on") == true
                        val i = Intent(this, LinkService::class.java).putExtra("who", call.argument<String>("who") ?: "")
                        var started = on
                        try {
                            if (on) { if (Build.VERSION.SDK_INT >= 26) startForegroundService(i) else startService(i) } else stopService(i)
                        } catch (e: Exception) { started = false } // Android can refuse a background start; the link still works
                        result.success(started)
                    }
                    // v2.38.3: a notification that opens the app (an incoming offer while Black Book is in the background)
                    "notify" -> {
                        val nm = getSystemService(NOTIFICATION_SERVICE) as android.app.NotificationManager
                        val b: android.app.Notification.Builder
                        if (Build.VERSION.SDK_INT >= 26) {
                            nm.createNotificationChannel(android.app.NotificationChannel("teamlink_offers", "Team transfers", android.app.NotificationManager.IMPORTANCE_HIGH))
                            b = android.app.Notification.Builder(this, "teamlink_offers")
                        } else {
                            @Suppress("DEPRECATION") b = android.app.Notification.Builder(this)
                        }
                        b.setSmallIcon(android.R.drawable.stat_sys_download_done)
                            .setContentTitle(call.argument<String>("title") ?: "Team transfer")
                            .setContentText(call.argument<String>("text") ?: "")
                            .setAutoCancel(true)
                        packageManager.getLaunchIntentForPackage(packageName)?.let {
                            b.setContentIntent(android.app.PendingIntent.getActivity(this, 0, it, android.app.PendingIntent.FLAG_IMMUTABLE or android.app.PendingIntent.FLAG_UPDATE_CURRENT))
                        }
                        nm.notify(call.argument<Int>("id") ?: 4300, b.build())
                        result.success(true)
                    }
                    // v2.38.4: ongoing progress while a file arrives in the background (quiet: no sound, updates in place)
                    "progress" -> {
                        val nm = getSystemService(NOTIFICATION_SERVICE) as android.app.NotificationManager
                        val b: android.app.Notification.Builder
                        if (Build.VERSION.SDK_INT >= 26) {
                            nm.createNotificationChannel(android.app.NotificationChannel("teamlink_progress", "Team transfer progress", android.app.NotificationManager.IMPORTANCE_LOW))
                            b = android.app.Notification.Builder(this, "teamlink_progress")
                        } else {
                            @Suppress("DEPRECATION") b = android.app.Notification.Builder(this)
                        }
                        b.setSmallIcon(android.R.drawable.stat_sys_download)
                            .setContentTitle(call.argument<String>("title") ?: "Receiving")
                            .setContentText(call.argument<String>("text") ?: "")
                            .setOngoing(true).setOnlyAlertOnce(true)
                            .setProgress(call.argument<Int>("max") ?: 100, call.argument<Int>("value") ?: 0, false)
                        packageManager.getLaunchIntentForPackage(packageName)?.let {
                            b.setContentIntent(android.app.PendingIntent.getActivity(this, 0, it, android.app.PendingIntent.FLAG_IMMUTABLE or android.app.PendingIntent.FLAG_UPDATE_CURRENT))
                        }
                        nm.notify(call.argument<Int>("id") ?: 5300, b.build())
                        result.success(true)
                    }
                    "cancelNotify" -> {
                        (getSystemService(NOTIFICATION_SERVICE) as android.app.NotificationManager).cancel(call.argument<Int>("id") ?: 4300)
                        result.success(true)
                    }
                    "multicast" -> {
                        val on = call.argument<Boolean>("on") == true
                        val wm = applicationContext.getSystemService(WIFI_SERVICE) as android.net.wifi.WifiManager
                        if (on && mcLock == null) mcLock = wm.createMulticastLock("blackbook-teamlink").apply { setReferenceCounted(false); acquire() }
                        if (!on) { mcLock?.release(); mcLock = null }
                        result.success(on)
                    }
                    "battery" -> { startActivity(Intent(android.provider.Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)); result.success(true) }
                    "screenOn" -> {
                        val on = call.argument<Boolean>("on") == true
                        runOnUiThread { if (on) window.addFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON) else window.clearFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON) }
                        result.success(on)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) { result.error("teamlink", e.message, null) }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fixit/downloads").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "save" -> {
                        val name = call.argument<String>("name")!!
                        val mime = call.argument<String>("mime") ?: "application/octet-stream"
                        val bytes = call.argument<ByteArray>("bytes")!!
                        val sub = call.argument<String>("sub") ?: "Black Book"
                        result.success(save(name, mime, bytes, sub))
                    }
                    "savePath" -> {
                        val name = call.argument<String>("name")!!
                        val mime = call.argument<String>("mime") ?: "application/octet-stream"
                        val path = call.argument<String>("path")!!
                        val sub = call.argument<String>("sub") ?: "Black Book"
                        Thread {
                            try { runOnUiThread { result.success(saveFromPath(name, mime, path, sub)) } }
                            catch (e: Exception) { runOnUiThread { result.error("save_failed", e.message ?: "Downloads write failed", null) } }
                        }.start()
                    }
                    "saveAsPath" -> {
                        pendingSaveAs?.second?.success(null)
                        pendingSaveAs = android.util.Pair(call.argument<String>("path")!!, result)
                        val i = Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
                            .setType(call.argument<String>("mime") ?: "application/octet-stream")
                            .putExtra(Intent.EXTRA_TITLE, call.argument<String>("name")!!)
                        @Suppress("DEPRECATION") startActivityForResult(i, CREATE_DOC)
                    }
                    // v2.38.1: foreground service for a running backup (offline; ongoing notification with progress)
                    "bgStart" -> {
                        try {
                            val i = Intent(this, BackupService::class.java)
                                .putExtra("text", call.argument<String>("text") ?: "Backing up…")
                                .putExtra("pct", call.argument<Int>("pct") ?: -1)
                            androidx.core.content.ContextCompat.startForegroundService(this, i)
                            result.success(true)
                        } catch (e: Exception) { result.success(false) }
                    }
                    "bgStop" -> {
                        try { stopService(Intent(this, BackupService::class.java)) } catch (e: Exception) {}
                        result.success(true)
                    }
                    "restart" -> {
                        result.success(true)
                        val launch = packageManager.getLaunchIntentForPackage(packageName)!!
                        startActivity(Intent.makeRestartActivityTask(launch.component))
                        Runtime.getRuntime().exit(0)
                    }
                    "open" -> {
                        startActivity(Intent(DownloadManager.ACTION_VIEW_DOWNLOADS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        result.success(true)
                    }
                    "list" -> result.success(listFixit(call.argument<String>("sub") ?: "Black Book"))
                    "read" -> {
                        val id = call.argument<String>("id")!!
                        val bytes = if (id.startsWith("content://")) contentResolver.openInputStream(android.net.Uri.parse(id))!!.use { it.readBytes() } else File(id).readBytes()
                        result.success(bytes)
                    }
                    "readToPath" -> {
                        val id = call.argument<String>("id")!!
                        val dest = File(call.argument<String>("dest")!!)
                        Thread {
                            try {
                                val inp = if (id.startsWith("content://")) contentResolver.openInputStream(android.net.Uri.parse(id))!! else File(id).inputStream()
                                inp.use { i -> dest.outputStream().use { o -> i.copyTo(o, 1 shl 16) } }
                                runOnUiThread { result.success(dest.absolutePath) }
                            } catch (e: Exception) { runOnUiThread { result.error("save_failed", e.message, null) } }
                        }.start()
                    }
                    // v2.8.1 Quick email: opens the mail app pre-filled (to, subject, text, attachment). Nothing is sent by the app.
                    "email" -> {
                        val name = call.argument<String>("name")!!
                        val mime = call.argument<String>("mime") ?: "application/octet-stream"
                        val dir = File(cacheDir, "email").apply { mkdirs() }
                        dir.listFiles()?.forEach { it.delete() }
                        val f = File(dir, name).apply { writeBytes(call.argument<ByteArray>("bytes")!!) }
                        val uri = androidx.core.content.FileProvider.getUriForFile(this, "$packageName.fixit.files", f)
                        val send = Intent(Intent.ACTION_SEND).apply {
                            type = mime
                            putExtra(Intent.EXTRA_EMAIL, (call.argument<List<String>>("to") ?: emptyList()).toTypedArray())
                            putExtra(Intent.EXTRA_SUBJECT, call.argument<String>("subject") ?: "")
                            putExtra(Intent.EXTRA_TEXT, call.argument<String>("text") ?: "")
                            putExtra(Intent.EXTRA_STREAM, uri)
                            clipData = android.content.ClipData.newRawUri(name, uri)
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        startActivity(Intent.createChooser(send, "Email with…").addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("save_failed", e.message, null)
            }
        }
    }

    /** .blackbook (and older .fettle / .fixit) files in Downloads/<sub>: MediaStore on Android 10+ (files this app saved, or readable ones), direct listing before. */
    private fun listFixit(sub: String): List<Map<String, Any>> {
        val out = mutableListOf<Map<String, Any>>()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val col = MediaStore.Downloads.EXTERNAL_CONTENT_URI
            val proj = arrayOf(MediaStore.Downloads._ID, MediaStore.Downloads.DISPLAY_NAME, MediaStore.Downloads.SIZE, MediaStore.Downloads.DATE_MODIFIED, MediaStore.Downloads.RELATIVE_PATH)
            val sel = "${MediaStore.Downloads.RELATIVE_PATH} LIKE ? AND (${MediaStore.Downloads.DISPLAY_NAME} LIKE ? OR ${MediaStore.Downloads.DISPLAY_NAME} LIKE ? OR ${MediaStore.Downloads.DISPLAY_NAME} LIKE ?)"
            contentResolver.query(col, proj, sel, arrayOf(Environment.DIRECTORY_DOWNLOADS + "/" + sub + "%", "%.blackbook", "%.fettle", "%.fixit"), "${MediaStore.Downloads.DATE_MODIFIED} DESC")?.use { c ->
                while (c.moveToNext()) {
                    val uri = android.content.ContentUris.withAppendedId(col, c.getLong(0))
                    out.add(mapOf("id" to uri.toString(), "name" to c.getString(1), "size" to c.getLong(2), "modified" to c.getLong(3) * 1000, "path" to (c.getString(4) ?: "") + c.getString(1)))
                }
            }
            return out
        }
        @Suppress("DEPRECATION")
        val dir = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS), sub)
        dir.listFiles()?.filter { it.name.endsWith(".blackbook") || it.name.endsWith(".fettle") || it.name.endsWith(".fixit") }?.sortedByDescending { it.lastModified() }?.forEach {
            out.add(mapOf("id" to it.absolutePath, "name" to it.name, "size" to it.length(), "modified" to it.lastModified(), "path" to "Download/$sub/${it.name}"))
        }
        return out
    }

    /** Writes into the public Downloads/<sub> folder. MediaStore on Android 10+, direct file before that. */
    private fun save(name: String, mime: String, bytes: ByteArray, sub: String): String {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, name)
                put(MediaStore.Downloads.MIME_TYPE, mime)
                put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/" + sub)
                put(MediaStore.Downloads.IS_PENDING, 1)
            }
            val uri = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values) ?: throw Exception("MediaStore insert failed")
            contentResolver.openOutputStream(uri)!!.use { it.write(bytes) }
            values.clear()
            values.put(MediaStore.Downloads.IS_PENDING, 0)
            contentResolver.update(uri, values, null, null)
            var finalName = name
            contentResolver.query(uri, arrayOf(MediaStore.Downloads.DISPLAY_NAME), null, null, null)?.use { c -> if (c.moveToFirst()) finalName = c.getString(0) }
            return "Download/$sub/$finalName"
        }
        @Suppress("DEPRECATION")
        val dir = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS), sub)
        dir.mkdirs()
        var f = File(dir, name)
        var n = 1
        while (f.exists()) { f = File(dir, name.substringBeforeLast('.') + " ($n)." + name.substringAfterLast('.')); n++ }
        f.writeBytes(bytes)
        return "Download/$sub/${f.name}"
    }

    /** v2.38: stream a file already on disk into Downloads/<sub> (no whole-file Binder copy). */
    private fun saveFromPath(name: String, mime: String, path: String, sub: String): String {
        val src = File(path)
        if (!src.exists()) throw Exception("The backup file is missing")
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, name)
                put(MediaStore.Downloads.MIME_TYPE, mime)
                put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/" + sub)
                put(MediaStore.Downloads.IS_PENDING, 1)
            }
            val uri = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values) ?: throw Exception("Downloads write failed")
            try {
                contentResolver.openOutputStream(uri)!!.use { out -> src.inputStream().use { inp -> inp.copyTo(out, 1 shl 16) } }
                values.clear()
                values.put(MediaStore.Downloads.IS_PENDING, 0)
                contentResolver.update(uri, values, null, null)
            } catch (e: Exception) {
                try { contentResolver.delete(uri, null, null) } catch (_: Exception) {}
                throw Exception("Downloads write failed: ${e.message}")
            }
            var finalName = name
            contentResolver.query(uri, arrayOf(MediaStore.Downloads.DISPLAY_NAME), null, null, null)?.use { c -> if (c.moveToFirst()) finalName = c.getString(0) }
            return "Download/$sub/$finalName"
        }
        @Suppress("DEPRECATION")
        val dir = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS), sub)
        dir.mkdirs()
        var f = File(dir, name)
        var n = 1
        while (f.exists()) { f = File(dir, name.substringBeforeLast('.') + " ($n)." + name.substringAfterLast('.')); n++ }
        src.copyTo(f, false)
        return "Download/$sub/${f.name}"
    }

    private val BIO_ALIAS = "fixit_vault_bio_v1"

    private fun bioKey(create: Boolean): javax.crypto.SecretKey {
        val ks = java.security.KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (ks.getKey(BIO_ALIAS, null) as? javax.crypto.SecretKey)?.let { if (!create) return it }
        if (!create) throw Exception("No biometric key")
        val p = android.security.keystore.KeyProperties.PURPOSE_ENCRYPT or android.security.keystore.KeyProperties.PURPOSE_DECRYPT
        val b = android.security.keystore.KeyGenParameterSpec.Builder(BIO_ALIAS, p)
            .setBlockModes(android.security.keystore.KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(android.security.keystore.KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .setUserAuthenticationRequired(true)
            .setInvalidatedByBiometricEnrollment(true)
        if (Build.VERSION.SDK_INT >= 30) b.setUserAuthenticationParameters(0, android.security.keystore.KeyProperties.AUTH_BIOMETRIC_STRONG)
        val g = javax.crypto.KeyGenerator.getInstance(android.security.keystore.KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        g.init(b.build())
        return g.generateKey()
    }

    /** Shows the biometric prompt bound to an AES-GCM cipher; [use] runs only after a successful strong biometric. */
    private fun bioCipher(encrypt: Boolean, iv: ByteArray?, result: MethodChannel.Result, use: (javax.crypto.Cipher) -> ByteArray) {
        val cipher = javax.crypto.Cipher.getInstance("AES/GCM/NoPadding")
        if (encrypt) cipher.init(javax.crypto.Cipher.ENCRYPT_MODE, bioKey(true))
        else cipher.init(javax.crypto.Cipher.DECRYPT_MODE, bioKey(false), javax.crypto.spec.GCMParameterSpec(128, iv))
        val prompt = androidx.biometric.BiometricPrompt(this, androidx.core.content.ContextCompat.getMainExecutor(this), object : androidx.biometric.BiometricPrompt.AuthenticationCallback() {
            override fun onAuthenticationSucceeded(r: androidx.biometric.BiometricPrompt.AuthenticationResult) {
                try { result.success(use(r.cryptoObject!!.cipher!!)) } catch (e: Exception) { result.error("biokey", e.message, null) }
            }
            override fun onAuthenticationError(code: Int, msg: CharSequence) { result.error("cancelled", msg.toString(), null) }
        })
        val info = androidx.biometric.BiometricPrompt.PromptInfo.Builder()
            .setTitle(if (encrypt) "Turn on fingerprint / face unlock" else "Unlock the Black Book vault")
            .setNegativeButtonText("Use passcode")
            .setAllowedAuthenticators(androidx.biometric.BiometricManager.Authenticators.BIOMETRIC_STRONG)
            .build()
        runOnUiThread { prompt.authenticate(info, androidx.biometric.BiometricPrompt.CryptoObject(cipher)) }
    }
}
