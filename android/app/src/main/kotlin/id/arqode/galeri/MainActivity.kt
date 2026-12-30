package id.arqode.galeri

import android.Manifest
import android.app.WallpaperManager
import android.content.ClipData
import android.content.ClipboardManager
import android.content.ContentUris
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.content.Intent
import android.content.pm.PackageManager
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteBuffer
import kotlin.concurrent.thread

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
                else -> result.notImplemented()
            }
        }
    }

    private fun mediaUri(id: String, video: Boolean): Uri = ContentUris.withAppendedId(
        if (video) MediaStore.Video.Media.EXTERNAL_CONTENT_URI else MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
        id.toLong()
    )

    private fun move(from: File, to: File) {
        check(from.isFile && !to.exists()) { "sumber hilang atau tujuan sudah ada" }
        to.parentFile?.mkdirs()
        val time = from.lastModified()
        if (!from.renameTo(to)) {
            try {
                from.copyTo(to)
                check(to.length() == from.length() && from.delete()) { "gagal memindahkan" }
            } catch (e: Exception) {
                if (from.exists()) to.delete()
                throw e
            }
        }
        to.setLastModified(time)
    }
}
