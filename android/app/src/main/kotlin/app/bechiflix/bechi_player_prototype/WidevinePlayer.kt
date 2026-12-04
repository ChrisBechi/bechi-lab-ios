package app.bechiflix.bechi_player_prototype

import android.content.Context
import android.graphics.Color
import android.media.MediaDrm
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.view.View
import android.view.SurfaceView
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.TrackSelectionOverride
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DataSpec
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.drm.DefaultDrmSessionManager
import androidx.media3.exoplayer.drm.ExoMediaDrm
import androidx.media3.exoplayer.drm.FrameworkMediaDrm
import androidx.media3.exoplayer.drm.HttpMediaDrmCallback
import androidx.media3.exoplayer.drm.MediaDrmCallback
import androidx.media3.exoplayer.drm.MediaDrmCallbackException
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.exoplayer.trackselection.DefaultTrackSelector
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.PlayerView
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.net.HttpURLConnection
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicBoolean

/** Uses the device CDM as supplied by Android. No keys are exported or saved. */
@UnstableApi
private class SbtLicenseCallback(private val config: SbtWidevineConfiguration) : MediaDrmCallback {
    private val closed = AtomicBoolean(false)
    private val active = ConcurrentHashMap<HttpURLConnection, Boolean>()
    // Widevine provisioning is the standard OS/CDM flow and has no source token.
    private val provisioning = HttpMediaDrmCallback(null, DefaultHttpDataSource.Factory())

    override fun executeProvisionRequest(uuid: UUID, request: ExoMediaDrm.ProvisionRequest): MediaDrmCallback.Response =
        provisioning.executeProvisionRequest(uuid, request)

    override fun executeKeyRequest(uuid: UUID, request: ExoMediaDrm.KeyRequest): MediaDrmCallback.Response {
        val uri = Uri.parse(config.license.toString())
        var connection: HttpURLConnection? = null
        try {
            if (closed.get() || uuid != C.WIDEVINE_UUID || request.data.isEmpty() || request.data.size > 262144) throw IOException("DRM session closed")
            connection = config.license.toURL().openConnection() as HttpURLConnection
            active[connection] = true
            connection.instanceFollowRedirects = false
            connection.requestMethod = "POST"
            connection.connectTimeout = 20000; connection.readTimeout = 20000
            connection.doOutput = true; connection.useCaches = false
            connection.setRequestProperty("Content-Type", "application/octet-stream")
            connection.setRequestProperty("x-dt-auth-token", config.token)
            connection.outputStream.use { it.write(request.data) }
            if (closed.get() || connection.responseCode != 200) throw IOException("Provider did not authorize playback")
            val out = ByteArrayOutputStream()
            connection.inputStream.use { input ->
                val block = ByteArray(8192)
                while (true) {
                    val count = input.read(block); if (count < 0) break
                    if (closed.get() || out.size() + count > 1048576) throw IOException("Invalid DRM response")
                    out.write(block, 0, count)
                }
            }
            if (out.size() == 0) throw IOException("Empty DRM response")
            return MediaDrmCallback.Response(out.toByteArray())
        } catch (_: Exception) {
            // Never include the signed media URL, headers or response body.
            throw MediaDrmCallbackException(DataSpec(uri), uri, emptyMap(), 0, IOException("SBT license unavailable"))
        } finally { connection?.let { active.remove(it); it.disconnect() } }
    }

    fun close() { closed.set(true); active.keys.forEach { it.disconnect() }; active.clear() }
}

