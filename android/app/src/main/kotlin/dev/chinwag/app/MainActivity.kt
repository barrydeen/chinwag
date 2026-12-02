package dev.chinwag.app

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var mediaBridge: MediaBridge? = null
    private var mediaChannel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val bridge = MediaBridge(applicationContext)
        val channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            MediaBridge.CHANNEL_NAME,
        )
        channel.setMethodCallHandler(bridge)
        mediaBridge = bridge
        mediaChannel = channel
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        mediaChannel?.setMethodCallHandler(null)
        mediaChannel = null
        mediaBridge?.dispose()
        mediaBridge = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
