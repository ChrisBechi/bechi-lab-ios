package app.bechiflix.bechi_player_prototype

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat

@androidx.annotation.OptIn(androidx.media3.common.util.UnstableApi::class)
class MainActivity : FlutterActivity() {
    private var hostedSource: HostedSource? = null
    private var widevine: WidevineBridge? = null
    private var fullscreen = false

    private fun updateSystemBars() {
        val controller = WindowCompat.getInsetsController(window, window.decorView)
        val bars = WindowInsetsCompat.Type.systemBars()
        if (fullscreen) {
            controller.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            controller.hide(bars)
        } else {
            controller.show(bars)
            controller.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_DEFAULT
        }
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus && fullscreen) updateSystemBars()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        hostedSource = HostedSource(this, flutterEngine.dartExecutor.binaryMessenger)
        widevine = WidevineBridge(this, flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.bechiflix.native/application").setMethodCallHandler { call, result ->
            if (call.method == "info") {
                val info = packageManager.getPackageInfo(packageName, 0)
                val build = if (android.os.Build.VERSION.SDK_INT >= 28) info.longVersionCode else info.versionCode.toLong()
                result.success(mapOf("version" to info.versionName, "build" to build))
            } else if (call.method == "open" && call.arguments is String) {
                val uri = android.net.Uri.parse(call.arguments as String)
                if (uri.scheme != "https" || uri.host != "github.com" || !uri.path.orEmpty().startsWith("/ChrisBechi/bechi-lab-ios/releases/") || uri.encodedUserInfo != null || uri.query != null || uri.fragment != null) {
                    result.error("URL", "Endereço inválido", null)
                } else {
                    try { startActivity(android.content.Intent(android.content.Intent.ACTION_VIEW, uri)); result.success(null) }
                    catch (_: Exception) { result.error("OPEN", "Não foi possível abrir a atualização", null) }
                }
            } else result.notImplemented()
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.bechiflix.native/player-chrome").setMethodCallHandler { call, result ->
            if (call.method == "fullscreen" && call.arguments is Boolean) {
                fullscreen = call.arguments as Boolean
                updateSystemBars()
                result.success(null)
            } else result.notImplemented()
        }
    }

    override fun onDestroy() {
        widevine?.dispose()
        widevine = null
        hostedSource?.dispose()
        hostedSource = null
        super.onDestroy()
    }
}
