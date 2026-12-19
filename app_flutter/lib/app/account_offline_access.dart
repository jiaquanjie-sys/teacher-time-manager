import '../data/remote/cloud_client.dart';

/// Optional official offline authorization; the public local workspace does not use it.
abstract interface class AccountOfflineAccess {
  Future<void> refresh(CloudClient client, String userId,
      {String? identifier, Map<String,dynamic>? profile});
  Future<Map<String,dynamic>?> read(String userId);
}
