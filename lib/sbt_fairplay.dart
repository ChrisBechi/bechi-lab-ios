import 'bechi_api.dart';
import 'source_case.dart' show jsonMap;

/// A provider session, not a playable JSON URL or a content-decryption key.
class SbtFairPlay {
  const SbtFairPlay(
    this.videoId,
    this.manifest,
    this.license,
    this.certificate,
    this.headers,
  );
  final String videoId, manifest, license, certificate;
  final Map<String, String> headers;

  factory SbtFairPlay.fromSession(Map<String, dynamic> session) {
    final id = session['video_id']?.toString() ?? '';
    final fps = jsonMap(session['fairplay']);
    final media = Uri.tryParse('${fps['manifest']}');
    final license = Uri.tryParse('${fps['license']}');
    final cert = Uri.tryParse('${fps['certificate']}');
    final headers = jsonMap(fps['license_headers']);
    final token = headers['x-dt-auth-token'];
    if (session['provider'] != 'sbt' ||
        !RegExp(r'^\d{13}$').hasMatch(id) ||
        media == null ||
        media.scheme != 'https' ||
        media.userInfo.isNotEmpty ||
        media.hasFragment ||
        !const {
          'stream.maissbt.com',
          'd1hd4hkign3aiy.cloudfront.net',
        }.contains(media.host) ||
        media.hasPort ||
        !RegExp(
          '^/content/[0-9]+/${id}_enc/streaming-hls/master[.]m3u8\$',
        ).hasMatch(media.path) ||
        license == null ||
        license.scheme != 'https' ||
        license.host != 'dmcuqtvsug9oy.cloudfront.net' ||
        license.hasPort ||
        license.userInfo.isNotEmpty ||
        license.hasQuery ||
        license.hasFragment ||
        !RegExp(r'^/license-server-fairplay/?$').hasMatch(license.path) ||
        cert?.toString() !=
            'https://dmcuqtvsug9oy.cloudfront.net/license-server-fairplay/cert/sbt' ||
        headers.length != 1 ||
        token is! String ||
        token.isEmpty ||
        token.length > 32768 ||
        token.contains('\r') ||
        token.contains('\n')) {
      throw const ApiFailure(
        'SBT_FAIRPLAY',
        'O servidor não forneceu a reprodução +SBT para iPhone. Atualize a conexão e tente novamente.',
      );
    }
    return SbtFairPlay(
      id,
      media.toString(),
      license.toString(),
      cert.toString(),
      {'x-dt-auth-token': token},
    );
  }

  Map<String, dynamic> toNative() => {
    'video_id': videoId,
    'manifest': manifest,
    'license': license,
    'certificate': certificate,
    'license_headers': headers,
  };
  @override
  String toString() => 'SbtFairPlay($videoId)';
}
