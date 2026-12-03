import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bechi_player_prototype/server_connection.dart';
import 'package:bechi_player_prototype/server_settings.dart';
import 'package:bechi_player_prototype/bechi_api.dart';
import 'package:bechi_player_prototype/main.dart';
import 'native_source_test.dart' show MemorySessionStore;
import 'accounts_test.dart' show MemoryAccounts;
import 'package:bechi_player_prototype/accounts_page.dart';
import 'player_layout_test.dart' show app, save, loadUiFonts;

class MemoryConnections implements ConnectionStore {
  MemoryConnections(this.value);
  ServerConnection value;
  int writes = 0;
  @override
  Future<ServerConnection> read() async => value;
  @override
  Future<void> write(ServerConnection connection) async {
    writes++;
    value = connection;
  }
}

class LoginApi extends BechiApi {
  LoginApi(ServerConnection connection, {this.offline = false})
    : super(connection: connection, store: MemorySessionStore());
  final bool offline;
  @override
  Future<bool> restore() async {
    if (offline) throw const ApiFailure('NETWORK', 'PC indisponível');
    return false;
  }
}

void main() {
  setUpAll(loadUiFonts);
  for (final config in [
    (TargetPlatform.iOS, const Size(320, 568)),
    (TargetPlatform.android, const Size(390, 844)),
    (TargetPlatform.iOS, const Size(820, 1180)),
  ]) {
    testWidgets('connection settings fit ${config.$1} ${config.$2}', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(config.$2);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      ServerConnection? applied;
      await tester.pumpWidget(
        app(
          Theme(
            data: ThemeData(
              brightness: Brightness.dark,
              platform: config.$1,
              fontFamily: 'Roboto',
            ),
            child: ServerSettingsPage(
              connection: ServerConnection(),
              check: (_) async {},
              onApply: (next) async => applied = next,
            ),
          ),
        ),
      );
      await tester.tap(find.text('Local'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('local-server-address')), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const Key('apply-server-connection')),
      );
      await tester.tap(find.byKey(const Key('apply-server-connection')));
      await tester.pumpAndSettle();
      expect(applied?.origin, defaultLocalOrigin);
      expect(tester.takeException(), isNull);
      await save(
        tester,
        'connection-${config.$1.name}-${config.$2.width.toInt()}',
      );
    });
  }

  testWidgets('an unreachable PC does not apply the connection', (
    tester,
  ) async {
    var applied = false;
    await tester.pumpWidget(
      app(
        ServerSettingsPage(
          connection: ServerConnection(mode: ServerMode.local),
          check: (_) async => throw const SocketException('unreachable'),
          onApply: (_) async {
            applied = true;
          },
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('apply-server-connection')));
    await tester.pumpAndSettle();
    expect(applied, false);
    expect(
      find.textContaining('Não foi possível conectar ao PC.'),
      findsOneWidget,
    );
  });

  testWidgets('invalid local input never prevents recovery to Online', (
    tester,
  ) async {
    ServerConnection? applied;
    var checks = 0;
    await tester.pumpWidget(
      app(
        ServerSettingsPage(
          connection: ServerConnection(mode: ServerMode.local),
          check: (_) async {
            checks++;
          },
          onApply: (next) async {
            applied = next;
          },
        ),
      ),
    );
    await tester.enterText(
      find.byKey(const Key('local-server-address')),
      'https://foreign.example',
    );
    await tester.tap(find.byKey(const Key('apply-server-connection')));
    await tester.pumpAndSettle();
    expect(checks, 0);
    expect(applied, isNull);
    expect(find.textContaining('Informe o IP local'), findsOneWidget);
    await tester.tap(find.text('Online'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('apply-server-connection')));
    await tester.pumpAndSettle();
    expect(checks, 1);
    expect(applied?.mode, ServerMode.online);
  });

  testWidgets(
    'login switches to the PC, closes old sessions and clears login fields',
    (tester) async {
      final settings = MemoryConnections(ServerConnection());
      final old = LoginApi(ServerConnection());
      var closed = false;
      old.trackSession(() async {
        closed = true;
      });
      await tester.pumpWidget(
        BechiNativeApp(
          api: old,
          accountStore: MemoryAccounts(),
          connectionStore: settings,
          apiFactory: LoginApi.new,
          connectionCheck: (_) async {},
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('add-account')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('login-email')),
        'own@example.test',
      );
      await tester.enterText(
        find.byKey(const Key('login-password')),
        'own-fixture-password',
      );
      await tester.ensureVisible(
        find.byKey(const Key('login-server-settings')),
      );
      await tester.tap(find.byKey(const Key('login-server-settings')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Local'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const Key('apply-server-connection')),
      );
      await tester.tap(find.byKey(const Key('apply-server-connection')));
      await tester.pumpAndSettle();
      expect(settings.writes, 1);
      expect(settings.value.mode, ServerMode.local);
      expect(closed, true);
      expect(find.byType(ServerSettingsPage), findsNothing);
      expect(find.text('Servidor: Local'), findsOneWidget);
      expect(find.byType(AccountsPage), findsOneWidget);
      await tester.tap(find.byKey(const Key('add-account')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('login-email')))
            .controller!
            .text,
        isEmpty,
      );
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('login-password')))
            .controller!
            .text,
        isEmpty,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('an offline startup can recover by choosing Online', (
    tester,
  ) async {
    final settings = MemoryConnections(
      ServerConnection(mode: ServerMode.local),
    );
    await tester.pumpWidget(
      BechiNativeApp(
        connectionStore: settings,
        accountStore: MemoryAccounts(),
        apiFactory: (c) => LoginApi(c, offline: c.isLocal),
        connectionCheck: (_) async {},
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AccountsPage), findsOneWidget);
    await tester.tap(find.text('Servidor: Local'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Online'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const Key('apply-server-connection')),
    );
    await tester.tap(find.byKey(const Key('apply-server-connection')));
    await tester.pumpAndSettle();
    expect(settings.value.mode, ServerMode.online);
    expect(find.byType(AccountsPage), findsOneWidget);
    expect(find.text('Servidor: Online'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
