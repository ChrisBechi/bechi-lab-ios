import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'server_connection.dart';

class ServerSettingsPage extends StatefulWidget {
  const ServerSettingsPage({
    super.key,
    required this.connection,
    required this.onApply,
    this.check = checkServerConnection,
  });
  final ServerConnection connection;
  final Future<void> Function(ServerConnection) onApply;
  final Future<void> Function(ServerConnection) check;
  @override
  State<ServerSettingsPage> createState() => _ServerSettingsPageState();
}

class _ServerSettingsPageState extends State<ServerSettingsPage> {
  late ServerMode mode = widget.connection.mode;
  late final address = TextEditingController(
    text: widget.connection.localOrigin,
  );
  bool busy = false;
  String? error;
  @override
  void dispose() {
    address.dispose();
    super.dispose();
  }

  Future<void> apply() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final next = ServerConnection(
        mode: mode,
        localOrigin: mode == ServerMode.local
            ? address.text
            : widget.connection.localOrigin,
      );
      await widget.check(next);
      await widget.onApply(next);
    } on FormatException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => error = mode == ServerMode.local
              ? 'Não foi possível conectar ao PC. Confira o endereço, mantenha o servidor ligado e conecte os dois aparelhos à mesma rede. No iPhone, permita o acesso à Rede Local.'
              : 'Não foi possível conectar ao servidor online. Confira a conexão e tente novamente.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ios = Theme.of(context).platform == TargetPlatform.iOS;
    void select(ServerMode? value) {
      if (value != null && !busy) {
        setState(() {
          mode = value;
          error = null;
        });
      }
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Conexão')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const Text(
              'Onde o Bechi Flix vai conectar?',
              style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 20),
            if (ios)
              CupertinoSlidingSegmentedControl<ServerMode>(
                groupValue: mode,
                children: const {
                  ServerMode.online: Padding(
                    padding: EdgeInsets.all(10),
                    child: Text('Online'),
                  ),
                  ServerMode.local: Padding(
                    padding: EdgeInsets.all(10),
                    child: Text('Local'),
                  ),
                },
                onValueChanged: select,
              )
            else
              SegmentedButton<ServerMode>(
                segments: const [
                  ButtonSegment(
                    value: ServerMode.online,
                    icon: Icon(Icons.cloud_outlined),
                    label: Text('Online'),
                  ),
                  ButtonSegment(
                    value: ServerMode.local,
                    icon: Icon(Icons.computer),
                    label: Text('Local'),
                  ),
                ],
                selected: {mode},
                onSelectionChanged: busy
                    ? null
                    : (value) => select(value.first),
              ),
            const SizedBox(height: 20),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                mode == ServerMode.local
                    ? Icons.computer
                    : Icons.cloud_outlined,
                color: const Color(0xff8bd9ff),
              ),
              title: Text(
                mode == ServerMode.local
                    ? 'Seu PC como servidor'
                    : 'Servidor da Oracle',
              ),
              subtitle: Text(
                mode == ServerMode.local
                    ? 'O PC deve estar ligado, com o Bechi Flix iniciado, na mesma rede do celular.'
                    : 'Conecta pela internet ao servidor online.',
              ),
            ),
            if (mode == ServerMode.local) ...[
              const SizedBox(height: 12),
              TextField(
                key: const Key('local-server-address'),
                controller: address,
                enabled: !busy,
                keyboardType: TextInputType.url,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(
                  labelText: 'Endereço do PC',
                  hintText: defaultLocalOrigin,
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (_) => apply(),
              ),
              const SizedBox(height: 12),
              const Text(
                'No iPhone, permita “Rede Local” quando o sistema solicitar.',
                style: TextStyle(fontSize: 13, color: Colors.white70),
              ),
            ],
            const SizedBox(height: 20),
            if (error != null) ...[
              Text(
                error!,
                key: const Key('server-connection-error'),
                style: const TextStyle(color: Color(0xffffa3a8)),
              ),
              const SizedBox(height: 16),
            ],
            SizedBox(
              height: 48,
              child: FilledButton.icon(
                key: const Key('apply-server-connection'),
                onPressed: busy ? null : apply,
                icon: busy
                    ? const SizedBox.square(
                        dimension: 17,
                        child: CircularProgressIndicator.adaptive(
                          strokeWidth: 2,
                        ),
                      )
                    : const Icon(Icons.check_circle_outline),
                label: Text(
                  busy
                      ? 'Testando conexão…'
                      : mode == ServerMode.local
                      ? 'Conectar ao PC'
                      : 'Usar modo Online',
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'O app testa a conexão antes de trocar. Cada servidor mantém sua própria sessão; pode ser necessário entrar na conta no primeiro acesso.',
              style: TextStyle(
                fontSize: 13,
                color: Colors.white70,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
