import '../../core/app_identity.dart';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Credentials are scoped to the server and protected by the OS secure store.
class RememberedLogin {
  RememberedLogin(String address, {FlutterSecureStorage? storage})
      : key =
            '${frameworkStoragePrefix}.login.${sha256.convert(utf8.encode(Uri.parse(address).origin))}',
        storage = storage ?? const FlutterSecureStorage();
  final String key;
  final FlutterSecureStorage storage;

  Future<Map<String, String>?> read() async {
    final value = await storage.read(key: key);
    if (value == null) return null;
    final data = jsonDecode(value);
    if (data is! Map ||
        data['email'] is! String ||
        data['password'] is! String) {
      throw const FormatException('Invalid saved login');
    }
    return {
      'email': data['email'] as String,
      'password': data['password'] as String
    };
  }

  Future<List<Map<String, String>>> accounts() async {
    final raw = await storage.read(key: '$key.accounts');
    if (raw == null) {
      final old = await read();
      return old == null
          ? []
          : [
              {...old, 'name': '', 'id': ''}
            ];
    }
    return (jsonDecode(raw) as List)
        .map((e) => Map<String, String>.from(e as Map))
        .toList();
  }

  Future<void> rememberAccount(
      String identifier, String name, String id, String? password) async {
    final rows = await accounts();
    rows.removeWhere(
        (r) => r['email'] == identifier || (id.isNotEmpty && r['id'] == id));
    rows.insert(0, {
      'email': identifier,
      'name': name,
      'id': id,
      if (password != null) 'password': password
    });
    await storage.write(key: '$key.accounts', value: jsonEncode(rows));
  }

  Future<void> forget(String identifier) async {
    final rows = await accounts();
    rows.removeWhere((r) => r['email'] == identifier);
    await storage.write(key: '$key.accounts', value: jsonEncode(rows));
    if ((await read())?['email'] == identifier) await storage.delete(key: key);
  }

  Future<void> clearPassword(String identifier) async {
    final rows = await accounts();
    for (final row in rows) {
      if (row['email'] == identifier) row.remove('password');
    }
    await storage.write(key: '$key.accounts', value: jsonEncode(rows));
    if ((await read())?['email'] == identifier) await storage.delete(key: key);
  }

  Future<void> save(String identifier, String password) async {
    final rows = await accounts();
    final matching = rows.where((r) => r['email'] == identifier).toList();
    final entry = matching.isEmpty
        ? <String, String>{'name': '', 'id': ''}
        : matching.first;
    rows.remove(entry);
    rows.insert(0, {...entry, 'email': identifier, 'password': password});
    await storage.write(key: '$key.accounts', value: jsonEncode(rows));
    await storage.write(
        key: key,
        value: jsonEncode({'email': identifier, 'password': password}));
  }

  Future<void> clearActive() => storage.delete(key: key);
  Future<void> clear() async {
    final current = await read();
    if (current != null) await clearPassword(current['email']!);
    await storage.delete(key: key);
  }
}

