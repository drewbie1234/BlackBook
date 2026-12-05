package uk.demo.fix_it

import android.app.Activity
import android.content.ClipData
import android.content.ComponentName
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/// v2.26: launch external emulator apps (Dolphin, NetherSX2/AetherSX2 …) with a game file the user picked.
/// The game stays where it is: the app keeps only a content URI with a persistable read grant, and hands that
/// grant to the emulator on launch. Nothing is copied, downloaded or sent anywhere.
object ExtEmu {
    private const val PICK = 7701
    private const val TREE = 7702
    private const val MANY = 7703
    private var pendingMany: MethodChannel.Result? = null
    private var pendingTree: MethodChannel.Result? = null
    private val fds = ArrayList<android.os.ParcelFileDescriptor>()
    private var pending: MethodChannel.Result? = null

    fun register(engine: FlutterEngine, act: Activity) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "bb/extemu").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "installed" -> result.success(call.argument<List<String>>("pkgs")!!.filter { installed(act, it) })
                    "pick" -> {
                        pending?.success(null); pending = result
                        val i = Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*")
                            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
                        @Suppress("DEPRECATION") act.startActivityForResult(i, PICK)
                    }
                    "test" -> result.success(test(act, call.argument<String>("pkg")!!, call.argument<String>("uri")!!))
                    "launch" -> result.success(launch(act, call.argument<String>("pkg")!!, call.argument<String>("mode")!!, call.argument<String>("uri")!!, call.argument<String>("path"), call.argument<String>("orig")).let { r -> mapOf("r" to r, "log" to lastLog) }.let { m -> m["r"] + "\u0000" + m["log"] })
                    // v2.28 one Add game button: a built-in console's file is copied into the app (then the link is dropped)
                    "copy" -> {
                        val u = Uri.parse(call.argument<String>("uri")!!); val dest = java.io.File(call.argument<String>("dest")!!)
                        Thread {
                            try { act.contentResolver.openInputStream(u)!!.use { i -> dest.outputStream().use { o -> i.copyTo(o, 1 shl 16) } }; act.runOnUiThread { result.success(true) } }
                            catch (e: Exception) { act.runOnUiThread { result.error("extemu", e.message, null) } }
                        }.start()
                    }
                    // v2.29.3: launchable apps for "Choose app", and opening a store listing
                    "apps" -> {
                        val pm = act.packageManager
                        val q = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
                        @Suppress("DEPRECATION") val l = pm.queryIntentActivities(q, 0)
                        result.success(l.map { mapOf("pkg" to it.activityInfo.packageName, "label" to it.loadLabel(pm).toString()) }.distinctBy { it["pkg"] }.filter { it["pkg"] != act.packageName })
                    }
                    // v2.29.3 game folders: pick a folder (SAF tree), make BlackBook/Games/<console> and BlackBook/BIOS, scan, place
                    "tree" -> {
                        pendingTree?.success(null); pendingTree = result
                        val i = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
                        // v2.29.4: open at the top of internal storage, where the user makes / picks "BlackBook"
                        // v2.31.5: "initial" opens somewhere else, e.g. Dolphin's own user-folder provider (content://org.dolphinemu.dolphinemu.user/document/root)
                        val init = call.argument<String>("initial")
                        if (android.os.Build.VERSION.SDK_INT >= 26) i.putExtra(DocumentsContract.EXTRA_INITIAL_URI, if (init != null) Uri.parse(init) else DocumentsContract.buildDocumentUri("com.android.externalstorage.documents", "primary:" + (call.argument<String>("hint") ?: "")))
                        @Suppress("DEPRECATION") act.startActivityForResult(i, TREE)
                    }
                    "mkdirs" -> {
                        val tree = Uri.parse(call.argument<String>("tree")!!)
                        val out = HashMap<String, String>()
                        for (p in call.argument<List<String>>("paths")!!) { out[p] = ensureDir(act, tree, p.split('/')).toString() }
                        result.success(out)
                    }
                    "scan" -> Thread {
                        try {
                            val tree = Uri.parse(call.argument<String>("tree")!!)
                            val root = ensureDir(act, tree, call.argument<String>("path")!!.split('/'))
                            val out = ArrayList<Map<String, Any>>()
                            walk(act, tree, root, "", out, 0)
                            act.runOnUiThread { result.success(out) }
                        } catch (e: Exception) { act.runOnUiThread { result.error("extemu", e.message, null) } }
                    }.start()
                    "place" -> Thread {
                        try {
                            val tree = Uri.parse(call.argument<String>("tree")!!)
                            val dir = ensureDir(act, tree, call.argument<String>("path")!!.split('/'))
                            val name = call.argument<String>("name")!!
                            val src = call.argument<String>("src")!!
                            // v2.32: a received file staged on the same storage is moved, not copied (no second copy's worth of space)
                            val moved = moveInto(act, tree, call.argument<String>("path")!!, name, src)
                            if (moved != null) { act.runOnUiThread { result.success(moved) }; return@Thread }
                            val doc = createUnique(act, tree, dir, name)
                            val input = if (src.startsWith("content:")) act.contentResolver.openInputStream(Uri.parse(src))!! else java.io.FileInputStream(src)
                            input.use { i -> act.contentResolver.openOutputStream(doc)!!.use { o -> i.copyTo(o, 1 shl 16) } }
                            act.runOnUiThread { result.success(doc.toString()) }
                        } catch (e: Exception) { act.runOnUiThread { result.error("extemu", e.message, null) } }
                    }.start()
                    // v2.29.4: is a granted folder still usable (after a reinstall the grant is gone)
                    "treeOk" -> result.success(try { act.contentResolver.persistedUriPermissions.any { it.uri.toString() == call.argument<String>("tree") && it.isWritePermission } } catch (_: Exception) { false })
                    // v2.30.4: the folder itself must still be there (a moved or renamed folder keeps its old grant)
                    "treeState" -> Thread {
                        val t = call.argument<String>("tree")!!
                        val st = try {
                            if (!act.contentResolver.persistedUriPermissions.any { it.uri.toString() == t && it.isWritePermission }) "nogrant"
                            else {
                                val tu = Uri.parse(t)
                                val root = DocumentsContract.buildDocumentUriUsingTree(tu, DocumentsContract.getTreeDocumentId(tu))
                                act.contentResolver.query(root, arrayOf(DocumentsContract.Document.COLUMN_MIME_TYPE, DocumentsContract.Document.COLUMN_FLAGS), null, null, null)?.use { c ->
                                    if (!c.moveToFirst()) "missing" else if (c.getString(0) != DocumentsContract.Document.MIME_TYPE_DIR) "missing"
                                    else if ((c.getInt(1) and DocumentsContract.Document.FLAG_DIR_SUPPORTS_CREATE) == 0) "readonly" else "ok"
                                } ?: "missing"
                            }
                        } catch (_: Exception) { "missing" }
                        act.runOnUiThread { result.success(st) }
                    }.start()
                    // v2.30.4: a document under the tree by its path (re-linking games after the folder moved); null if not there
                    "findRel" -> Thread {
                        val r = try {
                            val tree = Uri.parse(call.argument<String>("tree")!!)
                            var cur = DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
                            var ok = true
                            for (p in call.argument<String>("path")!!.split('/').filter { it.isNotEmpty() }) {
                                var found: Uri? = null
                                act.contentResolver.query(DocumentsContract.buildChildDocumentsUriUsingTree(tree, DocumentsContract.getDocumentId(cur)), arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID, DocumentsContract.Document.COLUMN_DISPLAY_NAME), null, null, null)?.use { c ->
                                    while (c.moveToNext()) if (c.getString(1) == p) { found = DocumentsContract.buildDocumentUriUsingTree(tree, c.getString(0)); break }
                                }
                                if (found == null) { ok = false; break }
                                cur = found!!
                            }
                            if (ok) cur.toString() else null
                        } catch (_: Exception) { null }
                        act.runOnUiThread { result.success(r) }
                    }.start()
                    // v2.30.4: a file already in the BlackBook folder: register it where it is (size + SHA-1, no copy)
                    "adopt" -> Thread {
                        try {
                            val u = Uri.parse(call.argument<String>("uri")!!)
                            val md = java.security.MessageDigest.getInstance("SHA-1"); var n = 0L
                            act.contentResolver.openInputStream(u)!!.use { i -> val b = ByteArray(1 shl 16); while (true) { val k = i.read(b); if (k < 0) break; md.update(b, 0, k); n += k } }
                            act.runOnUiThread { result.success(mapOf("uri" to u.toString(), "size" to n, "sha" to md.digest().joinToString("") { "%02x".format(it) }, "deleted" to true, "canDelete" to false, "inPlace" to true)) }
                        } catch (e: Exception) { act.runOnUiThread { result.error("extemu", e.message, null) } }
                    }.start()
                    // v2.30.4: move a document between folders of the same tree (a rename on disk, no copy); null if the provider can't
                    "moveWithin" -> Thread {
                        val r = try {
                            val tree = Uri.parse(call.argument<String>("tree")!!)
                            val src = DocumentsContract.buildDocumentUriUsingTree(tree, call.argument<String>("doc")!!)
                            val parent = DocumentsContract.buildDocumentUriUsingTree(tree, call.argument<String>("parent")!!)
                            val dir = ensureDir(act, tree, call.argument<String>("path")!!.split('/'))
                            if (android.os.Build.VERSION.SDK_INT >= 24) DocumentsContract.moveDocument(act.contentResolver, src, parent, dir)?.let { m ->
                                // v2.31.4: a clash at the destination made the provider add " (N)" after the extension: undo it if free
                                val nm = try { act.contentResolver.query(m, arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME), null, null, null)?.use { c -> if (c.moveToFirst()) c.getString(0) else null } } catch (_: Exception) { null }
                                val to = nm?.let { unsuffixed(it) }
                                if (to != null && kids(act, tree, dir).none { it.name.equals(to, true) }) (try { DocumentsContract.renameDocument(act.contentResolver, m, to) } catch (_: Exception) { null } ?: m) else m
                            }?.toString() else null
                        } catch (_: Exception) { null }
                        act.runOnUiThread { result.success(r) }
                    }.start()
                    // v2.31.4: the real document for a library entry: the stored link if it still opens, else the file in the
                    // same folder whose name is the stored name without a "(N)" suffix (or the only one with the same size).
                    "resolveDoc" -> Thread {
                        val r = try {
                            val tree = Uri.parse(call.argument<String>("tree")!!); val u = Uri.parse(call.argument<String>("uri")!!)
                            val ok = try { act.contentResolver.query(u, arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID), null, null, null)?.use { it.moveToFirst() } == true } catch (_: Exception) { false }
                            if (ok) u.toString() else {
                                val id = DocumentsContract.getDocumentId(u); val pid = id.substringBeforeLast('/')
                                val stored = id.substringAfterLast('/'); val want = unsuffixed(stored) ?: stored; val size = call.argument<Number>("size")?.toLong() ?: -1L
                                val ks = kids(act, tree, DocumentsContract.buildDocumentUriUsingTree(tree, pid)).filter { !it.dir }
                                (ks.firstOrNull { it.name == want } ?: ks.firstOrNull { it.name.equals(want, true) } ?: ks.filter { size > 0 && it.size == size }.singleOrNull())?.uri?.toString()
                            }
                        } catch (_: Exception) { null }
                        act.runOnUiThread { result.success(r) }
                    }.start()
                    // v2.31.4 one-time repair: rename "Game.ext (N)" files under Games back to "Game.ext" when that name is free.
                    "repairNames" -> Thread {
                        val out = ArrayList<Map<String, String>>()
                        try {
                            val tree = Uri.parse(call.argument<String>("tree")!!)
                            fun go(dir: Uri, depth: Int) {
                                if (depth > 4) return
                                val ks = kids(act, tree, dir)
                                val names = ks.map { it.name.lowercase() }.toMutableSet()
                                for (k in ks) {
                                    if (k.dir) { go(k.uri, depth + 1); continue }
                                    val to = unsuffixed(k.name) ?: continue
                                    if (to.lowercase() in names) continue
                                    val nu = try { DocumentsContract.renameDocument(act.contentResolver, k.uri, to) } catch (_: Exception) { null } ?: continue
                                    names.remove(k.name.lowercase()); names.add(to.lowercase())
                                    out.add(mapOf("old" to k.uri.toString(), "new" to nu.toString(), "name" to to))
                                }
                            }
                            go(ensureDir(act, tree, call.argument<String>("path")!!.split('/')), 0)
                        } catch (_: Exception) {}
                        act.runOnUiThread { result.success(out) }
                    }.start()
                    "docExists" -> Thread {
                        val ok = try { act.contentResolver.query(Uri.parse(call.argument<String>("uri")!!), arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID), null, null, null)?.use { it.moveToFirst() } == true } catch (_: Exception) { false }
                        act.runOnUiThread { result.success(ok) }
                    }.start()
                    // v2.29.4 move-on-import: copy into the BlackBook folder, check size and SHA-1 by reading it back,
                    // then delete the original only if its provider allows it (else the caller offers to remove it).
                    "importTo" -> Thread {
                        try {
                            val tree = Uri.parse(call.argument<String>("tree")!!)
                            val dir = ensureDir(act, tree, call.argument<String>("path")!!.split('/'))
                            val name = call.argument<String>("name")!!
                            val src = call.argument<String>("src")!!
                            val fromFile = !src.startsWith("content:")
                            // v2.31.4: same name and size already there → use it (checked by SHA-1 below), else a clean unique name
                            val ss = srcSize(act, src)
                            val existing = kids(act, tree, dir).firstOrNull { !it.dir && it.name == name && ss >= 0 && it.size == ss }
                            val doc = existing?.uri ?: createUnique(act, tree, dir, name)
                            val md = java.security.MessageDigest.getInstance("SHA-1"); var n = 0L
                            val input = if (fromFile) java.io.FileInputStream(src) else act.contentResolver.openInputStream(Uri.parse(src))!!
                            if (existing != null) input.use { i -> val b = ByteArray(1 shl 16); while (true) { val k = i.read(b); if (k < 0) break; md.update(b, 0, k); n += k } }
                            else input.use { i -> act.contentResolver.openOutputStream(doc)!!.use { o -> val b = ByteArray(1 shl 16); while (true) { val k = i.read(b); if (k < 0) break; md.update(b, 0, k); o.write(b, 0, k); n += k } } }
                            val sha = md.digest().joinToString("") { "%02x".format(it) }
                            val md2 = java.security.MessageDigest.getInstance("SHA-1"); var n2 = 0L
                            act.contentResolver.openInputStream(doc)!!.use { i -> val b = ByteArray(1 shl 16); while (true) { val k = i.read(b); if (k < 0) break; md2.update(b, 0, k); n2 += k } }
                            val ok = n2 == n && md2.digest().joinToString("") { "%02x".format(it) } == sha
                            if (!ok) { if (existing == null) try { DocumentsContract.deleteDocument(act.contentResolver, doc) } catch (_: Exception) {}; throw Exception(if (existing != null) "a different file with that name is already there" else "the copy didn't match the original") }
                            var deleted = false; var canDelete = false
                            // v2.30.4: never let the delete hit the copy (same document under another URI form)
                            val same = try { !fromFile && DocumentsContract.getDocumentId(Uri.parse(src)).equals(DocumentsContract.getDocumentId(doc), ignoreCase = true) } catch (_: Exception) { false }
                            if (same) { }
                            else if (fromFile) { canDelete = true; if (call.argument<Boolean>("delete") != false) deleted = java.io.File(src).delete() }
                            else {
                                val su = Uri.parse(src)
                                try { act.contentResolver.query(su, arrayOf(DocumentsContract.Document.COLUMN_FLAGS), null, null, null)?.use { c -> if (c.moveToFirst()) canDelete = (c.getInt(0) and DocumentsContract.Document.FLAG_SUPPORTS_DELETE) != 0 } } catch (_: Exception) {}
                                if (canDelete && call.argument<Boolean>("delete") == true) deleted = try { DocumentsContract.deleteDocument(act.contentResolver, su) } catch (_: Exception) { false }
                            }
                            act.runOnUiThread { result.success(mapOf("uri" to doc.toString(), "size" to n, "sha" to sha, "deleted" to deleted, "canDelete" to canDelete)) }
                        } catch (e: Exception) { act.runOnUiThread { result.error("extemu", e.message, null) } }
                    }.start()
                    // v2.30.1 Find games on my phone: list one folder of a picked tree (Dart walks it, so it can show progress and stop)
                    // v2.31.5 controller presets: read / write / list small text files under a folder the user granted (e.g. Dolphin's user folder)
                    "readRel" -> Thread {
                        try {
                            val tree = Uri.parse(call.argument<String>("tree")!!)
                            val f = findRel(act, tree, call.argument<String>("path")!!.split('/').filter { it.isNotEmpty() })
                            val t = f?.let { u -> act.contentResolver.openInputStream(u)!!.use { it.readBytes().toString(Charsets.UTF_8) } }
                            act.runOnUiThread { result.success(t) }
                        } catch (e: Exception) { act.runOnUiThread { result.error("extemu", e.message, null) } }
                    }.start()
                    "writeRel" -> Thread {
                        try {
                            val tree = Uri.parse(call.argument<String>("tree")!!)
                            val parts = call.argument<String>("path")!!.split('/').filter { it.isNotEmpty() }
                            val dir = ensureDir(act, tree, parts.dropLast(1))
                            val u = findRel(act, tree, parts) ?: DocumentsContract.createDocument(act.contentResolver, dir, "text/plain", parts.last())!!
                            act.contentResolver.openOutputStream(u, "wt")!!.use { it.write(call.argument<String>("text")!!.toByteArray(Charsets.UTF_8)) }
                            act.runOnUiThread { result.success(u.toString()) }
                        } catch (e: Exception) { act.runOnUiThread { result.error("extemu", e.message, null) } }
                    }.start()
                    "listRel" -> Thread {
                        try {
                            val tree = Uri.parse(call.argument<String>("tree")!!)
                            val parts = call.argument<String>("path")!!.split('/').filter { it.isNotEmpty() }
                            val d = if (parts.isEmpty()) DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree)) else findRel(act, tree, parts)
                            val out = ArrayList<String>()
                            if (d != null) act.contentResolver.query(DocumentsContract.buildChildDocumentsUriUsingTree(tree, DocumentsContract.getDocumentId(d)), arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME), null, null, null)?.use { c -> while (c.moveToNext()) out.add(c.getString(0) ?: "") }
                            act.runOnUiThread { result.success(out) }
                        } catch (e: Exception) { act.runOnUiThread { result.error("extemu", e.message, null) } }
                    }.start()
                    "children" -> Thread {
                        try {
                            val tree = Uri.parse(call.argument<String>("tree")!!)
                            val doc = call.argument<String>("doc") ?: DocumentsContract.getTreeDocumentId(tree)
                            val out = ArrayList<Map<String, Any>>()
                            act.contentResolver.query(DocumentsContract.buildChildDocumentsUriUsingTree(tree, doc), arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID, DocumentsContract.Document.COLUMN_DISPLAY_NAME, DocumentsContract.Document.COLUMN_MIME_TYPE, DocumentsContract.Document.COLUMN_SIZE), null, null, null)?.use { c ->
                                while (c.moveToNext()) out.add(mapOf("doc" to c.getString(0), "uri" to DocumentsContract.buildDocumentUriUsingTree(tree, c.getString(0)).toString(), "name" to (c.getString(1) ?: ""), "dir" to (c.getString(2) == DocumentsContract.Document.MIME_TYPE_DIR), "size" to (if (c.isNull(3)) -1L else c.getLong(3))))
                            }
                            act.runOnUiThread { result.success(out) }
                        } catch (e: Exception) { act.runOnUiThread { result.error("extemu", e.message, null) } }
                    }.start()
                    // v2.30.1: pick several files (opens in Downloads), for when Android won't let a whole folder be chosen
                    "pickMany" -> {
                        pendingMany?.success(null); pendingMany = result
                        val i = Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*").putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
                        if (android.os.Build.VERSION.SDK_INT >= 26) i.putExtra(DocumentsContract.EXTRA_INITIAL_URI, DocumentsContract.buildDocumentUri("com.android.providers.downloads.documents", "downloads"))
                        @Suppress("DEPRECATION") act.startActivityForResult(i, MANY)
                    }
                    // v2.30.1 Scan Downloads: All files access, asked only when the user taps Scan Downloads
                    // v2.32: free space where received files are staged (bytes)
                    "freeSpace" -> try { result.success(android.os.StatFs(call.argument<String>("path")!!).availableBytes) } catch (e: Exception) { result.success(-1L) }
                    "canMove" -> result.success(movePath(Uri.parse(call.argument<String>("tree")!!), "") != null)
                    "allFiles" -> result.success(android.os.Build.VERSION.SDK_INT >= 30 && android.os.Environment.isExternalStorageManager())
                    "askAllFiles" -> {
                        if (android.os.Build.VERSION.SDK_INT < 30) { result.success(false) } else {
                            val ok = try { act.startActivity(Intent(android.provider.Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION, Uri.parse("package:" + act.packageName))); true }
                                catch (_: Exception) { try { act.startActivity(Intent(android.provider.Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION)); true } catch (_: Exception) { false } }
                            result.success(ok)
                        }
                    }
                    "version" -> result.success(try { act.packageManager.getPackageInfo(call.argument<String>("pkg")!!, 0).versionName } catch (_: Exception) { null })
                    "hash" -> Thread {
                        try {
                            val md = java.security.MessageDigest.getInstance("SHA-1")
                            act.contentResolver.openInputStream(Uri.parse(call.argument<String>("uri")!!))!!.use { i -> val b = ByteArray(1 shl 16); while (true) { val k = i.read(b); if (k < 0) break; md.update(b, 0, k) } }
                            val h = md.digest().joinToString("") { "%02x".format(it) }
                            act.runOnUiThread { result.success(h) }
                        } catch (e: Exception) { act.runOnUiThread { result.error("extemu", e.message, null) } }
                    }.start()
                    "deleteDoc" -> result.success(try { DocumentsContract.deleteDocument(act.contentResolver, Uri.parse(call.argument<String>("uri")!!)) } catch (_: Exception) { false })
                    // Built-in cores read games in the BlackBook folder through an open file descriptor path.
                    "fdPath" -> {
                        val pfd = act.contentResolver.openFileDescriptor(Uri.parse(call.argument<String>("uri")!!), "r")!!
                        fds.add(pfd); result.success("/proc/self/fd/${pfd.fd}")
                    }
                    "closeFds" -> { fds.forEach { try { it.close() } catch (_: Exception) {} }; fds.clear(); result.success(true) }
                    // v2.29.3 Send file: read a picked file in chunks; save a received file to Download/BlackBook/Received
                    "readChunk" -> Thread {
                        try {
                            val off = (call.argument<Number>("off")!!).toLong(); val len = call.argument<Int>("len")!!
                            val buf = ByteArray(len); var n = 0
                            val u = Uri.parse(call.argument<String>("uri")!!)
                            // v2.32: positioned read on the file descriptor (no re-reading from the start for every chunk)
                            val pfd = try { act.contentResolver.openFileDescriptor(u, "r") } catch (e: Exception) { null }
                            var done = false
                            if (pfd != null) android.os.ParcelFileDescriptor.AutoCloseInputStream(pfd).use { ins ->
                                try {
                                    val ch = ins.channel
                                    val bb = java.nio.ByteBuffer.wrap(buf)
                                    var pos = off
                                    while (bb.hasRemaining()) { val k = ch.read(bb, pos); if (k < 0) break; pos += k }
                                    n = bb.position(); done = true
                                } catch (e: Exception) { n = 0 }
                            }
                            if (!done) {
                                act.contentResolver.openInputStream(u)!!.use { i ->
                                    var skip = off; while (skip > 0) { val k = i.skip(skip); if (k <= 0) break; skip -= k }
                                    while (n < len) { val k = i.read(buf, n, len - n); if (k < 0) break; n += k }
                                }
                            }
                            act.runOnUiThread { result.success(buf.copyOf(n)) }
                        } catch (e: Exception) { act.runOnUiThread { result.error("extemu", e.message, null) } }
                    }.start()
                    "saveReceived" -> Thread {
                        try {
                            val src = java.io.File(call.argument<String>("path")!!); val name = call.argument<String>("name")!!
                            if (android.os.Build.VERSION.SDK_INT < 29) {
                                val d = java.io.File(act.getExternalFilesDir(null), "BlackBook/Received").apply { mkdirs() }
                                src.copyTo(java.io.File(d, name), true); src.delete()
                                act.runOnUiThread { result.success("BlackBook/Received/$name") }; return@Thread
                            }
                            val v = android.content.ContentValues().apply {
                                put(android.provider.MediaStore.MediaColumns.DISPLAY_NAME, name)
                                put(android.provider.MediaStore.MediaColumns.RELATIVE_PATH, "Download/BlackBook/Received")
                            }
                            val u = act.contentResolver.insert(android.provider.MediaStore.Downloads.EXTERNAL_CONTENT_URI, v)!!
                            src.inputStream().use { i -> act.contentResolver.openOutputStream(u)!!.use { o -> i.copyTo(o, 1 shl 16) } }
                            src.delete()
                            act.runOnUiThread { result.success("Download/BlackBook/Received/$name") }
                        } catch (e: Exception) { act.runOnUiThread { result.error("extemu", e.message, null) } }
                    }.start()
                    // v2.31.1 "Set up controls": the app's own exported settings screen if it has one, else its main screen
                    "openControls" -> {
                        val pkg = call.argument<String>("pkg")!!
                        val acts = try { @Suppress("DEPRECATION") act.packageManager.getPackageInfo(pkg, android.content.pm.PackageManager.GET_ACTIVITIES).activities?.toList() ?: emptyList() } catch (_: Exception) { emptyList() }
                        val pick = acts.filter { it.exported && it.permission == null && it.name.contains("Settings", ignoreCase = true) }
                            .sortedByDescending { if (Regex("control|input|pad", RegexOption.IGNORE_CASE).containsMatchIn(it.name)) 1 else 0 }.firstOrNull()
                        val r = try {
                            if (pick != null) { act.startActivity(Intent().setClassName(pkg, pick.name).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)); "settings" }
                            else { val i = act.packageManager.getLaunchIntentForPackage(pkg); if (i == null) "missing" else { act.startActivity(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)); "main" } }
                        } catch (_: Exception) { val i = act.packageManager.getLaunchIntentForPackage(pkg); if (i == null) "missing" else { act.startActivity(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)); "main" } }
                        result.success(r)
                    }
                    "open" -> {
                        val i = act.packageManager.getLaunchIntentForPackage(call.argument<String>("pkg")!!)
                        if (i == null) result.success("missing") else { act.startActivity(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)); result.success("ok") }
                    }
                    "store" -> {
                        val id = call.argument<String>("id")!!
                        val ok = try { act.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=$id")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)); true } catch (_: Exception) { false }
                        if (!ok) act.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://play.google.com/store/apps/details?id=$id")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        result.success(true)
                    }
                    "forget" -> {
                        val u = Uri.parse(call.argument<String>("uri")!!)
                        try { act.contentResolver.releasePersistableUriPermission(u, Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION) } catch (_: Exception) { try { act.contentResolver.releasePersistableUriPermission(u, Intent.FLAG_GRANT_READ_URI_PERMISSION) } catch (_: Exception) {} }
                        result.success(true)
                    }
                    // v2.31.11: is a stored tree grant still alive? "ok", "gone" (not persisted any more, or the provider refuses
                    // it, e.g. after the other app was reinstalled) or "error" (anything else)
                    "treeCheck" -> Thread {
                        val r = try {
                            val tree = Uri.parse(call.argument<String>("tree")!!)
                            val held = act.contentResolver.persistedUriPermissions.any { it.uri == tree && it.isReadPermission && it.isWritePermission }
                            if (!held) "gone" else {
                                act.contentResolver.query(DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree)), arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID), null, null, null).use { c -> if (c == null) "gone" else "ok" }
                            }
                        } catch (_: SecurityException) { "gone" } catch (_: IllegalArgumentException) { "gone" } catch (_: Exception) { "error" }
                        act.runOnUiThread { result.success(r) }
                    }.start()
                    // v2.31.11: the app's App info page (Force stop lives there)
                    "appInfo" -> result.success(try { act.startActivity(Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:" + call.argument<String>("pkg")!!)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)); true } catch (_: Exception) { false })
                    else -> result.notImplemented()
                }
            } catch (e: Exception) { result.error("extemu", e.message, null) }
        }
    }

    private fun installed(act: Activity, pkg: String) = try { act.packageManager.getPackageInfo(pkg, 0); true } catch (_: Exception) { false }

    // ───── v2.31.4: file names without SAF collision suffixes ─────
    // ExternalStorageProvider.createDocument with "application/octet-stream" treats the whole name as the base, so a
    // clash became "Game.nkit.iso (1)" (suffix after the extension). Black Book now never asks it to resolve a clash.
    data class Kid(val uri: Uri, val name: String, val size: Long, val dir: Boolean)
    fun kids(act: Activity, tree: Uri, dir: Uri): List<Kid> {
        val out = ArrayList<Kid>()
        act.contentResolver.query(DocumentsContract.buildChildDocumentsUriUsingTree(tree, DocumentsContract.getDocumentId(dir)),
            arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID, DocumentsContract.Document.COLUMN_DISPLAY_NAME, DocumentsContract.Document.COLUMN_SIZE, DocumentsContract.Document.COLUMN_MIME_TYPE), null, null, null)?.use { c ->
            while (c.moveToNext()) out.add(Kid(DocumentsContract.buildDocumentUriUsingTree(tree, c.getString(0)), c.getString(1) ?: "", if (c.isNull(2)) -1L else c.getLong(2), c.getString(3) == DocumentsContract.Document.MIME_TYPE_DIR))
        }
        return out
    }
    /** "Game.nkit.iso (1)" → "Game.nkit.iso"; null if the name has no suffix after its extension. */
    fun unsuffixed(n: String): String? = Regex("""^(.*\.[A-Za-z0-9]{1,5}) \(\d+\)$""").find(n)?.groupValues?.get(1)
    /** "Game.nkit.iso", 1 → "Game (1).nkit.iso" (before the whole extension, incl. .nkit). */
    fun suffixed(n: String, k: Int): String {
        val i = n.lowercase().indexOf(".nkit.").takeIf { it > 0 } ?: n.lastIndexOf('.').takeIf { it > 0 } ?: n.length
        return n.substring(0, i) + " ($k)" + n.substring(i)
    }
    /** Create [name] in [dir]; never a provider-made "name.ext (1)". A clash gets "name (N).ext". */
    /** Real folder path for a shared-storage tree when this app has all-files access, else null. */
    fun movePath(tree: Uri, rel: String): java.io.File? {
        if (android.os.Build.VERSION.SDK_INT < 30 || !android.os.Environment.isExternalStorageManager()) return null
        if (tree.authority != "com.android.externalstorage.documents") return null
        val id = DocumentsContract.getTreeDocumentId(tree)
        val vol = id.substringBefore(':'); val r = id.substringAfter(':', "")
        val base = if (vol == "primary") "/storage/emulated/0" else "/storage/$vol"
        val d = java.io.File(listOf(base, r, rel).filter { it.isNotEmpty() }.joinToString("/"))
        return d
    }
    private fun moveInto(act: Activity, tree: Uri, rel: String, name: String, src: String): String? {
        if (src.startsWith("content:")) return null
        val dir = movePath(tree, rel) ?: return null
        val f = java.io.File(src)
        try {
            if (!dir.exists() && !dir.mkdirs()) return null
            var t = java.io.File(dir, name); var k = 1
            val stem = name.substringBeforeLast('.', name); val ext = if (name.contains('.')) "." + name.substringAfterLast('.') else ""
            while (t.exists()) { t = java.io.File(dir, "$stem ($k)$ext"); k++ }
            if (!f.renameTo(t)) return null
            android.media.MediaScannerConnection.scanFile(act, arrayOf(t.absolutePath), null, null)
            val base = if (DocumentsContract.getTreeDocumentId(tree).startsWith("primary")) "/storage/emulated/0/" else "/storage/" + DocumentsContract.getTreeDocumentId(tree).substringBefore(':') + "/"
            val docId = DocumentsContract.getTreeDocumentId(tree).substringBefore(':') + ":" + t.absolutePath.removePrefix(base)
            return DocumentsContract.buildDocumentUriUsingTree(tree, docId).toString()
        } catch (e: Exception) { return null }
    }

    fun createUnique(act: Activity, tree: Uri, dir: Uri, name: String): Uri {
        val have = kids(act, tree, dir).map { it.name.lowercase() }.toSet()
        var n = name; var k = 1
        while (n.lowercase() in have) n = suffixed(name, k++)
        val doc = DocumentsContract.createDocument(act.contentResolver, dir, "application/octet-stream", n)!!
        val got = try { act.contentResolver.query(doc, arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME), null, null, null)?.use { c -> if (c.moveToFirst()) c.getString(0) else null } } catch (_: Exception) { null }
        if (got != null && got != n) try { return DocumentsContract.renameDocument(act.contentResolver, doc, n) ?: doc } catch (_: Exception) {}
        return doc
    }
    fun srcSize(act: Activity, src: String): Long = try {
        if (!src.startsWith("content:")) java.io.File(src).length()
        else act.contentResolver.query(Uri.parse(src), arrayOf(OpenableColumns.SIZE), null, null, null)?.use { c -> if (c.moveToFirst() && !c.isNull(0)) c.getLong(0) else -1L } ?: -1L
    } catch (_: Exception) { -1L }

    /** The document at tree/parts (exact names), or null. */
    private fun findRel(act: Activity, tree: Uri, parts: List<String>): Uri? {
        var cur = DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
        for (p in parts) {
            var found: Uri? = null
            act.contentResolver.query(DocumentsContract.buildChildDocumentsUriUsingTree(tree, DocumentsContract.getDocumentId(cur)), arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID, DocumentsContract.Document.COLUMN_DISPLAY_NAME), null, null, null)?.use { c ->
                while (c.moveToNext()) if (c.getString(1) == p) { found = DocumentsContract.buildDocumentUriUsingTree(tree, c.getString(0)); break }
            }
            cur = found ?: return null
        }
        return cur
    }

    private fun ensureDir(act: Activity, tree: Uri, parts: List<String>): Uri {

        var cur = DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
        for (p in parts.filter { it.isNotEmpty() }) {
            var found: Uri? = null
            val kids = DocumentsContract.buildChildDocumentsUriUsingTree(tree, DocumentsContract.getDocumentId(cur))
            act.contentResolver.query(kids, arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID, DocumentsContract.Document.COLUMN_DISPLAY_NAME, DocumentsContract.Document.COLUMN_MIME_TYPE), null, null, null)?.use { c ->
                while (c.moveToNext()) if (c.getString(1) == p && c.getString(2) == DocumentsContract.Document.MIME_TYPE_DIR) { found = DocumentsContract.buildDocumentUriUsingTree(tree, c.getString(0)); break }
            }
            cur = found ?: DocumentsContract.createDocument(act.contentResolver, cur, DocumentsContract.Document.MIME_TYPE_DIR, p)!!
        }
        return cur
    }

    private fun walk(act: Activity, tree: Uri, dir: Uri, rel: String, out: ArrayList<Map<String, Any>>, depth: Int) {
        if (depth > 3 || out.size > 2000) return

        val kids = DocumentsContract.buildChildDocumentsUriUsingTree(tree, DocumentsContract.getDocumentId(dir))
        act.contentResolver.query(kids, arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID, DocumentsContract.Document.COLUMN_DISPLAY_NAME, DocumentsContract.Document.COLUMN_MIME_TYPE, DocumentsContract.Document.COLUMN_SIZE), null, null, null)?.use { c ->
            while (c.moveToNext()) {
                val u = DocumentsContract.buildDocumentUriUsingTree(tree, c.getString(0)); val n = c.getString(1)
                if (c.getString(2) == DocumentsContract.Document.MIME_TYPE_DIR) walk(act, tree, u, if (rel.isEmpty()) n else "$rel/$n", out, depth + 1)
                else out.add(mapOf("uri" to u.toString(), "name" to n, "size" to (if (c.isNull(3)) -1L else c.getLong(3)), "folder" to rel))
            }
        }
    }

    fun onResult(act: Activity, code: Int, res: Int, data: Intent?): Boolean {
        if (code == TREE) {
            val r = pendingTree; pendingTree = null
            val u = data?.data
            if (res != Activity.RESULT_OK || u == null) { r?.success(null); return true }
            try { act.contentResolver.takePersistableUriPermission(u, Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION) } catch (_: Exception) {}
            r?.success(u.toString()); return true
        }
        if (code == MANY) {
            val r = pendingMany; pendingMany = null
            if (res != Activity.RESULT_OK || data == null) { r?.success(null); return true }
            val us = ArrayList<Uri>(); data.clipData?.let { cd -> for (k in 0 until cd.itemCount) us.add(cd.getItemAt(k).uri) } ?: data.data?.let { us.add(it) }
            r?.success(us.map { u ->
                try { act.contentResolver.takePersistableUriPermission(u, Intent.FLAG_GRANT_READ_URI_PERMISSION) } catch (_: Exception) {}
                var name = u.lastPathSegment ?: "file"; var size = -1L
                act.contentResolver.query(u, null, null, null, null)?.use { c -> if (c.moveToFirst()) { val n = c.getColumnIndex(OpenableColumns.DISPLAY_NAME); if (n >= 0) name = c.getString(n); val s = c.getColumnIndex(OpenableColumns.SIZE); if (s >= 0 && !c.isNull(s)) size = c.getLong(s) } }
                mapOf("uri" to u.toString(), "name" to name, "size" to size, "folder" to "")
            }); return true
        }
        if (code != PICK) return false
        val r = pending; pending = null
        val uri = data?.data
        if (res != Activity.RESULT_OK || uri == null) { r?.success(null); return true }
        try { act.contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION) } catch (_: Exception) {}
        var name = uri.lastPathSegment ?: "game"; var size = -1L
        act.contentResolver.query(uri, null, null, null, null)?.use { c ->
            if (c.moveToFirst()) {
                val n = c.getColumnIndex(OpenableColumns.DISPLAY_NAME); if (n >= 0) name = c.getString(n)
                val s = c.getColumnIndex(OpenableColumns.SIZE); if (s >= 0 && !c.isNull(s)) size = c.getLong(s)
            }
        }
        r?.success(mapOf("uri" to uri.toString(), "name" to name, "size" to size))
        return true
    }

    private fun test(act: Activity, pkg: String, uri: String): Map<String, Any> {
        val app = installed(act, pkg)
        var readable = false; var size = -1L
        try { act.contentResolver.openFileDescriptor(Uri.parse(uri), "r")?.use { readable = true; size = it.statSize } } catch (_: Exception) {}
        return mapOf("installed" to app, "readable" to readable, "size" to size)
    }

    var lastLog = ""
    fun describe(i: Intent): String = buildString {
        append("action=").append(i.action).append('\n')
        append("component=").append(i.component?.flattenToShortString()).append('\n')
        append("categories=").append(i.categories?.joinToString()).append('\n')
        append("flags=0x").append(Integer.toHexString(i.flags)).append('\n')
        append("data=").append(i.dataString).append('\n')
        append("clipData=").append(i.clipData?.let { c -> (0 until c.itemCount).joinToString { k -> c.getItemAt(k).uri.toString() } }).append('\n')
        i.extras?.let { e -> for (k in e.keySet()) { @Suppress("DEPRECATION") val x = e.get(k); append("extra ").append(k).append('=').append(if (x is Array<*>) x.joinToString() else x.toString()).append('\n') } }
    }
    private fun launch(act: Activity, pkg: String, mode: String, uri: String, path: String? = null, orig: String? = null): String {
        val u = Uri.parse(uri)
        val i = when (mode) {
            // Dolphin: MainActivity reads a content URI from the data/ClipData, AutoStartFile as a fallback (no VIEW action)
            // v2.30.2: Dolphin's StartupHandler (MainActivity, the only exported entry) reads ClipData, then data, then
            // AutoStartFiles / AutoStartFile (raw paths). It then finishes MainActivity and starts its own (unexported)
            // EmulationActivity with "SelectedGames". A grant made only by the intent flag belongs to that MainActivity
            // and goes when it finishes, so the game can't be opened. Grant the URI to the package as well, which lasts.
            // v2.31.3: ES-DE's exact Dolphin rule (es_find_rules: org.dolphinemu.dolphinemu/.ui.main.TvMainActivity;
            // es_systems gc: ACTION_MAIN, CATEGORY_LEANBACK_LAUNCHER, AutoStartFile=%ROMSAF%, and *no* CLEAR_TASK).
            // CLEAR_TASK (used up to 2.31.2) destroys a running EmulationActivity whose onDestroy does not stop the core,
            // so the next boot runs on top of a live core: black screen, then a crash, until Dolphin is force-stopped.
            // The SAF URI is rebuilt with DocumentsContract, byte-for-byte as Dolphin's own folder scan builds it.
            "dolphin", "dolphin_esde" -> {
                var v = path ?: uri
                if (path == null) try {
                    val pu = Uri.parse(uri)
                    if (DocumentsContract.isDocumentUri(act, pu) && pu.pathSegments.firstOrNull() == "tree") {
                        v = DocumentsContract.buildDocumentUriUsingTree(
                            DocumentsContract.buildTreeDocumentUri(pu.authority, DocumentsContract.getTreeDocumentId(pu)),
                            DocumentsContract.getDocumentId(pu)).toString()
                    }
                } catch (_: Exception) {}
                for (x in listOf(orig ?: uri, v)) if (x.startsWith("content://")) try {
                    act.grantUriPermission(pkg, Uri.parse(x), Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
                } catch (_: Exception) { try { act.grantUriPermission(pkg, Uri.parse(x), Intent.FLAG_GRANT_READ_URI_PERMISSION) } catch (_: Exception) {} }
                if (mode == "dolphin_esde") Intent(Intent.ACTION_MAIN).addCategory("android.intent.category.LEANBACK_LAUNCHER")
                    .setComponent(ComponentName(pkg, "org.dolphinemu.dolphinemu.ui.main.TvMainActivity")).putExtra("AutoStartFile", v)
                else Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
                    .setComponent(ComponentName(pkg, "org.dolphinemu.dolphinemu.ui.main.MainActivity")).putExtra("AutoStartFile", v)
            }
            "dolphin_open" -> (act.packageManager.getLaunchIntentForPackage(pkg) ?: return "missing")
            // AetherSX2 / NetherSX2: EmulationActivity with bootPath = the content URI
            "aether" -> Intent(Intent.ACTION_VIEW).setComponent(ComponentName(pkg, "xyz.aethersx2.android.EmulationActivity"))
                .setData(u).putExtra("bootPath", uri)
            else -> Intent(Intent.ACTION_VIEW).setDataAndType(u, "*/*").setPackage(pkg)
        }
        i.addFlags(if (mode.startsWith("dolphin")) Intent.FLAG_ACTIVITY_NEW_TASK else Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        lastLog = describe(i)
        if (mode == "dolphin_open") return try { act.startActivity(i); "opened" } catch (e: Exception) { "missing" }
        return try { act.startActivity(i); "ok" } catch (e: android.content.ActivityNotFoundException) {
            // v2.29.3: an app that won't take a game file (e.g. a chosen or unknown build): just open it
            val open = act.packageManager.getLaunchIntentForPackage(pkg)
            if (open != null) { act.startActivity(open.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)); "opened" } else "missing"
        } catch (e: Exception) { e.message ?: "error" }
    }
}
