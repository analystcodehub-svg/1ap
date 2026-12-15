import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/app_state.dart';
import 'hybrid_chat_screen.dart';

/// Full-screen interactive image preview page with quick-reply chips and a message bar.
class ExpertPhotoPreviewScreen extends StatefulWidget {
  final String expertId;
  final String nickname;
  final bool isOnline;
  final String? avatarUrl;
  final int avatarIndex;

  const ExpertPhotoPreviewScreen({
    super.key,
    required this.expertId,
    required this.nickname,
    this.isOnline = true,
    this.avatarUrl,
    this.avatarIndex = 1,
  });

  @override
  State<ExpertPhotoPreviewScreen> createState() => _ExpertPhotoPreviewScreenState();
}

class _ExpertPhotoPreviewScreenState extends State<ExpertPhotoPreviewScreen> {
  final TextEditingController _messageController = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  bool _hasText = false;

  static const List<String> _quickReplies = [
    'Hi 👋',
    'Looking gorgeous ✨',
    'Free to talk?',
    '❤️',
    '😍',
  ];

  @override
  void initState() {
    super.initState();
    _messageController.addListener(() {
      final nonEmpty = _messageController.text.trim().isNotEmpty;
      if (nonEmpty != _hasText) {
        setState(() => _hasText = nonEmpty);
      }
    });
  }

  @override
  void dispose() {
    _messageController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _sendMessageAndOpenChat([String? overrideText]) {
    final text = (overrideText ?? _messageController.text).trim();
    if (text.isEmpty) return;

    final myUid = context.read<AppState>().uid;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => HybridChatScreen(
          myUid: myUid,
          otherUid: widget.expertId,
          otherUserName: widget.nickname,
          otherUserAvatarUrl: widget.avatarUrl,
          otherUserAvatarIndex: widget.avatarIndex,
          initialMessage: text,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final int safeIndex =
        (widget.avatarIndex >= 1 && widget.avatarIndex <= 6) ? widget.avatarIndex : 1;
    final String fallbackAsset = 'assets/avatars/female_$safeIndex.png';
    final bool hasNetwork = widget.avatarUrl != null && widget.avatarUrl!.trim().isNotEmpty;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Full-screen zoomable image with subtle brightness/glow boost
          InteractiveViewer(
            minScale: 1.0,
            maxScale: 4.0,
            child: ColorFiltered(
              colorFilter: const ColorFilter.matrix(<double>[
                1.08, 0, 0, 0, 12,
                0, 1.08, 0, 0, 12,
                0, 0, 1.08, 0, 12,
                0, 0, 0, 1, 0,
              ]),
              child: SizedBox.expand(
                child: hasNetwork
                    ? Image.network(
                        widget.avatarUrl!.trim(),
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stackTrace) => Image.asset(
                          fallbackAsset,
                          fit: BoxFit.cover,
                        ),
                      )
                    : Image.asset(
                        fallbackAsset,
                        fit: BoxFit.cover,
                      ),
              ),
            ),
          ),

          // Top gradient for legible header
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 96,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.45),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Bottom gradient for legible quick replies & message input
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            height: 165,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.65),
                      Colors.black.withValues(alpha: 0.25),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Top bar (Back + Expert Name + Online badge)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(
                  children: [
                    Material(
                      color: Colors.black.withValues(alpha: 0.45),
                      shape: const CircleBorder(),
                      child: IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            widget.nickname,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 19,
                              fontWeight: FontWeight.bold,
                              shadows: [
                                Shadow(color: Colors.black54, blurRadius: 6),
                              ],
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (widget.isOnline)
                            Row(
                              children: [
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: const BoxDecoration(
                                    color: Color(0xFF22C55E),
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 5),
                                const Text(
                                  'Online now',
                                  style: TextStyle(
                                    color: Colors.white70,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Bottom interactive quick-replies + message bar
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Quick-reply icebreaker chips
                    SizedBox(
                      height: 36,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: _quickReplies.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (context, index) {
                          final chipText = _quickReplies[index];
                          return GestureDetector(
                            onTap: () => _sendMessageAndOpenChat(chipText),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.35),
                                ),
                              ),
                              child: Text(
                                chipText,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 10),
                    // Message input bar
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _messageController,
                            focusNode: _focusNode,
                            style: const TextStyle(color: Colors.white, fontSize: 15),
                            textInputAction: TextInputAction.send,
                            onSubmitted: (_) => _sendMessageAndOpenChat(),
                            decoration: InputDecoration(
                              hintText: 'Message ${widget.nickname}...',
                              hintStyle: const TextStyle(color: Colors.white70),
                              filled: true,
                              fillColor: Colors.white.withValues(alpha: 0.16),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 13,
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(26),
                                borderSide: BorderSide(
                                  color: Colors.white.withValues(alpha: 0.35),
                                ),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(26),
                                borderSide: const BorderSide(
                                  color: Color(0xFF60A5FA),
                                  width: 1.5,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        GestureDetector(
                          onTap: _sendMessageAndOpenChat,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            width: 46,
                            height: 46,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(
                                colors: _hasText
                                    ? const [Color(0xFF3B82F6), Color(0xFF7C3AED)]
                                    : [
                                        Colors.white.withValues(alpha: 0.25),
                                        Colors.white.withValues(alpha: 0.25),
                                      ],
                              ),
                            ),
                            child: const Icon(
                              Icons.send_rounded,
                              color: Colors.white,
                              size: 20,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
