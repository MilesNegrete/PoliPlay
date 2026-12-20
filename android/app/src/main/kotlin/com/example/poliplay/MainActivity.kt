package com.example.poliplay

import android.content.Intent
import android.view.KeyEvent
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

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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
