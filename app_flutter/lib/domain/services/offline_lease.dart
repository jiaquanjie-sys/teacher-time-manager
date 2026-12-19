import '../../app/account_offline_access.dart';
import '../../core/app_identity.dart';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:ed25519_edwards/ed25519_edwards.dart' as ed;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../../data/remote/cloud_client.dart';
import 'offline_lease_trust.dart';

class OfflineLease implements AccountOfflineAccess {
  OfflineLease(String address,{FlutterSecureStorage? storage})
      : origin=Uri.parse(address).origin,
        storage=storage??const FlutterSecureStorage();
  final String origin;
  final FlutterSecureStorage storage;
  String get prefix=>'${frameworkStoragePrefix}.offline.${sha256.convert(utf8.encode(origin))}';
  Future<String> device() async {
    final saved=await storage.read(key:'$prefix.device');
    if(saved!=null) return saved;
    final random=Random.secure();
    final value=List.generate(16,(_)=>random.nextInt(256).toRadixString(16).padLeft(2,'0')).join();
    await storage.write(key:'$prefix.device',value:value);
    return value;
  }
  static Map<String,dynamic> verify(Map<String,dynamic> envelope,String device,int now,
      {String publicKey=offlineLeasePublicKey}) {
    final payload=envelope['payload'];
    if(payload is! String || payload.length>8192) throw const FormatException('离线授权格式无效');
    final bytes=base64Decode(payload);
    if(!ed.verify(ed.PublicKey(base64Decode(publicKey)),Uint8List.fromList(bytes),base64Decode(envelope['signature'] as String))) {
      throw const FormatException('离线授权签名无效');
    }
    final data=Map<String,dynamic>.from(jsonDecode(utf8.decode(bytes)) as Map);
    if(data['format']!='ttm-offline-v1'||data['device']!=device || data['issued'] is! int || data['expires'] is! int
        || data['membershipExpires'] is! int || data['userId'] is! String
        || data['expires']>data['issued']+86400000 || data['expires']>data['membershipExpires']
        || now<data['issued']-120000 || now>=data['expires']) throw const FormatException('离线授权已到期或设备时钟异常，请联网验证');
    return data;
  }
  Future<void> refresh(CloudClient client,String userId,{String? identifier,Map<String,dynamic>? profile}) async {
    final envelope=await client.request('POST','/v2/offline-lease',{'device':await device()});
    final now=DateTime.now().millisecondsSinceEpoch;
    final verified=verify(envelope,await device(),now);
    if(verified['userId']!=userId) throw const FormatException('离线授权账号不匹配');
    final old=await storage.read(key:'$prefix.$userId');
    final previous=old==null?<String,dynamic>{}:Map<String,dynamic>.from(jsonDecode(old) as Map);
    await storage.write(key:'$prefix.$userId',value:jsonEncode({
      'envelope':envelope,'token':client.token,'lastSeen':now,
      'identifier':identifier??previous['identifier'],'profile':profile??previous['profile'],
    }));
  }
  Future<Map<String,dynamic>?> read(String userId) async {
    final raw=await storage.read(key:'$prefix.$userId');
    if(raw==null) return null;
    final saved=Map<String,dynamic>.from(jsonDecode(raw) as Map);
    final now=DateTime.now().millisecondsSinceEpoch;
    if(now<(saved['lastSeen'] as int)-120000) throw const FormatException('设备时钟已回拨，请联网验证');
    final state=verify(Map<String,dynamic>.from(saved['envelope'] as Map),await device(),now);
    if(state['userId']!=userId) throw const FormatException('离线账号不匹配');
    saved['lastSeen']=now;
    await storage.write(key:'$prefix.$userId',value:jsonEncode(saved));
    return {...saved,'lease':state};
  }
  Future<void> revoke(String userId)=>storage.delete(key:'$prefix.$userId');
}

