import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Only the selected episode number crosses into the isolated iOS view.
class OfficialEpisodeView extends StatefulWidget {
  const OfficialEpisodeView({
    super.key,
    required this.episode,
    required this.onBack,
    required this.onEpisodes,
    required this.onNext,
    required this.onTryServer,
  });

  final int episode;
  final VoidCallback onBack, onEpisodes, onTryServer;
  final VoidCallback? onNext;

  @override
  State<OfficialEpisodeView> createState() => _OfficialEpisodeViewState();
}

class _OfficialEpisodeViewState extends State<OfficialEpisodeView> {
  int attempt = 0;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Voltar',
                onPressed: widget.onBack,
                icon: const Icon(Icons.arrow_back),
              ),
              Expanded(
                child: Text(
                  'Berço de Ouro · T1 E${widget.episode}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                tooltip: 'Episódios',
                onPressed: widget.onEpisodes,
                icon: const Icon(Icons.playlist_play),
              ),
              if (widget.onNext != null)
                IconButton(
                  tooltip: 'Próximo episódio',
                  onPressed: widget.onNext,
                  icon: const Icon(Icons.skip_next),
                ),
              IconButton(
                tooltip: 'Reabrir',
                onPressed: () => setState(() => attempt++),
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          Expanded(
            child: UiKitView(
              key: ValueKey((widget.episode, attempt)),
              viewType: 'app.bechiflix.native/official-episode',
              creationParams: widget.episode,
              creationParamsCodec: const StandardMessageCodec(),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Escolha o Servidor Alternativo. O Bechi não salva o progresso nesse modo.',
                    style: TextStyle(fontSize: 12, color: Colors.white70),
                  ),
                ),
                TextButton(
                  onPressed: widget.onTryServer,
                  child: const Text('Tentar pelo Bechi'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
