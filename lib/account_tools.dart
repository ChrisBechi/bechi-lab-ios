part of 'catalog.dart';

class AccountTools extends StatelessWidget {
  const AccountTools({super.key, required this.api});
  final BechiApi api;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: api.personal,
    builder: (context, _) {
      final state = api.personal;
      final profile = state.profiles
          .where((p) => p['id'] == state.profileId)
          .firstOrNull;
      return Column(
        children: [
          if (AccountSelectionScope.maybeOf(context) case final selector?)
            ListTile(
              leading: const Icon(Icons.switch_account_outlined),
              title: const Text('Trocar conta'),
              trailing: const Icon(Icons.chevron_right),
              onTap: selector.open,
            ),
          ListTile(
            leading: const Icon(Icons.account_circle_outlined),
            title: Text(profile?['name'] ?? 'Perfis da conta'),
            subtitle: Text(
              state.hasAccount
                  ? 'Histórico e lista separados por perfil'
                  : 'Entre com uma conta do catálogo para sincronizar',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showPage(context, ProfilesPage(api: api)),
          ),
          ListTile(
            leading: const Icon(Icons.sync),
            title: const Text('Sincronização Local ↔ Online'),
            subtitle: Text(
              state.syncMessage ??
                  'A mesma conta compartilha histórico, lista e preferências.\n${state.pending} alteração(ões) aguardando envio.',
            ),
            isThreeLine: true,
            trailing: state.syncing
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : IconButton(
                    tooltip: 'Sincronizar agora',
                    onPressed: () => state.synchronize(),
                    icon: const Icon(Icons.refresh),
                  ),
          ),
          ListTile(
            leading: const Icon(Icons.connected_tv_outlined),
            title: const Text('Vincular uma TV'),
            subtitle: const Text(
              'Use o código mostrado nas configurações da Samsung',
            ),
            onTap: !state.hasAccount
                ? null
                : () async {
                    final code = TextEditingController();
                    final value = await showDialog<String>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Vincular TV'),
                        content: TextField(
                          controller: code,
                          maxLength: 8,
                          textCapitalization: TextCapitalization.characters,
                          decoration: const InputDecoration(
                            labelText: 'Código da TV',
                          ),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text('Cancelar'),
                          ),
                          FilledButton(
                            onPressed: () =>
                                Navigator.pop(ctx, code.text.trim()),
                            child: const Text('Vincular'),
                          ),
                        ],
                      ),
                    );
                    code.dispose();
                    if (value == null || !context.mounted) return;
                    try {
                      await api.request(
                        'me/link-device',
                        method: 'POST',
                        body: {'code': value},
                      );
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('TV vinculada ao perfil atual.'),
                          ),
                        );
                      }
                    } on ApiFailure catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(
                          context,
                        ).showSnackBar(SnackBar(content: Text(e.message)));
                      }
                    }
                  },
          ),
          ListTile(
            leading: const Icon(Icons.system_update_outlined),
            title: const Text('Sobre e atualizações'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showPage(context, AppReleasePage(api: api)),
          ),
          const Divider(),
        ],
      );
    },
  );
}

class ProfilesPage extends StatefulWidget {
  const ProfilesPage({super.key, required this.api});
  final BechiApi api;
  @override
  State<ProfilesPage> createState() => _ProfilesPageState();
}

