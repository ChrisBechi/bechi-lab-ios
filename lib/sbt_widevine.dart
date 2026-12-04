import 'bechi_api.dart';
import 'source_case.dart' show jsonMap;

/// Configuration for the system CDM. Content keys stay inside MediaDrm.
class SbtWidevine {
  const SbtWidevine(this.videoId, this.manifest, this.license, this.headers);
  final String videoId, manifest, license;
  final Map<String, String> headers;
  factory SbtWidevine.fromSession(Map<String, dynamic> session) {
    final id = session['video_id']?.toString() ?? '';
    final media = Uri.tryParse('${session['manifest']}');
    final license = Uri.tryParse('${session['license']}');
    final headers = jsonMap(session['license_headers']);
    final token = headers['x-dt-auth-token'];
    if (session['provider'] != 'sbt' ||
        !RegExp(r'^\d{13}$').hasMatch(id) ||
        media == null ||
        media.scheme != 'https' ||
        media.userInfo.isNotEmpty ||
        media.hasFragment ||
        media.hasPort ||
        !const {
          'stream.maissbt.com',
          'd1hd4hkign3aiy.cloudfront.net',
        }.contains(media.host) ||
        !RegExp(
          '^/content/[0-9]+/${id}_enc/streaming/manifest[.]mpd\$',
        ).hasMatch(media.path) ||
        license == null ||
        license.scheme != 'https' ||
        license.host != 'dmcuqtvsug9oy.cloudfront.net' ||
        license.port != 443 ||
        license.hasPort ||
        license.userInfo.isNotEmpty ||
        license.hasFragment ||
        license.path != '/license-proxy-widevine/cenc/' ||
        license.hasQuery && license.query != 'specConform=true' ||
        license.queryParametersAll.entries.any(
          (e) =>
              e.key != 'specConform' ||
              e.value.length != 1 ||
              e.value.single != 'true',
        ) ||
        headers.length != 1 ||
        token is! String ||
        token.isEmpty ||
        token.length > 32768 ||
        token.contains('\r') ||
        token.contains('\n')) {
      throw const ApiFailure(
        'SBT_WIDEVINE',
        'O servidor não forneceu uma sessão +SBT compatível com Android. Abra o capítulo novamente.',
      );
    }
    return SbtWidevine(id, media.toString(), license.toString(), {
      'x-dt-auth-token': token,
    });
  }
  Map<String, dynamic> toNative() => {
    'video_id': videoId,
    'manifest': manifest,
    'license': license,
    'license_headers': headers,
  };
  @override
  String toString() => 'SbtWidevine($videoId)';
}
