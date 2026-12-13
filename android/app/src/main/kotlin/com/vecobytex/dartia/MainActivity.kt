package com.vecobytex.dartia

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.FileNotFoundException

/**
 * Reaching the files the user works on, three ways, in order of how much they
 * let the app do:
 *
 *  1. All files access: with MANAGE_EXTERNAL_STORAGE granted (Android 11 and
 *     newer, or the storage permission of the era before it), a file the user
 *     opened maps to a real path, and a file that imports another one can read
 *     its neighbours with no query in between. [realPath] does that mapping,
 *     and only for the external-storage provider: a cloud provider's document
 *     has no path on the device.
 *  2. A folder the user granted through ACTION_OPEN_DOCUMENT_TREE. A tree grant
 *     covers every file under it, so a project can be read by document id with
 *     [readTreeFile], and [treeFor] says which granted folder holds a file.
 *  3. One document at a time through ACTION_OPEN_DOCUMENT, which is what the
 *     editor has always used: the grant is on that document and reaches
 *     nothing else.
 *
 * The picking, the reading and the writing happen here because Dart cannot
 * reach a `content://` URI on its own. Nothing here copies a file into the app.
 */
class MainActivity : FlutterActivity() {
    private val channelName = "dartia/saf"
    private val requestOpen = 4401
    private val requestCreate = 4402
    private val requestTree = 4403

    private var pendingResult: MethodChannel.Result? = null
    private var pendingIsCreate = false
    private var pendingIsTree = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openDocument" -> startPick(result, isCreate = false, name = null)
                    "createDocument" -> startPick(
                        result,
                        isCreate = true,
                        name = call.argument<String>("name"),
                    )
                    "openTree" -> startTreePick(result, call.argument<String>("nearUri"))
                    "readDocument" -> {
                        val uri = call.argument<String>("uri")
                        if (uri == null) {
                            result.error("bad-argument", "readDocument needs a uri", null)
                        } else {
                            readDocument(Uri.parse(uri), result)
                        }
                    }
                    "writeDocument" -> {
                        val uri = call.argument<String>("uri")
                        val text = call.argument<String>("content")
                        if (uri == null || text == null) {
                            result.error("bad-argument", "writeDocument needs uri and content", null)
                        } else {
                            writeDocument(Uri.parse(uri), text, result)
                        }
                    }
                    "hasPermission" -> {
                        val uri = call.argument<String>("uri")
                        result.success(uri != null && hasWritePermission(Uri.parse(uri)))
                    }
                    "releasePermission" -> {
                        val uri = call.argument<String>("uri")
                        if (uri != null) releasePermission(Uri.parse(uri))
                        result.success(null)
                    }
                    "allFilesAccess" -> result.success(hasAllFilesAccess())
                    "openAllFilesSettings" -> openAllFilesSettings(result)
                    "realPath" -> {
                        val uri = call.argument<String>("uri")
                        result.success(if (uri == null) null else realPath(Uri.parse(uri)))
                    }
                    "documentInfo" -> {
                        val uri = call.argument<String>("uri")
                        if (uri == null) {
                            result.error("bad-argument", "documentInfo needs a uri", null)
                        } else {
                            result.success(documentInfo(Uri.parse(uri)))
                        }
                    }
                    "treeFor" -> {
                        val uri = call.argument<String>("uri")
                        result.success(if (uri == null) null else treeFor(Uri.parse(uri)))
                    }
                    "readTreeFile" -> {
                        val tree = call.argument<String>("treeUri")
                        val documentId = call.argument<String>("documentId")
                        if (tree == null || documentId == null) {
                            result.error(
                                "bad-argument",
                                "readTreeFile needs treeUri and documentId",
                                null,
                            )
                        } else {
                            readTreeFile(Uri.parse(tree), documentId, result)
                        }
                    }
                    "children" -> {
                        val tree = call.argument<String>("treeUri")
                        val documentId = call.argument<String>("documentId")
                        if (tree == null) {
                            result.error("bad-argument", "children needs treeUri", null)
                        } else {
                            listChildren(Uri.parse(tree), documentId, result)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun startPick(result: MethodChannel.Result, isCreate: Boolean, name: String?) {
        if (pendingResult != null) {
            result.error("busy", "a document picker is already open", null)
            return
        }
        pendingResult = result
        pendingIsCreate = isCreate
        pendingIsTree = false

        val intent = if (isCreate) {
            Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "application/octet-stream"
                putExtra(Intent.EXTRA_TITLE, name ?: "untitled.dart")
            }
        } else {
            Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "*/*"
            }
        }
        // The write flag is what makes the document editable in place, and the
        // persistable flag is what lets the grant outlive this process.
        intent.addFlags(
            Intent.FLAG_GRANT_READ_URI_PERMISSION or
                Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION,
        )

        try {
            startActivityForResult(intent, if (isCreate) requestCreate else requestOpen)
        } catch (error: Exception) {
            pendingResult = null
            result.error("no-picker", "no file manager answered the request", error.message)
        }
    }

