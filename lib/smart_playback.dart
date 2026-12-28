import 'source_case.dart';

typedef StreamRow = Map<String, dynamic>;

int videoHeight(StreamRow stream) {
  var best = 0;
  for (final height in [
    stream['source_height'],
    for (final value in jsonRows(stream['variants'])) value['height_px'],
  ]) {
    if (height is num && height > best && height <= 8640) {
      best = height.toInt();
    }
  }
  if (best > 0) return best;
  final label = (stream['name'] ?? '').toString().toLowerCase();
  if (RegExp(r'\b(?:8k|4320p)\b').hasMatch(label)) return 4320;
  if (RegExp(r'\b(?:4k|uhd|ultra[ -]?hd|2160p)\b').hasMatch(label)) return 2160;
  if (RegExp(r'\b1440p\b').hasMatch(label)) return 1440;
  if (RegExp(r'\b(?:fhd|full[ -]?hd|1080[pi])\b').hasMatch(label)) return 1080;
  if (RegExp(r'\b(?:hd|720p)\b').hasMatch(label)) return 720;
  return int.tryParse(
        RegExp(r'\b(576|540|480|360|240)p\b').firstMatch(label)?.group(1) ?? '',
      ) ??
      0;
}

int _languageScore(StreamRow stream, String? preference) {
  String code(dynamic value) =>
      (value ?? '').toString().toLowerCase().split(RegExp('[-_]')).first;
  final language = code(preference);
  if (language.isEmpty || language == 'original') return 0;
  final tracks = jsonRows(stream['audio']);
  if (tracks.isNotEmpty) {
    return tracks.any((track) => code(track['language_code']) == language)
        ? 1
        : -1;
  }
  if (language != 'pt') return 0;
  final label = (stream['name'] ?? '').toString().toLowerCase();
  if (RegExp(r'\b(?:dublado|nacional|dual|pt-br)\b').hasMatch(label)) return 1;
  return RegExp(r'\blegendado\b').hasMatch(label) ? -1 : 0;
}

bool directVideo(StreamRow stream) =>
    (stream['kind'] ?? 'main') == 'main' &&
    stream['available'] != false &&
    stream['id'] is String &&
    (stream['id'] as String).isNotEmpty &&
    !const {'sbt', 'globoplay', 'torrent'}.contains(stream['source_type']);

/// Rank only interchangeable, native video sources for one movie or episode.
/// Keep the order of the catalog when the metadata cannot separate two copies.
List<StreamRow> rankedSources(
  Iterable<StreamRow> streams, {
  String? preferredId,
  String? audio,
}) {
  final seen = <String>{};
  final candidates = streams
      .where((s) => directVideo(s) && seen.add(s['id']))
      .toList();
  final ranked = candidates.indexed.toList();
  ranked.sort((a, b) {
    final left = a.$2, right = b.$2;
    int flag(bool value) => value ? 1 : 0;
    for (final difference in [
      videoHeight(right) - videoHeight(left),
      _languageScore(right, audio) - _languageScore(left, audio),
      flag(right['id'] == preferredId) - flag(left['id'] == preferredId),
      flag(right['is_default'] == true) - flag(left['is_default'] == true),
    ]) {
      if (difference != 0) return difference;
    }
    return a.$1.compareTo(b.$1);
  });
  return ranked.map((value) => value.$2).toList();
}

/// Retain specialized players and extras in the chooser. Only reorder the
/// interchangeable slots, so a protected source never changes decoder family.
List<StreamRow> orderedChoices(List<StreamRow> streams, String? audio) {
  final ordered = rankedSources(streams, audio: audio).iterator;
  return [
    for (final stream in streams)
      if (!directVideo(stream))
        stream
      else if (ordered.moveNext())
        ordered.current,
  ];
}
