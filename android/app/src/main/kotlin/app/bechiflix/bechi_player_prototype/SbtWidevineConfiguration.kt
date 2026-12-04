package app.bechiflix.bechi_player_prototype

import java.net.URI

/** Only the signed source published by our +SBT session endpoint is accepted. */
internal class SbtWidevineConfiguration(values: Map<*, *>) {
    val manifest: URI
    val license: URI
    val token: String

    init {
        val id = values["video_id"] as? String ?: ""
        require(Regex("^[0-9]{13}$").matches(id))
        manifest = URI(values["manifest"] as? String ?: "")
        license = URI(values["license"] as? String ?: "")
        val headers = values["license_headers"] as? Map<*, *> ?: emptyMap<Any, Any>()
        token = headers["x-dt-auth-token"] as? String ?: ""
        require(manifest.scheme == "https" && manifest.host in setOf("stream.maissbt.com", "d1hd4hkign3aiy.cloudfront.net"))
        require(manifest.port == -1 && manifest.userInfo == null && manifest.fragment == null)
        require(Regex("^/content/[0-9]+/${id}_enc/streaming/manifest[.]mpd$").matches(manifest.path ?: ""))
        require(license.scheme == "https" && license.host == "dmcuqtvsug9oy.cloudfront.net")
        require(license.port == -1 && license.userInfo == null && license.fragment == null)
        require(license.path == "/license-proxy-widevine/cenc/" && (license.rawQuery == null || license.rawQuery == "specConform=true"))
        require(headers.size == 1 && token.isNotEmpty() && token.length <= 32768 && !token.contains('\r') && !token.contains('\n'))
    }

    override fun toString(): String = "SbtWidevineConfiguration"
}