    /**
     * Asks for a folder. The grant is read and write, and it is persisted, so
     * the folder keeps working after a restart.
     *
     * [nearUri] is a hint: the picker opens at the folder the open file lives
     * in, instead of wherever it was last time.
     */
    private fun startTreePick(result: MethodChannel.Result, nearUri: String?) {
        if (pendingResult != null) {
            result.error("busy", "a picker is already open", null)
            return
        }
        pendingResult = result
        pendingIsCreate = false
        pendingIsTree = true

        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
            addFlags(
                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                    Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                    Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION,
            )
            if (nearUri != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                putExtra(DocumentsContract.EXTRA_INITIAL_URI, Uri.parse(nearUri))
            }
        }
        try {
            startActivityForResult(intent, requestTree)
        } catch (error: Exception) {
            pendingResult = null
            result.error("no-picker", "no file manager answered the request", error.message)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != requestOpen &&
            requestCode != requestCreate &&
            requestCode != requestTree
        ) {
            return
        }
        val result = pendingResult ?: return
        pendingResult = null
        val isTree = pendingIsTree
        val isCreate = pendingIsCreate
        pendingIsTree = false
        pendingIsCreate = false

        if (resultCode != Activity.RESULT_OK) {
            // Cancel is not an error: the Dart side treats null as "nothing
            // was picked" and leaves the editor alone.
            result.success(null)
            return
        }
        val uri = data?.data
        if (uri == null) {
            result.success(null)
            return
        }

        takePersistable(uri)

        if (isTree) {
            val documentId = try {
                DocumentsContract.getTreeDocumentId(uri)
            } catch (error: Exception) {
                result.error("not-a-tree", "that is not a folder", error.message)
                return
            }
            result.success(
                mapOf(
                    "uri" to uri.toString(),
                    "documentId" to documentId,
                    "name" to (displayName(uri) ?: documentId),
                ),
            )
            return
        }

        val name = displayName(uri) ?: "document.dart"

        if (isCreate) {
            // A document just created is empty; reading it here would only
            // risk a FileNotFound on a provider that has not flushed it yet.
            result.success(mapOf("uri" to uri.toString(), "name" to name, "content" to ""))
            return
        }

