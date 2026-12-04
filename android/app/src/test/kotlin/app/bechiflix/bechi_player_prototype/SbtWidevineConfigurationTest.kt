package app.bechiflix.bechi_player_prototype

import org.junit.Assert.*
import org.junit.Test

class SbtWidevineConfigurationTest {
    private fun source(): Map<String, Any> = mapOf(
        "video_id" to "6352181512112",
        "manifest" to "https://stream.maissbt.com/content/63/6352181512112_enc/streaming/manifest.mpd?Expires=123&Signature=fixture",
        "license" to "https://dmcuqtvsug9oy.cloudfront.net/license-proxy-widevine/cenc/?specConform=true",
        "license_headers" to mapOf("x-dt-auth-token" to "fixture-token")
    )

    @Test fun acceptsThePublishedSignedChapterOnly() {
        val value = SbtWidevineConfiguration(source())
        assertEquals("stream.maissbt.com", value.manifest.host)
        assertEquals("dmcuqtvsug9oy.cloudfront.net", value.license.host)
        assertFalse(value.toString().contains("fixture-token"))
        assertFalse(value.toString().contains("Signature"))
    }

    @Test fun rejectsForeignLicenseDestinationsAndChapterMismatches() {
        val invalid = listOf(
            mapOf("manifest" to "https://127.0.0.1/private"),
            mapOf("manifest" to "https://stream.maissbt.com/content/63/1111111111111_enc/streaming/manifest.mpd"),
            mapOf("manifest" to "https://user:password@stream.maissbt.com/content/63/6352181512112_enc/streaming/manifest.mpd"),
            mapOf("license" to "https://dmcuqtvsug9oy.cloudfront.net.evil.invalid/license-proxy-widevine/cenc/"),
            mapOf("license" to "https://dmcuqtvsug9oy.cloudfront.net/license-proxy-widevine/cenc/?redirect=1"),
            mapOf("license" to "http://dmcuqtvsug9oy.cloudfront.net/license-proxy-widevine/cenc/"),
            mapOf("license_headers" to mapOf("Authorization" to "private")),
            mapOf("license_headers" to mapOf("x-dt-auth-token" to "token\r\nheader: value"))
        )
        invalid.forEach { change ->
            assertThrows(Exception::class.java) { SbtWidevineConfiguration(source() + change) }
        }
    }
}
