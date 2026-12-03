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
    private val host = "studip.tu-braunschweig.de"
    private fun digest(value:String)=java.security.MessageDigest.getInstance("SHA-256").digest(value.toByteArray()).joinToString("") { "%02x".format(it) }
    private fun scopeTag():String?{
        val session=sessionTag() ?: return null
        val saved=getSharedPreferences("campusProfile",MODE_PRIVATE)
        return if(saved.getString("session",null)==session) saved.getString("scope",null) else session
    }
    private fun sessionTag(): String? {
        val cookies = android.webkit.CookieManager.getInstance().getCookie("https://$host/dispatch.php/my_courses") ?: return null
        val session = cookies.split(';').map { it.trim() }.firstOrNull {
            it.substringBefore('=').equals("Seminar_Session", true) || it.substringBefore('=').equals("PHPSESSID", true)
        } ?: return null
        return digest(session)
    }
    private fun localDocument(relative:String):File {
        val root = File(filesDir,"Unterlagen").canonicalFile
        val file = File(filesDir,relative).canonicalFile
        require(file.path.startsWith(root.path + File.separator))
        return file
    }
    private val worker = Executors.newSingleThreadExecutor()
    private var picker: MethodChannel.Result? = null
    private var picked: Uri? = null
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "de.studipsync.mobile/documents")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "storedBytes" -> worker.execute {
                            try {
                                val seen = mutableSetOf<Pair<Long, Long>>()
                                val originals = filesDir.listFiles().orEmpty().asSequence().filter {
                                    it.name.matches(Regex("[a-f0-9]{64}\\.pdf")) || it.name.endsWith(".retained")
                                }
                                val tree = File(filesDir, "Unterlagen").walkTopDown()
                                    .onEnter { it.canonicalFile == it.absoluteFile }.asSequence()
                                val bytes = (originals + tree).filter { it.isFile && !it.name.startsWith(".sync-") }
                                    .sumOf {
                                        val st = android.system.Os.lstat(it.path)
                                        if (seen.add(st.st_dev to st.st_ino)) st.st_size else 0L
                                    }
                                runOnUiThread { result.success(bytes) }
                            } catch (e: Exception) {
                                runOnUiThread { result.error("storage", "Speicherverbrauch nicht lesbar.", null) }
                            }
                        }
                        "freeBytes" -> result.success(StatFs(filesDir.path).availableBytes)
                        "scope" -> result.success(scopeTag())
                        "signedOut" -> result.success(getSharedPreferences("campusProfile",MODE_PRIVATE).getBoolean("signedOut",false))
                        "visibleScope" -> {
                            val value=call.argument<String>("scope")!!
                            require(value=="public" || (value==scopeTag()) || value==getSharedPreferences("campusProfile",MODE_PRIVATE).getString("scope",null))
                            getSharedPreferences("campusProfile",MODE_PRIVATE).edit().putString("visible",value).apply()
                            contentResolver.notifyChange(android.provider.DocumentsContract.buildRootsUri(packageName+".offline"),null)
                            result.success(null)
                        }
                        "wifi" -> {
                            val manager=getSystemService(CONNECTIVITY_SERVICE) as android.net.ConnectivityManager
                            val caps=manager.getNetworkCapabilities(manager.activeNetwork)
                            result.success(caps?.hasTransport(android.net.NetworkCapabilities.TRANSPORT_WIFI)==true)
                        }
                        "campusCookie" -> {
                            val uri=Uri.parse(call.argument<String>("url"))
                            require(uri.scheme=="https" && uri.host==host && uri.userInfo==null && (uri.port==-1 || uri.port==443))
                            val scope=scopeTag()
                            result.success(if(scope!=null && scope==call.argument<String>("scope")) android.webkit.CookieManager.getInstance().getCookie(uri.toString()) else null)
                        }
                        "linkBlob" -> {
                            val hash=call.argument<String>("hash")!!
                            require(Regex("[a-f0-9]{64}").matches(hash))
                            val target=localDocument(call.argument<String>("relative")!!)
                            val tmp=File(target.parentFile,".sync-"+java.util.UUID.randomUUID())
                            try {
                                val blob = File(filesDir, "$hash.pdf")
                                try {
                                    android.system.Os.link(blob.path, tmp.path)
                                } catch (error: android.system.ErrnoException) {
                                    if (error.errno !in setOf(android.system.OsConstants.EACCES,
                                            android.system.OsConstants.EPERM, android.system.OsConstants.EXDEV,
                                            android.system.OsConstants.EOPNOTSUPP)) throw error
                                    blob.copyTo(tmp)
                                }
                                android.system.Os.rename(tmp.path,target.path)
                            } finally {tmp.delete()}
                            result.success(null)
                        }
                        "openLocal" -> {
                            val file=localDocument(call.argument<String>("relative")!!)
                            val uri=androidx.core.content.FileProvider.getUriForFile(this,packageName+".documents",file)
                            val mime=android.webkit.MimeTypeMap.getSingleton().getMimeTypeFromExtension(file.extension.lowercase()) ?: "application/octet-stream"
                            val view=Intent(Intent.ACTION_VIEW).setDataAndType(uri,mime).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            startActivity(Intent.createChooser(view,file.name))
                            result.success(null)
                        }
                        "selectCourses" -> {
                            if(picker!=null){result.error("busy","Auswahl läuft.",null);return@setMethodCallHandler}
                            startActivityForResult(Intent(this,CampusActivity::class.java).putExtra("select",true),704)
                            picker=result
                        }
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
        if(requestCode==704){
            val rows=data?.getStringExtra("courses")
            val session=sessionTag()
            val identity=data?.getStringExtra("account")
            val scope=if(identity!=null)digest("$host/$identity") else session
            if(resultCode==Activity.RESULT_OK && session!=null && scope!=null && rows!=null){
                getSharedPreferences("campusProfile",MODE_PRIVATE).edit().putString("session",session)
                    .putString("scope",scope).putBoolean("signedOut",false).commit()
            }
            picker?.success(if(resultCode==Activity.RESULT_OK && rows!=null && scope!=null) mapOf("scope" to scope, "courses" to rows) else null)
            picker=null
        }
        if (requestCode == 701 || requestCode == 703) {
            picked = if (resultCode == Activity.RESULT_OK) data?.data else null
            picker?.success(picked != null)
            picker = null
        }
    }
    override fun onDestroy() { worker.shutdown(); super.onDestroy() }
}
