import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_ringtone_player/flutter_ringtone_player.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:provider/provider.dart';
import '../providers/app_state.dart';
import '../services/device_persistence_service.dart';
import '../services/user_database_service.dart';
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
  bool _isPurchasing = false;
  bool _isRestoring = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _playWelcomeVoice();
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
    super.dispose();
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
        'subscriptionPlan': '₹1 Trial • ₹899/quarter',
        'subscriptionUpdatedAt': DateTime.now().millisecondsSinceEpoch,
      });
    }
    await DevicePersistenceService.instance.syncDeviceAccount(
      uid: uid,
      subscriptionActive: true,
      subscriptionPlan: '₹1 Trial • ₹899/quarter',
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
    setState(() => _isRestoring = true);
    try {
      await InAppPurchase.instance.restorePurchases();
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
                  IconButton(
                    onPressed: _closeScreen,
                    icon: const Icon(Icons.close_rounded, color: Colors.white70),
                    tooltip: 'Skip',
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
                      'Auto-pays ₹999 every week, cancel anytime',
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
                  ],
                ),
              ),
            ),

            // Bottom Google Play Billing Bar + Cancel Link
            Container(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              decoration: BoxDecoration(
                color: const Color(0xFF0E0C12),
                border: Border(
                  top: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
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
                            height: 52,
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
