package com.laf.laf_gallery

import android.content.ComponentName
import android.content.Intent
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.Drawable
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Build
import android.view.KeyEvent
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileNotFoundException
import java.io.IOException
import java.nio.charset.Charset
import java.nio.file.Files
import java.nio.file.Paths
import java.nio.file.attribute.BasicFileAttributes
import org.apache.commons.compress.archivers.sevenz.SevenZFile

class MainActivity : FlutterActivity() {
    private val ioChannel = "laf/io"
    private var volumeCapture = false
    private var channel: MethodChannel? = null

    private val authority: String get() = "$packageName.fileprovider"

    /** Pinned-shortcut requests whose intent arrived before Dart attached its receiver. */
    private val pendingPinned = ArrayList<PinnedReq>()

    /** True once Dart has registered its `pinnedOpen` receiver on the channel. */
    private var pinnedAttached = false

    private data class PinnedReq(
        val path: String,
        val mode: String,
        val mime: String?,
        val pkg: String?,
    )

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, ioChannel)
        channel!!.setMethodCallHandler { call, result ->
            when (call.method) {
                "readBytes" -> {
                    val uriStr = call.argument<String>("uri")
                    if (uriStr == null) {
                        result.error("bad_args", "uri is null", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val uri = Uri.parse(uriStr)
                        val bytes = contentResolver.openInputStream(uri)?.use { it.readBytes() }
                        if (bytes == null) {
                            result.error("read", "input stream is null", null)
                        } else {
                            result.success(bytes)
                        }
                    } catch (e: Exception) {
                        result.error("read", e.message, null)
                    }
                }
                "setVolumeCapture" -> {
                    volumeCapture = call.arguments as? Boolean ?: false
                    result.success(null)
                }
                "decodeText" -> {
                    val bytes = call.argument<ByteArray>("bytes")
                    if (bytes == null) {
                        result.error("bad_args", "bytes is null", null)
                        return@setMethodCallHandler
                    }
                    val charsetName = call.argument<String>("charset")
                    val text = try {
                        String(bytes, Charset.forName(charsetName ?: "UTF-8"))
                    } catch (e: Exception) {
                        // Unknown / illegal charset name -> fall back to UTF-8.
                        String(bytes, Charsets.UTF_8)
                    }
                    result.success(text)
                }
                "openWith" -> {
                    val filePath = call.argument<String>("filePath")
                    if (filePath == null) {
                        result.error("bad_args", "filePath is null", null)
                        return@setMethodCallHandler
                    }
                    val mime = call.argument<String>("mimeType")
                    val pkg = call.argument<String>("packageName")
                    val ok = try {
                        launchView(filePath, mime, pkg)
                    } catch (e: Exception) {
                        false
                    }
                    result.success(ok)
                }
                "shareUri" -> {
                    val filePath = call.argument<String>("filePath")
                    if (filePath == null) {
                        result.error("bad_args", "filePath is null", null)
                        return@setMethodCallHandler
                    }
                    val uri = try {
                        sharedUriFor(filePath)
                    } catch (e: Exception) {
                        null
                    }
                    result.success(uri?.toString())
                }
                "pinShortcut" -> {
                    val filePath = call.argument<String>("filePath")
                    val label = call.argument<String>("label")
                    val target = call.argument<String>("target")
                    if (filePath == null || label == null || target == null) {
                        result.error("bad_args", "filePath/label/target are required", null)
                        return@setMethodCallHandler
                    }
                    val mime = call.argument<String>("mimeType")
                    val pkg = call.argument<String>("packageName")
                    val mode = call.argument<String>("mode") ?: "read"
                    result.success(pinShortcut(filePath, label, target, mime, pkg, mode))
                }
                "canPinShortcut" -> {
                    result.success(canPinShortcut())
                }
                "statTimes" -> {
                    val paths = call.argument<List<String>>("paths")
                    if (paths == null) {
                        result.error("stat", "paths is null", null)
                        return@setMethodCallHandler
                    }
                    // Off the main thread; large lists must not jank the UI.
                    Thread {
                        val out = ArrayList<Map<String, Any?>>(paths.size)
                        for (path in paths) {
                            out.add(statOne(path))
                        }
                        runOnUiThread { result.success(out) }
                    }.start()
                }
                "apkIcon" -> {
                    val path = call.argument<String>("path")
                    if (path == null) {
                        result.error("bad_args", "path is null", null)
                        return@setMethodCallHandler
                    }
                    // Manifest/icon parsing can take a while on large APKs.
                    Thread {
                        val bytes = apkIconPng(path)
                        runOnUiThread {
                            try {
                                result.success(bytes)
                            } catch (_: Exception) {
                                // The activity may be gone; nothing to deliver.
                            }
                        }
                    }.start()
                }
                "attachPinnedOpens" -> {
                    pinnedAttached = true
                    val queued = ArrayList(pendingPinned)
                    pendingPinned.clear()
                    for (req in queued) {
                        deliverPinned(req)
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, sevenZChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "list" -> {
                        val path = call.argument<String>("path")
                        if (path == null) {
                            result.error(ZIP_ERROR, "path is null", null)
                            return@setMethodCallHandler
                        }
                        try {
                            result.success(listSevenZEntries(File(path)))
                        } catch (e: Exception) {
                            result.error(ZIP_ERROR, e.message ?: e.toString(), null)
                        }
                    }
                    "read" -> {
                        val path = call.argument<String>("path")
                        val name = call.argument<String>("name")
                        if (path == null || name == null) {
                            result.error(ZIP_ERROR, "path/name is null", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val bytes = readSevenZEntry(File(path), name)
                            if (bytes == null) {
                                result.error(ZIP_ERROR, "entry not found: $name", null)
                            } else {
                                result.success(bytes)
                            }
                        } catch (e: Exception) {
                            result.error(ZIP_ERROR, e.message ?: e.toString(), null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    // ---- 7z (.cb7) archive access -------------------------------------------

    /** All non-directory entry names inside the archive, in stream order. */
    private fun listSevenZEntries(file: File): List<String> {
        if (!file.exists()) throw FileNotFoundException(file.absolutePath)
        val names = ArrayList<String>()
        SevenZFile.builder().setFile(file).get().use { sevenZ ->
            var entry = sevenZ.nextEntry
            while (entry != null) {
                if (!entry.isDirectory) names.add(entry.name)
                entry = sevenZ.nextEntry
            }
        }
        return names
    }

    /**
     * Reads a single entry's decompressed bytes.
     *
     * SevenZFile has no random access: entries are walked sequentially with
     * [SevenZFile.nextEntry] and the matching one is streamed out. Returns null
     * when the archive has no entry with [name].
     */
    private fun readSevenZEntry(file: File, name: String): ByteArray? {
        if (!file.exists()) throw FileNotFoundException(file.absolutePath)
        SevenZFile.builder().setFile(file).get().use { sevenZ ->
            var entry = sevenZ.nextEntry
            while (entry != null) {
                if (!entry.isDirectory && entry.name == name) {
                    if (entry.size > MAX_ENTRY_BYTES) {
                        throw IOException("entry too large: ${entry.size} bytes")
                    }
                    val out = ByteArrayOutputStream()
                    val buffer = ByteArray(64 * 1024)
                    var total = 0L
                    while (true) {
                        val read = sevenZ.read(buffer, 0, buffer.size)
                        if (read < 0) break
                        total += read
                        if (total > MAX_ENTRY_BYTES) {
                            throw IOException("entry too large: exceeded $MAX_ENTRY_BYTES bytes")
                        }
                        out.write(buffer, 0, read)
                    }
                    return out.toByteArray()
                }
                entry = sevenZ.nextEntry
            }
        }
        return null
    }

    /// Reads an APK's launcher icon and returns it as PNG bytes.
    ///
    /// APKs are archives, not images. PackageManager parses only the manifest and
    /// resources here, so a 300MB APK does not get loaded into memory.
    private fun apkIconPng(path: String): ByteArray? {
        return try {
            val info = packageManager.getPackageArchiveInfo(path, 0) ?: return null
            val app = info.applicationInfo ?: return null
            app.sourceDir = path
            app.publicSourceDir = path
            val drawable: Drawable = packageManager.getApplicationIcon(app)
            val width = drawable.intrinsicWidth.takeIf { it > 0 } ?: 192
            val height = drawable.intrinsicHeight.takeIf { it > 0 } ?: 192
            val maxSide = maxOf(width, height)
            val scale = if (maxSide > 512) 512.0 / maxSide else 1.0
            val outWidth = (width * scale).toInt().coerceAtLeast(1)
            val outHeight = (height * scale).toInt().coerceAtLeast(1)
            val bitmap = Bitmap.createBitmap(outWidth, outHeight, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bitmap)
            drawable.setBounds(0, 0, outWidth, outHeight)
            drawable.draw(canvas)
            val out = ByteArrayOutputStream()
            bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)
            bitmap.recycle()
            out.toByteArray()
        } catch (_: Exception) {
            null
        }
    }

    // ---- File timestamps (gallery detail view) ------------------------------

    /**
     * Returns `{path, modifiedMs, createdMs, sizeBytes}` for [path]; missing /
     * unreadable files yield the path with null values instead of throwing.
     */
    private fun statOne(path: String): Map<String, Any?> {
        val out = HashMap<String, Any?>()
        out["path"] = path
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            try {
                val attrs = Files.readAttributes(
                    Paths.get(path),
                    BasicFileAttributes::class.java,
                )
                out["modifiedMs"] = attrs.lastModifiedTime().toMillis()
                out["createdMs"] = attrs.creationTime().toMillis()
                out["sizeBytes"] = attrs.size()
            } catch (e: Exception) {
                out["modifiedMs"] = null
                out["createdMs"] = null
                out["sizeBytes"] = null
            }
        } else {
            // java.nio.file is API 26+; fall back to java.io (modified only).
            out["modifiedMs"] = try {
                val f = File(path)
                if (f.exists()) f.lastModified() else null
            } catch (e: Exception) {
                null
            }
            out["createdMs"] = null
            out["sizeBytes"] = try {
                val f = File(path)
                if (f.exists()) f.length() else null
            } catch (e: Exception) {
                null
            }
        }
        return out
    }

    // ---- Intent handling (pinned shortcuts) ---------------------------------

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null) {
            handlePinnedIntent(intent)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handlePinnedIntent(intent)
    }

    private fun handlePinnedIntent(intent: Intent?) {
        if (intent == null) return
        val path = intent.getStringExtra(EXTRA_PATH) ?: return
        if (path.isEmpty()) return
        val action = intent.getStringExtra(EXTRA_ACTION) ?: "read"
        // Older shortcuts only carried action; new shortcuts carry mode too.
        val mode = intent.getStringExtra(EXTRA_MODE)
            ?: if (action == "openWith") "external" else "read"
        val req = PinnedReq(
            path = path,
            mode = mode,
            mime = intent.getStringExtra(EXTRA_MIME),
            pkg = intent.getStringExtra(EXTRA_PACKAGE),
        )
        if (pinnedAttached && channel != null) {
            deliverPinned(req)
        } else {
            pendingPinned.add(req)
        }
    }

    private fun deliverPinned(req: PinnedReq) {
        // External shortcuts are handled entirely by Android; forwarding them
        // to Dart as well would open the file twice.
        if (req.mode == "external") {
            try {
                launchView(req.path, req.mime, req.pkg)
            } catch (_: Exception) {
                // Ignore: the shortcut can outlive the file.
            }
            return
        }
        val payload = hashMapOf<String, Any?>(
            "path" to req.path,
            "mode" to req.mode,
        )
        channel?.invokeMethod("pinnedOpen", payload)
    }

    // ---- Shortcut pinning ---------------------------------------------------

    private fun canPinShortcut(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        val manager = getSystemService(ShortcutManager::class.java) ?: return false
        return manager.isRequestPinShortcutSupported
    }

    private fun pinShortcut(
        filePath: String,
        label: String,
        target: String,
        mimeType: String?,
        packageName: String?,
        requestedMode: String,
    ): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        val manager = getSystemService(ShortcutManager::class.java) ?: return false
        if (!manager.isRequestPinShortcutSupported) return false

        // The pinned intent must NOT carry the content:// uri: URI grants are not
        // persisted for later shortcut launches. Instead we hand MainActivity the
        // absolute path + requested action and resolve everything on launch.
        val mode = when {
            target == "external" -> "external"
            requestedMode in setOf("read", "preview", "gallery") -> requestedMode
            else -> "read"
        }
        val isExternal = mode == "external"
        val intent = Intent(Intent.ACTION_VIEW, null, this, MainActivity::class.java).apply {
            putExtra(EXTRA_ACTION, if (isExternal) "openWith" else "read")
            putExtra(EXTRA_MODE, mode)
            putExtra(EXTRA_PATH, filePath)
            if (!mimeType.isNullOrEmpty()) putExtra(EXTRA_MIME, mimeType)
            if (!packageName.isNullOrEmpty()) putExtra(EXTRA_PACKAGE, packageName)
        }

        val id = "laf_" + mode + "_" + filePath.hashCode().toUInt().toString(16)
        val shortcut = ShortcutInfo.Builder(this, id)
            .setShortLabel(label)
            .setLongLabel(label)
            .setIcon(Icon.createWithResource(this, R.mipmap.ic_launcher))
            .setIntent(intent)
            .setActivity(ComponentName(this, MainActivity::class.java))
            .build()

        return try {
            manager.requestPinShortcut(shortcut, null)
        } catch (_: Exception) {
            false
        }
    }

    private fun launchView(filePath: String, mimeType: String?, packageName: String?): Boolean {
        val uri = sharedUriFor(filePath)
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, if (mimeType.isNullOrEmpty()) "*/*" else mimeType)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            if (!packageName.isNullOrEmpty()) setPackage(packageName)
        }
        if (intent.resolveActivity(packageManager) == null) return false
        return try {
            if (!packageName.isNullOrEmpty()) {
                startActivity(intent)
            } else {
                val chooser = Intent.createChooser(intent, null)
                chooser.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                startActivity(chooser)
            }
            true
        } catch (_: Exception) {
            false
        }
    }

    /**
     * Copies [filePath] into `cacheDir/shared/` (no-op when it already lives there)
     * and returns its FileProvider `content://` uri.
     */
    private fun sharedUriFor(filePath: String): Uri {
        val src = File(filePath)
        if (!src.exists()) throw IllegalArgumentException("file not found: $filePath")
        val sharedDir = File(cacheDir, "shared")
        if (!sharedDir.exists()) sharedDir.mkdirs()
        val name = src.name.ifEmpty { "shared_file" }
        val dst = File(sharedDir, name)
        if (src.absolutePath != dst.absolutePath) {
            if (!dst.exists() || dst.length() != src.length() || src.lastModified() > dst.lastModified()) {
                src.inputStream().use { input ->
                    dst.outputStream().use { output -> input.copyTo(output) }
                }
            }
        }
        return FileProvider.getUriForFile(this, authority, dst)
    }

    // ---- Key events ---------------------------------------------------------

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (volumeCapture && event.action == KeyEvent.ACTION_DOWN) {
            when (event.keyCode) {
                KeyEvent.KEYCODE_VOLUME_UP -> {
                    channel?.invokeMethod("onVolumeKey", "up")
                    return true
                }
                KeyEvent.KEYCODE_VOLUME_DOWN -> {
                    channel?.invokeMethod("onVolumeKey", "down")
                    return true
                }
            }
        }
        return super.dispatchKeyEvent(event)
    }

    companion object {
        private const val sevenZChannel = "laf/7z"
        private const val ZIP_ERROR = "7z"

        /** Reject single entries larger than this to bound memory use. */
        private const val MAX_ENTRY_BYTES = 64L * 1024 * 1024

        const val EXTRA_ACTION = "lafAction"
        const val EXTRA_MODE = "lafMode"
        const val EXTRA_PATH = "lafPath"
        const val EXTRA_MIME = "lafMime"
        const val EXTRA_PACKAGE = "lafPackage"
    }
}
