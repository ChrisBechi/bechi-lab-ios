Map<String, dynamic> relayHead(String path, String id, {bool hls = false}) {
  final resource = hls ? 'index.m3u8' : 'index.mp4';
  final media = 'superflix/media/$id/${'a' * 32}/$resource?exp=1&sig=test';
  if (path.startsWith('superflix/start/$id/index.m3u8?')) {
    return {
      'data': {'location': '/api/v1/$media'},
    };
  }
  if (path == media) {
    return {
      'data': {'type': hls ? 'application/vnd.apple.mpegurl' : 'video/mp4'},
    };
  }
  throw StateError('Unexpected relay HEAD');
}
