const bechiOrigin = 'https://bechi-flix.137-131-229-110.sslip.io';

typedef LiveFeed = ({String id, int index, String label});

class SourceCase {
  const SourceCase(
    this.id,
    this.name,
    this.example,
    this.sourceType, {
    this.slug,
    this.season = 1,
    this.episode = 1,
    this.liveId,
    this.liveIndex = 0,
    this.isEvent = false,
    this.liveFeeds = const [],
    this.programs = const [],
    this.asset,
    this.preferredStreamId,
    this.sourceOptionId,
  });
  final String id, name, example, sourceType;
  final String? slug, liveId, asset, preferredStreamId;
  final String? sourceOptionId;
  final int season, episode;
  final int liveIndex;
  final bool isEvent;
  final List<LiveFeed> liveFeeds;
  final List<Map<String, dynamic>> programs;
  bool get isLive => liveId != null;

  factory SourceCase.fromStream(
    Map<String, dynamic> stream, {
    required String title,
    required String? slug,
    required int season,
    required int episode,
  }) {
    final name = stream['name']?.toString() ?? 'Principal';
    final type = stream['source_type']?.toString() ?? 'media_server';
    final id =
        stream['superflix_browser'] == true ||
            name.toLowerCase().startsWith('superflix')
        ? 'superflix-catalog'
        : name.toLowerCase().startsWith('c7')
        ? 'c7'
        : type == 'web_video'
        ? 'nflix'
        : type;
    return SourceCase(
      id,
      name,
      title,
      type,
      slug: slug,
      season: season,
      episode: episode,
      preferredStreamId: stream['id'],
      sourceOptionId: stream['source_option_id'],
    );
  }
}

