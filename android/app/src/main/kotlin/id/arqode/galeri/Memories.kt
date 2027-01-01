package id.arqode.galeri

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.ContentUris
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.provider.MediaStore
import android.util.Log
import android.view.View
import android.widget.RemoteViews
import java.util.Calendar
import kotlin.concurrent.thread

// Home-screen widget ("On this day", a photo or a video) and a daily notification.
class Memories : AppWidgetProvider() {
    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        prefs(context).edit().apply { appWidgetIds.forEach { remove("widget$it") } }.apply()
    }

    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action
        if (action != AppWidgetManager.ACTION_APPWIDGET_UPDATE && action != Intent.ACTION_BOOT_COMPLETED && action != DAILY) {
            super.onReceive(context, intent)
            return
        }
        val pending = goAsync()
        thread {
            try {
                if (action != DAILY) schedule(context)
                refresh(context)
                if (action == DAILY) announce(context)
            } catch (e: Exception) {
                Log.w("Kala", "memories", e)
            } finally {
                pending.finish()
            }
        }
    }

    companion object {
        private const val DAILY = "id.arqode.galeri.DAILY"

        fun prefs(c: Context) = c.getSharedPreferences("memories", Context.MODE_PRIVATE)

        private class Found(val uri: Uri, val years: Int, val count: Int)

        // The most recent earlier year that has photos from today's date, hidden ones left out.
        private fun find(c: Context): Found? {
            val hidden = prefs(c).getStringSet("hidden", emptySet())!!
            val today = Calendar.getInstance()
            val day = Calendar.getInstance()
            val found = mutableMapOf<Int, MutableList<Long>>()
            val columns = arrayOf(
                MediaStore.Images.Media._ID, MediaStore.Images.Media.DATE_TAKEN, MediaStore.Images.Media.DATE_ADDED)
            c.contentResolver.query(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, columns, null, null, null)?.use {
                while (it.moveToNext()) {
                    day.timeInMillis = if (it.getLong(1) > 0) it.getLong(1) else it.getLong(2) * 1000
                    val years = today.get(Calendar.YEAR) - day.get(Calendar.YEAR)
                    if (years > 0 && day.get(Calendar.MONTH) == today.get(Calendar.MONTH) &&
                        day.get(Calendar.DAY_OF_MONTH) == today.get(Calendar.DAY_OF_MONTH) &&
                        it.getString(0) !in hidden
                    ) found.getOrPut(years) { mutableListOf() }.add(it.getLong(0))
                }
            }
            val years = found.keys.minOrNull() ?: return null
            val ids = found[years]!!
            return Found(
                ContentUris.withAppendedId(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, ids.first()), years, ids.size)
        }

        private fun open(c: Context) = PendingIntent.getActivity(
            c, 0, c.packageManager.getLaunchIntentForPackage(c.packageName)!!,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)

        fun refresh(c: Context) {
            val manager = AppWidgetManager.getInstance(c)
            val locked = prefs(c).getBoolean("lock", false)
            val memory by lazy { memoryViews(c, locked) }
            for (id in manager.getAppWidgetIds(ComponentName(c, Memories::class.java))) {
                val chosen = prefs(c).getString("widget$id", null)
                manager.updateAppWidget(id, if (chosen == null) memory else mediaViews(c, id, Uri.parse(chosen), locked))
            }
        }

        private fun memoryViews(c: Context, locked: Boolean): RemoteViews {
            // A locked app shows no photo on the home screen.
            val found = if (locked) null else find(c)
            val text = when {
                locked -> "Kala terkunci"
                found == null -> "Belum ada kenangan hari ini"
                else -> "${found.years} tahun lalu hari ini"
            }
            return views(c, found?.let { runCatching { picture(c, it.uri) }.getOrNull() }, text, false, open(c))
        }

        // The photo or video the user chose for this widget.
        private fun mediaViews(c: Context, id: Int, uri: Uri, locked: Boolean): RemoteViews {
            val video = "video" in uri.pathSegments
            val hidden = uri.lastPathSegment in prefs(c).getStringSet("hidden", emptySet())!!
            // Deleted, moved or unreadable files must not stop the other widgets from updating.
            val bitmap = if (locked || hidden) null else
                runCatching { if (video) frame(c, uri) else picture(c, uri) }.getOrNull()
            if (bitmap == null) {
                return views(c, null, if (locked) "Kala terkunci" else "File tidak tersedia", false, open(c))
            }
            val view = Intent(Intent.ACTION_VIEW)
                .setPackage(c.packageName)
                .setDataAndType(uri, if (video) "video/*" else "image/*")
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            return views(c, bitmap, "", video, PendingIntent.getActivity(
                c, 100 + id, view, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
        }

        private fun views(c: Context, bitmap: Bitmap?, text: String, play: Boolean, tap: PendingIntent) =
            RemoteViews(c.packageName, R.layout.memory_widget).apply {
                if (bitmap != null) setImageViewBitmap(R.id.memory_image, bitmap)
                setViewVisibility(R.id.memory_image, if (bitmap == null) View.GONE else View.VISIBLE)
                setViewVisibility(R.id.memory_play, if (play) View.VISIBLE else View.GONE)
                setTextViewText(R.id.memory_text, text)
                setViewVisibility(R.id.memory_text, if (text.isEmpty()) View.GONE else View.VISIBLE)
                setOnClickPendingIntent(R.id.memory_root, tap)
            }

        private fun picture(c: Context, uri: Uri): Bitmap =
            ImageDecoder.decodeBitmap(ImageDecoder.createSource(c.contentResolver, uri)) { d, info, _ ->
                d.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
                val k = minOf(1f, 500f / maxOf(info.size.width, info.size.height))
                d.setTargetSize((info.size.width * k).toInt(), (info.size.height * k).toInt())
            }

        private fun frame(c: Context, uri: Uri): Bitmap? {
            val reader = MediaMetadataRetriever()
            return try {
                reader.setDataSource(c, uri)
                reader.getScaledFrameAtTime(-1, MediaMetadataRetriever.OPTION_CLOSEST_SYNC, 500, 500)
            } finally {
                reader.release()
            }
        }

        private fun announce(c: Context) {
            if (!prefs(c).getBoolean("notify", false)) return
            val found = find(c) ?: return
            val manager = c.getSystemService(NotificationManager::class.java)
            manager.createNotificationChannel(
                NotificationChannel("memories", "Kenangan", NotificationManager.IMPORTANCE_DEFAULT))
            manager.notify(
                1,
                Notification.Builder(c, "memories")
                    .setSmallIcon(android.R.drawable.ic_menu_gallery)
                    .setContentTitle("Kenangan hari ini")
                    .setContentText("${found.count} foto dari ${found.years} tahun lalu")
                    .setContentIntent(open(c))
                    .setAutoCancel(true)
                    .build())
        }

        // Every day at the chosen hour. An alarm that is already set is left alone, unless the hour moved.
        fun schedule(c: Context, moved: Boolean = false) {
            val intent = Intent(c, Memories::class.java).setAction(DAILY)
            if (!moved && PendingIntent.getBroadcast(
                    c, 1, intent, PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE) != null) return
            val next = Calendar.getInstance().apply {
                set(Calendar.HOUR_OF_DAY, prefs(c).getInt("hour", 8))
                set(Calendar.MINUTE, 0)
                if (timeInMillis <= System.currentTimeMillis()) add(Calendar.DAY_OF_MONTH, 1)
            }
            c.getSystemService(AlarmManager::class.java).setInexactRepeating(
                AlarmManager.RTC, next.timeInMillis, AlarmManager.INTERVAL_DAY,
                PendingIntent.getBroadcast(c, 1, intent, PendingIntent.FLAG_IMMUTABLE))
        }
    }
}
