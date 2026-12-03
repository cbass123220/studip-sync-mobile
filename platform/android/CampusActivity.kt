package de.studipsync.studip_sync_mobile

import android.app.Activity
import android.app.AlertDialog
import android.content.Intent
import android.graphics.Color
import android.net.Uri
import android.os.Bundle
import android.os.StatFs
import android.view.View
import android.view.WindowManager
import android.webkit.CookieManager
import android.webkit.WebResourceRequest
import android.webkit.WebStorage
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import org.json.JSONArray
import org.json.JSONTokener
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

/** The campus owns every login and MFA form. There is no JavaScript bridge. */
class CampusActivity : Activity() {
    private val host = "studip.tu-braunschweig.de"
    private val courses get() = "https://$host/dispatch.php/my_courses"
    private lateinit var web: WebView
    private lateinit var address: TextView
    private lateinit var courseButton: Button
    private val io = Executors.newSingleThreadExecutor()
    @Volatile private var closed = false
    private var busy = false
    private var staged: File? = null
    private val maxPdf = 64L * 1024 * 1024
    private val reserve = 32L * 1024 * 1024

    private fun campus(uri: Uri) = uri.scheme == "https" && uri.host == host &&
        uri.userInfo == null && (uri.port == -1 || uri.port == 443)
    private fun loginSite(uri: Uri): Boolean {
        val domain = uri.host ?: return false
        return uri.scheme == "https" && uri.userInfo == null && (uri.port == -1 || uri.port == 443) &&
            listOf("tu-braunschweig.de","tu-bs.de","duosecurity.com").any { domain == it || domain.endsWith(".$it") }
    }
    private fun isDownload(uri: Uri): Boolean {
        if (!campus(uri)) return false
        val path = uri.path ?: return false
        return (path == "/sendfile.php" && uri.getQueryParameter("file_id") != null) ||
            Regex("^/dispatch\\.php/file/download/[0-9a-fA-F]{32}(?:/.*)?$").matches(path) ||
            Regex("^/download/(normal|force_download)/[0-9]+/[^/]+/.*$").matches(path)
    }

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        window.setFlags(WindowManager.LayoutParams.FLAG_SECURE, WindowManager.LayoutParams.FLAG_SECURE)
        val column = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        val bar = LinearLayout(this)
        fun button(label: String, action: () -> Unit) = Button(this).apply {
            text = label; isAllCaps = false; setOnClickListener { action() }; bar.addView(this)
        }
        button("Zurück") { if (web.canGoBack()) web.goBack() else finish() }
        courseButton = button(if(intent.getBooleanExtra("select",false)) "Kurse übernehmen" else "Kurse") { if (web.url?.substringBefore('?') == courses) showCourses() else web.loadUrl(courses) }
        button("Sitzung beenden") { endSession() }
        address = TextView(this).apply { setPadding(16, 8, 16, 8); setTextColor(Color.DKGRAY); setBackgroundColor(Color.WHITE) }
        web = WebView(this)
        if (android.os.Build.VERSION.SDK_INT >= 26) web.importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS
        web.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            allowFileAccess = false
            allowContentAccess = false
            mixedContentMode = android.webkit.WebSettings.MIXED_CONTENT_NEVER_ALLOW
            cacheMode = android.webkit.WebSettings.LOAD_NO_CACHE
            @Suppress("DEPRECATION")
            setSaveFormData(false)
        }
        web.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                if (!request.isForMainFrame) return false
                val uri = request.url
                if (!loginSite(uri)) { note("Diese Anmeldeseite bitte im Systembrowser öffnen."); return true }
                if (isDownload(uri) && request.method == "GET") { offer(uri); return true }
                return false
            }
            override fun onPageStarted(view: WebView, url: String, icon: android.graphics.Bitmap?) {
                val uri = Uri.parse(url)
                if (!loginSite(uri)) { view.stopLoading(); return }
                address.text = "HTTPS · ${uri.host}"
            }
        }
        web.setDownloadListener { url, _, _, _, _ ->
            val uri = Uri.parse(url)
            if (isDownload(uri)) offer(uri) else note("Für diesen Dateilink bitte den Systembrowser verwenden.")
        }
        column.addView(web, LinearLayout.LayoutParams(-1,0,1f))
        column.addView(bar)
        androidx.core.view.ViewCompat.setOnApplyWindowInsetsListener(column) { view, insets ->
            val bars = insets.getInsets(androidx.core.view.WindowInsetsCompat.Type.systemBars() or
                androidx.core.view.WindowInsetsCompat.Type.displayCutout())
            view.setPadding(bars.left, bars.top, bars.right, bars.bottom)
            insets
        }
        setContentView(column)
        web.loadUrl(courses)
    }

    private fun showCourses() {
        // Only course links and table captions on the original course overview.
        val script = """
          (() => Array.from(document.querySelectorAll('main table tbody tr, #layout_content table tbody tr'))
            .flatMap(row => {
              const anchor = Array.from(row.querySelectorAll('a[href]')).find(a => {
                const u = new URL(a.href);
                return u.origin === location.origin && u.pathname === '/dispatch.php/course/go' &&
                  /^[a-f0-9]{32}$/i.test(u.searchParams.get('to') || '') && !u.searchParams.has('redirect_to');
              });
              if (!anchor) return [];
              return [[new URL(anchor.href).searchParams.get('to'), anchor.textContent.trim(),
                row.closest('table').caption?.textContent.trim() || 'Veranstaltungen']];
            }))()
        """.trimIndent()
        web.evaluateJavascript(script) { result ->
            if (closed || web.url?.substringBefore('?') != courses) return@evaluateJavascript
            val rows = runCatching { JSONTokener(result).nextValue() as? JSONArray }.getOrNull()
            if (rows == null || rows.length() == 0) { note("Keine Kurse erkannt. Du kannst die Originalansicht verwenden."); return@evaluateJavascript }
            if(intent.getBooleanExtra("select",false)){
                CookieManager.getInstance().flush()
                val identity = """
                    (() => {
                      if (location.origin !== 'https://studip.tu-braunschweig.de' || location.pathname !== '/dispatch.php/my_courses') return null;
                      const id = window.STUDIP?.USER_ID;
                      if (typeof id === 'string' && /^[a-f0-9]{32}$/i.test(id)) return 'id:' + id.toLowerCase();
                      for (const a of document.querySelectorAll('#profile-menu a[href], #avatar-menu a[href], header a[rel="me"]')) {
                        const u = new URL(a.href);
                        if (u.origin !== location.origin || u.pathname !== '/dispatch.php/profile') continue;
                        const user = u.searchParams.get('username');
                        if (user && /^[a-z0-9_.-]{1,128}$/i.test(user)) return 'name:' + user;
                      }
                      return null;
                    })()
                """.trimIndent()
                web.evaluateJavascript(identity) { value ->
                    if(closed || web.url?.substringBefore('?')!=courses)return@evaluateJavascript
                    val account=runCatching { JSONTokener(value).nextValue() as? String }.getOrNull()
                    setResult(RESULT_OK,Intent().putExtra("courses",rows.toString()).putExtra("account",account))
                    finish()
                }
                return@evaluateJavascript
            }
            val groups = linkedMapOf<String, MutableMap<String,String>>()
            for (i in 0 until rows.length()) {
                val row=rows.optJSONArray(i) ?: continue
                val id=row.optString(0)
                if (!Regex("[a-fA-F0-9]{32}").matches(id)) continue
                groups.getOrPut(row.optString(2)) { linkedMapOf() }[id]=row.optString(1)
            }
            val terms=groups.keys.toList()
            AlertDialog.Builder(this).setTitle("Semester").setItems(terms.toTypedArray()) { _, term ->
                val entries=groups.getValue(terms[term]).entries.toList()
                AlertDialog.Builder(this).setTitle(terms[term]).setItems(entries.map { it.value }.toTypedArray()) { _, index ->
                    val id=entries[index].key
                    web.loadUrl("https://$host/dispatch.php/course/go?to=$id&redirect_to=dispatch.php%2Fcourse%2Ffiles")
                }.show()
            }.show()
        }
    }

    private fun note(message: String) { if (!closed) address.text = message }
    private fun offer(uri: Uri) {
        if (busy) return
        AlertDialog.Builder(this).setTitle("Kurs-PDF offline speichern?")
            .setMessage("Nach dem Download wählst du den Speicherort in der Android-Dateiauswahl.")
            .setNegativeButton("Abbrechen",null).setPositiveButton("Herunterladen") { _,_ -> fetch(uri) }.show()
    }

    private fun fetch(start: Uri) {
        if (busy) return
        busy=true
        note("PDF wird geladen …")
        io.execute {
            val part=File.createTempFile("campus-", ".part",cacheDir)
            try {
                var uri=start
                var complete=false
                for (hop in 0..3) {
                    check(!closed && campus(uri))
                    val conn = URL(uri.toString()).openConnection() as HttpURLConnection
                    try {
                        conn.instanceFollowRedirects=false
                        conn.connectTimeout=10000; conn.readTimeout=20000
                        CookieManager.getInstance().getCookie(uri.toString())?.let { conn.setRequestProperty("Cookie",it) }
                        val code=conn.responseCode
                        if (code in 300..399) {
                            uri=Uri.parse(URL(URL(uri.toString()),conn.getHeaderField("Location") ?: error("redirect")).toString())
                            check(isDownload(uri))
                            continue
                        }
                        check(code==200)
                        val cap=minOf(maxPdf,StatFs(cacheDir.path).availableBytes-reserve)
                        val expected = conn.getHeaderField("Content-Length")?.toLongOrNull() ?: -1
                        check(cap>0 && expected<=cap)
                        var size=0L
                        conn.inputStream.buffered().use { input ->
                            input.mark(6)
                            val header=ByteArray(5)
                            java.io.DataInputStream(input).readFully(header)
                            check(header.contentEquals("%PDF-".toByteArray()))
                            input.reset()
                            part.outputStream().use { output ->
                                val buffer=ByteArray(32768)
                                while(true) {
                                    val n=input.read(buffer); if(n<0)break
                                    size+=n;check(!closed && size<=cap)
                                    output.write(buffer,0,n)
                                }
                            }
                        }
                        check(size>5 && (expected<0 || size==expected))
                        complete=true;break
                    } finally {conn.disconnect()}
                }
                check(complete)
                runOnUiThread {
                    if(closed){part.delete();return@runOnUiThread}
                    staged=part
                    val name=uri.lastPathSegment?.takeIf { it.endsWith(".pdf",true) }
                        ?.replace(Regex("[^\\p{L}\\p{N}._ -]"),"_")?.take(100) ?: "Studienunterlage.pdf"
                    try {
                        startActivityForResult(Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                            type="application/pdf";addCategory(Intent.CATEGORY_OPENABLE);putExtra(Intent.EXTRA_TITLE,name)
                        },702)
                    } catch(_:Exception){part.delete();staged=null;busy=false;note("Kein Dateianbieter verfügbar.")}
                }
            } catch(_:Exception){
                part.delete()
                runOnUiThread{busy=false;note("PDF nicht geladen. Prüfe Sitzung, Zugriffsrecht, Speicher und Verbindung.")}
            }
        }
    }
    @Deprecated("Android activity result callback")
    override fun onActivityResult(requestCode:Int,resultCode:Int,data:Intent?){
        super.onActivityResult(requestCode,resultCode,data)
        if(requestCode!=702)return
        val part=staged ?: return
        staged=null
        val uri=data?.data
        if(resultCode!=RESULT_OK || uri==null){part.delete();busy=false;note("Speichern abgebrochen.");return}
        io.execute {
            try {
                val output=contentResolver.openOutputStream(uri,"w") ?: error("Dateianbieter")
                output.use { dest -> part.inputStream().use { it.copyTo(dest) } }
                runOnUiThread { if(!closed) {setResult(RESULT_OK,Intent().setData(uri));finish()} }
            } catch(_:Exception){runOnUiThread{busy=false;note("Speichern fehlgeschlagen. Prüfe den Zielordner.")}}
            finally {part.delete()}
        }
    }
    private fun endSession(){
        if(busy){note("Beende zuerst den Download.");return}
        getSharedPreferences("campusProfile",MODE_PRIVATE).edit().clear().putBoolean("signedOut",true).commit()
        web.stopLoading();web.clearHistory();web.clearCache(true);WebStorage.getInstance().deleteAllData()
        CookieManager.getInstance().removeAllCookies { CookieManager.getInstance().flush();finish() }
    }
    override fun onDestroy(){
        closed=true;staged?.delete();web.stopLoading();web.destroy();io.shutdown();super.onDestroy()
    }
}
