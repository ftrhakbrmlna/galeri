package id.arqode.galeri

import android.Manifest
import android.app.WallpaperManager
import android.content.ClipData
import android.content.ClipboardManager
import android.content.ContentUris
import android.media.MediaMetadataRetriever
import androidx.media3.common.MediaItem
import androidx.media3.common.util.UnstableApi
import androidx.media3.transformer.Composition
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.Transformer
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.content.Intent
import android.content.pm.PackageManager
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.OutputStream
import java.security.MessageDigest
import java.nio.ByteBuffer
import kotlin.concurrent.thread

@UnstableApi
class MainActivity : FlutterActivity() {
    // Ask for the panel's highest refresh rate; many phones otherwise run apps at 60 Hz.
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= 30) {
            val screen = display ?: return
            val best = screen.supportedModes
                .filter { it.physicalWidth == screen.mode.physicalWidth }
                .maxByOrNull { it.refreshRate } ?: return
            window.attributes = window.attributes.apply { preferredDisplayModeId = best.modeId }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "galeri/files").setMethodCallHandler { call, result ->
            when (call.method) {
                "allowed" -> result.success(
                    if (Build.VERSION.SDK_INT >= 30) Environment.isExternalStorageManager()
                    else checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED
                )
                "request" -> {
                    if (Build.VERSION.SDK_INT >= 30) {
                        startActivity(Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION, Uri.parse("package:$packageName")))
                    } else {
                        requestPermissions(arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE), 1)
                    }
                    result.success(null)
                }
                "root" -> result.success(Environment.getExternalStorageDirectory().path)
                // Real path from MediaStore; a plugin may hand back a cached copy.
                "path" -> result.success(
                    contentResolver.query(
                        MediaStore.Files.getContentUri("external"), arrayOf(MediaStore.MediaColumns.DATA),
                        "_id=?", arrayOf(call.arguments as String), null
                    )?.use { if (it.moveToFirst()) it.getString(0) else null }
                )
                "move" -> thread {
                    try {
                        val from = File(call.argument<String>("from")!!)
                        val to = File(call.argument<String>("to")!!)
                        move(from, to)
                        MediaScannerConnection.scanFile(this, arrayOf(from.path, to.path), null) { path, uri ->
                            if (path == to.path) runOnUiThread { result.success(uri?.lastPathSegment) }
                        }
                    } catch (e: Exception) {
                        runOnUiThread { result.error("move", e.message, null) }
                    }
                }
                "launch" -> {
                    val type = intent.type ?: intent.data?.let { contentResolver.getType(it) } ?: ""
                    result.success(mapOf(
                        "action" to when (intent.action) {
                            Intent.ACTION_VIEW -> "view"
                            Intent.ACTION_PICK, Intent.ACTION_GET_CONTENT -> "pick"
                            else -> "main"
                        },
                        "type" to if ("video" in type) "video" else if ("image" in type) "image" else "*",
                        "uri" to intent.dataString
                    ))
                }
                "read" -> thread {
                    val bytes = runCatching {
                        contentResolver.openInputStream(Uri.parse(call.arguments as String))?.use { it.readBytes() }
                    }.getOrNull()
                    runOnUiThread { result.success(bytes) }
                }
                "pick" -> {
                    val uri = mediaUri(call.argument<String>("id")!!, call.argument<Boolean>("video")!!)
                    setResult(RESULT_OK, Intent().setData(uri).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
                    result.success(null)
                    finish()
                }
                "copy" -> {
                    val clipboard = getSystemService(CLIPBOARD_SERVICE) as ClipboardManager
                    clipboard.setPrimaryClip(ClipData.newUri(contentResolver, "Foto", mediaUri(call.arguments as String, false)))
                    result.success(null)
                }
                "wallpaper" -> thread {
                    try {
                        val bytes = call.argument<ByteArray>("bytes")!!
                        val bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
                        WallpaperManager.getInstance(this).setBitmap(bitmap, null, true, call.argument<Int>("which")!!)
                        runOnUiThread { result.success(null) }
                    } catch (e: Exception) {
                        runOnUiThread { result.error("wallpaper", e.message, null) }
                    }
                }
                "jpeg" -> thread {
                    try {
                        val bitmap = Bitmap.createBitmap(
                            call.argument<Int>("w")!!, call.argument<Int>("h")!!, Bitmap.Config.ARGB_8888)
                        bitmap.copyPixelsFromBuffer(ByteBuffer.wrap(call.argument<ByteArray>("rgba")!!))
                        val out = ByteArrayOutputStream()
                        bitmap.compress(Bitmap.CompressFormat.JPEG, 95, out)
                        runOnUiThread { result.success(out.toByteArray()) }
                    } catch (e: Throwable) {
                        runOnUiThread { result.error("jpeg", e.message, null) }
                    }
                }
                "sdNeeded" -> {
                    val f = File(call.arguments as String)
                    result.success(needsSaf(f) && tree(f) == null)
                }
                "sdGrant" -> {
                    startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE), 2)
                    result.success(null)
                }
                "delete" -> thread {
                    try {
                        check(remove(File(call.arguments as String))) { "tidak bisa dihapus" }
                        runOnUiThread { result.success(null) }
                    } catch (e: Exception) {
                        runOnUiThread { result.error("delete", e.message, null) }
                    }
                }
                "awake" -> {
                    val flag = android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                    if (call.arguments as Boolean) window.addFlags(flag) else window.clearFlags(flag)
                    result.success(null)
                }
                "frames" -> thread {
                    val retriever = MediaMetadataRetriever()
                    val frames = runCatching {
                        retriever.setDataSource(this, mediaUri(call.arguments as String, true))
                        val ms = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)!!.toLong()
                        (0 until 8).mapNotNull { i ->
                            retriever.getScaledFrameAtTime(
                                ms * 1000 * i / 8, MediaMetadataRetriever.OPTION_CLOSEST_SYNC, 160, 160
                            )?.let { frame ->
                                val out = ByteArrayOutputStream()
                                frame.compress(Bitmap.CompressFormat.JPEG, 70, out)
                                out.toByteArray()
                            }
                        }
                    }.getOrDefault(emptyList())
                    retriever.release()
                    runOnUiThread { result.success(frames) }
                }
                "trim" -> {
                    val out = File(cacheDir, "trim_${System.currentTimeMillis()}.mp4")
                    val clip = MediaItem.ClippingConfiguration.Builder()
                        .setStartPositionMs(call.argument<Number>("start")!!.toLong())
                        .setEndPositionMs(call.argument<Number>("end")!!.toLong())
                        .build()
                    val item = MediaItem.Builder()
                        .setUri(mediaUri(call.argument<String>("id")!!, true))
                        .setClippingConfiguration(clip)
                        .build()
                    Transformer.Builder(this)
                        .addListener(object : Transformer.Listener {
                            override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                                result.success(out.path)
                            }

                            override fun onError(
                                composition: Composition, exportResult: ExportResult, exportException: ExportException
                            ) {
                                out.delete()
                                result.error("trim", exportException.message, null)
                            }
                        })
                        .build()
                        .start(item, out.path)
                }
                "sizes" -> thread {
                    val rows = mutableListOf<List<Any?>>()
                    contentResolver.query(
                        MediaStore.Files.getContentUri("external"),
                        arrayOf(MediaStore.MediaColumns._ID, MediaStore.MediaColumns.SIZE, MediaStore.MediaColumns.DATA),
                        "media_type IN (1,3)", null, null
                    )?.use { while (it.moveToNext()) rows.add(listOf(it.getString(0), it.getLong(1), it.getString(2))) }
                    runOnUiThread { result.success(rows) }
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        val uri = data?.data
        if (requestCode == 2 && resultCode == RESULT_OK && uri != null) {
            contentResolver.takePersistableUriPermission(
                uri, Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
        }
    }

    private fun mediaUri(id: String, video: Boolean): Uri = ContentUris.withAppendedId(
        if (video) MediaStore.Video.Media.EXTERNAL_CONTENT_URI else MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
        id.toLong()
    )

    // Android 9-10 can only write to an SD card through the Storage Access Framework.
    private fun needsSaf(f: File) =
        Build.VERSION.SDK_INT < 30 && !f.path.startsWith(Environment.getExternalStorageDirectory().path)

    private fun volume(f: File) = Regex("^/storage/(emulated/\\d+|[^/]+)").find(f.path)!!.value

    private fun tree(f: File): Uri? {
        val id = volume(f).removePrefix("/storage/") + ":"
        return contentResolver.persistedUriPermissions
            .firstOrNull { it.isWritePermission && DocumentsContract.getTreeDocumentId(it.uri) == id }?.uri
    }

    private fun document(f: File): Uri {
        val t = tree(f) ?: error("Izin kartu SD belum diberikan")
        val relative = f.path.removePrefix(volume(f)).trimStart('/')
        return DocumentsContract.buildDocumentUriUsingTree(t, DocumentsContract.getTreeDocumentId(t) + relative)
    }

    private fun makeDir(d: File) {
        if (d.exists()) return
        makeDir(d.parentFile!!)
        DocumentsContract.createDocument(
            contentResolver, document(d.parentFile!!), DocumentsContract.Document.MIME_TYPE_DIR, d.name)
    }

    private fun create(f: File): OutputStream {
        val parent = f.parentFile!!
        if (!needsSaf(f)) {
            parent.mkdirs()
            return f.outputStream()
        }
        makeDir(parent)
        val uri = DocumentsContract.createDocument(
            contentResolver, document(parent), "application/octet-stream", f.name) ?: error("gagal membuat file")
        return contentResolver.openOutputStream(uri) ?: error("gagal menulis file")
    }

    private fun remove(f: File): Boolean =
        if (!f.exists()) true
        else if (needsSaf(f)) DocumentsContract.deleteDocument(contentResolver, document(f))
        else f.delete()

    private fun sha(f: File): ByteArray {
        val digest = MessageDigest.getInstance("SHA-256")
        f.inputStream().use { input ->
            val buffer = ByteArray(65536)
            while (true) {
                val n = input.read(buffer)
                if (n < 0) break
                digest.update(buffer, 0, n)
            }
        }
        return digest.digest()
    }

    private fun move(from: File, to: File) {
        check(from.isFile && !to.exists()) { "sumber hilang atau tujuan sudah ada" }
        if (to.parentFile?.name == ".Sampah") {
            val noMedia = File(to.parentFile, ".nomedia")
            if (!noMedia.exists()) create(noMedia).close()
        }
        val time = from.lastModified()
        if (needsSaf(to) || !from.renameTo(to)) {
            try {
                create(to).use { out -> from.inputStream().use { it.copyTo(out) } }
                // The source is removed only after the copy is proven identical.
                check(sha(from).contentEquals(sha(to))) { "salinan tidak cocok" }
                check(remove(from)) { "sumber tidak bisa dihapus" }
            } catch (e: Exception) {
                if (from.exists() && to.exists()) remove(to)
                throw e
            }
        }
        to.setLastModified(time)
    }
}
