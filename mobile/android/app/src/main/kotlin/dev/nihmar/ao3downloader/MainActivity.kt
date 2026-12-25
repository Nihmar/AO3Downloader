package dev.nihmar.ao3downloader

import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.DocumentsContract
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.OutputStream
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "dev.nihmar.ao3downloader/storage"
        private const val UPDATE_CHANNEL = "dev.nihmar.ao3downloader/update"
        private const val PICK_FOLDER_REQUEST = 4107
    }

    private var pendingPickResult: MethodChannel.Result? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private val ioExecutor: ExecutorService = Executors.newSingleThreadExecutor()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pickFolder" -> pickFolder(result)
                    "saveFile" -> saveFile(call.arguments as? Map<*, *>, result)
                    "releaseFolder" -> releaseFolder(call.arguments as? Map<*, *>, result)
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, UPDATE_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "appVersion" ->
                        result.success(packageManager.getPackageInfo(packageName, 0).versionName)
                    "installApk" -> installApk(call.argument("path"), result)
                    else -> result.notImplemented()
                }
            }
    }

    /** Opens the system installer, which asks for confirmation, on a downloaded update. */
    private fun installApk(path: String?, result: MethodChannel.Result) {
        try {
            val uri = FileProvider.getUriForFile(this, "$packageName.updates", File(path!!))
            startActivity(
                Intent(Intent.ACTION_VIEW)
                    .setDataAndType(uri, "application/vnd.android.package-archive")
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION),
            )
            result.success(null)
        } catch (error: Exception) {
            result.error("install_failed", error.message, null)
        }
    }

    private fun pickFolder(result: MethodChannel.Result) {
        if (pendingPickResult != null) {
            result.error("picker_active", "A folder picker is already open.", null)
            return
        }
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
            addFlags(
                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                    Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                    Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION,
            )
        }
        pendingPickResult = result
        try {
            startActivityForResult(intent, PICK_FOLDER_REQUEST)
        } catch (error: Exception) {
            pendingPickResult = null
            result.error("picker_failed", error.message ?: "Could not open the folder picker.", null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != PICK_FOLDER_REQUEST) return
        val result = pendingPickResult ?: return
        pendingPickResult = null
        val uri = data?.data
        if (resultCode != RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        val flags = (data.flags and
            (Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION))
        if (flags and Intent.FLAG_GRANT_WRITE_URI_PERMISSION == 0) {
            result.error("permission_denied", "The selected folder is read-only.", null)
            return
        }
        try {
            contentResolver.takePersistableUriPermission(uri, flags)
        } catch (error: SecurityException) {
            result.error(
                "permission_denied",
                "Could not keep access to the selected folder. Choose a different folder.",
                null,
            )
            return
        }
        try {
            result.success(mapOf("uri" to uri.toString(), "name" to folderDisplayName(uri)))
        } catch (error: Exception) {
            result.error("picker_failed", error.message ?: "Could not read the selected folder.", null)
        }
    }

    private fun folderDisplayName(uri: Uri): String {
        try {
            val documentUri = DocumentsContract.buildDocumentUriUsingTree(
                uri,
                DocumentsContract.getTreeDocumentId(uri),
            )
            val cursor = contentResolver.query(
                documentUri,
                arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME),
                null,
                null,
                null,
            )
            if (cursor != null) {
                cursor.use {
                    if (it.moveToFirst()) {
                        val name = it.getString(0)
                        if (!name.isNullOrBlank()) return name
                    }
                }
            }
        } catch (_: Exception) {
            // Fall back to the URI path below.
        }
        val decoded = Uri.decode(uri.lastPathSegment ?: "")
        val name = decoded.substringAfterLast(':').substringAfterLast('/').trim()
        return name.ifEmpty { "Selected folder" }
    }

    private fun releaseFolder(arguments: Map<*, *>?, result: MethodChannel.Result) {
        val treeUri = arguments?.get("treeUri") as? String
        if (treeUri.isNullOrBlank()) {
            result.error("invalid_args", "Missing folder URI.", null)
            return
        }
        try {
            contentResolver.releasePersistableUriPermission(
                Uri.parse(treeUri),
                Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION,
            )
        } catch (_: Exception) {
            // The permission may already be gone; clearing local state still succeeds.
        }
        result.success(null)
    }

    private fun saveFile(arguments: Map<*, *>?, result: MethodChannel.Result) {
        val treeUri = arguments?.get("treeUri") as? String
        val sourcePath = arguments?.get("sourcePath") as? String
        val rawFileName = arguments?.get("fileName") as? String
        val mimeType = arguments?.get("mimeType") as? String ?: "application/octet-stream"
        if (treeUri.isNullOrBlank() || sourcePath.isNullOrBlank() || rawFileName.isNullOrBlank()) {
            result.error("invalid_args", "Missing file or folder information.", null)
            return
        }
        val fileName = sanitizeFileName(rawFileName)
        if (fileName.isEmpty()) {
            result.error("invalid_args", "Invalid file name.", null)
            return
        }

        ioExecutor.execute {
            try {
                val source = File(sourcePath)
                if (!source.isFile) {
                    throw IllegalStateException("The downloaded file is missing.")
                }
                val tree = Uri.parse(treeUri)
                val resolver = contentResolver
                val treeDocumentId = DocumentsContract.getTreeDocumentId(tree)
                val parentDocumentUri = DocumentsContract.buildDocumentUriUsingTree(tree, treeDocumentId)
                val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(tree, treeDocumentId)

                var targetUri: Uri? = null
                resolver.query(
                    childrenUri,
                    arrayOf(
                        DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                        DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                    ),
                    null,
                    null,
                    null,
                )?.use { cursor ->
                    while (cursor.moveToNext()) {
                        val documentId = cursor.getString(0)
                        val displayName = cursor.getString(1)
                        if (displayName == fileName) {
                            targetUri = DocumentsContract.buildDocumentUriUsingTree(tree, documentId)
                            break
                        }
                    }
                }

                val finalUri = targetUri ?: DocumentsContract.createDocument(
                    resolver,
                    parentDocumentUri,
                    mimeType,
                    fileName,
                ) ?: throw IllegalStateException("Could not create the file in the selected folder.")

                openWritableStream(finalUri).use { output ->
                    FileInputStream(source).use { input ->
                        input.copyTo(output)
                    }
                    output.flush()
                }
                mainHandler.post {
                    result.success(mapOf("uri" to finalUri.toString(), "name" to fileName))
                }
            } catch (error: SecurityException) {
                mainHandler.post {
                    result.error(
                        "permission_denied",
                        "Folder access was revoked. Choose the folder again.",
                        null,
                    )
                }
            } catch (error: Exception) {
                mainHandler.post {
                    result.error("save_failed", error.message ?: "Could not save file to the folder.", null)
                }
            }
        }
    }

    private fun openWritableStream(uri: Uri): OutputStream {
        val resolver = contentResolver
        try {
            resolver.openOutputStream(uri, "wt")?.let { return it }
        } catch (_: Exception) {
            // Some document providers do not support truncate mode; fall back to "w".
        }
        return resolver.openOutputStream(uri, "w")
            ?: throw IllegalStateException("Could not open the destination file for writing.")
    }

    private fun sanitizeFileName(raw: String): String {
        val cleaned = raw
            .replace(Regex("""[\\/:*?"<>|\u0000-\u001f]"""), " ")
            .replace(Regex("""\s+"""), " ")
            .trim()
            .trimEnd('.', ' ')
        return cleaned.take(140).trimEnd('.', ' ')
    }

    override fun onDestroy() {
        ioExecutor.shutdown()
        super.onDestroy()
    }
}
