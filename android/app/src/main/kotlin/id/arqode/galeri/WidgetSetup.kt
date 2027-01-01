package id.arqode.galeri

import android.app.Activity
import android.app.AlertDialog
import android.appwidget.AppWidgetManager
import android.content.Intent
import android.os.Bundle
import kotlin.concurrent.thread

// Asked when a widget is placed (or reconfigured): what should it show?
class WidgetSetup : Activity() {
    private val id by lazy {
        intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID)
    }

    private val result by lazy { Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id) }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setResult(RESULT_CANCELED, result)
        if (id == AppWidgetManager.INVALID_APPWIDGET_ID) return finish()
        if (savedInstanceState != null) return
        AlertDialog.Builder(this, android.R.style.Theme_DeviceDefault_Dialog_Alert)
            .setTitle("Isi widget")
            .setItems(arrayOf("Kenangan hari ini", "Pilih foto", "Pilih video")) { _, which ->
                if (which == 0) done(null)
                else startActivityForResult(
                    // Kala's own picker.
                    Intent(Intent.ACTION_GET_CONTENT).setPackage(packageName)
                        .setType(if (which == 1) "image/*" else "video/*"), 1)
            }
            .setOnCancelListener { finish() }
            .show()
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        val uri = data?.data
        if (resultCode == RESULT_OK && uri != null) done(uri.toString()) else finish()
    }

    private fun done(uri: String?) {
        Memories.prefs(this).edit().putString("widget$id", uri).apply()
        val app = applicationContext
        thread { runCatching { Memories.refresh(app) } }
        setResult(RESULT_OK, result)
        finish()
    }
}
