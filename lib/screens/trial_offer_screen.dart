import 'dart:async';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_ringtone_player/flutter_ringtone_player.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:provider/provider.dart';
import '../providers/app_state.dart';
import '../services/device_persistence_service.dart';
import '../services/hybrid_chat_service.dart';
import '../services/local_chat_database.dart';
import '../services/user_database_service.dart';
import 'hybrid_chat_screen.dart';
import 'male_dashboard_screen.dart';

/// Dark Trial & AutoPay Offer Screen using Google Play Billing (Play-Policy compliant).
class TrialOfferScreen extends StatefulWidget {
  final bool navigateToDashboardOnClose;
  final Widget? nextScreen;

  const TrialOfferScreen({
    super.key,
    this.navigateToDashboardOnClose = true,
    this.nextScreen,
  });

  @override
  State<TrialOfferScreen> createState() => _TrialOfferScreenState();
}

class _TrialOfferScreenState extends State<TrialOfferScreen> {
  static const String _subscriptionProductId = 'sajnire_trial_quarterly';

  StreamSubscription<List<PurchaseDetails>>? _purchaseSub;
  StreamSubscription? _chatSub;
  final TextEditingController _msgController = TextEditingController();
  bool _isPurchasing = false;
  bool _isRestoring = false;
  String _expertUid = '21ebxgL71BX8eC5yqEVOSzIj7xm1';
  String _expertName = 'Sonia';
  String? _expertAvatarUrl;
  int _expertAvatarIndex = 1;
  String? _latestIncomingText;

