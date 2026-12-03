package de.studipsync.studip_sync_mobile

import android.app.Activity
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.os.StatFs
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.Executors
import kotlin.math.min
import kotlin.math.max

class MainActivity : FlutterActivity() {
    private val worker = Executors.newSingleThreadExecutor()
    private var picker: MethodChannel.Result? = null
    private var picked: Uri? = null
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "de.studipsync.mobile/documents")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "freeBytes" -> result.success(StatFs(filesDir.path).availableBytes)
                        "campus" -> {
                            if (picker != null) { result.error("busy","Dateiauswahl läuft.", null); return@setMethodCallHandler }
                            startActivityForResult(Intent(this,CampusActivity::class.java),703)
                            picker=result
                        }
                        "studip" -> {
                            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://studip.tu-braunschweig.de/dispatch.php/my_courses")))
                            result.success(null)
                        }
                        "pick" -> {
                            if (picker != null) { result.error("busy","Dateiauswahl läuft.", null); return@setMethodCallHandler }
                            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                type = "application/pdf"
                                addCategory(Intent.CATEGORY_OPENABLE)
                            }
                            startActivityForResult(intent, 701)
                            picker = result
                        }
                        "render" -> {
                            val hash = call.argument<String>("hash")
                            val index = call.argument<Int>("page") ?: 0
                            val uri = picked
                            worker.execute {
                                try {
                                    val descriptor = if (hash == null && uri != null) {
                                        contentResolver.openFileDescriptor(uri, "r") ?: error("Keine Datei")
                                    } else {
                                        require(hash != null && Regex("[a-f0-9]{64}").matches(hash))
                                        ParcelFileDescriptor.open(File(filesDir, "$hash.pdf"), ParcelFileDescriptor.MODE_READ_ONLY)
                                    }
                                    val page = descriptor.use { fd -> PdfRenderer(fd).use { renderer ->
                                        renderer.openPage(index).use { page ->
                                            val scale = min(1600.0/max(page.width,1),2200.0/max(page.height,1))
                                            val bitmap = Bitmap.createBitmap(max(1,(page.width*scale).toInt()),
                                                max(1,(page.height*scale).toInt()),Bitmap.Config.ARGB_8888)
                                            try {
                                                bitmap.eraseColor(Color.WHITE)
                                                page.render(bitmap,null,null,PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                                                val bytes=ByteArrayOutputStream()
                                                bitmap.compress(Bitmap.CompressFormat.PNG,100,bytes)
                                                mapOf("count" to renderer.pageCount,"image" to bytes.toByteArray())
                                            } finally { bitmap.recycle() }
                                        }
                                    } }
                                    runOnUiThread { result.success(page) }
                                } catch (_: Exception) {
                                    runOnUiThread { result.error("pdf","PDF kann nicht geöffnet werden.",null) }
                                }
                            }
                        }
                        else -> result.notImplemented()
                    }
                } catch (_: Exception) { result.error("android","Aktion auf diesem Gerät nicht verfügbar.",null) }
            }
    }
    @Deprecated("Android activity result callback")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode,resultCode,data)
        if (requestCode == 701 || requestCode == 703) {
            picked = if (resultCode == Activity.RESULT_OK) data?.data else null
            picker?.success(picked != null)
            picker = null
        }
    }
    override fun onDestroy() { worker.shutdown(); super.onDestroy() }
}
