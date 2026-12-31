package io.github.milesnegrete.poliplay

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.media.MediaMetadataRetriever
import android.os.Build
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import android.provider.OpenableColumns
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.security.MessageDigest
import java.util.concurrent.Executors

internal class AndroidLibrary(private val activity: Activity) {
    private val resolver = activity.contentResolver
    private val images = Executors.newFixedThreadPool(3)
    private val worker = Executors.newSingleThreadExecutor()
    private var pickerResult: MethodChannel.Result? = null
    private var reconnectUri: String? = null
    private val pickerRequestCode = 55103
    private val readPermission = Intent.FLAG_GRANT_READ_URI_PERMISSION

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pairFile" -> result.success(File(activity.noBackupFilesDir, "paired-devices.json").absolutePath)
            "pickFolder" -> pickFolder(call.argument<String>("initialUri"), call.argument<Boolean>("reconnect") == true, result)
            "unavailableFolders" -> {
                val folders = call.argument<List<String>>("folders").orEmpty()
                background(result) {
                    folders.filterNot { path ->
                        runCatching {
                            val tree = Uri.parse(path)
                            checkPermission(tree)
                            val root = DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
                            resolver.query(root, arrayOf(Document.COLUMN_DOCUMENT_ID), null, null, null)
                                ?.use { it.moveToFirst() } == true
                        }.getOrDefault(false)
                    }
                }
            }
            "releaseFolder" -> {
                val tree = Uri.parse(requireNotNull(call.argument<String>("uri")))
                background(result) {
                    if (resolver.persistedUriPermissions.any { it.uri == tree && it.isReadPermission }) {
                        resolver.releasePersistableUriPermission(tree, readPermission)
                    }
                    true
                }
            }
            "listFiles" -> background(result) {
                listFiles(Uri.parse(requireNotNull(call.argument<String>("uri"))))
            }
            "fileSize" -> background(result) {
                val uri = Uri.parse(requireNotNull(call.argument<String>("uri")))
                resolver.query(uri, arrayOf(OpenableColumns.SIZE), null, null, null)?.use {
                    if (it.moveToFirst() && !it.isNull(0)) it.getLong(0) else 0L
                } ?: 0
            }
            "thumbnail" -> background(result, images) {
                thumbnail(
                    Uri.parse(requireNotNull(call.argument<String>("uri"))),
                    call.argument<Int>("max") ?: 480,
                )
            }
            "artwork" -> background(result, images) {
                val uri = Uri.parse(requireNotNull(call.argument<String>("uri")))
                val bitmap = when (call.argument<String>("kind")) {
                    "pdf" -> resolver.openFileDescriptor(uri, "r")?.use { fd ->
                        android.graphics.pdf.PdfRenderer(fd).use { pdf ->
                            pdf.openPage(0).use { page ->
                                val height = (256.0 * page.height / page.width).toInt().coerceIn(1, 768)
                                android.graphics.Bitmap.createBitmap(256, height, android.graphics.Bitmap.Config.ARGB_8888).also {
                                    it.eraseColor(android.graphics.Color.WHITE)
                                    page.render(it, null, null, android.graphics.pdf.PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                                }
                            }
                        }
                    }
                    "music", "video" -> {
                        val reader = MediaMetadataRetriever()
                        try {
                            reader.setDataSource(activity, uri)
                            if (call.argument<String>("kind") == "music") {
                                reader.embeddedPicture?.let { data ->
                                    val options = android.graphics.BitmapFactory.Options().apply { inJustDecodeBounds = true }
                                    android.graphics.BitmapFactory.decodeByteArray(data, 0, data.size, options)
                                    options.inJustDecodeBounds = false
                                    options.inSampleSize = maxOf(1, maxOf(options.outWidth, options.outHeight) / 512)
                                    android.graphics.BitmapFactory.decodeByteArray(data, 0, data.size, options)
                                }
                            } else if (Build.VERSION.SDK_INT >= 27) {
                                reader.getScaledFrameAtTime(-1L, MediaMetadataRetriever.OPTION_CLOSEST_SYNC, 384, 240)
                            } else reader.frameAtTime
                        } finally { reader.release() }
                    }
                    else -> null
                }
                if (bitmap == null) byteArrayOf() else java.io.ByteArrayOutputStream().use {
                    bitmap.compress(android.graphics.Bitmap.CompressFormat.JPEG, 84, it)
                    bitmap.recycle()
                    it.toByteArray()
                }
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

    private fun pickFolder(initialUri: String?, reconnect: Boolean, result: MethodChannel.Result) {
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
        reconnectUri = if (reconnect) initialUri else null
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
        if (reconnectUri != null && reconnectUri != uri.toString()) {
            result.error("wrong_folder", "Select the original folder.", null)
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
            Document.COLUMN_MIME_TYPE, Document.COLUMN_FLAGS, Document.COLUMN_SIZE,
            Document.COLUMN_LAST_MODIFIED)
        while (pending.isNotEmpty()) {
            val parent = pending.removeLast()
            if (!visited.add(parent)) continue
            val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, parent)
            val cursor = resolver.query(children, columns, null, null, null)
                ?: throw IOException("The selected folder is no longer available. Select it again.")
            cursor.use {
                if (it.extras.getBoolean(DocumentsContract.EXTRA_LOADING) ||
                    it.extras.getString(DocumentsContract.EXTRA_ERROR) != null) {
                    throw IOException("Folder contents are unavailable. Try again later.")
                }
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
                            "mimeType" to mimeType.orEmpty(),
                            "size" to (if (it.isNull(4)) "0" else it.getLong(4).toString()),
                            "modified" to (if (it.isNull(5)) "0" else it.getLong(5).toString())))
                    }
                }
            }
        }
        return files
    }

    private fun thumbnail(uri: Uri, maxSize: Int): ByteArray {
        val bounds = android.graphics.BitmapFactory.Options().apply { inJustDecodeBounds = true }
        resolver.openInputStream(uri)?.use { android.graphics.BitmapFactory.decodeStream(it, null, bounds) }
        val longest = maxOf(bounds.outWidth, bounds.outHeight).coerceAtLeast(1)
        val options = android.graphics.BitmapFactory.Options().apply {
            inSampleSize = Integer.highestOneBit((longest / maxSize).coerceAtLeast(1))
        }
        val bitmap = resolver.openInputStream(uri)?.use {
            android.graphics.BitmapFactory.decodeStream(it, null, options)
        } ?: return byteArrayOf()
        val scale = maxSize.toFloat() / maxOf(bitmap.width, bitmap.height).coerceAtLeast(1)
        val scaled = if (scale < 1f) {
            android.graphics.Bitmap.createScaledBitmap(
                bitmap,
                (bitmap.width * scale).toInt().coerceAtLeast(1),
                (bitmap.height * scale).toInt().coerceAtLeast(1),
                true,
            ).also { if (it != bitmap) bitmap.recycle() }
        } else bitmap
        return java.io.ByteArrayOutputStream().use {
            scaled.compress(android.graphics.Bitmap.CompressFormat.JPEG, 82, it)
            scaled.recycle()
            it.toByteArray()
        }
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

    private fun background(result: MethodChannel.Result, executor: java.util.concurrent.Executor = worker, operation: () -> Any) {
        executor.execute {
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
        images.shutdown()
        worker.shutdown()
    }
}
