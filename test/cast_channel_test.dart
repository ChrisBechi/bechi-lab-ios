import 'package:bechi_player_prototype/tv_cast.dart';
import 'package:bechi_player_prototype/native_source.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Exercises the real Dart plugin. Only the OS side of its iOS channels is
/// simulated. In particular session start success is not yet receiver readiness.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channels = [
    'context',
    'discovery_manager',
    'session_manager',
    'remote_media_client',
  ];
  const device = {
    'index': 0,
    'deviceID': 'samsung',
    'friendlyName': 'Sala',
    'uniqueID': 'local-1',
    'category': 'video',
    'isOnLocalNetwork': true,
  };
  const raw = 'https://media.example/selected.mp4?exp=2170010100&sig=test';
  final media = TvVideo(Uri.parse(raw), 'Episódio', 'video/mp4');
  final calls = <MethodCall>[];
  Future<void> emit(String channel, String event, Object? data) async {
    await messenger.handlePlatformMessage(
      'google_cast.$channel',
      const StandardMethodCodec().encodeMethodCall(MethodCall(event, data)),
      null,
    );
    await Future<void>.delayed(Duration.zero);
  }

  Future<void> status(
    String url,
    int state, {
    int idleReason = 0,
    int session = 2,
  }) => emit('remote_media_client', 'onUpdateMediaStatus', {
    'mediaSessionID': session,
    'playerState': state,
    'idleReason': idleReason,
    'repeatMode': 0,
    'queueHasNextItem': false,
    'mediaInformation': {
      'contentID': url,
      'contentURL': url,
      'streamType': 1,
      'contentType': 'video/mp4',
    },
  });

  test(
    'Cast bridge waits for TV, uses only current video and ends its own session',
    () async {
      for (final name in channels) {
        final channel = MethodChannel('google_cast.$name');
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return true;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      }
      final sender = GoogleTvSender();
      final states = <TvState>[];
      final events = sender.states.listen(states.add);
      addTearDown(events.cancel);
      await sender.discover();
      expect(calls.first.method, 'setSharedInstanceWithOptions');
      expect(calls.first.arguments['logLevel'], 'none');
      expect(
        calls.first.arguments['discoveryCriteria']['applicationID'],
        'CC1AD845',
      );
      await emit('discovery_manager', 'onDevicesChanged', [device]);
      final chosen = (await sender.devices.first).single;
      expect(chosen, (id: 'samsung', name: 'Sala'));
      var ready = false;
      final connect = sender.connect(chosen).then((_) => ready = true);
      await Future<void>.delayed(Duration.zero);
      expect(ready, isFalse);
      expect(calls.last.method, 'startSessionWithDevice');
      await emit('session_manager', 'onCurrentSessionChanged', {
        'sessionID': 'session',
        'connectionState': 2,
        'device': device,
        'currentDeviceMuted': false,
        'currentDeviceVolume': 0.5,
      });
      await connect;
      expect(calls.last.method, 'stopDiscovery');
      final ticks = <Duration>[];
      final positions = sender.positions.listen(ticks.add);
      addTearDown(positions.cancel);
      await status(raw, 1, idleReason: 1, session: 1);
      await sender.load(media, (
        position: const Duration(seconds: 23),
        playing: true,
      ));
      await Future<void>.delayed(Duration.zero);
      expect(states, isEmpty, reason: 'stale FINISHED for this episode');
      final sent =
          calls.singleWhere((call) => call.method == 'loadMedia').arguments
              as Map;
      expect(sent['contentURL'], raw);
      expect(sent['playPosition'], 23);
      expect(sent['autoPlay'], true);
      expect(sent.containsKey('credentials'), false);
      await emit('remote_media_client', 'onUpdatePlayerPosition', 200);
      expect(ticks, isEmpty, reason: 'late position event from session 1');
      await status(raw, 2);
      await emit('remote_media_client', 'onUpdatePlayerPosition', 25);
      expect(states.last, TvState.playing);
      expect(ticks.last, const Duration(seconds: 25));
      await sender.play(false);
      expect(calls.last.method, 'pause');
      await sender.seek(const Duration(seconds: 28), false);
      expect(calls.last.arguments['position'], 28);
      await sender.close();
      await sender.close();
      expect(
        calls.where((call) => call.method == 'endSessionAndStopCasting'),
        hasLength(1),
      );

      final next = GoogleTvSender();
      final changes = <TvState>[];
      final subscription = next.states.listen(changes.add);
      addTearDown(subscription.cancel);
      await next.discover();
      await next.connect(chosen);
      const origin = 'http://192.0.2.1:3000';
      const id = '40fbc9ee-a128-40cd-8838-b7214c395703';
      final url = '$origin/api/v1/torrent/media/$id/${"a" * 43}/video.mkv';
      final magnet = TvVideo.fromPlayback(
        NativePlayback(
          url: url,
          name: 'Filme',
          sourceType: 'torrent',
          headers: const {'Cookie': 'cine_device=private'},
        ),
        origin: origin,
        activeTorrentId: id,
        title: 'Filme',
      );
      await next.load(magnet, (position: Duration.zero, playing: false));
      final request =
          calls.lastWhere((call) => call.method == 'loadMedia').arguments
              as Map;
      expect(request['contentURL'], url);
      expect(request['contentType'], 'video/x-matroska');
      expect(request.toString(), isNot(contains('private')));
      await status(url, 3);
      expect(changes.last, TvState.paused);
      await status('https://media.example/someone-else.mp4', 2);
      expect(changes.last, TvState.lost);
      final count = calls.length;
      await next.play(false);
      await next.close();
      expect(
        calls,
        hasLength(count),
        reason: 'another sender now owns the receiver',
      );
    },
  );
}