class _ProfilesPageState extends State<ProfilesPage> {
  late Future<void> loaded = widget.api.personal.refresh();
  bool busy = false;
  String? error;
  final colors = {
    'blue': Colors.lightBlue,
    'purple': Colors.purpleAccent,
    'green': Colors.green,
    'orange': Colors.orange,
    'pink': Colors.pinkAccent,
    'teal': Colors.teal,
  };
  Future<void> edit([Item? profile]) async {
    final name = TextEditingController(text: profile?['name'] ?? '');
    String accent = profile?['accent'] ?? 'blue';
    final chosen = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(profile == null ? 'Novo perfil' : 'Editar perfil'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                maxLength: 32,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Nome do perfil'),
              ),
              Wrap(
                spacing: 4,
                children: [
                  for (final color in colors.entries)
                    IconButton(
                      tooltip: color.key,
                      isSelected: accent == color.key,
                      onPressed: () => set(() => accent = color.key),
                      icon: Icon(
                        accent == color.key ? Icons.check_circle : Icons.circle,
                        color: color.value,
                      ),
                    ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Salvar'),
            ),
          ],
        ),
      ),
    );
    final label = name.text.trim();
    name.dispose();
    if (chosen != true || !mounted) return;
    await run(() async {
      await widget.api.request(
        'me/profiles${profile == null ? '' : '/${profile['id']}'}',
        method: profile == null ? 'POST' : 'PUT',
        body: {'name': label, 'accent': accent},
      );
      await widget.api.personal.refresh();
    });
  }

  Future<void> run(Future<void> Function() action) async {
    setState(() => busy = true);
    try {
      await action();
      if (mounted) setState(() => error = null);
    } on ApiFailure catch (e) {
      if (mounted) setState(() => error = e.message);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AdaptivePage(
    title: const Text('Perfis'),
    body: FutureBuilder(
      future: loaded,
      builder: (ctx, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const ScreenLoading(LoadingScreen.account);
        }
        if (snap.hasError) {
          return Center(
            child: actionButton(
              context,
              'Tentar novamente',
              () => setState(() => loaded = widget.api.personal.refresh()),
            ),
          );
        }
        return ListenableBuilder(
          listenable: widget.api.personal,
          builder: (ctx, _) => ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text(
                'Quem vai assistir?',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              for (final p in widget.api.personal.profiles)
                ListTile(
                  leading: CircleAvatar(
                    backgroundColor: colors[p['accent']],
                    child: Text(
                      (p['name'] as String).characters.first.toUpperCase(),
                      style: const TextStyle(color: Colors.black),
                    ),
                  ),
                  title: Text(p['name']),
                  subtitle: p['id'] == widget.api.personal.profileId
                      ? const Text('Perfil atual')
                      : null,
                  onTap: busy
                      ? null
                      : () => run(() async {
                          await widget.api.personal.select(p['id']);
                          if (context.mounted) Navigator.pop(context);
                        }),
                  trailing: PopupMenuButton<String>(
                    enabled: !busy,
                    onSelected: (action) {
                      if (action == 'edit') {
                        edit(p);
                      } else {
                        run(() async {
                          final confirm = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: const Text('Excluir perfil?'),
                              content: Text(
                                'O perfil ${p['name']} deixará de aparecer nesta conta.',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(ctx, false),
                                  child: const Text('Cancelar'),
                                ),
                                TextButton(
                                  onPressed: () => Navigator.pop(ctx, true),
                                  child: const Text('Excluir'),
                                ),
                              ],
                            ),
                          );
                          if (confirm == true) {
                            await widget.api.request(
                              'me/profiles/${p['id']}',
                              method: 'DELETE',
                            );
                            await widget.api.personal.refresh();
                          }
                        });
                      }
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(value: 'edit', child: Text('Editar')),
                      if (p['is_default'] != true)
                        const PopupMenuItem(
                          value: 'delete',
                          child: Text('Excluir'),
                        ),
                    ],
                  ),
                ),
              if (widget.api.personal.hasAccount &&
                  widget.api.personal.profiles.length < 6)
                ListTile(
                  leading: const Icon(Icons.person_add_outlined),
                  title: const Text('Adicionar perfil'),
                  onTap: busy ? null : () => edit(),
                ),
              if (error != null)
                Text(error!, style: const TextStyle(color: Colors.redAccent)),
              if (busy) const LinearProgressIndicator(),
            ],
          ),
        );
      },
    ),
  );
}

class AppReleasePage extends StatefulWidget {
  const AppReleasePage({super.key, required this.api});
  final BechiApi api;
  @override
  State<AppReleasePage> createState() => _AppReleasePageState();
}

class _AppReleasePageState extends State<AppReleasePage> {
  late Future<List<dynamic>> loaded = load();
  Future<List<dynamic>> load() =>
      Future.wait([appInfo(), widget.api.request('app/release')]);
  @override
  Widget build(BuildContext context) => AdaptivePage(
    title: const Text('Sobre e atualizações'),
    body: FutureBuilder(
      future: loaded,
      builder: (ctx, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const ScreenLoading(LoadingScreen.account);
        }
        if (snap.hasError) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Não foi possível consultar as atualizações.'),
                actionButton(
                  ctx,
                  'Tentar novamente',
                  () => setState(() => loaded = load()),
                ),
              ],
            ),
          );
        }
        final current = jsonMap(snap.data![0]),
            release = jsonMap(snap.data![1]);
        final newer =
            (release['build'] as num? ?? 0) > (current['build'] as num? ?? 0);
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const MobileBrand(),
            const SizedBox(height: 20),
            Text(
              'Bechi Flix ${current['version']} · build ${current['build'] ?? '—'}',
            ),
            const SizedBox(height: 16),
            Text(
              newer
                  ? 'Nova versão disponível'
                  : 'Você está na versão mais recente',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Text('Versão ${release['version']} · build ${release['build']}'),
            const SizedBox(height: 16),
            Text(release['notes'] ?? ''),
            const SizedBox(height: 24),
            actionButton(
              ctx,
              newer ? 'Ver atualização' : 'Abrir página da versão',
              () async {
                try {
                  await openRelease(release['url']);
                } catch (_) {
                  if (ctx.mounted) {
                    ScaffoldMessenger.of(ctx).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Não foi possível abrir a página de atualização.',
                        ),
                      ),
                    );
                  }
                }
              },
            ),
          ],
        );
      },
    ),
  );
}
