import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'bechi_api.dart';
import 'player_controls.dart';

// Keep a short history of decoded frames. Never open a second stream.
class PreviewHistory {
  final _images = <int, Uint8List>{};
  int _bytes = 0, _last = -1, _generation = 0;
  bool _busy = false;
  void clear() {
    _images.clear();
    _bytes = 0;
    _last = -1;
    _generation++;
  }

  Uint8List? at(int second) => _images[second];
  Future<void> sample(Player player, Duration position) async {
    final second = position.inSeconds ~/ 5 * 5, gen = _generation;
    if (_busy ||
        _last == second ||
        _images.containsKey(second) ||
        player.platform is! NativePlayer ||
        player.state.width == null) {
      return;
    }
    _busy = true;
    _last = second;
    try {
      final jpeg = await player.screenshot();
      if (gen != _generation ||
          jpeg == null ||
          jpeg.isEmpty ||
          jpeg.length > 512 * 1024) {
        return;
      }
      while (_images.isNotEmpty &&
          (_bytes + jpeg.length > 3 * 1024 * 1024 || _images.length >= 30)) {
        _bytes -= _images.remove(_images.keys.first)!.length;
      }
      _images[second] = jpeg;
      _bytes += jpeg.length;
    } catch (_) {
      /* Some decoders do not expose frames. */
    } finally {
      _busy = false;
    }
  }
}

class PlayerSeekPreview extends StatefulWidget {
  const PlayerSeekPreview({
    super.key,
    required this.api,
    required this.data,
    required this.position,
    required this.history,
  });
  final BechiApi api;
  final Map<String, dynamic> data;
  final Duration position;
  final PreviewHistory history;
  @override
  State<PlayerSeekPreview> createState() => _PlayerSeekPreviewState();
}

class _PlayerSeekPreviewState extends State<PlayerSeekPreview> {
  Timer? _timer;
  CancelScope? _scope;
  Uint8List? _frame;
  @override
  void initState() {
    super.initState();
    _prepare();
  }

  @override
  void didUpdateWidget(PlayerSeekPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.position.inSeconds ~/ 5 != widget.position.inSeconds ~/ 5 ||
        oldWidget.data != widget.data) {
      _prepare();
    }
  }

  void _prepare() {
    _timer?.cancel();
    _scope?.cancel();
    final second = widget.position.inSeconds ~/ 5 * 5;
    _frame = widget.history.at(second);
    final id = widget.data['stream']?['id'];
    if (_frame != null ||
        widget.data['seek_preview'] != true ||
        id is! String) {
      return;
    }
    final scope = _scope = CancelScope();
    _timer = Timer(const Duration(milliseconds: 170), () async {
      try {
        final value = await widget.api.request(
          'playback/$id/preview?second=$second'
          '${widget.data['network_id'] is String ? '&network_id=${Uri.encodeQueryComponent(widget.data['network_id'] as String)}' : ''}',
          scope: scope,
        );
        final jpeg = value['jpeg'];
        if (mounted &&
            scope == _scope &&
            jpeg is String &&
            jpeg.length < 90000) {
          final bytes = base64Decode(jpeg);
          setState(() => _frame = bytes);
        }
      } catch (_) {
        /* Show the thumbnail instead. */
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _scope?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final raw = widget.data['thumbnail_url'];
    Uri? uri;
    if (raw is String && raw.isNotEmpty) {
      try {
        uri = widget.api.mediaUri(raw);
      } catch (_) {}
    }
    final memory = _frame;
    final ImageProvider? image = memory != null
        ? MemoryImage(memory)
        : uri != null && ['http', 'https'].contains(uri.scheme)
        ? NetworkImage(uri.toString())
        : null;
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xff0e151f),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.white70),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (image != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image(
                  image: ResizeImage(image, width: 280),
                  width: 144,
                  height: 81,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 8),
              child: Text(playerTime(widget.position)),
            ),
          ],
        ),
      ),
    );
  }
}
