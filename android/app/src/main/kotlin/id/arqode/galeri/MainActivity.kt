package id.arqode.galeri

import android.Manifest
import android.app.WallpaperManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.pm.PackageInstaller
import android.widget.Toast
import android.content.ClipData
import android.content.ClipboardManager
import android.content.ContentUris
import android.content.ContentValues
import android.graphics.Canvas
import android.graphics.ImageDecoder
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.pdf.PdfDocument
import android.media.MediaMetadataRetriever
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import androidx.core.content.FileProvider
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.effect.Presentation
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.Effects
import androidx.media3.common.util.UnstableApi
import androidx.media3.transformer.Composition
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.Transformer
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.content.Intent
import android.app.KeyguardManager
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.os.CancellationSignal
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

class CleanProvider : FileProvider()

class InstallReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)
        if (status == PackageInstaller.STATUS_PENDING_USER_ACTION) {
            @Suppress("DEPRECATION")
            val confirm = intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT) ?: return
            context.startActivity(confirm.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } else if (status != PackageInstaller.STATUS_SUCCESS) {
            val reason = intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE)
            Toast.makeText(context, "Update gagal: $reason", Toast.LENGTH_LONG).show()
        }
    }
}

@UnstableApi
class MainActivity : FlutterActivity() {
    private var pending: MethodChannel.Result? = null
    private var pendingText = ""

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
                "app" -> result.success(mapOf(
                    "version" to packageManager.getPackageInfo(packageName, 0).versionName,
                    "abi" to Build.SUPPORTED_ABIS[0]
                ))
                "install" -> thread {
                    try {
                        install(File(call.arguments as String))
                        runOnUiThread { result.success(null) }
                    } catch (e: Throwable) {
                        runOnUiThread { result.error("install", e.message, null) }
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
                "ocr" -> try {
                    val reader = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
                    reader.process(InputImage.fromFilePath(this, mediaUri(call.arguments as String, false)))
                        .addOnSuccessListener { result.success(it.text) }
                        .addOnFailureListener { result.error("ocr", it.message, null) }
                        .addOnCompleteListener { reader.close() }
                } catch (e: Throwable) {
                    result.error("ocr", e.message, null)
                }
                "mute" -> thread {
                    try {
                        val path = cleanedVideo(call.arguments as String, false).path
                        runOnUiThread { result.success(path) }
                    } catch (e: Throwable) {
                        runOnUiThread { result.error("mute", e.message, null) }
                    }
                }
                "setDate" -> thread {
                    try {
                        val time = call.argument<Number>("time")!!.toLong()
                        val path = contentResolver.query(
                            mediaUri(call.argument<String>("id")!!, false),
                            arrayOf(MediaStore.MediaColumns.DATA), null, null, null
                        )!!.use {
                            check(it.moveToFirst()) { "File tidak ditemukan" }
                            it.getString(0)
                        }
                        val stamp = java.text.SimpleDateFormat("yyyy:MM:dd HH:mm:ss", java.util.Locale.US)
                            .format(java.util.Date(time))
                        val exif = android.media.ExifInterface(path)
                        exif.setAttribute(android.media.ExifInterface.TAG_DATETIME_ORIGINAL, stamp)
                        exif.setAttribute(android.media.ExifInterface.TAG_DATETIME, stamp)
                        exif.saveAttributes()
                        // MediaStore infers the time zone from this.
                        check(File(path).setLastModified(time)) { "Tanggal file tidak bisa diubah" }
                        MediaScannerConnection.scanFile(this, arrayOf(path), null) { _, _ ->
                            runOnUiThread { result.success(null) }
                        }
                    } catch (e: Throwable) {
                        runOnUiThread { result.error("setDate", e.message, null) }
                    }
                }
                "frame" -> thread {
                    val meta = MediaMetadataRetriever()
                    try {
                        meta.setDataSource(this, mediaUri(call.argument<String>("id")!!, true))
                        val bitmap = meta.getFrameAtTime(
                            call.argument<Number>("ms")!!.toLong() * 1000, MediaMetadataRetriever.OPTION_CLOSEST)!!
                        val out = ByteArrayOutputStream()
                        bitmap.compress(Bitmap.CompressFormat.JPEG, 95, out)
                        bitmap.recycle()
                        runOnUiThread { result.success(out.toByteArray()) }
                    } catch (e: Throwable) {
                        runOnUiThread { result.error("frame", e.message, null) }
                    } finally {
                        meta.release()
                    }
                }
                "clearCache" -> thread {
                    var freed = 0L
                    cacheDir.listFiles()?.forEach { entry ->
                        freed += entry.walk().filter { it.isFile }.sumOf { it.length() }
                        entry.deleteRecursively()
                    }
                    runOnUiThread { result.success(freed) }
                }
                "sync" -> thread {
                    try {
                        val hour = call.argument<Int>("hour")!!
                        val moved = hour != Memories.prefs(this).getInt("hour", 8)
                        Memories.prefs(this).edit()
                            .putInt("hour", hour)
                            .putStringSet("hidden", call.argument<List<String>>("hidden")!!.toSet())
                            .putBoolean("notify", call.argument<Boolean>("notify")!!)
                            .putBoolean("lock", call.argument<Boolean>("lock")!!)
                            .apply()
                        Memories.schedule(this, moved)
                        Memories.refresh(this)
                        runOnUiThread { result.success(null) }
                    } catch (e: Throwable) {
                        runOnUiThread { result.error("sync", e.message, null) }
                    }
                }
                "askNotify" -> {
                    if (Build.VERSION.SDK_INT >= 33) requestPermissions(arrayOf("android.permission.POST_NOTIFICATIONS"), 7)
                    result.success(null)
                }
                "exif" -> thread {
                    try {
                        val video = call.argument<Boolean>("video") == true
                        var path = ""
                        var bytes = 0L
                        contentResolver.query(
                            mediaUri(call.argument<String>("id")!!, video),
                            arrayOf(MediaStore.MediaColumns.DATA, MediaStore.MediaColumns.SIZE), null, null, null
                        )?.use {
                            if (it.moveToFirst()) {
                                path = it.getString(0) ?: ""
                                bytes = it.getLong(1)
                            }
                        }
                        val map = mutableMapOf<String, Any?>("path" to path, "size" to bytes)
                        if (!video) try {
                            val exif = android.media.ExifInterface(path)
                            listOf("Make", "Model", "FNumber", "FocalLengthIn35mmFilm", "ISOSpeedRatings",
                                "ExposureBiasValue", "ExposureTime").forEach { map[it] = exif.getAttribute(it) }
                            val point = FloatArray(2)
                            if (exif.getLatLong(point)) {
                                map["lat"] = point[0].toDouble()
                                map["lng"] = point[1].toDouble()
                            }
                        } catch (e: Exception) {
                            // No readable EXIF.
                        }
                        runOnUiThread { result.success(map) }
                    } catch (e: Throwable) {
                        runOnUiThread { result.error("exif", e.message, null) }
                    }
                }
                "maps" -> try {
                    val at = "${call.argument<Double>("lat")},${call.argument<Double>("lng")}"
                    startActivity(Intent(Intent.ACTION_VIEW, android.net.Uri.parse("geo:$at?q=$at")))
                    result.success(null)
                } catch (e: Exception) {
                    result.error("maps", "Tidak ada aplikasi peta", null)
                }
                "rename" -> thread {
                    try {
                        check(Build.VERSION.SDK_INT >= 29) { "Ganti nama butuh Android 10 ke atas" }
                        val values = android.content.ContentValues()
                        values.put(MediaStore.MediaColumns.DISPLAY_NAME, call.argument<String>("name")!!)
                        val uri = mediaUri(call.argument<String>("id")!!, call.argument<Boolean>("video") == true)
                        check(contentResolver.update(uri, values, null, null) == 1) { "Nama tidak bisa diubah" }
                        runOnUiThread { result.success(null) }
                    } catch (e: Throwable) {
                        runOnUiThread { result.error("rename", e.message, null) }
                    }
                }
                "apps" -> thread {
                    val intent = sendIntent(call.argument<Boolean>("multiple")!!, call.argument<String>("mime")!!)
                    val apps = packageManager.queryIntentActivities(intent, 0)
                        .filter { it.activityInfo.packageName != packageName }
                        .map {
                            val icon = Bitmap.createBitmap(96, 96, Bitmap.Config.ARGB_8888)
                            val drawable = it.loadIcon(packageManager)
                            drawable.setBounds(0, 0, 96, 96)
                            drawable.draw(Canvas(icon))
                            val out = ByteArrayOutputStream()
                            icon.compress(Bitmap.CompressFormat.PNG, 100, out)
                            mapOf(
                                "label" to it.loadLabel(packageManager).toString(),
                                "pkg" to it.activityInfo.packageName,
                                "name" to it.activityInfo.name,
                                "icon" to out.toByteArray()
                            )
                        }
                    runOnUiThread { result.success(apps) }
                }
                "clean" -> thread {
                    try {
                        val videos = call.argument<List<Boolean>>("videos")!!
                        val paths = call.argument<List<String>>("ids")!!.mapIndexed { i, id ->
                            outgoing(id, videos[i], call.argument<Int>("size") ?: 0).path
                        }
                        runOnUiThread { result.success(paths) }
                    } catch (e: Throwable) {
                        runOnUiThread { result.error("clean", e.message, null) }
                    }
                }
                "send" -> thread {
                    try {
                        val ids = call.argument<List<String>>("ids")!!
                        val videos = call.argument<List<Boolean>>("videos")!!
                        val strip = call.argument<Boolean>("clean") == true
                        val size = call.argument<Int>("size") ?: 0
                        // Never fall back to the original: that would leak the location silently.
                        val uris = ArrayList(ids.indices.map {
                            if (strip || (size > 0 && !videos[it])) FileProvider.getUriForFile(
                                this, "$packageName.clean", outgoing(ids[it], videos[it], size))
                            else mediaUri(ids[it], videos[it])
                        })
                        val intent = sendIntent(uris.size > 1, call.argument<String>("mime")!!)
                            .setClassName(call.argument<String>("pkg")!!, call.argument<String>("name")!!)
                            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        if (uris.size > 1) intent.putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
                        else intent.putExtra(Intent.EXTRA_STREAM, uris[0])
                        val clip = ClipData.newUri(contentResolver, "media", uris[0])
                        uris.drop(1).forEach { clip.addItem(ClipData.Item(it)) }
                        intent.clipData = clip
                        runOnUiThread {
                            try {
                                startActivity(intent)
                                result.success(null)
                            } catch (e: Exception) {
                                result.error("send", e.message, null)
                            }
                        }
                    } catch (e: Throwable) {
                        runOnUiThread { result.error("send", e.message, null) }
                    }
                }
                "pdf" -> thread {
                    try {
                        val name = savePdf((call.arguments as List<*>).map { it as String })
                        runOnUiThread { result.success(name) }
                    } catch (e: Throwable) {
                        runOnUiThread { result.error("pdf", e.message, null) }
                    }
                }
                "auth" -> authenticate(result)
                "saveDoc" -> {
                    pending = result
                    pendingText = call.arguments as String
                    startActivityForResult(
                        Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
                            .setType("application/json").putExtra(Intent.EXTRA_TITLE, "kala-cadangan.json"), 3)
                }
                "openDoc" -> {
                    pending = result
                    startActivityForResult(
                        Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*"), 4)
                }
                "compress" -> {
                    val id = call.argument<String>("id")!!
                    if (!call.argument<Boolean>("video")!!) {
                        thread {
                            try {
                                val path = jpegCopy(id, 2560, 75, File(cacheDir, "small_$id.jpg")).path
                                runOnUiThread { result.success(path) }
                            } catch (e: Throwable) {
                                runOnUiThread { result.error("compress", e.message, null) }
                            }
                        }
                    } else {
                        val out = File(cacheDir, "small_$id.mp4")
                        val item = EditedMediaItem.Builder(MediaItem.fromUri(mediaUri(id, true)))
                            .setEffects(Effects(listOf(), listOf(Presentation.createForHeight(call.argument<Int>("height")!!))))
                            .build()
                        Transformer.Builder(this).setVideoMimeType(MimeTypes.VIDEO_H264)
                            .addListener(object : Transformer.Listener {
                                override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                                    result.success(out.path)
                                }

                                override fun onError(
                                    composition: Composition, exportResult: ExportResult, exportException: ExportException
                                ) {
                                    out.delete()
                                    result.error("compress", exportException.message, null)
                                }
                            })
                            .build()
                            .start(item, out.path)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        val uri = data?.data
        if (requestCode == 3 || requestCode == 4) {
            val waiting = pending ?: return
            pending = null
            if (resultCode != RESULT_OK || uri == null) return waiting.success(null)
            try {
                if (requestCode == 3) {
                    contentResolver.openOutputStream(uri, "wt")!!.use { it.write(pendingText.toByteArray()) }
                    waiting.success("ok")
                } else {
                    waiting.success(contentResolver.openInputStream(uri)!!.bufferedReader().use { it.readText() })
                }
            } catch (e: Exception) {
                waiting.error("document", e.message, null)
            }
            return
        }
        if (requestCode == 2 && resultCode == RESULT_OK && uri != null) {
            contentResolver.takePersistableUriPermission(
                uri, Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
        }
    }

    // Self-update. Android 12+ can skip the confirmation once "install unknown apps" is allowed.
    // Android itself rejects an APK signed with a different key.
    private fun install(apk: File) {
        val installer = packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
        params.setAppPackageName(packageName)
        if (Build.VERSION.SDK_INT >= 31) {
            params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
        }
        val id = installer.createSession(params)
        installer.openSession(id).use { session ->
            session.openWrite("apk", 0, apk.length()).use { out ->
                apk.inputStream().use { it.copyTo(out) }
                session.fsync(out)
            }
            // The system adds the status extras, so the PendingIntent must be mutable.
            val mutable = if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0
            val status = PendingIntent.getBroadcast(
                this, id, Intent(this, InstallReceiver::class.java), PendingIntent.FLAG_UPDATE_CURRENT or mutable)
            session.commit(status.intentSender)
        }
    }

    // Fingerprint, face or the screen lock, using the system prompt.
    private fun authenticate(result: MethodChannel.Result) {
        if (!(getSystemService(KEYGUARD_SERVICE) as KeyguardManager).isDeviceSecure) return result.success(true)
        var done = false
        fun finish(ok: Boolean) {
            if (!done) {
                done = true
                result.success(ok)
            }
        }
        val builder = BiometricPrompt.Builder(this).setTitle("Buka kunci Kala")
        if (Build.VERSION.SDK_INT >= 30) {
            builder.setAllowedAuthenticators(
                BiometricManager.Authenticators.BIOMETRIC_WEAK or BiometricManager.Authenticators.DEVICE_CREDENTIAL)
        } else if (Build.VERSION.SDK_INT == 29) {
            builder.setDeviceCredentialAllowed(true)
        } else {
            builder.setNegativeButton("Batal", mainExecutor) { _, _ -> finish(false) }
        }
        builder.build().authenticate(CancellationSignal(), mainExecutor, object : BiometricPrompt.AuthenticationCallback() {
            override fun onAuthenticationSucceeded(auth: BiometricPrompt.AuthenticationResult?) = finish(true)
            override fun onAuthenticationError(errorCode: Int, errString: CharSequence?) = finish(false)
        })
    }

    // Re-encoding drops all metadata, location included; rotation is applied to the pixels.
    private fun jpegCopy(id: String, maxSide: Int, quality: Int, out: File): File {
        val source = ImageDecoder.createSource(contentResolver, mediaUri(id, false))
        val bitmap = ImageDecoder.decodeBitmap(source) { decoder, info, _ ->
            decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            val k = minOf(1f, maxSide.toFloat() / maxOf(info.size.width, info.size.height))
            decoder.setTargetSize((info.size.width * k).toInt(), (info.size.height * k).toInt())
        }
        out.parentFile?.mkdirs()
        out.outputStream().use { bitmap.compress(Bitmap.CompressFormat.JPEG, quality, it) }
        bitmap.recycle()
        return out
    }

    private fun outgoing(id: String, video: Boolean, size: Int): File = when {
        video -> cleanedVideo(id)
        size > 0 -> jpegCopy(id, size, 90, File(cacheDir, "clean/kecil_${size}_$id.jpg"))
        else -> cleaned(id)
    }

    private fun cleaned(id: String): File = jpegCopy(id, 8192, 95, File(cacheDir, "clean/foto_$id.jpg"))

    // Copies audio and video samples into a new file without re-encoding; the location stays behind.
    private fun cleanedVideo(id: String, audio: Boolean = true): File {
        val uri = mediaUri(id, true)
        val out = File(cacheDir, "clean/video_${audio}_$id.mp4")
        out.parentFile?.mkdirs()
        // Old copies are large, so drop those older than a day.
        out.parentFile?.listFiles()
            ?.filter { System.currentTimeMillis() - it.lastModified() > 86_400_000 }
            ?.forEach { it.delete() }
        val extractor = MediaExtractor()
        var muxer: MediaMuxer? = null
        try {
            extractor.setDataSource(this, uri, null)
            val mux = MediaMuxer(out.path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
            muxer = mux
            val meta = MediaMetadataRetriever()
            try {
                meta.setDataSource(this, uri)
                mux.setOrientationHint(
                    meta.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toInt() ?: 0)
            } finally {
                meta.release()
            }
            val tracks = mutableMapOf<Int, Int>()
            var size = 8 shl 20
            for (i in 0 until extractor.trackCount) {
                val format = extractor.getTrackFormat(i)
                val mime = format.getString(MediaFormat.KEY_MIME)!!
                // Other tracks are metadata, which can hold GPS data.
                if (!mime.startsWith("video/") && !(audio && mime.startsWith("audio/"))) continue
                tracks[i] = mux.addTrack(format)
                extractor.selectTrack(i)
                if (format.containsKey(MediaFormat.KEY_MAX_INPUT_SIZE)) {
                    size = maxOf(size, format.getInteger(MediaFormat.KEY_MAX_INPUT_SIZE))
                }
            }
            mux.start()
            val buffer = ByteBuffer.allocate(size)
            val info = MediaCodec.BufferInfo()
            while (true) {
                val n = extractor.readSampleData(buffer, 0)
                if (n < 0) break
                val key = extractor.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC != 0
                info.set(0, n, extractor.sampleTime, if (key) MediaCodec.BUFFER_FLAG_KEY_FRAME else 0)
                mux.writeSampleData(tracks[extractor.sampleTrackIndex]!!, buffer, info)
                extractor.advance()
            }
            mux.stop()
            return out
        } catch (e: Throwable) {
            out.delete()
            throw e
        } finally {
            muxer?.release()
            extractor.release()
        }
    }

    private fun sendIntent(multiple: Boolean, mime: String) =
        Intent(if (multiple) Intent.ACTION_SEND_MULTIPLE else Intent.ACTION_SEND).setType(mime)

    // One photo per A4 page, saved to Download.
    private fun savePdf(ids: List<String>): String {
        check(ids.size <= 30) { "Maksimal 30 foto per PDF" }
        val document = PdfDocument()
        try {
            ids.forEachIndexed { index, id ->
                // ImageDecoder applies the photo's rotation and can shrink while decoding.
                val source = ImageDecoder.createSource(contentResolver, mediaUri(id, false))
                val bitmap = ImageDecoder.decodeBitmap(source) { decoder, info, _ ->
                    decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
                    val k = minOf(1f, 1200f / maxOf(info.size.width, info.size.height))
                    decoder.setTargetSize((info.size.width * k).toInt(), (info.size.height * k).toInt())
                }
                val page = document.startPage(PdfDocument.PageInfo.Builder(595, 842, index + 1).create())
                val k = minOf(563f / bitmap.width, 810f / bitmap.height)
                val w = bitmap.width * k
                val h = bitmap.height * k
                val area = RectF((595 - w) / 2, (842 - h) / 2, (595 + w) / 2, (842 + h) / 2)
                page.canvas.drawBitmap(bitmap, null, area, Paint(Paint.FILTER_BITMAP_FLAG))
                document.finishPage(page)
            }
            val name = "Kala_${System.currentTimeMillis()}.pdf"
            if (Build.VERSION.SDK_INT >= 29) {
                val values = ContentValues().apply {
                    put(MediaStore.MediaColumns.DISPLAY_NAME, name)
                    put(MediaStore.MediaColumns.MIME_TYPE, "application/pdf")
                }
                val uri = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)!!
                contentResolver.openOutputStream(uri)!!.use { document.writeTo(it) }
            } else {
                val folder = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
                folder.mkdirs()
                File(folder, name).outputStream().use { document.writeTo(it) }
            }
            return name
        } finally {
            document.close()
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
