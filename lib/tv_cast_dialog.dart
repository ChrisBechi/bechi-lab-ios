import 'dart:async';
import 'package:flutter/material.dart';

import 'player_controls.dart';
import 'tv_cast.dart';

/// Discovery doesn't pause playback. Take the position only once the TV has
/// connected, then release the phone decoder before the receiver fetches media.
class TvCastDialog extends StatefulWidget {
  const TvCastDialog({
    super.key,
    required this.video,
    required this.sender,
    required this.duration,
    required this.takeOver,
    required this.onPosition,
    required this.onPlaying,
    this.onSeek,
  });

  final TvVideo video;
  final TvSender sender;
  final Duration duration;
  final Future<CastStart> Function() takeOver;
  final ValueChanged<Duration> onPosition;
  final ValueChanged<bool> onPlaying;
  final VoidCallback? onSeek;

  @override
  State<TvCastDialog> createState() => _TvCastDialogState();
}

class _TvCastDialogState extends State<TvCastDialog> {
  StreamSubscription<List<CastTarget>>? _devices;
  StreamSubscription<TvState>? _states;
  StreamSubscription<Duration>? _positions;
  Timer? _timeout;
  List<CastTarget> _targets = [];
  CastTarget? _target;
  TvState? _state;
  bool _closing = false, _empty = false, _playing = true;
  String? _error;
  Duration _time = Duration.zero;
  double? _drag;

  @override
  void initState() {
    super.initState();
    unawaited(_search());
  }

  Future<void> _search() async {
    try {
      await widget.sender.discover().timeout(const Duration(seconds: 8));
      if (!mounted || _closing) return;
      _devices = widget.sender.devices.listen((devices) {
        if (mounted && !_closing) setState(() => _targets = devices);
      }, onError: _fail);
      _timeout = Timer(const Duration(seconds: 7), () {
        if (mounted && !_closing) setState(() => _empty = true);
      });
    } catch (e) {
      _fail(e);
    }
  }

  void _fail(Object error) {
    if (!mounted || _closing) return;
    _timeout?.cancel();
    setState(() {
      _error = error is CastFailure
          ? error.message
          : _target == null
          ? 'Não foi possível buscar TVs. Confira o Wi-Fi e a permissão de rede local.'
          : 'A TV não respondeu. Verifique a conexão e tente novamente.';
    });
  }

  Future<void> _connect(CastTarget device) async {
    if (_closing || _target != null) return;
    _timeout?.cancel();
    setState(() => _target = device);
    try {
      _states = widget.sender.states.listen(_onState, onError: _fail);
      await widget.sender.connect(device).timeout(const Duration(seconds: 22));
      if (!mounted || _closing || _error != null) return;
      final start = await widget.takeOver();
      if (!mounted || _closing || _error != null) return;
      _playing = start.playing;
      _time = start.position;
      _positions = widget.sender.positions.listen((time) {
        if (!mounted ||
            _closing ||
            _drag != null ||
            _error != null ||
            (_state != TvState.playing && _state != TvState.paused)) {
          return;
        }
        // Some receivers publish a transient zero while resuming or unloading.
        if (time == Duration.zero && _time > const Duration(seconds: 1)) return;
        final value = widget.duration > Duration.zero && time > widget.duration
            ? widget.duration
            : time;
        if (_time.inSeconds == value.inSeconds) return;
        setState(() => _time = value);
        widget.onPosition(value);
      }, onError: _fail);
      _onState(TvState.loading);
      await widget.sender.load(widget.video, start);
    } catch (e) {
      _fail(e);
    }
  }

  void _onState(TvState state) {
    if (!mounted || _closing || _error != null) return;
    if (state == TvState.lost || state == TvState.failed) {
      _fail(
        CastFailure(
          state == TvState.lost
              ? 'A conexão com a TV foi encerrada.'
              : 'A TV não conseguiu abrir este vídeo. Tente outra fonte.',
        ),
      );
      return;
    }
    if (state == TvState.finished) {
      if (widget.duration > Duration.zero) widget.onPosition(widget.duration);
      _finish(completed: true);
      return;
    }
    if (_state == state) return;
    _timeout?.cancel();
    if (state == TvState.loading) {
      _timeout = Timer(
        widget.video.loadingTimeout,
        () => _fail(
          const CastFailure(
            'A TV demorou para abrir o vídeo. Confira se ela tem acesso à fonte.',
          ),
        ),
      );
    } else {
      _playing = state == TvState.playing;
      widget.onPlaying(_playing);
    }
    setState(() => _state = state);
  }

  Future<void> _command(Future<void> Function() action) async {
    try {
      await action().timeout(const Duration(seconds: 5));
    } catch (e) {
      _fail(e);
    }
  }

  void _finish({bool completed = false}) {
    if (_closing) return;
    _closing = true;
    Navigator.of(context).pop(completed);
  }

  @override
  void dispose() {
    _closing = true;
    _timeout?.cancel();
    unawaited(_devices?.cancel());
    unawaited(_states?.cancel());
    unawaited(_positions?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final device = _target;
    final remote = _state == TvState.paused || _state == TvState.playing;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(
                  remote ? Icons.cast_connected_rounded : Icons.cast_rounded,
                  color: Colors.lightBlueAccent,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    device?.name ?? 'Transmitir para a TV',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (device == null)
                  IconButton(
                    onPressed: _finish,
                    tooltip: 'Fechar',
                    icon: const Icon(Icons.close),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            if (_error != null)
              Text(_error!)
            else if (device == null) ...[
              if (_targets.isEmpty)
                _empty
                    ? const Text(
                        'Nenhuma TV encontrada. Ligue uma TV com Google Cast na mesma rede Wi-Fi e permita o acesso à rede local.',
                      )
                    : const _Waiting('Buscando TVs no Wi-Fi…'),
              for (final target in _targets)
                ListTile(
                  key: ValueKey(target.id),
                  leading: const Icon(Icons.tv_rounded),
                  title: Text(
                    target.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () => _connect(target),
                ),
            ] else if (!remote)
              _Waiting(
                _state == null ? 'Conectando à TV…' : 'Abrindo o vídeo na TV…',
              )
            else ...[
              Text(
                widget.video.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 12),
              PlayerTimeline(
                playing: _playing,
                live: false,
                position: _drag == null
                    ? _time
                    : Duration(milliseconds: _drag!.round()),
                duration: widget.duration,
                onPlay: () => _command(() => widget.sender.play(!_playing)),
                onSeekStart: (ms) => _drag = ms,
                onDrag: (ms) => setState(() => _drag = ms),
                onSeekEnd: (ms) {
                  final position = Duration(milliseconds: ms.round());
                  setState(() {
                    _drag = null;
                    _time = position;
                  });
                  widget.onPosition(position);
                  widget.onSeek?.call();
                  unawaited(
                    _command(() => widget.sender.seek(position, _playing)),
                  );
                },
              ),
            ],
            if (device != null) ...[
              const SizedBox(height: 12),
              TextButton.icon(
                key: const Key('cast-stop'),
                onPressed: _finish,
                icon: Icon(
                  _state == null ? Icons.close : Icons.phone_iphone_rounded,
                ),
                label: Text(_state == null ? 'Cancelar' : 'Voltar ao celular'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Waiting extends StatelessWidget {
  const _Waiting(this.message);
  final String message;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      const SizedBox.square(
        dimension: 18,
        child: CircularProgressIndicator(strokeWidth: 2),
      ),
      const SizedBox(width: 12),
      Expanded(child: Text(message)),
    ],
  );
}