  @override
  void initState() {
    super.initState();
    _loadDefaultExpert();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _playWelcomeVoice();
      _initLiveChatListener();
    });
    _purchaseSub = InAppPurchase.instance.purchaseStream.listen(
      _onPurchaseUpdated,
      onError: (e) {
        if (mounted) {
          setState(() => _isPurchasing = false);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Billing error: $e')),
          );
        }
      },
    );
  }

  Future<void> _playWelcomeVoice() async {
    try {
      await FlutterRingtonePlayer().play(
        fromAsset: 'assets/audio/trial_voice.mp3',
        looping: false,
        volume: 1.0,
      );
    } catch (e) {
      debugPrint('[TrialOffer] Error playing welcome voice: $e');
    }
  }

  @override
  void dispose() {
    FlutterRingtonePlayer().stop();
    _purchaseSub?.cancel();
    _chatSub?.cancel();
    _msgController.dispose();
    super.dispose();
  }

  void _initLiveChatListener() {
    if (!mounted) return;
    final myUid = context.read<AppState>().uid;
    if (myUid.isEmpty) return;
    HybridChatService.instance.initListeners(myUid);
    // Mark user LIVE in RTDB so SajniRe Desktop Controller sees them immediately
    try {
      final presenceRef = FirebaseDatabase.instanceFor(
        app: FirebaseDatabase.instance.app,
        databaseURL: 'https://zegochat-c44b0.asia-southeast1.firebasedatabase.app',
      ).ref('status/$myUid');
      presenceRef.update({
        'isOnline': true,
        'status': 'online',
        'lastChanged': ServerValue.timestamp,
      }).catchError((_) {});
      presenceRef.onDisconnect().update({
        'isOnline': false,
        'status': 'offline',
        'lastChanged': ServerValue.timestamp,
      }).catchError((_) {});
    } catch (_) {}
    _chatSub?.cancel();
    _chatSub = LocalChatDatabase.instance.updates.listen((_) {
      _loadLatestIncomingChat();
    });
    _loadLatestIncomingChat();
  }

  Future<void> _loadLatestIncomingChat() async {
    if (!mounted) return;
    final myUid = context.read<AppState>().uid;
    if (myUid.isEmpty) return;
    try {
      final recents = await LocalChatDatabase.instance.getRecentChats(myUid);
      if (recents.isEmpty || !mounted) return;
      final latest = recents.first;
      final otherUid = (latest['otherUserId'] as String?) ?? '';
      final lastMsg = (latest['lastMessage'] as String?)?.trim() ?? '';
      if (otherUid.isEmpty || lastMsg.isEmpty) return;

      final profile = await LocalChatDatabase.instance.getEnrichedProfile(
        otherUid,
        defaultRole: 'expert',
      );
      if (!mounted) return;
      setState(() {
        _expertUid = otherUid;
        _expertName = (profile['nickname'] as String?) ?? _expertName;
        _expertAvatarUrl = (profile['avatarUrl'] as String?) ?? _expertAvatarUrl;
        _expertAvatarIndex = (profile['avatarIndex'] as num?)?.toInt() ?? _expertAvatarIndex;
        _latestIncomingText = lastMsg;
      });
    } catch (_) {}
  }

  Future<void> _loadDefaultExpert() async {
    try {
      final snap = await UserDatabaseService.instance.expertsRef.limitToFirst(1).get();
      if (!snap.exists || snap.value == null || !mounted) return;
      final map = Map<String, dynamic>.from(snap.value as Map);
      if (map.isEmpty) return;
      final entry = map.entries.first;
      final data = Map<String, dynamic>.from(entry.value as Map);
      setState(() {
        _expertUid = (data['uid'] as String?) ?? entry.key;
        _expertName = (data['nickname'] as String?) ?? (data['name'] as String?) ?? 'Sonia';
        _expertAvatarUrl = (data['profileImageUrl'] as String?) ?? (data['avatarUrl'] as String?);
        _expertAvatarIndex = (data['avatarIndex'] as num?)?.toInt() ?? 1;
      });
    } catch (_) {}
  }

  void _openHybridChat([String? initialText]) {
    FlutterRingtonePlayer().stop();
    final myUid = context.read<AppState>().uid;
    final trimmed = (initialText ?? _msgController.text).trim();
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => HybridChatScreen(
          myUid: myUid,
          otherUid: _expertUid,
          otherUserName: _expertName,
          otherUserAvatarUrl: _expertAvatarUrl,
          otherUserAvatarIndex: _expertAvatarIndex,
          initialMessage: trimmed.isNotEmpty ? trimmed : null,
        ),
      ),
    );
  }

  Future<void> _onPurchaseUpdated(List<PurchaseDetails> purchases) async {
    for (final purchase in purchases) {
      if (purchase.productID != _subscriptionProductId) continue;

      if (purchase.status == PurchaseStatus.pending) {
        if (mounted) setState(() => _isPurchasing = true);
      } else if (purchase.status == PurchaseStatus.error) {
        if (mounted) {
          setState(() => _isPurchasing = false);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                purchase.error?.message ?? 'Payment cancelled or failed.',
              ),
            ),
          );
        }
      } else if (purchase.status == PurchaseStatus.purchased ||
          purchase.status == PurchaseStatus.restored) {
        if (purchase.pendingCompletePurchase) {
          await InAppPurchase.instance.completePurchase(purchase);
        }
        await _activateSubscription();
      }
    }
  }

  Future<void> _activateSubscription() async {
    if (!mounted) return;
    final appState = context.read<AppState>();
    final uid = appState.uid;

    if (uid.isNotEmpty) {
      await UserDatabaseService.instance.updateUser(uid, {
        'subscriptionActive': true,
        'subscriptionPlan': '₹1 Trial • ₹1442/week',
        'subscriptionUpdatedAt': DateTime.now().millisecondsSinceEpoch,
      });
    }
    appState.setSubscriptionActive(true);
    await DevicePersistenceService.instance.syncDeviceAccount(
      uid: uid,
      subscriptionActive: true,
      subscriptionPlan: '₹1 Trial • ₹1442/week',
    );

    if (!mounted) return;
    setState(() {
      _isPurchasing = false;
      _isRestoring = false;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Trial activated! AutoPay can be cancelled anytime in Google Play.'),
        backgroundColor: Color(0xFF16A34A),
      ),
    );
    _closeScreen();
  }

  Future<void> _startGooglePlayTrial() async {
    if (_isPurchasing) return;
    setState(() => _isPurchasing = true);

    try {
      final available = await InAppPurchase.instance.isAvailable();
      if (!available) {
        if (mounted) {
          setState(() => _isPurchasing = false);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Google Play Billing is not available on this device.'),
            ),
          );
        }
        return;
      }

      final response = await InAppPurchase.instance
          .queryProductDetails({_subscriptionProductId});

      if (response.productDetails.isEmpty) {
        if (mounted) {
          setState(() => _isPurchasing = false);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Subscription plan "$_subscriptionProductId" is not yet configured in Google Play Console.',
              ),
            ),
          );
        }
        return;
      }

      final product = response.productDetails.first;
      final param = PurchaseParam(productDetails: product);
      await InAppPurchase.instance.buyNonConsumable(purchaseParam: param);
    } catch (e) {
      if (mounted) {
        setState(() => _isPurchasing = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not start trial: $e')),
        );
      }
    }
  }

  Future<void> _restoreSubscription() async {
    if (_isRestoring) return;
    final appState = context.read<AppState>();
    setState(() => _isRestoring = true);
    try {
      await InAppPurchase.instance.restorePurchases();
      final uid = appState.uid;
      if (uid.isNotEmpty) {
        final userData = await UserDatabaseService.instance.getUser(uid);
        final hasSub = userData?['subscriptionActive'] == true;
        final coins = (userData?['coinBalance'] as num?)?.toInt() ?? 0;
        if (hasSub || coins > 0) {
          appState.setSubscriptionActive(hasSub);
          if (coins > 0) appState.setCoinBalance(coins);
          if (mounted) {
            setState(() => _isRestoring = false);
            _closeScreen();
          }
          return;
        }
      }
    } catch (_) {}
    if (mounted) {
      setState(() => _isRestoring = false);
    }
  }

  void _closeScreen() {
    FlutterRingtonePlayer().stop();
    if (!mounted) return;
    if (widget.navigateToDashboardOnClose) {
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(
          builder: (_) => widget.nextScreen ?? const MaleCallerDashboard(),
        ),
        (route) => false,
      );
    } else {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        systemNavigationBarColor: Color(0xFF0E0C12),
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: const Color(0xFF070609),
      body: SafeArea(
        child: Column(
          children: [
            // Top bar with Restore & Skip (Play-Policy compliant)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton(
                    onPressed: _isRestoring ? null : _restoreSubscription,
                    child: Text(
                      _isRestoring ? 'Restoring...' : 'Restore',
                      style: const TextStyle(color: Colors.white38, fontSize: 13),
                    ),
                  ),
                  if (!widget.navigateToDashboardOnClose)
                    IconButton(
                      onPressed: _closeScreen,
                      icon: const Icon(Icons.close_rounded, color: Colors.white70),
                      tooltip: 'Close',
                    ),
                ],
              ),
            ),

            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(
                  children: [
                    // Hero portrait emblem (blended seamlessly with radial fade)
                    Stack(
                      alignment: Alignment.center,
                      children: [
                        Container(
                          width: 232,
                          height: 232,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(
                              colors: [
                                const Color(0xFFE879F9).withValues(alpha: 0.42),
                                const Color(0xFF7C3AED).withValues(alpha: 0.14),
                                Colors.transparent,
                              ],
                            ),
                          ),
                        ),
                        ShaderMask(
                          shaderCallback: (rect) {
                            return const RadialGradient(
                              center: Alignment.center,
                              radius: 0.5,
                              colors: [
                                Colors.white,
                                Colors.white,
                                Colors.transparent,
                              ],
                              stops: [0.0, 0.85, 1.0],
                            ).createShader(rect);
                          },
                          blendMode: BlendMode.dstIn,
                          child: Image.asset(
                            'assets/avatars/trial_hero_girl.jpg',
                            width: 220,
                            height: 220,
                            fit: BoxFit.cover,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),

                    const Text(
                      'Start Your Trial',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 26,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: const [
                        Text(
                          'at ',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        Text(
                          '₹1',
                          style: TextStyle(
                            color: Color(0xFFFF4E78),
                            fontSize: 48,
                            fontWeight: FontWeight.w900,
                            height: 1.0,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Auto-pays ₹1442 every week, cancel anytime',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white38,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                    const SizedBox(height: 18),

                    Row(
                      children: [
                        Expanded(child: Divider(color: Colors.white.withValues(alpha: 0.12))),
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 12),
                          child: Text(
                            'Benefits',
                            style: TextStyle(
                              color: Colors.white38,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Expanded(child: Divider(color: Colors.white.withValues(alpha: 0.12))),
                      ],
                    ),
                    const SizedBox(height: 16),

                    _buildBenefitRow(
                      icon: Icons.chat_bubble_rounded,
                      iconColor: const Color(0xFFFF4E78),
                      title: 'Unlimited Chats',
                      subtitle: 'unlimited baatein bina interruption',
                    ),
                    const SizedBox(height: 14),
                    _buildBenefitRow(
                      icon: Icons.psychology_rounded,
                      iconColor: const Color(0xFFFF6B8B),
                      title: 'Long-Term Memory',
                      subtitle: 'aapki pasand sab yaad rahegi',
                    ),
                    const SizedBox(height: 14),
                    _buildBenefitRow(
                      icon: Icons.access_time_filled_rounded,
                      iconColor: const Color(0xFFFB567C),
                      title: 'Always Available',
                      subtitle: 'hamesha online tumhare liye',
                    ),
                    const SizedBox(height: 14),
                    _buildBenefitRow(
                      icon: Icons.favorite_rounded,
                      iconColor: const Color(0xFFFF4E78),
                      title: 'Deeper Connection',
                      subtitle: 'sacha aur pyara rishta',
                    ),
                    const SizedBox(height: 14),
                    _buildBenefitRow(
                      icon: Icons.videocam_rounded,
                      iconColor: const Color(0xFFFF6B8B),
                      title: 'HD Voice & Video Calls',
                      subtitle: 'crystal clear call bina rukawat',
                    ),
                    const SizedBox(height: 14),
                    _buildBenefitRow(
                      icon: Icons.lock_rounded,
                      iconColor: const Color(0xFFFB567C),
                      title: '100% Private & Safe',
                      subtitle: 'aapki baatein bilkul surakshit',
                    ),
                    const SizedBox(height: 14),
                    _buildBenefitRow(
                      icon: Icons.bolt_rounded,
                      iconColor: const Color(0xFFFF4E78),
                      title: 'Instant Matchmaking',
                      subtitle: 'apni pasand se turant connect',
                    ),
                    const SizedBox(height: 14),
                    _buildBenefitRow(
                      icon: Icons.verified_rounded,
                      iconColor: const Color(0xFFFF6B8B),
                      title: 'Verified Profiles',
                      subtitle: 'har profile 100% real aur verified',
                    ),
                    const SizedBox(height: 14),
                    _buildBenefitRow(
                      icon: Icons.block_rounded,
                      iconColor: const Color(0xFFFB567C),
                      title: 'No Ads Experience',
                      subtitle: 'bina kisi ads ke smooth baatein',
                    ),
                    const SizedBox(height: 14),
                    _buildBenefitRow(
                      icon: Icons.support_agent_rounded,
                      iconColor: const Color(0xFFFF4E78),
                      title: 'Priority Support',
                      subtitle: 'har waqt fast aur friendly help',
                    ),
                    const SizedBox(height: 16),
                  ],
                ),
              ),
            ),

            // Bottom Quick Send Message Box + Google Play Billing Bar
            Container(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
              decoration: BoxDecoration(
                color: const Color(0xFF0E0C12),
                border: Border(
                  top: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_latestIncomingText != null && _latestIncomingText!.isNotEmpty) ...[
                    GestureDetector(
                      onTap: () => _openHybridChat(),
                      child: Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1A1220),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: const Color(0xFFFF4E78).withValues(alpha: 0.45),
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: const BoxDecoration(
                                color: Color(0xFF34D399),
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: RichText(
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                text: TextSpan(
                                  children: [
                                    TextSpan(
                                      text: '$_expertName: ',
                                      style: const TextStyle(
                                        color: Color(0xFFFF6B9D),
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    TextSpan(
                                      text: _latestIncomingText,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            const Text(
                              'Reply →',
                              style: TextStyle(
                                color: Color(0xFFFF6B9D),
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                    decoration: BoxDecoration(
                      color: const Color(0xFF14111A),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: const Color(0xFFFF4E78).withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _msgController,
                            readOnly: true,
                            onTap: () => _openHybridChat(),
                            style: const TextStyle(color: Colors.white, fontSize: 14),
                            decoration: const InputDecoration(
                              hintText: 'Message karo...',
                              hintStyle: TextStyle(color: Colors.white38, fontSize: 13.5),
                              filled: false,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(vertical: 7),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        GestureDetector(
                          onTap: () => _openHybridChat(),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              gradient: const LinearGradient(
                                colors: [Color(0xFFFF6B9D), Color(0xFFFF7A6B)],
                              ),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'Send',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                SizedBox(width: 4),
                                Icon(Icons.send_rounded, color: Colors.white, size: 15),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: const Color(0xFF1A1722),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.08),
                                ),
                              ),
                              child: const Icon(
                                Icons.play_arrow_rounded,
                                color: Color(0xFF34D399),
                                size: 22,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'PAY VIA',
                                    style: TextStyle(
                                      color: Colors.white38,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: 0.8,
                                    ),
                                  ),
                                  const SizedBox(height: 1),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: const Text(
                                      'Google Play',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: GestureDetector(
                          onTap: _isPurchasing ? null : _startGooglePlayTrial,
                          child: Container(
                            height: 50,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(20),
                              gradient: const LinearGradient(
                                colors: [Color(0xFFFF6B9D), Color(0xFFFF7A6B)],
                              ),
                            ),
                            child: Center(
                              child: _isPurchasing
                                  ? const SizedBox(
                                      width: 22,
                                      height: 22,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.5,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Text(
                                      'Start Trial at ₹1',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 15.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  GestureDetector(
                    onTap: () => DevicePersistenceService.instance.openPlaySubscriptions(),
                    child: const Text(
                      'Manage or Cancel AutoPay anytime in Google Play',
                      style: TextStyle(
                        color: Colors.white38,
                        fontSize: 11.5,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }

  Widget _buildBenefitRow({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
  }) {
    return Row(
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: iconColor.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: iconColor.withValues(alpha: 0.25)),
          ),
          child: Icon(icon, color: iconColor, size: 22),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: const TextStyle(
                  color: Colors.white38,
                  fontSize: 12.5,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
