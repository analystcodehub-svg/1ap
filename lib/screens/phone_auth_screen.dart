import 'dart:async';
import 'dart:ui';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../providers/app_state.dart';
import '../services/block_service.dart';
import '../services/general_feed_service.dart';
import '../services/user_database_service.dart';
import '../services/device_persistence_service.dart';
import 'auth_wrapper.dart';
import 'male_dashboard_screen.dart';
import 'trial_offer_screen.dart';
import 'phone_number_login_screen.dart';
import 'terms_condition_screen.dart';
import 'privacy_policy_screen.dart';

class PhoneAuthScreen extends StatefulWidget {
  const PhoneAuthScreen({super.key});

  @override
  State<PhoneAuthScreen> createState() => _PhoneAuthScreenState();
}

class _PhoneAuthScreenState extends State<PhoneAuthScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _glowController;
  bool _isQuickLoading = false;

  static const _bgTop = Color(0xFF0C0718);
  static const _bgMid = Color(0xFF1A0F33);
  static const _bgBottom = Color(0xFF0E081D);
  static const _neonPurple = Color(0xFF8B5CF6);
  static const _neonPink = Color(0xFFEC4899);
  static const _neonMagenta = Color(0xFFD946EF);
  static const _warmGold = Color(0xFFFDE68A);

  @override
  void initState() {
    super.initState();
    _glowController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _glowController.dispose();
    super.dispose();
  }

  Future<void> _onQuickLoginPressed() async {
    if (_isQuickLoading) return;
    setState(() => _isQuickLoading = true);

    final setupCompleter = Completer<void>();
    AuthWrapper.pendingSetup = setupCompleter.future;

    try {
      User? user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        try {
          final cred = await FirebaseAuth.instance.signInAnonymously();
          user = cred.user;
        } on FirebaseAuthException catch (e) {
          debugPrint('Quick Login signInAnonymously error: ${e.code} ${e.message}');
        }
      }

      if (!mounted) return;
      final appState = context.read<AppState>();
      final uid = user?.uid ?? '';
      final shortTag = uid.length >= 4 ? uid.substring(0, 4).toUpperCase() : 'USER';
      final nickname =
          appState.nickname.isNotEmpty ? appState.nickname : 'Dost $shortTag';

      appState.setMobileNumber('');
      appState.setSelectedGender('Male');
      appState.setNickname(nickname);

      bool hasActiveSubscription = false;

      if (uid.isNotEmpty) {
        final persisted = await DevicePersistenceService.instance.restoreOrRegisterQuickLogin(
          uid: uid,
          defaultNickname: nickname,
          primaryLanguage: appState.primaryLanguage,
          avatarIndex: appState.avatarIndex,
        );
        final restoredCoins = (persisted['coinBalance'] as num?)?.toInt() ?? 0;
        final restoredFreeMsgs = (persisted['freeMessagesUsed'] as num?)?.toInt() ?? 0;
        final restoredName = (persisted['nickname'] ?? '').toString().trim();
        hasActiveSubscription = persisted['subscriptionActive'] == true;

        if (mounted) {
          if (restoredName.isNotEmpty) appState.setNickname(restoredName);
          if (restoredCoins > 0) appState.setCoinBalance(restoredCoins);
          if (restoredFreeMsgs > 0) appState.setFreeMessagesUsed(restoredFreeMsgs);
        }

        // Persist male caller profile & presence in background so navigation is instant
        () async {
          try {
            final existingUser = await UserDatabaseService.instance.getUser(uid);
            if (existingUser == null) {
              await UserDatabaseService.instance.setUser(uid, {
                'uid': uid,
                'mobileNumber': '',
                'nickname': restoredName.isNotEmpty ? restoredName : nickname,
                'gender': 'male',
                'primaryLanguage': appState.primaryLanguage,
                'avatarIndex': appState.avatarIndex,
                'coinBalance': restoredCoins > 0 ? restoredCoins : appState.coinBalance,
                'freeMessagesUsed': restoredFreeMsgs,
                'subscriptionActive': hasActiveSubscription,
                'isQuickLogin': true,
              });
              GeneralFeedService.instance.registerMaleIfEligible(
                uid: uid,
                nickname: restoredName.isNotEmpty ? restoredName : nickname,
                avatarIndex: appState.avatarIndex,
                language: appState.primaryLanguage,
              );
            } else {
              final existingName = (existingUser['nickname'] ?? '').toString();
              final existingCoins = (existingUser['coinBalance'] as num?)?.toInt() ?? 0;
              if (existingName.isNotEmpty && mounted) {
                appState.setNickname(existingName);
              }
              if (existingCoins > restoredCoins && mounted) {
                appState.setCoinBalance(existingCoins);
                DevicePersistenceService.instance.syncDeviceAccount(
                  uid: uid,
                  coinBalance: existingCoins,
                );
              }
            }
            BlockService.instance.syncBlockedUsers(uid);
          } catch (e) {
            debugPrint('Quick Login background profile setup error: $e');
          } finally {
            if (!setupCompleter.isCompleted) setupCompleter.complete();
            AuthWrapper.pendingSetup = null;
          }
        }();
      } else {
        if (!setupCompleter.isCompleted) setupCompleter.complete();
        AuthWrapper.pendingSetup = null;
      }

      appState.setSubscriptionActive(hasActiveSubscription);
      if (mounted) {
        final canSkipTrial = hasActiveSubscription || appState.coinBalance > 0;
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(
            builder: (context) => canSkipTrial
                ? const MaleCallerDashboard()
                : const TrialOfferScreen(navigateToDashboardOnClose: true),
          ),
          (route) => false,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isQuickLoading = false);
      }
    }
  }

  void _openPhoneLoginPage() {
    if (_isQuickLoading) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => const PhoneNumberLoginScreen(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: _bgBottom,
        systemNavigationBarIconBrightness: Brightness.light,
        systemNavigationBarDividerColor: Colors.transparent,
      ),
      child: Scaffold(
        backgroundColor: _bgBottom,
        resizeToAvoidBottomInset: true,
        body: Stack(
          children: [
            // Deep violet-night gradient background
            Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [_bgTop, _bgMid, _bgBottom],
                  stops: [0.0, 0.48, 1.0],
                ),
              ),
            ),

            // Ambient animated neon glow orbs
            AnimatedBuilder(
              animation: _glowController,
              builder: (context, _) {
                final pulse = _glowController.value;
                return Stack(
                  children: [
                    Positioned(
                      top: -70 + (pulse * 12),
                      left: -60,
                      child: _buildGlowOrb(
                        240,
                        _neonPurple.withValues(alpha: 0.24 + pulse * 0.08),
                      ),
                    ),
                    Positioned(
                      top: 120 - (pulse * 10),
                      right: -70,
                      child: _buildGlowOrb(
                        260,
                        _neonPink.withValues(alpha: 0.20 + pulse * 0.08),
                      ),
                    ),
                    Positioned(
                      bottom: -80,
                      left: 40,
                      right: 40,
                      child: _buildGlowOrb(
                        260,
                        _neonMagenta.withValues(alpha: 0.14 + pulse * 0.06),
                      ),
                    ),
                  ],
                );
              },
            ),

            SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: constraints.maxHeight,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20.0,
                          vertical: 12.0,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Top Brand + Besties Showcase
                            Column(
                              children: [
                                const SizedBox(height: 6),
                                _buildBrandLogo(),
                                const SizedBox(height: 10),
                                _buildTopBadge('✨ Your Besties ✨'),
                                const SizedBox(height: 12),
                                _buildShowcaseHero(),
                              ],
                            ),

                            const SizedBox(height: 18),

                            // Bottom Glassmorphic Phone Auth Card
                            _buildGlassAuthCard(),
                            const SizedBox(height: 8),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGlowOrb(double size, Color color) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [color, color.withValues(alpha: 0.0)],
          ),
        ),
      ),
    );
  }

  Widget _buildBrandLogo() {
    return ShaderMask(
      shaderCallback: (bounds) => const LinearGradient(
        colors: [
          Color(0xFFF5D0FE),
          Color(0xFFF472B6),
          _warmGold,
        ],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ).createShader(bounds),
      child: Text(
        'SajniRe',
        textAlign: TextAlign.center,
        style: GoogleFonts.yellowtail(
          fontSize: 48,
          fontWeight: FontWeight.w700,
          color: Colors.white,
          height: 1.05,
          shadows: [
            Shadow(
              color: _neonPink.withValues(alpha: 0.65),
              blurRadius: 24,
            ),
            Shadow(
              color: _neonPurple.withValues(alpha: 0.55),
              blurRadius: 40,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBadge(String label) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 350),
      child: Container(
        key: ValueKey(label),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 7),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(30),
          border: Border.all(
            color: _warmGold.withValues(alpha: 0.40),
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: _neonPurple.withValues(alpha: 0.30),
              blurRadius: 18,
              spreadRadius: 1,
            ),
          ],
        ),
        child: Text(
          label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.3,
          ),
        ),
      ),
    );
  }

  Widget _buildShowcaseHero() {
    return SizedBox(
      height: 278,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          // Ambient central bloom behind hero artwork
          AnimatedBuilder(
            animation: _glowController,
            builder: (context, _) {
              return Container(
                width: 260,
                height: 210,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: _neonMagenta.withValues(
                        alpha: 0.25 + _glowController.value * 0.12,
                      ),
                      blurRadius: 72,
                      spreadRadius: 20,
                    ),
                  ],
                ),
              );
            },
          ),

          // Crisp 3-besties hero artwork with soft vignette edges
          Positioned(
            top: 0,
            left: -8,
            right: -8,
            bottom: 14,
            child: ShaderMask(
              shaderCallback: (rect) => const RadialGradient(
                center: Alignment.center,
                radius: 0.90,
                colors: [
                  Colors.white,
                  Colors.white,
                  Colors.transparent,
                ],
                stops: [0.0, 0.72, 1.0],
              ).createShader(rect),
              blendMode: BlendMode.dstIn,
              child: Image.asset(
                'assets/besties_hero.png',
                fit: BoxFit.contain,
              ),
            ),
          ),

          // Floating glass pill overlapping bottom edge of hero cards
          Positioned(
            bottom: 4,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1F1338).withValues(alpha: 0.80),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.28),
                      width: 1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: _neonPink.withValues(alpha: 0.35),
                        blurRadius: 18,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: const Text(
                    'Hey, meet your besties! 💕',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGlassAuthCard() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.white.withValues(alpha: 0.11),
                const Color(0xFF1C1136).withValues(alpha: 0.78),
              ],
            ),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.18),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: _neonPurple.withValues(alpha: 0.22),
                blurRadius: 30,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Start Talking Instantly',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.2,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Jump right in with one tap or sign in via OTP',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.65),
                  fontSize: 12.5,
                ),
              ),
              const SizedBox(height: 20),

              // Primary Glowing Gradient Quick Login Button
              GestureDetector(
                onTap: _isQuickLoading ? null : _onQuickLoginPressed,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  height: 54,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(28),
                    gradient: LinearGradient(
                      colors: _isQuickLoading
                          ? [
                              _neonPurple.withValues(alpha: 0.5),
                              _neonPink.withValues(alpha: 0.5),
                            ]
                          : const [
                              Color(0xFF7C3AED),
                              Color(0xFFA855F7),
                              Color(0xFFEC4899),
                            ],
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: _neonMagenta.withValues(alpha: 0.48),
                        blurRadius: 22,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Center(
                    child: _isQuickLoading
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2.4,
                            ),
                          )
                        : const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.bolt_rounded,
                                color: _warmGold,
                                size: 22,
                              ),
                              SizedBox(width: 6),
                              Text(
                                'Quick Login',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.4,
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
              ),

              const SizedBox(height: 14),

              // Secondary text-only link to open Phone Number Login Page
              Center(
                child: GestureDetector(
                  onTap: _openPhoneLoginPage,
                  behavior: HitTestBehavior.opaque,
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: Text(
                      'Login with Phone Number',
                      style: TextStyle(
                        color: Color(0xFFF5D0FE),
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        decoration: TextDecoration.underline,
                        decorationColor: Color(0xFFF5D0FE),
                        letterSpacing: 0.2,
                      ),
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 16),

              // Footer Terms & Privacy
              RichText(
                textAlign: TextAlign.center,
                text: TextSpan(
                  style: TextStyle(
                    fontSize: 11.5,
                    color: Colors.white.withValues(alpha: 0.62),
                    height: 1.45,
                  ),
                  children: [
                    const TextSpan(text: 'By Continuing, you agree to our '),
                    TextSpan(
                      text: 'Terms & Conditions',
                      style: const TextStyle(
                        color: Color(0xFFF5D0FE),
                        fontWeight: FontWeight.w600,
                        decoration: TextDecoration.underline,
                      ),
                      recognizer: TapGestureRecognizer()
                        ..onTap = () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) =>
                                  const TermsConditionScreen(),
                            ),
                          );
                        },
                    ),
                    const TextSpan(text: ' and '),
                    TextSpan(
                      text: 'Privacy Policy',
                      style: const TextStyle(
                        color: Color(0xFFF5D0FE),
                        fontWeight: FontWeight.w600,
                        decoration: TextDecoration.underline,
                      ),
                      recognizer: TapGestureRecognizer()
                        ..onTap = () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) =>
                                  const PrivacyPolicyScreen(),
                            ),
                          );
                        },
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
}