const codecCases = [
  SourceCase(
    'codec-avi',
    'Teste nativo · AVI / Xvid / MP3',
    'Vídeo sintético local',
    'fixture',
    asset: 'assets/fixtures/native-xvid-mp3.avi',
  ),
  SourceCase(
    'codec-hevc',
    'Teste nativo · HEVC / EAC3 / legendas',
    'Vídeo sintético local com duas faixas de áudio',
    'fixture',
    asset: 'assets/fixtures/native-hevc-eac3.mkv',
  ),
  SourceCase(
    'codec-mp4',
    'Teste nativo · MP4 / AAC',
    'Vídeo sintético local',
    'fixture',
    asset: 'assets/fixtures/native-aac.mp4',
  ),
  SourceCase(
    'codec-mkv',
    'Teste nativo · MKV / AC3',
    'Vídeo sintético local',
    'fixture',
    asset: 'assets/fixtures/native-ac3.mkv',
  ),
  SourceCase(
    'codec-webm',
    'Teste nativo · WebM / VP9 / Opus',
    'Vídeo sintético local',
    'fixture',
    asset: 'assets/fixtures/native-vp9-opus.webm',
  ),
  SourceCase(
    'codec-mov',
    'Teste nativo · MOV / H264 / PCM',
    'Vídeo sintético local',
    'fixture',
    asset: 'assets/fixtures/native-h264-pcm.mov',
  ),
  SourceCase(
    'codec-ts',
    'Teste nativo · MPEG-TS / H264 / AAC',
    'Vídeo sintético local',
    'fixture',
    asset: 'assets/fixtures/native-h264-aac.ts',
  ),
  SourceCase(
    'codec-flv',
    'Teste nativo · FLV / MP3',
    'Vídeo sintético local',
    'fixture',
    asset: 'assets/fixtures/native-flv1-mp3.flv',
  ),
  SourceCase(
    'codec-wmv',
    'Teste nativo · WMV / WMA',
    'Vídeo sintético local',
    'fixture',
    asset: 'assets/fixtures/native-wmv2-wma.wmv',
  ),
  SourceCase(
    'codec-mpeg',
    'Teste nativo · MPEG-2 / MP2',
    'Vídeo sintético local',
    'fixture',
    asset: 'assets/fixtures/native-mpeg2-mp2.mpg',
  ),
  SourceCase(
    'codec-dts',
    'Teste nativo · MKV / H264 / DTS',
    'Vídeo sintético local',
    'fixture',
    asset: 'assets/fixtures/native-h264-dts.mkv',
  ),
];
const sourceCases = [
  SourceCase(
    'superflix-telefonistas',
    'SuperFlix · As Telefonistas',
    'As Telefonistas',
    'hosted_video',
    slug: 'cable-girls',
  ),
  SourceCase(
    'superflix-sereias',
    'SuperFlix · Sereias',
    'Sereias',
    'hosted_video',
    slug: 'sereias-2025',
  ),
  SourceCase(
    'drive',
    'Google Drive',
    'Cyberchase',
    'google_drive',
    slug: 'cyberchase',
  ),
  SourceCase(
    'drive-avi',
    'Google Drive · AVI / Xvid / MP3',
    'Super Shock · T1 EP10',
    'google_drive',
    slug: 'super-shock',
    episode: 10,
  ),
  SourceCase(
    'terabox',
    'TeraBox',
    'Berlim e a Dama com Arminho',
    'terabox',
    slug: 'berlim-e-a-dama-com-arminho',
  ),
  SourceCase(
    'rede-vod',
    'Rede Canais · séries',
    'Sereias',
    'redecanais',
    slug: 'sereias-2025',
  ),
  SourceCase(
    'mediafire',
    'MediaFire',
    'Meu Nome é Farah · T2 EP1',
    'mediafire',
    slug: 'meu-nome-e-farah',
    season: 2,
  ),
  SourceCase(
    'nflix',
    'NoveFlix',
    'Sol da Minha Vida',
    'web_video',
    slug: 'sol-da-minha-vida',
  ),
  SourceCase('c7', 'C7', 'Berlim', 'hosted_video', slug: 'berlim'),
  SourceCase(
    'magnet',
    'Magnet · 1080p',
    'Jogos Mortais 3',
    'torrent',
    slug: 'jogos-mortais-3-2006',
  ),
  SourceCase(
    'archive',
    'Internet Archive',
    'Scooby-Doo',
    'archive_org',
    slug: 'scooby-doo-2002',
  ),
  SourceCase(
    'animes',
    'Animes Digital',
    'Naruto Shippuden',
    'animesdigital',
    slug: 'naruto-shippuden',
  ),
  SourceCase(
    'southpark',
    'South Park oficial',
    'South Park',
    'southpark',
    slug: 'south-park-2006',
  ),
  SourceCase(
    'embed-live',
    'EmbedTV · ao vivo',
    'Premiere',
    'live',
    liveId: 'premiere',
  ),
  SourceCase(
    'rede-live',
    'Rede Canais · ao vivo',
    'SporTV',
    'live',
    liveId: 'rede-canais-rtv-229-2',
  ),
  SourceCase(
    'superflix-live',
    'SuperFlix · ao vivo',
    'SporTV',
    'live',
    liveId: 'superflix-sportv',
  ),
];
Map<String, dynamic> jsonMap(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : {};
List<Map<String, dynamic>> jsonRows(dynamic value) => value is List
    ? value.whereType<Map>().map((v) => Map<String, dynamic>.from(v)).toList()
    : [];
List<Map<String, dynamic>> episodeStreams(Map<String, dynamic> episode) {
  final online = episode['online_source'];
  final onlineId = online is Map && online['available'] != false
      ? online['stream_id']
      : null;
  final streams = jsonRows(episode['streams'])
      .where(
        (s) =>
            s['available'] != false &&
            s['kind'] != 'trailer' &&
            s['id'] is String &&
            (s['id'] as String).isNotEmpty &&
            (s['source_type'] != 'torrent' || s['id'] == onlineId),
      )
      .toList();
  if (onlineId is String &&
      onlineId.isNotEmpty &&
      !streams.any((s) => s['id'] == onlineId)) {
    streams.add({'source_type': 'torrent', 'name': 'Online', 'id': onlineId});
  }
  return streams;
}

/// Keep the original choice wherever possible. Only the selected episode
/// will request a playback session, even when browsing a different provider.
Map<String, dynamic>? episodeStreamFor(
  SourceCase preferred,
  Map<String, dynamic> episode,
) {
  final streams = episodeStreams(episode);
  final exact = streams
      .where((s) => s['id'] == preferred.preferredStreamId)
      .firstOrNull;
  final same = streams
      .where(
        (s) =>
            (s['source_type'] ?? 'media_server') == preferred.sourceType &&
            (preferred.sourceType == 'torrent' || s['name'] == preferred.name),
      )
      .firstOrNull;
  return exact ??
      same ??
      (preferred.preferredStreamId == null
          ? selectSource(preferred, streams)
          : null) ??
      streams.firstOrNull;
}

Map<String, dynamic>? selectSource(
  SourceCase source,
  List<Map<String, dynamic>> streams,
) {
  final hostedFamily =
      source.sourceType == 'web_video' &&
      RegExp(
        r'^(MixDrop|Byse|DoodStream|Streamtape)\b',
        caseSensitive: false,
      ).hasMatch(source.name);
  final exact = streams
      .where(
        (s) =>
            source.preferredStreamId != null &&
            s['id'] == source.preferredStreamId &&
            s['available'] != false,
      )
      .firstOrNull;
  if (exact != null) return exact;
  for (final stream in streams) {
    if (stream['available'] == false ||
        (stream['source_type'] ?? 'media_server') != source.sourceType) {
      continue;
    }
    if (hostedFamily && stream['name'] != source.name) continue;
    if (source.id == 'c7' && !'${stream['name']}'.startsWith('C7')) continue;
    if (source.id.startsWith('superflix-') &&
        stream['superflix_browser'] != true &&
        !'${stream['name']}'.startsWith('SuperFlix')) {
      continue;
    }
    if (stream['id'] is String) return stream;
  }
  return null;
}

Map<String, dynamic>? selectMagnetOption(List<Map<String, dynamic>> options) {
  final available = options.where((v) => v['available'] == true).toList();
  int height(Map<String, dynamic> v) =>
      int.tryParse(
        RegExp(r'(\d{3,4})p').firstMatch('${v['label']}')?.group(1) ?? '',
      ) ??
      0;
  available.sort((a, b) => height(b).compareTo(height(a)));
  return available.isEmpty ? null : available.first;
}
