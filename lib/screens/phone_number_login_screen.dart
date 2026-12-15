import 'dart:ui';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:smart_auth/smart_auth.dart';
import '../providers/app_state.dart';
import 'otp_verification_screen.dart';
import 'terms_condition_screen.dart';
import 'privacy_policy_screen.dart';

class PhoneNumberLoginScreen extends StatefulWidget {
  const PhoneNumberLoginScreen({super.key});

  @override
  State<PhoneNumberLoginScreen> createState() => _PhoneNumberLoginScreenState();
}

class _PhoneNumberLoginScreenState extends State<PhoneNumberLoginScreen> {
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _referralController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  final FocusNode _phoneFocusNode = FocusNode();

  bool _referralValid = false;
  bool _referralChecking = false;
  bool _isLoading = false;
  bool _isPhoneFocused = false;
  String? _referralError;
  bool _showReferralField = false;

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
    _phoneFocusNode.addListener(() {
      if (mounted) {
        setState(() => _isPhoneFocused = _phoneFocusNode.hasFocus);
      }
    });
    _requestPhoneHint();
  }

  Future<void> _requestPhoneHint() async {
    try {
      final res = await SmartAuth.instance.requestPhoneNumberHint();
      if (res.hasData && res.data != null) {
        String phone = res.data!.replaceAll(RegExp(r'[^\d+]'), '');
        if (phone.startsWith('+91')) {
          phone = phone.substring(3);
        } else if (phone.startsWith('91') && phone.length == 12) {
          phone = phone.substring(2);
        } else if (phone.startsWith('0') && phone.length == 11) {
          phone = phone.substring(1);
        }
        if (phone.length == 10 && mounted) {
          setState(() {
            _phoneController.text = phone;
          });
        }
      }
    } catch (e) {
      debugPrint('Phone hint error: $e');
    }
  }

  @override
  void dispose() {
    _phoneController.dispose();
    _referralController.dispose();
    _phoneFocusNode.dispose();
    super.dispose();
  }

  Future<void> _validateReferralCode(String code) async {
    if (code.trim().isEmpty) {
      setState(() {
        _referralValid = false;
        _referralError = null;
      });
      return;
    }
    setState(() {
      _referralChecking = true;
      _referralError = null;
    });
    try {
      final snap = await FirebaseFirestore.instance
          .collection('experts')
          .where('referralCode', isEqualTo: code.trim().toUpperCase())
          .limit(1)
          .get();
      if (snap.docs.isNotEmpty) {
        setState(() {
          _referralValid = true;
          _referralError = null;
        });
        if (mounted) {
          context
              .read<AppState>()
              .setEnteredReferralCode(code.trim().toUpperCase());
        }
      } else {
        setState(() {
          _referralValid = false;
          _referralError = 'Invalid referral code';
        });
      }
    } catch (_) {
      setState(() {
        _referralValid = false;
        _referralError = 'Could not verify code. Try again.';
      });
    } finally {
      if (mounted) {
        setState(() => _referralChecking = false);
      }
    }
  }

  void _onGetOtpPressed() async {
    if (_isLoading) return;
    if (_formKey.currentState!.validate()) {
      final phone = _phoneController.text.trim();
      final phoneNumber = '+91$phone';

      setState(() => _isLoading = true);

      try {
        await FirebaseAuth.instance.verifyPhoneNumber(
          phoneNumber: phoneNumber,
          verificationCompleted: (PhoneAuthCredential credential) async {
            try {
              if (mounted) {
                if (credential.smsCode != null &&
                    credential.smsCode!.isNotEmpty) {
                  context
                      .read<AppState>()
                      .setAutoRetrievedSmsCode(credential.smsCode);
                }
                context.read<AppState>().setAutoRetrievedCredential(credential);
                setState(() => _isLoading = false);
              }
            } catch (e) {
              debugPrint('Auto-retrieval credential error: $e');
              if (mounted) setState(() => _isLoading = false);
            }
          },
          verificationFailed: (FirebaseAuthException e) {
            if (mounted) {
              setState(() => _isLoading = false);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Verification failed: ${e.message}')),
              );
            }
          },
          codeSent: (String verificationId, int? resendToken) {
            if (mounted) {
              setState(() => _isLoading = false);
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => OtpVerificationScreen(
                    verificationId: verificationId,
                    mobileNumber: phone,
                  ),
                ),
              );
            }
          },
          codeAutoRetrievalTimeout: (String verificationId) {},
          timeout: const Duration(seconds: 60),
        );
      } catch (e) {
        if (mounted) {
          setState(() => _isLoading = false);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Error: $e')),
          );
        }
      }
    }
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
            Positioned(
              top: -60,
              left: -50,
              child: _buildGlowOrb(240, _neonPurple.withValues(alpha: 0.25)),
            ),
            Positioned(
              top: 140,
              right: -70,
              child: _buildGlowOrb(250, _neonPink.withValues(alpha: 0.20)),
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
                          horizontal: 20,
                          vertical: 12,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: IconButton(
                                    onPressed: () => Navigator.pop(context),
                                    style: IconButton.styleFrom(
                                      backgroundColor:
                                          Colors.white.withValues(alpha: 0.08),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(14),
                                        side: BorderSide(
                                          color: Colors.white
                                              .withValues(alpha: 0.16),
                                        ),
                                      ),
                                    ),
                                    icon: const Icon(
                                      Icons.arrow_back_ios_new_rounded,
                                      color: Colors.white,
                                      size: 18,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 16),
                                ShaderMask(
                                  shaderCallback: (bounds) =>
                                      const LinearGradient(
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
                                      fontSize: 44,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                      shadows: [
                                        Shadow(
                                          color: _neonPink.withValues(alpha: 0.65),
                                          blurRadius: 24,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  'Verify with your mobile number to continue',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.72),
                                    fontSize: 13.5,
                                  ),
                                ),
                              ],
                            ),

                            const SizedBox(height: 28),

                            // Phone Input Glass Card
                            ClipRRect(
                              borderRadius: BorderRadius.circular(28),
                              child: BackdropFilter(
                                filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                                child: Container(
                                  padding: const EdgeInsets.fromLTRB(
                                      20, 24, 20, 20),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(28),
                                    gradient: LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: [
                                        Colors.white.withValues(alpha: 0.11),
                                        const Color(0xFF1C1136)
                                            .withValues(alpha: 0.80),
                                      ],
                                    ),
                                    border: Border.all(
                                      color:
                                          Colors.white.withValues(alpha: 0.18),
                                      width: 1.2,
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color:
                                            _neonPurple.withValues(alpha: 0.22),
                                        blurRadius: 30,
                                        offset: const Offset(0, 10),
                                      ),
                                    ],
                                  ),
                                  child: Form(
                                    key: _formKey,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        const Text(
                                          'Enter your phone number',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 18,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        const SizedBox(height: 18),
                                        AnimatedContainer(
                                          duration:
                                              const Duration(milliseconds: 220),
                                          decoration: BoxDecoration(
                                            color: Colors.white
                                                .withValues(alpha: 0.07),
                                            borderRadius:
                                                BorderRadius.circular(16),
                                            border: Border.all(
                                              color: _isPhoneFocused
                                                  ? _neonPink.withValues(
                                                      alpha: 0.85)
                                                  : Colors.white
                                                      .withValues(alpha: 0.20),
                                              width: _isPhoneFocused ? 1.5 : 1.0,
                                            ),
                                            boxShadow: _isPhoneFocused
                                                ? [
                                                    BoxShadow(
                                                      color: _neonPink.withValues(
                                                          alpha: 0.25),
                                                      blurRadius: 16,
                                                    ),
                                                  ]
                                                : null,
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 14,
                                            vertical: 4,
                                          ),
                                          child: Row(
                                            children: [
                                              Row(
                                                children: [
                                                  ClipRRect(
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            3),
                                                    child: Image.network(
                                                      'https://flagcdn.com/w40/in.png',
                                                      width: 24,
                                                      height: 16,
                                                      fit: BoxFit.cover,
                                                      errorBuilder: (context,
                                                              error,
                                                              stackTrace) =>
                                                          const Text('🇮🇳',
                                                              style: TextStyle(
                                                                  fontSize:
                                                                      18)),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 8),
                                                  const Text(
                                                    '+91',
                                                    style: TextStyle(
                                                      fontSize: 16,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: Colors.white,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              const SizedBox(width: 12),
                                              Container(
                                                height: 22,
                                                width: 1,
                                                color: Colors.white
                                                    .withValues(alpha: 0.22),
                                              ),
                                              const SizedBox(width: 12),
                                              Expanded(
                                                child: TextFormField(
                                                  controller: _phoneController,
                                                  focusNode: _phoneFocusNode,
                                                  autofocus: true,
                                                  keyboardType:
                                                      TextInputType.phone,
                                                  maxLength: 10,
                                                  inputFormatters: [
                                                    FilteringTextInputFormatter
                                                        .digitsOnly,
                                                  ],
                                                  cursorColor: _neonPink,
                                                  style: const TextStyle(
                                                    fontSize: 16,
                                                    fontWeight: FontWeight.w600,
                                                    color: Colors.white,
                                                    letterSpacing: 0.8,
                                                  ),
                                                  decoration: InputDecoration(
                                                    counterText: '',
                                                    hintText: '10-digit number',
                                                    hintStyle: TextStyle(
                                                      color: Colors.white
                                                          .withValues(
                                                              alpha: 0.45),
                                                      fontWeight:
                                                          FontWeight.w400,
                                                      letterSpacing: 0,
                                                    ),
                                                    filled: false,
                                                    border: InputBorder.none,
                                                    enabledBorder:
                                                        InputBorder.none,
                                                    focusedBorder:
                                                        InputBorder.none,
                                                    errorStyle: const TextStyle(
                                                      color: Color(0xFFFDA4AF),
                                                      fontSize: 11.5,
                                                    ),
                                                    contentPadding:
                                                        const EdgeInsets
                                                            .symmetric(
                                                      vertical: 12,
                                                    ),
                                                  ),
                                                  validator: (value) {
                                                    if (value == null ||
                                                        value.isEmpty) {
                                                      return 'Please enter mobile number';
                                                    }
                                                    if (value.length < 10) {
                                                      return 'Please enter a valid 10-digit number';
                                                    }
                                                    return null;
                                                  },
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(height: 10),
                                        _buildReferralSection(),
                                        const SizedBox(height: 16),
                                        GestureDetector(
                                          onTap: _isLoading
                                              ? null
                                              : _onGetOtpPressed,
                                          child: Container(
                                            height: 54,
                                            decoration: BoxDecoration(
                                              borderRadius:
                                                  BorderRadius.circular(28),
                                              gradient: LinearGradient(
                                                colors: _isLoading
                                                    ? [
                                                        _neonPurple.withValues(
                                                            alpha: 0.5),
                                                        _neonPink.withValues(
                                                            alpha: 0.5),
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
                                                  color: _neonMagenta.withValues(
                                                      alpha: 0.48),
                                                  blurRadius: 22,
                                                  offset: const Offset(0, 6),
                                                ),
                                              ],
                                            ),
                                            child: Center(
                                              child: _isLoading
                                                  ? const SizedBox(
                                                      width: 22,
                                                      height: 22,
                                                      child:
                                                          CircularProgressIndicator(
                                                        color: Colors.white,
                                                        strokeWidth: 2.4,
                                                      ),
                                                    )
                                                  : const Text(
                                                      'Continue',
                                                      style: TextStyle(
                                                        color: Colors.white,
                                                        fontSize: 16.5,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        letterSpacing: 0.4,
                                                      ),
                                                    ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 14),
                                        RichText(
                                          textAlign: TextAlign.center,
                                          text: TextSpan(
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              color: Colors.white
                                                  .withValues(alpha: 0.62),
                                              height: 1.45,
                                            ),
                                            children: [
                                              const TextSpan(
                                                text:
                                                    'By Continuing, you agree to our ',
                                              ),
                                              TextSpan(
                                                text: 'Terms & Conditions',
                                                style: const TextStyle(
                                                  color: Color(0xFFF5D0FE),
                                                  fontWeight: FontWeight.w600,
                                                  decoration:
                                                      TextDecoration.underline,
                                                ),
                                                recognizer:
                                                    TapGestureRecognizer()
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
                                                  decoration:
                                                      TextDecoration.underline,
                                                ),
                                                recognizer:
                                                    TapGestureRecognizer()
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
                              ),
                            ),
                            const SizedBox(height: 12),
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

  Widget _buildReferralSection() {
    if (!_showReferralField) {
      return Align(
        alignment: Alignment.centerRight,
        child: GestureDetector(
          onTap: () => setState(() => _showReferralField = true),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
            child: Text(
              'Have a referral code?',
              style: TextStyle(
                color: const Color(0xFFF5D0FE).withValues(alpha: 0.85),
                fontWeight: FontWeight.w600,
                fontSize: 12.5,
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          decoration: BoxDecoration(
            color: _referralValid
                ? Colors.green.withValues(alpha: 0.16)
                : Colors.white.withValues(alpha: 0.07),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: _referralValid
                  ? Colors.greenAccent.withValues(alpha: 0.7)
                  : _referralError != null
                      ? const Color(0xFFFDA4AF)
                      : Colors.white.withValues(alpha: 0.20),
              width: 1.1,
            ),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              Icon(
                _referralValid
                    ? Icons.check_circle_rounded
                    : Icons.card_giftcard_rounded,
                color: _referralValid
                    ? Colors.greenAccent
                    : Colors.white.withValues(alpha: 0.65),
                size: 19,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextFormField(
                  controller: _referralController,
                  textCapitalization: TextCapitalization.characters,
                  cursorColor: _neonPink,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: _referralValid ? Colors.greenAccent : Colors.white,
                    letterSpacing: 1.8,
                  ),
                  decoration: InputDecoration(
                    hintText: 'Referral Code (Optional)',
                    hintStyle: TextStyle(
                      color: Colors.white.withValues(alpha: 0.45),
                      fontWeight: FontWeight.normal,
                      letterSpacing: 0,
                      fontSize: 13.5,
                    ),
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(vertical: 12),
                    errorText: _referralError,
                    errorStyle: const TextStyle(color: Color(0xFFFDA4AF)),
                  ),
                  onChanged: (v) {
                    if (v.trim().length >= 6) {
                      _validateReferralCode(v);
                    } else if (v.isEmpty) {
                      setState(() {
                        _referralValid = false;
                        _referralError = null;
                      });
                    }
                  },
                ),
              ),
              if (_referralChecking)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: _neonPink,
                  ),
                ),
              if (_referralValid)
                const Text(
                  'Applied!',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Colors.greenAccent,
                  ),
                ),
            ],
          ),
        ),
        if (_referralValid)
          const Padding(
            padding: EdgeInsets.only(top: 6, left: 4),
            child: Text(
              '🎉 Referral code applied successfully!',
              style: TextStyle(
                fontSize: 12,
                color: Colors.greenAccent,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
      ],
    );
  }
}
