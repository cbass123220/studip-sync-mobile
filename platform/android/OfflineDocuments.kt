package de.studipsync.studip_sync_mobile

import android.database.Cursor
import android.database.MatrixCursor
import android.os.CancellationSignal
import android.os.ParcelFileDescriptor
import android.provider.DocumentsContract.Document
import android.provider.DocumentsContract.Root
import android.provider.DocumentsProvider
import android.webkit.MimeTypeMap
import java.io.File
import java.io.FileNotFoundException

/** Android's document picker exposes the active library read-only. */
class OfflineDocuments : DocumentsProvider() {
    private val documentColumns = arrayOf(Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME,
        Document.COLUMN_MIME_TYPE, Document.COLUMN_FLAGS, Document.COLUMN_SIZE, Document.COLUMN_LAST_MODIFIED)
    private fun scope(): String {
        val prefs = context!!.getSharedPreferences("campusProfile", 0)
        if (prefs.getBoolean("signedOut", false)) return "public"
        return prefs.getString("visible", "public") ?: "public"
    }
    private fun base() = File(context!!.filesDir, "Unterlagen/" + scope()).canonicalFile
    private fun file(id: String): File {
        val root = base()
        if (id.substringBefore(':') != scope() || !id.contains(':')) throw FileNotFoundException()
        val relative = id.substringAfter(':')
        if (relative.split('/').any { it == ".." || it.startsWith(".sync-") }) throw FileNotFoundException()
        val f = if (relative.isEmpty()) root else File(root, relative).canonicalFile
        if (f != root && (!f.path.startsWith(root.path + File.separator) || !f.exists())) throw FileNotFoundException()
        return f
    }
    private fun id(f: File) = scope() + ":" + f.relativeTo(base()).invariantSeparatorsPath
    private fun type(f: File) = if (f == base() || f.isDirectory) Document.MIME_TYPE_DIR else
        MimeTypeMap.getSingleton().getMimeTypeFromExtension(f.extension.lowercase()) ?: "application/octet-stream"
    private fun add(cursor: MatrixCursor, f: File) {
        val row = cursor.newRow()
        val values = mapOf(Document.COLUMN_DOCUMENT_ID to id(f), Document.COLUMN_DISPLAY_NAME to if(f==base()) "Stud.IP-Unterlagen" else f.name,
            Document.COLUMN_MIME_TYPE to type(f), Document.COLUMN_FLAGS to 0, Document.COLUMN_SIZE to if(f.isFile)f.length() else null,
            Document.COLUMN_LAST_MODIFIED to f.lastModified())
        for(column in cursor.columnNames) row.add(values[column])
    }
    override fun onCreate() = true
    override fun queryRoots(projection: Array<out String>?): Cursor {
        val cursor=MatrixCursor(projection ?: arrayOf(Root.COLUMN_ROOT_ID, Root.COLUMN_DOCUMENT_ID, Root.COLUMN_TITLE, Root.COLUMN_FLAGS, Root.COLUMN_ICON, Root.COLUMN_MIME_TYPES))
        val values=mapOf(Root.COLUMN_ROOT_ID to scope(),Root.COLUMN_DOCUMENT_ID to (scope()+":"),Root.COLUMN_TITLE to "Stud.IP-Unterlagen",
            Root.COLUMN_FLAGS to Root.FLAG_LOCAL_ONLY,Root.COLUMN_ICON to android.R.drawable.ic_menu_agenda,Root.COLUMN_MIME_TYPES to "*/*")
        val row=cursor.newRow()
        for(column in cursor.columnNames)row.add(values[column])
        return cursor
    }
    override fun queryDocument(documentId:String,projection:Array<out String>?):Cursor =
        MatrixCursor(projection ?: documentColumns).also { add(it,file(documentId)) }
    override fun queryChildDocuments(parentDocumentId:String,projection:Array<out String>?,sortOrder:String?):Cursor {
        val cursor=MatrixCursor(projection ?: documentColumns)
        val parent=file(parentDocumentId)
        for(child in parent.listFiles().orEmpty().filterNot { it.name.startsWith(".sync-") }.sortedBy { it.name.lowercase() }){
            if (child.canonicalFile == child.absoluteFile) add(cursor,child)
        }
        return cursor
    }
    override fun openDocument(documentId:String,mode:String,signal:CancellationSignal?):ParcelFileDescriptor {
        val source=file(documentId)
        if(mode!="r" || !source.isFile)throw FileNotFoundException()
        return ParcelFileDescriptor.open(source,ParcelFileDescriptor.MODE_READ_ONLY)
    }
}
