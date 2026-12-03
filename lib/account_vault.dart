import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract class AccountStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
}

class SecureAccountStore implements AccountStore {
  const SecureAccountStore();
  static const storage = FlutterSecureStorage();
  @override
  Future<String?> read(String key) => storage.read(key: key);
  @override
  Future<void> write(String key, String value) =>
      storage.write(key: key, value: value);
}

class SavedAccount {
  const SavedAccount({
    required this.id,
    required this.label,
    required this.token,
    this.email,
    this.accountKey,
  });
  final String id, label, token;
  final String? email, accountKey;
  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'token': token,
    'email': email,
    'account_key': accountKey,
  };
  static SavedAccount? parse(dynamic value) {
    if (value is! Map ||
        value['id'] is! String ||
        value['label'] is! String ||
        value['token'] is! String ||
        !RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(value['token'])) {
      return null;
    }
    return SavedAccount(
      id: value['id'],
      label: value['label'],
      token: value['token'],
      email: value['email'] is String ? value['email'] : null,
      accountKey: value['account_key'] is String ? value['account_key'] : null,
    );
  }
}

/// Keychain/Keystore stores sessions; passwords are never retained.
class AccountVault {
  const AccountVault({this.store = const SecureAccountStore()});
  final AccountStore store;
  String key(String origin) => 'bechi.accounts.v1:$origin';
  Future<List<SavedAccount>> load(String origin, {String? legacyToken}) async {
    final raw = await store.read(key(origin));
    if (raw == null) {
      final entries =
          legacyToken != null &&
              RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(legacyToken)
          ? [
              SavedAccount(
                id: 'legacy',
                label: 'Conta salva',
                token: legacyToken,
              ),
            ]
          : <SavedAccount>[];
      await store.write(
        key(origin),
        jsonEncode(entries.map((v) => v.toJson()).toList()),
      );
      return entries;
    }
    final value = jsonDecode(raw);
    if (value is! List) {
      throw const FormatException('Não foi possível ler as contas salvas.');
    }
    return value
        .map(SavedAccount.parse)
        .whereType<SavedAccount>()
        .take(10)
        .toList();
  }

  Future<void> save(String origin, SavedAccount entry) async {
    final entries = await load(origin);
    entries.removeWhere((v) => v.id == entry.id || v.token == entry.token);
    if (entries.length >= 10) {
      throw const FormatException(
        'Remova uma conta salva antes de adicionar outra.',
      );
    }
    entries.add(entry);
    await store.write(
      key(origin),
      jsonEncode(entries.map((v) => v.toJson()).toList()),
    );
  }

  Future<void> remove(String origin, String id) async {
    final entries = await load(origin);
    entries.removeWhere((v) => v.id == id);
    await store.write(
      key(origin),
      jsonEncode(entries.map((v) => v.toJson()).toList()),
    );
  }
}
