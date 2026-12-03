import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'bechi_api.dart';
import 'source_case.dart';

class LiveLibrary extends ChangeNotifier {
  LiveLibrary(this.api) {
    api.personal.addListener(_profileChanged);
  }
  final BechiApi api;
  Map<String, Map<String, dynamic>> entries = {};
  final Map<String, ({String state, String? code, DateTime at})> status = {};
  bool _disposed = false;
  String? _profile;
  void _profileChanged() {
    if (_profile != api.profileId) {
      _profile = api.profileId;
      entries = {};
      status.clear();
      load();
    }
  }

  Future<void> load() async {
    final scope = api.profileId;
    try {
      final values = jsonRows(await api.request('me/live-library'));
      if (!_disposed && scope == api.profileId) {
        entries = {for (final v in values) '${v['channel_key']}': v};
        notifyListeners();
      }
    } on ApiFailure {
      /* The guide remains usable when saved preferences are offline. */
    }
  }

  void note(String id, int index, String state, {String? code}) {
    status['$id:$index'] = (state: state, code: code, at: DateTime.now());
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (!_disposed) notifyListeners();
      });
    } else if (!_disposed) {
      notifyListeners();
    }
  }

  Future<void> save(
    String key,
    String name, {
    LiveFeed? feed,
    bool? favorite,
    bool watched = false,
  }) async {
    final scope = api.profileId;
    final old = entries[key] ?? <String, dynamic>{};
    final value = {
      ...old,
      'channel_key': key,
      'channel_name': name,
      if (feed != null) 'source_id': feed.id,
      if (feed != null) 'source_index': feed.index,
      'favorite': ?favorite,
      if (watched) 'last_watched_at': DateTime.now().toUtc().toIso8601String(),
    };
    entries[key] = value;
    if (!_disposed) notifyListeners();
    try {
      await api.personal.write(
        'me/live-library',
        body: {
          'channel_key': key,
          'channel_name': name,
          if (feed != null) 'source_id': feed.id,
          if (feed != null) 'source_index': feed.index,
          'favorite': ?favorite,
          if (watched) 'watched': true,
        },
      );
    } on ApiFailure {
      if (!_disposed && scope == api.profileId) {
        entries[key] = old;
        notifyListeners();
      }
      rethrow;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    api.personal.removeListener(_profileChanged);
    super.dispose();
  }
}
