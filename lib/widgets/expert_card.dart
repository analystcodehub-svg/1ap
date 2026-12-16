import 'package:flutter/material.dart';

class ExpertCard extends StatelessWidget {
  final String expertId;
  final String nickname;
  final String language;
  final VoidCallback onCallTap;
  final VoidCallback onChatTap;
  final VoidCallback? onVideoCallTap;
  final bool isOnline;
  final bool showAudioButton;
  final bool showVideoButton;
  final int age;
  final String? avatarUrl;
  final int avatarIndex;

  const ExpertCard({
    super.key,
    required this.expertId,
    required this.nickname,
    required this.language,
    required this.onCallTap,
    required this.onChatTap,
    this.onVideoCallTap,
    this.isOnline = true,
    this.showAudioButton = true,
    this.showVideoButton = false,
    this.age = 22,
    this.avatarUrl,
    this.avatarIndex = 1,
  });


  String get displayRating {
    if (expertId.isEmpty) return "4.5";
    int hash = expertId.hashCode.abs();
    double rating = (40 + (hash % 11)) / 10;
    return rating.toStringAsFixed(1);
  }

  Widget _buildLargePhoto(BuildContext context) {
    final int safeIndex =
        (avatarIndex >= 1 && avatarIndex <= 6) ? avatarIndex : 1;
    final String fallbackAsset = 'assets/avatars/female_$safeIndex.png';
    final bool hasNetwork = avatarUrl != null && avatarUrl!.trim().isNotEmpty;

    return GestureDetector(
      onTap: onChatTap,
      child: Stack(
      children: [
        Container(
          width: 132,
          height: 156,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            color: Colors.grey.shade200,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.08),
                blurRadius: 8,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: hasNetwork
                ? Image.network(
                    avatarUrl!.trim(),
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
        if (isOnline)
          Positioned(
            right: 5,
            bottom: 5,
            child: Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                color: const Color(0xFF22C55E),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
              ),
            ),
          ),
      ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: Colors.grey.withValues(alpha: 0.2)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(10.0),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            _buildLargePhoto(context),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          nickname,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.amber.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.star_rounded, size: 14, color: Colors.amber),
                            const SizedBox(width: 2),
                            Text(
                              displayRating,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: Colors.black87,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      InkWell(
                        onTap: onChatTap,
                        borderRadius: BorderRadius.circular(20),
                        child: Container(
                          padding: const EdgeInsets.all(7),
                          decoration: BoxDecoration(
                            color: Colors.blue.withValues(alpha: 0.1),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.chat_bubble_rounded,
                            size: 16,
                            color: Colors.blue,
                          ),
                        ),
                      ),
                      if (showAudioButton) ...[
                        const SizedBox(width: 6),
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: onCallTap,
                            icon: const Icon(Icons.call_rounded, size: 15),
                            label: const FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                'Call',
                                maxLines: 1,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF16A34A),
                              foregroundColor: Colors.white,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(20),
                              ),
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                              minimumSize: const Size(0, 36),
                            ),
                          ),
                        ),
                      ],
                      if (showVideoButton) ...[
                        const SizedBox(width: 6),
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: onVideoCallTap ??
                                () {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Video call coming soon!'),
                                      duration: Duration(seconds: 2),
                                    ),
                                  );
                                },
                            icon: const Icon(Icons.videocam_rounded, size: 15),
                            label: const FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                'Video',
                                maxLines: 1,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF7C3AED),
                              foregroundColor: Colors.white,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(20),
                              ),
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                              minimumSize: const Size(0, 36),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
