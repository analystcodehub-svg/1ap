import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import '../providers/app_state.dart';
import 'user_database_service.dart';

class PurchaseRestoreService {
  static final PurchaseRestoreService instance =
      PurchaseRestoreService._internal();
  PurchaseRestoreService._internal();

  bool _isRestoring = false;
  bool get isRestoring => _isRestoring;

  /// Known consumable recharge packages (productId -> {amount, totalCoins}).
  static const Map<String, ({double amount, int totalCoins})> _rechargePacks = {
    'sajnire_recharge_20': (amount: 20.0, totalCoins: 200),
    'sajnire_recharge_50': (amount: 50.0, totalCoins: 530),
    'sajnire_recharge_100': (amount: 100.0, totalCoins: 1150),
    'sajnire_recharge_140': (amount: 140.0, totalCoins: 1680),
    'sajnire_recharge_200': (amount: 200.0, totalCoins: 2500),
    'sajnire_recharge_300': (amount: 300.0, totalCoins: 4050),
    'sajnire_recharge_500': (amount: 500.0, totalCoins: 6750),
    'sajnire_recharge_900': (amount: 900.0, totalCoins: 12150),
    'sajnire_recharge_1900': (amount: 1900.0, totalCoins: 26600),
  };

  /// Silently restores Google Play purchases & subscriptions for the current
  /// user (including Quick Login / anonymous users after reinstall).
  /// Returns the number of newly restored items/subscriptions.
  Future<int> restorePurchases({AppState? appState}) async {
    if (_isRestoring) return 0;
    final uid = appState?.uid.isNotEmpty == true
        ? appState!.uid
        : (FirebaseAuth.instance.currentUser?.uid ?? '');
    if (uid.isEmpty) return 0;

    _isRestoring = true;
    StreamSubscription<List<PurchaseDetails>>? sub;
    int restoredCount = 0;

    try {
      final available = await InAppPurchase.instance.isAvailable();
      if (!available) return 0;

      final settleTimer = Completer<void>();
      Timer? idleTimer;

      void bumpIdleTimer() {
        idleTimer?.cancel();
        idleTimer = Timer(const Duration(seconds: 2), () {
          if (!settleTimer.isCompleted) settleTimer.complete();
        });
      }

      sub = InAppPurchase.instance.purchaseStream.listen(
        (purchases) async {
          bumpIdleTimer();
          for (final purchase in purchases) {
            if (purchase.status == PurchaseStatus.restored ||
                purchase.status == PurchaseStatus.purchased) {
              final didRestore = await _processRestoredPurchase(
                uid: uid,
                purchase: purchase,
                appState: appState,
              );
              if (didRestore) restoredCount++;
            }
            if (purchase.pendingCompletePurchase) {
              try {
                await InAppPurchase.instance.completePurchase(purchase);
              } catch (e) {
                debugPrint('[RESTORE] completePurchase error: $e');
              }
            }
          }
        },
        onError: (e) {
          debugPrint('[RESTORE] purchaseStream error: $e');
          if (!settleTimer.isCompleted) settleTimer.complete();
        },
      );

      bumpIdleTimer();
      await InAppPurchase.instance.restorePurchases();

      // Wait up to 4 seconds for Google Play Billing stream callbacks to settle.
      await Future.any([
        settleTimer.future,
        Future.delayed(const Duration(seconds: 4)),
      ]);
      idleTimer?.cancel();
      return restoredCount;
    } catch (e) {
      debugPrint('[RESTORE] restorePurchases error: $e');
      return restoredCount;
    } finally {
      await sub?.cancel();
      _isRestoring = false;
    }
  }

  Future<bool> _processRestoredPurchase({
    required String uid,
    required PurchaseDetails purchase,
    AppState? appState,
  }) async {
    final productId = purchase.productID;
    final txnId = purchase.purchaseID ?? '';
    final pack = _rechargePacks[productId];

    if (pack != null) {
      // Idempotency check: never credit the same Google Play transaction twice.
      if (txnId.isEmpty) return false;
      final docRef =
          FirebaseFirestore.instance.collection('recharge_history').doc(txnId);
      final existing = await docRef.get();
      if (existing.exists) return false;

      await UserDatabaseService.instance.addUserCoins(uid, pack.totalCoins);
      final updated = await UserDatabaseService.instance.getUser(uid);
      if (updated != null && updated['coinBalance'] != null) {
        appState?.setCoinBalance((updated['coinBalance'] as num).toInt());
      }

      await docRef.set({
        'buyer_name': uid,
        'userId': uid,
        'productId': productId,
        'amount': pack.amount,
        'coinsCredited': pack.totalCoins,
        'gateway': 'Google Play (Restored)',
        'status': 'success',
        'timestamp': FieldValue.serverTimestamp(),
        'txnId': txnId,
      });
      return true;
    }

    // Subscription or non-consumable entitlement restoration (works across
    // reinstalls even for anonymous / Quick Login accounts via Google Play).
    final safePurchaseId =
        txnId.isNotEmpty ? txnId : 'sub_${productId}_restored';

    await UserDatabaseService.instance.updateUser(uid, {
      'activeSubscriptionProductId': productId,
      'hasActiveSubscription': true,
    });

    await UserDatabaseService.instance.usersRef
        .child(uid)
        .child('subscriptions')
        .child(productId)
        .set({
      'productId': productId,
      'purchaseId': safePurchaseId,
      'status': 'active',
      'restoredAt': DateTime.now().millisecondsSinceEpoch,
    });

    await FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('subscriptions')
        .doc(productId)
        .set({
      'productId': productId,
      'purchaseId': safePurchaseId,
      'status': 'active',
      'purchaseToken': purchase.verificationData.serverVerificationData,
      'restoredAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    return true;
  }
}