@UnstableApi
private class WidevineController(context: Context, val id: String, private val emit: (Map<String, Any>) -> Unit) {
    private val handler = Handler(Looper.getMainLooper())
    private val selector = DefaultTrackSelector(context).apply {
        parameters = buildUponParameters().setPreferredAudioLanguage("pt").setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true).build()
    }
    private val http = DefaultHttpDataSource.Factory().setConnectTimeoutMs(20000).setReadTimeoutMs(25000).setAllowCrossProtocolRedirects(false)
    private var license: SbtLicenseCallback? = null
    private val sources = DefaultMediaSourceFactory(http)
    val player = ExoPlayer.Builder(context)
        .setTrackSelector(selector)
        .setLoadControl(DefaultLoadControl.Builder().setBufferDurationsMs(15000, 45000, 1500, 3000).build())
        .setMediaSourceFactory(sources).build().apply {
            setAudioAttributes(AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MOVIE).build(), true)
            setHandleAudioBecomingNoisy(true)
        }
    private var pending: MethodChannel.Result? = null
    private var closed = false
    private var failed = false
    private var generation = 0
    private val tick = object : Runnable {
        override fun run() { if (!closed) { snapshot(); handler.postDelayed(this, 500) } }
    }

    init {
        player.addListener(object : Player.Listener {
            override fun onEvents(player: Player, events: Player.Events) {
                if (closed) return
                if (player.playbackState == Player.STATE_READY && pending != null) {
                    val result = pending; pending = null; result?.success(null)
                }
                snapshot()
            }
            override fun onPlayerError(error: PlaybackException) {
                if (closed || failed) return
                failed = true
                val drm = error.errorCode in 6000..6999
                val code = if (drm) "SBT_DRM" else "SBT_PLAYBACK"
                val message = if (drm) "O +SBT não autorizou a reprodução neste aparelho. Tente abrir o capítulo novamente." else "O Android não conseguiu reproduzir este capítulo do +SBT. Tente novamente."
                val result = pending; pending = null; result?.error(code, message, null)
                emit(mapOf("id" to id, "code" to code, "error" to message))
            }
        })
        handler.post(tick)
    }

    fun snapshot() {
        if (closed || failed || player.mediaItemCount == 0) return
        val audio = mutableListOf<Map<String, Any>>(); val subtitles = mutableListOf<Map<String, Any>>()
        var audioId = "auto"; var subtitleId = "no"
        player.currentTracks.groups.forEachIndexed { groupIndex, group ->
            if (group.type == C.TRACK_TYPE_AUDIO || group.type == C.TRACK_TYPE_TEXT) {
                for (i in 0 until group.length) {
                    if (!group.isTrackSupported(i)) continue
                    val format = group.getTrackFormat(i); val track = "$groupIndex:$i"
                    val language = format.language ?: ""
                    val label = format.label ?: if (language.startsWith("pt")) "Português" else language.ifBlank { if (group.type == C.TRACK_TYPE_AUDIO) "Áudio ${i+1}" else "Legenda ${i+1}" }
                    val value = mapOf("id" to track, "label" to label, "language" to language)
                    if (group.type == C.TRACK_TYPE_AUDIO) { audio.add(value); if (group.isTrackSelected(i)) audioId = track }
                    else { subtitles.add(value); if (group.isTrackSelected(i)) subtitleId = track }
                }
            }
        }
        emit(mapOf("id" to id, "position_ms" to player.currentPosition.coerceAtLeast(0), "duration_ms" to player.duration.coerceAtLeast(0),
            "buffer_ms" to player.bufferedPosition.coerceAtLeast(0), "playing" to player.isPlaying,
            "buffering" to (player.playbackState == Player.STATE_BUFFERING || player.playbackState == Player.STATE_IDLE),
            "completed" to (player.playbackState == Player.STATE_ENDED), "width" to player.videoSize.width, "height" to player.videoSize.height,
            "audio" to audio, "subtitles" to subtitles, "audio_id" to audioId, "subtitle_id" to subtitleId))
    }

    fun load(source: SbtWidevineConfiguration, position: Long, play: Boolean, result: MethodChannel.Result) {
        stop()
        if (!MediaDrm.isCryptoSchemeSupported(C.WIDEVINE_UUID)) { result.error("DRM_UNSUPPORTED", "Este Android não oferece Widevine compatível com o +SBT.", null); return }
        failed = false; pending = result
        val callback = SbtLicenseCallback(source); license = callback
        val drm = DefaultDrmSessionManager.Builder().setUuidAndExoMediaDrmProvider(C.WIDEVINE_UUID, FrameworkMediaDrm.DEFAULT_PROVIDER).build(callback)
        sources.setDrmSessionManagerProvider { drm }
        selector.parameters = selector.buildUponParameters().clearOverrides().setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true).setPreferredAudioLanguage("pt").build()
        val item = MediaItem.Builder().setUri(source.manifest.toString()).setMimeType(MimeTypes.APPLICATION_MPD)
            .setDrmConfiguration(MediaItem.DrmConfiguration.Builder(C.WIDEVINE_UUID).setLicenseUri(source.license.toString()).build()).build()
        player.setMediaItem(item, position.coerceAtLeast(0)); player.playWhenReady = play; player.prepare()
        val epoch = generation
        handler.postDelayed({
            if (!closed && generation == epoch && pending != null) {
                val waiting = pending; pending = null
                stop(); waiting?.error("SOURCE_TIMEOUT", "O +SBT demorou a liberar a reprodução. Tente novamente.", null)
            }
        }, 65000)
    }

    fun select(kind: String, id: String) {
        val type = if (kind == "audio") C.TRACK_TYPE_AUDIO else C.TRACK_TYPE_TEXT
        val builder = selector.buildUponParameters().clearOverridesOfType(type)
        if (id == "no" && type == C.TRACK_TYPE_TEXT) { selector.parameters = builder.setTrackTypeDisabled(type, true).build(); return }
        builder.setTrackTypeDisabled(type, false)
        if (id != "auto") {
            val parts = id.split(':'); val groupIndex = parts.getOrNull(0)?.toIntOrNull(); val index = parts.getOrNull(1)?.toIntOrNull()
            val group = groupIndex?.let { player.currentTracks.groups.getOrNull(it) }
            if (group == null || index == null || group.type != type || index !in 0 until group.length || !group.isTrackSupported(index)) return
            builder.setOverrideForType(TrackSelectionOverride(group.mediaTrackGroup, index))
        }
        selector.parameters = builder.build(); snapshot()
    }

    fun stop() {
        generation++
        val old = pending; pending = null; old?.error("CANCELLED", "Reprodução encerrada.", null)
        player.stop(); player.clearMediaItems(); license?.close(); license = null
    }
    fun dispose() { if (closed) return; closed = true; stop(); handler.removeCallbacksAndMessages(null); player.release() }
}

