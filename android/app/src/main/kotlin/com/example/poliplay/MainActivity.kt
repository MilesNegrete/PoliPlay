package com.example.poliplay

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val library by lazy { AndroidLibrary(this) }
    private var libraryChannel: MethodChannel? = null
    private val music by lazy { AndroidMusic(applicationContext) }
    private var musicChannel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        libraryChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "poliplay/android_library")
        libraryChannel?.setMethodCallHandler(library::handle)
        musicChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "poliplay/android_music")
        musicChannel?.setMethodCallHandler(music::handle)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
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
