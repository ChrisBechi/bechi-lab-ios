import 'package:flutter/material.dart';
import 'account_vault.dart';
import 'login_page.dart';
import 'server_connection.dart';
import 'web_mobile_style.dart';

class AccountSelectionScope extends InheritedWidget {
  const AccountSelectionScope({
    super.key,
    required this.open,
    required super.child,
  });
  final VoidCallback open;
  static AccountSelectionScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AccountSelectionScope>();
  @override
  bool updateShouldNotify(AccountSelectionScope oldWidget) =>
      open != oldWidget.open;
}

class AccountsPage extends StatelessWidget {
  const AccountsPage({
    super.key,
    required this.accounts,
    required this.onSelect,
    required this.onAdd,
    required this.onRemove,
    this.busy = false,
    this.error,
  });
  final List<SavedAccount> accounts;
  final ValueChanged<SavedAccount> onSelect, onRemove;
  final VoidCallback onAdd;
  final bool busy;
  final String? error;
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xff091322),
    body: Stack(
      fit: StackFit.expand,
      children: [
        const ExcludeSemantics(child: LoginPosterWall()),
        const IgnorePointer(child: ColoredBox(color: Color(0xe6071c38))),
        SafeArea(
          child: LayoutBuilder(
            builder: (context, box) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: box.maxHeight),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 600),
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const MobileBrand(),
                          const SizedBox(height: 28),
                          const Text(
                            'Escolha sua conta',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            accounts.isEmpty
                                ? 'Adicione uma conta para começar a assistir.'
                                : 'Suas contas ficam salvas somente neste aparelho.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Color(0xffb3c5d8)),
                          ),
                          const SizedBox(height: 30),
                          LayoutBuilder(
                            builder: (context, limits) {
                              final width = limits.maxWidth < 340
                                  ? limits.maxWidth
                                  : (limits.maxWidth - 16) / 2;
                              return Wrap(
                                spacing: 16,
                                runSpacing: 16,
                                alignment: WrapAlignment.center,
                                children: [
                                  for (final account in accounts)
                                    SizedBox(
                                      width: width,
                                      child: Stack(
                                        children: [
                                          Semantics(
                                            button: true,
                                            label:
                                                'Entrar com ${account.label}',
                                            child: Material(
                                              color: const Color(0xd91a2b40),
                                              borderRadius:
                                                  BorderRadius.circular(18),
                                              child: InkWell(
                                                key: ValueKey(
                                                  'saved-account-${account.id}',
                                                ),
                                                borderRadius:
                                                    BorderRadius.circular(18),
                                                onTap: busy
                                                    ? null
                                                    : () => onSelect(account),
                                                child: Padding(
                                                  padding:
                                                      const EdgeInsets.fromLTRB(
                                                        18,
                                                        28,
                                                        18,
                                                        20,
                                                      ),
                                                  child: Column(
                                                    children: [
                                                      const CircleAvatar(
                                                        radius: 27,
                                                        backgroundColor: Color(
                                                          0xff254d72,
                                                        ),
                                                        child: Icon(
                                                          Icons.person_outline,
                                                          size: 30,
                                                          color: Color(
                                                            0xffa3dfff,
                                                          ),
                                                        ),
                                                      ),
                                                      const SizedBox(
                                                        height: 14,
                                                      ),
                                                      Text(
                                                        account.label,
                                                        maxLines: 2,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        textAlign:
                                                            TextAlign.center,
                                                        style: const TextStyle(
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          fontSize: 14,
                                                        ),
                                                      ),
                                                      const SizedBox(height: 6),
                                                      const Text(
                                                        'Entrar',
                                                        style: TextStyle(
                                                          color: Color(
                                                            0xffa3dfff,
                                                          ),
                                                          fontSize: 12,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                          Positioned(
                                            right: 0,
                                            top: 0,
                                            child: IconButton(
                                              tooltip:
                                                  'Remover ${account.label} deste aparelho',
                                              onPressed: busy
                                                  ? null
                                                  : () => onRemove(account),
                                              icon: const Icon(
                                                Icons.close,
                                                size: 18,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  SizedBox(
                                    width: width,
                                    child: Material(
                                      color: const Color(0xb3102135),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(18),
                                        side: const BorderSide(
                                          color: Color(0xff426688),
                                        ),
                                      ),
                                      child: InkWell(
                                        key: const Key('add-account'),
                                        borderRadius: BorderRadius.circular(18),
                                        onTap: busy ? null : onAdd,
                                        child: const Padding(
                                          padding: EdgeInsets.symmetric(
                                            horizontal: 20,
                                            vertical: 32,
                                          ),
                                          child: Column(
                                            children: [
                                              Icon(
                                                Icons.add_circle_outline,
                                                size: 50,
                                                color: Color(0xff9cdfff),
                                              ),
                                              SizedBox(height: 15),
                                              Text(
                                                'Adicionar conta',
                                                style: TextStyle(
                                                  fontSize: 15,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                          if (busy) ...[
                            const SizedBox(height: 20),
                            const CircularProgressIndicator(),
                          ],
                          if (error != null) ...[
                            const SizedBox(height: 18),
                            Text(
                              error!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: Color(0xffffb5b5)),
                            ),
                          ],
                          if (ServerScope.maybeOf(context)
                              case final server?) ...[
                            const SizedBox(height: 28),
                            TextButton.icon(
                              onPressed: busy ? null : server.openSettings,
                              icon: Icon(
                                server.connection.isLocal
                                    ? Icons.computer
                                    : Icons.cloud_outlined,
                                size: 18,
                              ),
                              label: Text(
                                'Servidor: ${server.connection.label}',
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}
