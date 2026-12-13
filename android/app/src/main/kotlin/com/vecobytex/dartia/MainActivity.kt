package com.vecobytex.dartia

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.FileNotFoundException

/**
 * The Storage Access Framework, for editing a file where the user keeps it.
 *
 * Dart cannot reach a `content://` URI on its own, and `file_picker` hands back
 * a throwaway copy instead of the document, so the picker and the reads and
 * writes go through this channel:
 *
 *  - `openDocument` opens ACTION_OPEN_DOCUMENT and returns the document's URI,
 *    its display name and its text, after taking a persistable permission so
 *    the URI still works after a restart.
 *  - `createDocument` opens ACTION_CREATE_DOCUMENT in the folder the user
 *    picks, and returns the new document's URI.
 *  - `readDocument` / `writeDocument` read and write that URI in place.
 *  - `hasPermission` says whether the persisted grant is still there, which is
 *    how the app tells "the user revoked it" from "the file is still ours".
 *
 * Nothing here copies a file into the app: the point of 0.4.0 is that the
 * document the user picked is the document that gets written.
 */
class MainActivity : FlutterActivity() {
    private val channelName = "dartia/saf"
    private val requestOpen = 4401
    private val requestCreate = 4402

    private var pendingResult: MethodChannel.Result? = null
    private var pendingIsCreate = false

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

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != requestOpen && requestCode != requestCreate) return
        val result = pendingResult ?: return
        pendingResult = null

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
        val name = displayName(uri) ?: "document.dart"

        if (pendingIsCreate) {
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