        try {
            val text = readText(uri)
            result.success(mapOf("uri" to uri.toString(), "name" to name, "content" to text))
        } catch (error: Exception) {
            result.error("unreadable", "the document could not be read", error.message)
        }
    }

    private fun takePersistable(uri: Uri) {
        try {
            contentResolver.takePersistableUriPermission(
                uri,
                Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION,
            )
        } catch (_: SecurityException) {
            // Some providers hand back a grant that cannot be persisted. The
            // document still works for this run; a restart will ask again.
        }
    }

    private fun releasePermission(uri: Uri) {
        try {
            contentResolver.releasePersistableUriPermission(
                uri,
                Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION,
            )
        } catch (_: SecurityException) {
        }
    }

    private fun hasWritePermission(uri: Uri): Boolean =
        contentResolver.persistedUriPermissions.any {
            it.uri == uri && it.isReadPermission && it.isWritePermission
        }

    /** Whether this build may read the storage by path, without a picker. */
    private fun hasAllFilesAccess(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            Environment.isExternalStorageManager()
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            checkSelfPermission(Manifest.permission.READ_EXTERNAL_STORAGE) ==
                PackageManager.PERMISSION_GRANTED
        } else {
            true
        }
    }

    /**
     * Opens the one settings screen that turns "All files access" on for this
     * app. Only ever called from a tap: nothing here decides to leave the app.
     */
    private fun openAllFilesSettings(result: MethodChannel.Result) {
        val packageUri = Uri.parse("package:$packageName")
        val first = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION, packageUri)
        } else {
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, packageUri)
        }
        try {
            startActivity(first)
            result.success(true)
            return
        } catch (_: Exception) {
            // Fall through to the screen that lists every app.
        }
        try {
            val fallback = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION)
            } else {
                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, packageUri)
            }
            startActivity(fallback)
            result.success(true)
        } catch (error: Exception) {
            result.error("no-settings", "no settings screen answered", error.message)
        }
    }

    /**
     * The real path behind a document URI, or null when there is none.
     *
     * Only the external-storage provider has one: its document ids are
     * `primary:relative/path` or `VOLUME:relative/path`. A cloud provider keeps
     * the bytes somewhere else, so a file there is read through SAF instead.
     */
    private fun realPath(uri: Uri): String? {
        if (uri.scheme == "file") return uri.path
        if (uri.authority != "com.android.externalstorage.documents") return null
        val documentId = try {
            DocumentsContract.getDocumentId(uri)
        } catch (_: Exception) {
            return null
        }
        val parts = documentId.split(":", limit = 2)
        val volume = parts[0]
        val relative = if (parts.size > 1) parts[1] else ""
        val base = if (volume.equals("primary", ignoreCase = true)) {
            Environment.getExternalStorageDirectory().absolutePath
        } else {
            "/storage/$volume"
        }
        return if (relative.isEmpty()) base else "$base/$relative"
    }

    private fun documentInfo(uri: Uri): Map<String, Any?>? {
        val documentId = try {
            DocumentsContract.getDocumentId(uri)
        } catch (_: Exception) {
            return null
        }
        var name: String? = null
        var modified = 0L
        var size = 0L
        try {
            contentResolver.query(uri, null, null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val nameIndex = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (nameIndex >= 0) name = cursor.getString(nameIndex)
                    val modifiedIndex =
                        cursor.getColumnIndex(DocumentsContract.Document.COLUMN_LAST_MODIFIED)
                    if (modifiedIndex >= 0 && !cursor.isNull(modifiedIndex)) {
                        modified = cursor.getLong(modifiedIndex)
                    }
                    val sizeIndex = cursor.getColumnIndex(OpenableColumns.SIZE)
                    if (sizeIndex >= 0 && !cursor.isNull(sizeIndex)) {
                        size = cursor.getLong(sizeIndex)
                    }
                }
            }
        } catch (_: Exception) {
            // A provider that will not answer still has a document id, which is
            // what the import resolution needs.
        }
        return mapOf(
            "uri" to uri.toString(),
            "documentId" to documentId,
            "name" to name,
            "lastModified" to modified,
            "size" to size,
        )
    }

    /**
     * The granted folder that holds [fileUri], or null when no granted folder
     * does.
     */
    private fun treeFor(fileUri: Uri): Map<String, Any?>? {
        val fileDocumentId = try {
            DocumentsContract.getDocumentId(fileUri)
        } catch (_: Exception) {
            return null
        }
        for (permission in contentResolver.persistedUriPermissions) {
            if (!permission.isReadPermission) continue
            val tree = permission.uri
            if (!DocumentsContract.isTreeUri(tree)) continue
            if (tree.authority != fileUri.authority) continue
            val root = try {
                DocumentsContract.getTreeDocumentId(tree)
            } catch (_: Exception) {
                continue
            }
            if (fileDocumentId == root || fileDocumentId.startsWith("$root/")) {
                return mapOf("uri" to tree.toString(), "documentId" to root)
            }
        }
        return null
    }

    private fun readTreeFile(treeUri: Uri, documentId: String, result: MethodChannel.Result) {
        Thread {
            try {
                val uri = DocumentsContract.buildDocumentUriUsingTree(treeUri, documentId)
                val text = readText(uri)
                runOnUiThread { result.success(text) }
            } catch (error: Exception) {
                runOnUiThread {
                    result.error(errorCode(error), "the document could not be read", error.message)
                }
            }
        }.start()
    }

    private fun listChildren(treeUri: Uri, documentId: String?, result: MethodChannel.Result) {
        Thread {
            try {
                val parent = documentId ?: DocumentsContract.getTreeDocumentId(treeUri)
                val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, parent)
                val entries = ArrayList<Map<String, Any?>>()
                contentResolver.query(
                    childrenUri,
                    arrayOf(
                        DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                        DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                        DocumentsContract.Document.COLUMN_MIME_TYPE,
                        DocumentsContract.Document.COLUMN_LAST_MODIFIED,
                        DocumentsContract.Document.COLUMN_SIZE,
                    ),
                    null,
                    null,
                    null,
                )?.use { cursor ->
                    while (cursor.moveToNext()) {
                        val id = cursor.getString(0)
                        val mime = cursor.getString(2)
                        entries.add(
                            mapOf(
                                "documentId" to id,
                                "name" to cursor.getString(1),
                                "uri" to
                                    DocumentsContract
                                        .buildDocumentUriUsingTree(treeUri, id)
                                        .toString(),
                                "isDirectory" to
                                    (mime == DocumentsContract.Document.MIME_TYPE_DIR),
                                "lastModified" to
                                    (if (cursor.isNull(3)) 0L else cursor.getLong(3)),
                                "size" to (if (cursor.isNull(4)) 0L else cursor.getLong(4)),
                            ),
                        )
                    }
                }
                runOnUiThread { result.success(entries) }
            } catch (error: Exception) {
                runOnUiThread {
                    result.error(errorCode(error), "the folder could not be listed", error.message)
                }
            }
        }.start()
    }

    private fun displayName(uri: Uri): String? {
        return try {
            contentResolver.query(uri, null, null, null, null)?.use { cursor ->
                val index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (index >= 0 && cursor.moveToFirst()) cursor.getString(index) else null
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun readText(uri: Uri): String {
        val stream = contentResolver.openInputStream(uri)
            ?: throw FileNotFoundException(uri.toString())
        return stream.use { it.readBytes().toString(Charsets.UTF_8) }
    }

    private fun readDocument(uri: Uri, result: MethodChannel.Result) {
        Thread {
            try {
                val text = readText(uri)
                runOnUiThread { result.success(text) }
            } catch (error: Exception) {
                runOnUiThread {
                    result.error(errorCode(error), "the document could not be read", error.message)
                }
            }
        }.start()
    }

    private fun writeDocument(uri: Uri, text: String, result: MethodChannel.Result) {
        Thread {
            try {
                // "wt" truncates: without it a shorter save leaves the tail of
                // the previous, longer content in the file.
                val stream = contentResolver.openOutputStream(uri, "wt")
                    ?: throw FileNotFoundException(uri.toString())
                stream.use { it.write(text.toByteArray(Charsets.UTF_8)) }
                runOnUiThread { result.success(null) }
            } catch (error: Exception) {
                runOnUiThread {
                    result.error(errorCode(error), "the document could not be written", error.message)
                }
            }
        }.start()
    }

    /** Tells the Dart side which of the two failures it is looking at. */
    private fun errorCode(error: Exception): String = when (error) {
        is SecurityException -> "denied"
        is FileNotFoundException -> "gone"
        else -> "failed"
    }
}
