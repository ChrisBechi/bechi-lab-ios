import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bechi_player_prototype/account_vault.dart';
import 'package:bechi_player_prototype/accounts_page.dart';
import 'package:bechi_player_prototype/bechi_api.dart';
import 'package:bechi_player_prototype/main.dart';
import 'package:bechi_player_prototype/catalog.dart';
import 'package:bechi_player_prototype/server_connection.dart';
import 'native_source_test.dart' show MemorySessionStore;
import 'player_layout_test.dart' show loadUiFonts;

class MemoryAccounts implements AccountStore {
  final values = <String, String>{};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }
}

class AccountsApi extends BechiApi {
  AccountsApi(ServerConnection connection)
    : super(connection: connection, store: MemorySessionStore());
  bool logged = false;
  int restores = 0;
  @override
  bool get authenticated => logged;
  @override
  Future<bool> restore() async {
    restores++;
    return logged = await store.read() != null;
  }

  @override
  Future<dynamic> request(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
    CancelScope? scope,
  }) async {
    if (path == 'me/preferences') return <String, dynamic>{};
    if (path == 'me/session') return {'account': false, 'profiles': []};
    if (path == 'me/library') return <String, dynamic>{};
    if (path == 'home?rankings=1') return {'hero': [], 'rails': []};
    throw StateError(path);
  }
}

void main() {
  setUpAll(loadUiFonts);
  test(
    'Vault preserves separate servers, migrates once and never stores a password',
    () async {
      final store = MemoryAccounts(), token = 'a' * 43;
      final vault = AccountVault(store: store);
      expect(
        (await vault.load(
          'https://online.invalid',
          legacyToken: token,
        )).single.label,
        'Conta salva',
      );
      await vault.remove('https://online.invalid', 'legacy');
      expect(
        await vault.load('https://online.invalid', legacyToken: token),
        isEmpty,
      );
      await vault.save(
        'http://192.168.0.4:3000',
        SavedAccount(
          id: 'one',
          label: 'Pessoa',
          email: 'one@example.invalid',
          token: token,
        ),
      );
      expect(await vault.load('https://online.invalid'), isEmpty);
      expect((await vault.load('http://192.168.0.4:3000')).single.token, token);
      expect(store.values.values.join(), isNot(contains('password')));
    },
  );
  for (final size in [
    const Size(280, 568),
    const Size(390, 844),
    const Size(820, 1180),
  ]) {
    testWidgets('Account cards and empty add action fit $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final populated in [false, true]) {
        var added = false;
        String? selected;
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(),
            home: AccountsPage(
              accounts: populated
                  ? [
                      SavedAccount(
                        id: 'one',
                        label: 'conta.muito.longa@example.invalid',
                        token: 'a' * 43,
                      ),
                    ]
                  : [],
              onAdd: () => added = true,
              onSelect: (v) => selected = v.id,
              onRemove: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        if (populated) {
          await tester.ensureVisible(
            find.byKey(const ValueKey('saved-account-one')),
          );
          await tester.tap(find.byKey(const ValueKey('saved-account-one')));
          expect(selected, 'one');
        }
        await tester.ensureVisible(find.byKey(const Key('add-account')));
        await tester.tap(find.byKey(const Key('add-account')));
        expect(added, true);
      }
    });
  }
  testWidgets(
    'Startup shows saved accounts and validates only after selection',
    (tester) async {
      final store = MemoryAccounts(),
          vault = AccountVault(store: MemoryAccounts());
      final connection = ServerConnection();
      final account = SavedAccount(
        id: 'one',
        label: 'Conta salva',
        token: 'a' * 43,
      );
      await AccountVault(store: store).save(connection.origin, account);
      final initial = AccountsApi(connection);
      AccountsApi? selected;
      await tester.pumpWidget(
        BechiNativeApp(
          api: initial,
          accountStore: store,
          apiFactory: (c) => selected = AccountsApi(c),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AccountsPage), findsOneWidget);
      expect(initial.restores, 0);
      expect(find.byType(CatalogHome), findsNothing);
      await tester.tap(find.byKey(const ValueKey('saved-account-one')));
      await tester.pumpAndSettle();
      expect(selected!.restores, 1);
      expect(find.byType(CatalogHome), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      expect(await vault.load(connection.origin), isEmpty);
    },
  );
}
