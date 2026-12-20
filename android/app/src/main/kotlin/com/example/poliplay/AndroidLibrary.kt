package com.example.poliplay

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.media.MediaMetadataRetriever
import android.os.Build
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.security.MessageDigest
import java.util.concurrent.Executors

internal class AndroidLibrary(private val activity: Activity) {
    private val resolver = activity.contentResolver
    private val worker = Executors.newSingleThreadExecutor()
    private var pickerResult: MethodChannel.Result? = null
    private val pickerRequestCode = 55103
    private val readPermission = Intent.FLAG_GRANT_READ_URI_PERMISSION

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pickFolder" -> pickFolder(call.argument<String>("initialUri"), result)
            "listFiles" -> background(result) {
                listFiles(Uri.parse(requireNotNull(call.argument<String>("uri"))))
            }
            "duration" -> background(result) {
                val reader = MediaMetadataRetriever()
                try {
                    reader.setDataSource(activity, Uri.parse(requireNotNull(call.argument<String>("uri"))))
                    reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L
                } finally {
                    reader.release()
                }
            }
            "range" -> background(result) {
                val uri = Uri.parse(requireNotNull(call.argument<String>("uri")))
                val offset = requireNotNull(call.argument<Number>("offset")).toLong()
                val length = requireNotNull(call.argument<Int>("length"))
                require(length in 0..33554432)
                requireNotNull(resolver.openFileDescriptor(uri, "r")).use { descriptor ->
                    java.io.FileInputStream(descriptor.fileDescriptor).use { input ->
                        input.channel.position(offset)
                        val buffer = java.nio.ByteBuffer.allocate(length)
                        while (buffer.hasRemaining() && input.channel.read(buffer) > 0) {}
                        buffer.array().copyOf(buffer.position())
                    }
                }
            }
            "localFile" -> background(result) {
                localFile(
                    Uri.parse(requireNotNull(call.argument<String>("uri"))),
                    call.argument<Boolean>("temporary") == true,
                )
            }
            else -> result.notImplemented()
        }
    }

    private fun pickFolder(initialUri: String?, result: MethodChannel.Result) {
        if (pickerResult != null) {
            result.error("picker_open", "The folder picker is already open.", null)
            return
        }
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
            addFlags(readPermission or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && initialUri != null) {
                putExtra(DocumentsContract.EXTRA_INITIAL_URI, Uri.parse(initialUri))
            }
        }
        pickerResult = result
        try {
            activity.startActivityForResult(intent, pickerRequestCode)
        } catch (error: Exception) {
            pickerResult = null
            result.error("picker_unavailable", error.message, null)
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != pickerRequestCode) return false
        val result = pickerResult
        pickerResult = null
        if (result == null) return true
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return true
        }
        try {
            resolver.takePersistableUriPermission(uri, readPermission)
            result.success(uri.toString())
        } catch (error: SecurityException) {
            result.error("permission_denied", "Android did not grant lasting access to this folder.", null)
        }
        return true
    }

    private fun listFiles(tree: Uri): List<Map<String, String>> {
        checkPermission(tree)
        val pending = ArrayDeque<String>()
        val visited = mutableSetOf<String>()
        val files = mutableListOf<Map<String, String>>()
        val root = DocumentsContract.getTreeDocumentId(tree)
        val folders = mutableMapOf(root to root)
        pending.add(root)
        val columns = arrayOf(Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME,
            Document.COLUMN_MIME_TYPE, Document.COLUMN_FLAGS)
        while (pending.isNotEmpty()) {
            val parent = pending.removeLast()
            if (!visited.add(parent)) continue
            val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, parent)
            val cursor = resolver.query(children, columns, null, null, null)
                ?: throw IOException("The selected folder is no longer available. Select it again.")
            cursor.use {
                while (it.moveToNext()) {
                    val id = it.getString(0) ?: continue
                    val mimeType = it.getString(2)
                    if (mimeType == Document.MIME_TYPE_DIR) {
                        folders[id] = "${folders[parent]}/${it.getString(1) ?: id}"
                        pending.add(id)
                    } else if (it.getInt(3) and Document.FLAG_VIRTUAL_DOCUMENT == 0) {
                        val document = DocumentsContract.buildDocumentUriUsingTree(tree, id)
                        val name = it.getString(1)?.takeUnless { value -> value.isBlank() }
                            ?: id.substringAfterLast('/').substringAfterLast(':')
                        files.add(mapOf("uri" to document.toString(), "name" to name,
                            "folder" to (if ('/' in parent) parent else folders.getValue(parent)),
                            "mimeType" to mimeType.orEmpty()))
                    }
                }
            }
        }
        return files
    }

    private fun localFile(document: Uri, temporary: Boolean): String {
        val tree = DocumentsContract.buildTreeDocumentUri(
            requireNotNull(document.authority), DocumentsContract.getTreeDocumentId(document),
        )
        checkPermission(tree)
        val cache = File(activity.cacheDir, "library-documents")
        if (!cache.isDirectory && !cache.mkdirs()) throw IOException("Could not create the media cache.")

        val columns = arrayOf(Document.COLUMN_LAST_MODIFIED, Document.COLUMN_SIZE)
        val revision = if (temporary) null else resolver.query(document, columns, null, null, null)?.use {
            if (it.moveToFirst() && !it.isNull(0) && it.getLong(0) > 0) "${it.getLong(0)}:${it.getLong(1)}"
            else null
        }
        val destination = revision?.let {
            val id = MessageDigest.getInstance("SHA-256")
                .digest("$document:$it".toByteArray()).joinToString("") { byte -> "%02x".format(byte) }
            File(cache, id)
        }
        if (destination?.isFile == true) return destination.path

        val copy = File.createTempFile("document-", ".tmp", cache)
        try {
            val stream = resolver.openInputStream(document) ?: throw IOException("This file is no longer available.")
            stream.use { input -> copy.outputStream().use { output -> input.copyTo(output) } }
            if (destination == null) return copy.path
            if (!copy.renameTo(destination)) throw IOException("Could not cache this file.")
            return destination.path
        } catch (error: Exception) {
            copy.delete()
            throw error
        }
    }

    private fun checkPermission(tree: Uri) {
        if (resolver.persistedUriPermissions.none { it.isReadPermission && it.uri == tree }) {
            throw SecurityException("Select the library folder again to renew access.")
        }
    }

    private fun background(result: MethodChannel.Result, operation: () -> Any) {
        worker.execute {
            try {
                val value = operation()
                activity.runOnUiThread { result.success(value) }
            } catch (error: Exception) {
                activity.runOnUiThread { result.error("library_access", error.message, null) }
            }
        }
    }

    fun close() {
        pickerResult?.success(null)
        pickerResult = null
        worker.shutdown()
    }
}
