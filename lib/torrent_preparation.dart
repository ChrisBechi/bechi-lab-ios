import 'package:flutter/material.dart';
import 'player_controls.dart';

/// The same milestones as the web details, based on worker data, not a timer.
double torrentPreparationProgress(Map<String, dynamic>? status, bool ready) {
  if (ready) return 1;
  final files = status?['files'];
  if (files is! List || files.isEmpty) return 0;
  if (status?['fileIndex'] == null) return .25;
  if (status?['state'] == 'READY') return .75;
  final buffer = status?['buffering'];
  final required = buffer is Map ? buffer['requiredBytes'] : null;
  final received = buffer is Map ? buffer['receivedBytes'] : null;
  final ratio =
      required is num &&
          required.isFinite &&
          required > 0 &&
          received is num &&
          received.isFinite
      ? (received / required).clamp(0.0, 1.0)
      : 0.0;
  return .5 + (ratio * 24).floor() / 100;
}

class TorrentPreparation extends StatelessWidget {
  const TorrentPreparation({
    super.key,
    required this.status,
    required this.message,
    required this.ready,
    this.error,
    required this.onRetry,
  });
  final Map<String, dynamic>? status;
  final String message;
  final bool ready;
  final String? error;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TorrentSignal(
          status: status,
          alignment: CrossAxisAlignment.start,
          showBuffer: false,
        ),
        const SizedBox(height: 12),
        Text(
          error ?? (ready ? 'Pronto para assistir' : message),
          style: TextStyle(
            fontSize: 13,
            color: error == null ? Colors.white70 : Colors.redAccent,
          ),
        ),
        const SizedBox(height: 9),
        if (error == null)
          LinearProgressIndicator(
            value: torrentPreparationProgress(status, ready),
            minHeight: 4,
            semanticsLabel: 'Preparação para assistir',
          ),
        if (error != null)
          TextButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('Tentar novamente'),
          ),
      ],
    ),
  );
}
