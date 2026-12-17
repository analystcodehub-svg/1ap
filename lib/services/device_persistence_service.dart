import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'user_database_service.dart';

/// Persists Quick Login wallet & subscription state per Android device
/// using ANDROID_ID (survives app uninstall/reinstall on the same device).
class DevicePersistenceService {
  static final DevicePersistenceService instance = DevicePersistenceService._();
  DevicePersistenceService._();

  static const MethodChannel _channel = MethodChannel('com.sajnire.app/auth');

  final FirebaseDatabase _db = FirebaseDatabase.instanceFor(
    app: Firebase.app(),
    databaseURL: UserDatabaseService.databaseUrl,
  );

  String? _cachedDeviceId;

  Future<String> getDeviceId() async {
    if (_cachedDeviceId != null && _cachedDeviceId!.isNotEmpty) {
      return _cachedDeviceId!;
    }
    String rawId = '';
    try {
      rawId = await _channel.invokeMethod<String>('getAndroidId') ?? '';
    } catch (_) {}

    if (rawId.trim().isEmpty) {
      try {
        final prefs = await SharedPreferences.getInstance();
        rawId = prefs.getString('persistent_device_fallback_id') ?? '';
        if (rawId.isEmpty) {
          rawId = 'dev_${DateTime.now().millisecondsSinceEpoch}';
          await prefs.setString('persistent_device_fallback_id', rawId);
        }
      } catch (_) {}
    }

    final sanitized = rawId.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    _cachedDeviceId = sanitized;
    return sanitized;
  }

  /// Restores wallet balance & subscription from `device_accounts/$deviceId`
  /// if this device was previously used with Quick Login, or registers it.
  Future<Map<String, dynamic>> restoreOrRegisterQuickLogin({
    required String uid,
    required String defaultNickname,
    required String primaryLanguage,
    required int avatarIndex,
  }) async {
    final result = <String, dynamic>{
      'nickname': defaultNickname,
      'coinBalance': 0,
      'freeMessagesUsed': 0,
      'subscriptionActive': false,
      'subscriptionPlan': '',
    };

    try {
      final deviceId = await getDeviceId();
      if (deviceId.isEmpty || uid.isEmpty) return result;

      final devRef = _db.ref('device_accounts/$deviceId');
      final snap = await devRef.get();

      if (snap.exists && snap.value is Map) {
        final saved = Map<String, dynamic>.from(snap.value as Map);
        final savedNick = (saved['nickname'] ?? '').toString().trim();
        final savedCoins = (saved['coinBalance'] as num?)?.toInt() ?? 0;
        final savedFreeMsgs = (saved['freeMessagesUsed'] as num?)?.toInt() ?? 0;
        final savedSub = saved['subscriptionActive'] == true;
        final savedPlan = (saved['subscriptionPlan'] ?? '').toString();

        result['nickname'] = savedNick.isNotEmpty ? savedNick : defaultNickname;
        result['coinBalance'] = savedCoins;
        result['freeMessagesUsed'] = savedFreeMsgs;
        result['subscriptionActive'] = savedSub;
        result['subscriptionPlan'] = savedPlan;

        await devRef.update({
          'uid': uid,
          'updatedAt': ServerValue.timestamp,
        });
      } else {
        await devRef.set({
          'uid': uid,
          'nickname': defaultNickname,
          'coinBalance': 0,
          'freeMessagesUsed': 0,
          'subscriptionActive': false,
          'subscriptionPlan': '',
          'primaryLanguage': primaryLanguage,
          'avatarIndex': avatarIndex,
          'createdAt': ServerValue.timestamp,
          'updatedAt': ServerValue.timestamp,
        });
      }
    } catch (e) {
      debugPrint('[DevicePersistence] restoreOrRegister error: $e');
    }

    return result;
  }

  /// Syncs wallet balance or subscription status to `device_accounts/$deviceId`.
  Future<void> syncDeviceAccount({
    String? uid,
    int? coinBalance,
    bool? subscriptionActive,
    String? subscriptionPlan,
    String? nickname,
  }) async {
    try {
      final deviceId = await getDeviceId();
      if (deviceId.isEmpty) return;
      final updates = <String, dynamic>{
        'updatedAt': ServerValue.timestamp,
      };
      if (uid != null && uid.isNotEmpty) updates['uid'] = uid;
      if (coinBalance != null) updates['coinBalance'] = coinBalance;
      if (subscriptionActive != null) updates['subscriptionActive'] = subscriptionActive;
      if (subscriptionPlan != null) updates['subscriptionPlan'] = subscriptionPlan;
      if (nickname != null && nickname.isNotEmpty) updates['nickname'] = nickname;

      await _db.ref('device_accounts/$deviceId').update(updates);
    } catch (e) {
      debugPrint('[DevicePersistence] syncDeviceAccount error: $e');
    }
  }

  /// Opens Google Play Subscriptions screen so user can cancel AutoPay anytime.
  Future<bool> openPlaySubscriptions() async {
    try {
      return await _channel.invokeMethod<bool>('openPlaySubscriptions') ?? false;
    } catch (_) {
      return false;
    }
  }
}
