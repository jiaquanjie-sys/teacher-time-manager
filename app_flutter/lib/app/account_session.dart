import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../core/app_identity.dart';
import '../data/remote/cloud_client.dart';

class AccountSession {
  AccountSession({required this.accountId, required this.client,
    required this.logout, required bool hasVerifiedLogin})
      : _hasVerifiedLogin = hasVerifiedLogin;
  final String accountId;
  final CloudClient client;
  final VoidCallback logout;
  bool _hasVerifiedLogin;
  bool get hasVerifiedLogin => _hasVerifiedLogin;
  void revokeLocalAccess() => _hasVerifiedLogin = false;
}

class VerifiedAccount {
  const VerifiedAccount({required this.accountId, required this.token,
    required this.profile});
  final String accountId;
  final String token;
  final Map<String, dynamic>? profile;
}

/// OS-protected proof of a completed login for the public local workspace.
/// Membership fields and token age never determine local business access.
/// Only the login/profile-completion path may create this record.
class VerifiedAccountStore {
  VerifiedAccountStore(String address, {FlutterSecureStorage? storage})
      : origin = CloudClient(address).base.origin,
        storage = storage ?? const FlutterSecureStorage();
  final String origin;
  final FlutterSecureStorage storage;
  String get _prefix => '$frameworkStoragePrefix.verified.${sha256.convert(utf8.encode(origin))}';
  bool _validId(String value) => RegExp(r'^[a-f0-9-]{36}$').hasMatch(value);

  Future<void> recordLogin(CloudClient client,
      {Map<String, dynamic>? profile}) async {
    final id = client.userId;
    final token = client.token;
    if (client.base.origin != origin || id == null || !_validId(id) ||
        token == null || token.isEmpty || profile?['needsProfile'] == true) {
      throw StateError('必须先完成真实账号登录及资料补全');
    }
    await storage.write(key: '$_prefix.$id', value: jsonEncode({
      'accountId': id, 'token': token, 'profile': profile,
    }));
    await storage.write(key: '$_prefix.active', value: id);
  }

  Future<VerifiedAccount?> restore() async {
    final id = await storage.read(key: '$_prefix.active');
    if (id == null || !_validId(id)) return null;
    final raw = await storage.read(key: '$_prefix.$id');
    if (raw == null) return null;
    try {
      final value = jsonDecode(raw);
      if (value is! Map || value['accountId'] != id ||
          value['token'] is! String || (value['token'] as String).isEmpty) {
        return null;
      }
      final profile = value['profile'];
      if (profile != null && profile is! Map) return null;
      if (profile is Map && profile['needsProfile'] == true) return null;
      return VerifiedAccount(accountId: id, token: value['token'] as String,
        profile: profile is Map ? Map<String, dynamic>.from(profile) : null);
    } on FormatException {
      return null;
    }
  }

  Future<void> forget(String accountId) async {
    if (!_validId(accountId)) return;
    await storage.delete(key: '$_prefix.$accountId');
    if (await storage.read(key: '$_prefix.active') == accountId) {
      await storage.delete(key: '$_prefix.active');
    }
  }
}
