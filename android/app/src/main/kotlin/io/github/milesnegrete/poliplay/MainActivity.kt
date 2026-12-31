package io.github.milesnegrete.poliplay

import android.content.Intent
import android.os.Build
import android.view.KeyEvent
import android.view.DragEvent
import android.provider.OpenableColumns
import java.io.File
import io.flutter.plugin.common.EventChannel
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val library by lazy { AndroidLibrary(this) }
    private var libraryChannel: MethodChannel? = null
    private val music by lazy { AndroidMusic(applicationContext) { musicChannel?.invokeMethod("refresh", null) } }
    private var musicChannel: MethodChannel? = null

    private var readerChannel: EventChannel? = null
    private var turns: EventChannel.EventSink? = null
    private val captured = mutableSetOf<Int>()

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        val code = event.keyCode
        if (code != KeyEvent.KEYCODE_VOLUME_UP && code != KeyEvent.KEYCODE_VOLUME_DOWN) {
            return super.dispatchKeyEvent(event)
        }
        if (event.action == KeyEvent.ACTION_UP && captured.remove(code)) return true
        if (event.action == KeyEvent.ACTION_DOWN) {
            if (event.repeatCount > 0 && code in captured) return true
            if (event.repeatCount == 0 && turns != null && hasWindowFocus()) {
                captured.add(code)
                turns?.success(if (code == KeyEvent.KEYCODE_VOLUME_DOWN) 1 else -1)
                return true
            }
        }
        return super.dispatchKeyEvent(event)
    }

    private var diagnostics: MethodChannel? = null
    private var incoming: MethodChannel? = null
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        incoming?.invokeMethod("available", null)
    }

    private fun takeFile(): Map<String, String>? {
        val source = intent
        if (source.action != Intent.ACTION_VIEW) return null
        val uri = source.data ?: return null
        setIntent(Intent(this, MainActivity::class.java))
        if (uri.scheme != "content") return null
        val type = source.type?.substringBefore('/') ?: return null
        if (type != "audio" && type != "video") return null
        val name = runCatching {
            contentResolver.query(uri, arrayOf("_display_name"), null, null, null)?.use {
                if (it.moveToFirst()) it.getString(0) else null
            }
        }.getOrNull() ?: uri.lastPathSegment ?: type
        return mapOf("path" to uri.toString(), "name" to name, "type" to type)
    }

    private var importing = false
    private var pendingImport: String? = null

    // A drag grant is temporary. Keep private copies of the dropped media.
    private fun acceptDrop(event: DragEvent): Boolean {
        if (Build.VERSION.SDK_INT < 24) return false
        return when (event.action) {
            DragEvent.ACTION_DRAG_STARTED -> !importing && event.clipDescription?.let {
                it.hasMimeType("audio/*") || it.hasMimeType("video/*") || it.hasMimeType("image/*") ||
                    it.hasMimeType("application/pdf") || it.hasMimeType("application/epub+zip") ||
                    it.hasMimeType("application/vnd.comicbook+zip") || it.hasMimeType("application/x-cbz") ||
                    it.hasMimeType("application/zip")
            } == true
            DragEvent.ACTION_DROP -> {
                if (importing) return false
                val grant = requestDragAndDropPermissions(event) ?: return false
                val clip = event.clipData
                val uris = (0 until clip.itemCount).mapNotNull { clip.getItemAt(it).uri }
                    .filter { it.scheme == "content" }.distinct()
                importing = true
                Thread {
                    val folder = File(filesDir, "Imports")
                    val copied = uris.count { uri ->
                        runCatching {
                            val name = contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                                ?.use { if (it.moveToFirst()) it.getString(0) else null } ?: return@runCatching false
                            if (name.startsWith(".") || File(name).name != name || name.substringAfterLast('.').lowercase() !in
                                "epub pdf mobi cbz jpg jpeg png webp gif bmp mp4 m4v mov mkv avi webm mpeg mpg wmv 3gp ts m2ts vob ogv flv mp3 m4a m4b aac wav flac ogg opus wma aiff alac ape mid midi amr 3ga".split(" ")) return@runCatching false
                            folder.mkdirs()
                            var target = File(folder, name)
                            var i = 2
                            while (target.exists()) target = File(folder, "${name.substringBeforeLast('.')} (${i++}).${name.substringAfterLast('.')}")
                            val temp = File.createTempFile(".drop", ".tmp", folder)
                            try {
                                requireNotNull(contentResolver.openInputStream(uri)).use { input ->
                                    temp.outputStream().use { output -> input.copyTo(output) }
                                }
                                temp.renameTo(target)
                            } finally {
                                if (temp.exists()) temp.delete()
                            }
                        }.getOrDefault(false)
                    }
                    runOnUiThread {
                        grant.release()
                        importing = false
                        if (copied > 0) {
                            pendingImport = folder.absolutePath
                            incoming?.invokeMethod("available", null)
                        }
                        android.widget.Toast.makeText(this, "Imported $copied of ${uris.size} files", android.widget.Toast.LENGTH_SHORT).show()
                    }
                }.start()
                true
            }
            else -> true
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        diagnostics = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "poliplay/diagnostics")
        diagnostics?.setMethodCallHandler { call, result ->
            when (call.method) {
                "capabilities" -> {
                    val info = packageManager.getPackageInfo(packageName, 0)
                    val model = Build.MODEL.lowercase()
                    result.success(mapOf(
                        "upgrade" to (info.lastUpdateTime > info.firstInstallTime),
                        "folding" to (model.contains("surface duo") || packageManager.hasSystemFeature("android.hardware.sensor.hinge_angle")),
                        "laptop" to (packageManager.hasSystemFeature("org.chromium.arc.device_management") ||
                            packageManager.hasSystemFeature("android.hardware.type.pc") ||
                            (resources.configuration.keyboard == android.content.res.Configuration.KEYBOARD_QWERTY &&
                                android.view.InputDevice.getDeviceIds().any { id -> android.view.InputDevice.getDevice(id)?.supportsSource(android.view.InputDevice.SOURCE_MOUSE) == true })),
                        "lowMemory" to (getSystemService(ACTIVITY_SERVICE) as android.app.ActivityManager).isLowRamDevice
                    ))
                }
                "device" -> result.success("${Build.MANUFACTURER} ${Build.MODEL} · Android ${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT})")
                "share" -> {
                    val send = Intent(Intent.ACTION_SEND).apply {
                        type = "text/plain"
                        putExtra(Intent.EXTRA_TEXT, call.arguments as String)
                    }
                    try {
                        startActivity(Intent.createChooser(send, "Share PoliPlay diagnostics"))
                        result.success(null)
                    } catch (_: android.content.ActivityNotFoundException) {
                        result.error("unavailable", "Sharing unavailable", null)
                    }
                }
                else -> result.notImplemented()
            }
        }
        incoming = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "poliplay/open")
        window.decorView.setOnDragListener { _, event -> acceptDrop(event) }
        incoming?.setMethodCallHandler { call, result ->
            if (call.method == "imports") {
                result.success(pendingImport)
                pendingImport = null
            } else result.success(takeFile())
        }
        readerChannel = EventChannel(flutterEngine.dartExecutor.binaryMessenger, "poliplay/reader_keys")
        readerChannel?.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink) { turns = events }
            override fun onCancel(arguments: Any?) { turns = null }
        })
        libraryChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "poliplay/android_library")
        libraryChannel?.setMethodCallHandler(library::handle)
        musicChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "poliplay/android_music")
        musicChannel?.setMethodCallHandler(music::handle)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        diagnostics?.setMethodCallHandler(null)
        diagnostics = null
        incoming?.setMethodCallHandler(null)
        incoming = null
        readerChannel?.setStreamHandler(null)
        readerChannel = null
        turns = null
        captured.clear()
        libraryChannel?.setMethodCallHandler(null)
        libraryChannel = null
        musicChannel?.setMethodCallHandler(null)
        musicChannel = null
        music.close()
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (!library.onActivityResult(requestCode, resultCode, data)) {
            super.onActivityResult(requestCode, resultCode, data)
        }
    }

    override fun onDestroy() {
        library.close()
        super.onDestroy()
    }
}