@UnstableApi
class WidevineBridge(private val context: Context, engine: FlutterEngine) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {
    private val players = mutableMapOf<String, WidevineController>()
    private var events: EventChannel.EventSink? = null
    private val commands = MethodChannel(engine.dartExecutor.binaryMessenger, "app.bechiflix.native/widevine")
    private val eventChannel = EventChannel(engine.dartExecutor.binaryMessenger, "app.bechiflix.native/widevine-events")
    init {
        commands.setMethodCallHandler(this); eventChannel.setStreamHandler(this)
        engine.platformViewsController.registry.registerViewFactory("app.bechiflix.native/widevine-view", object : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
            override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
                val id = (args as? Map<*, *>)?.get("id") as? String
                val controller = id?.takeIf { validId(it) }?.let { controller(it) }
                val view = PlayerView(context).apply {
                    useController = false; resizeMode = AspectRatioFrameLayout.RESIZE_MODE_FIT
                    setBackgroundColor(Color.BLACK); setShutterBackgroundColor(Color.BLACK)
                    isFocusable = false; isClickable = false; player = controller?.player
                    (videoSurfaceView as? SurfaceView)?.setSecure(true)
                }
                return object : PlatformView {
                    override fun getView(): View = view
                    override fun dispose() { view.player = null }
                }
            }
        })
    }
    private fun validId(id: String): Boolean = try { UUID.fromString(id).toString() == id } catch (_: Exception) { false }
    private fun controller(id: String): WidevineController {
        require(players.containsKey(id) || players.size < 2)
        return players.getOrPut(id) { WidevineController(context, id) { events?.success(it) } }
    }
    override fun onListen(arguments: Any?, sink: EventChannel.EventSink) { events = sink }
    override fun onCancel(arguments: Any?) { events = null }
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *>; val id = args?.get("id") as? String
        if (args == null || id == null || !validId(id)) { result.error("SBT_SESSION", "Sessão protegida inválida.", null); return }
        if (call.method == "dispose") { players.remove(id)?.dispose(); result.success(null); return }
        try {
            val current = controller(id)
            when (call.method) {
                "load" -> {
                    val source = args["source"] as? Map<*, *> ?: throw IllegalArgumentException()
                    current.load(SbtWidevineConfiguration(source), (args["position_ms"] as? Number)?.toLong() ?: 0, args["play"] as? Boolean ?: true, result)
                }
                "play" -> { current.player.play(); current.snapshot(); result.success(null) }
                "pause" -> { current.player.pause(); current.snapshot(); result.success(null) }
                "stop" -> { current.stop(); result.success(null) }
                "seek" -> { current.player.seekTo(((args["position_ms"] as? Number)?.toLong() ?: 0).coerceAtLeast(0)); current.snapshot(); result.success(null) }
                "volume" -> { current.player.volume = (((args["value"] as? Number)?.toFloat() ?: 100f) / 100).coerceIn(0f, 1f); result.success(null) }
                "audio", "subtitle" -> { current.select(call.method, args["track"] as? String ?: "no"); result.success(null) }
                else -> result.notImplemented()
            }
        } catch (_: Exception) { result.error("SBT_WIDEVINE", "Não foi possível preparar a reprodução protegida do +SBT.", null) }
    }
    fun dispose() { players.values.forEach { it.dispose() }; players.clear(); commands.setMethodCallHandler(null); eventChannel.setStreamHandler(null); events = null }
}
