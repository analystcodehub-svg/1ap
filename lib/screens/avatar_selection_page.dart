import 'dart:io';
import 'dart:ui' as ui;
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import '../providers/app_state.dart';
import '../theme/app_theme.dart';

class AvatarSelectionPage extends StatefulWidget {
  final VoidCallback onNext;
  final String gender;

  const AvatarSelectionPage({
    super.key,
    required this.onNext,
    required this.gender,
  });

  @override
  State<AvatarSelectionPage> createState() => _AvatarSelectionPageState();
}

class _AvatarSelectionPageState extends State<AvatarSelectionPage> {
  int _selectedIndex = 1;
  File? _customImageFile;
  bool _isUploading = false;
  final ImagePicker _picker = ImagePicker();

  Future<void> _pickImage(ImageSource source) async {
    try {
      final XFile? picked = await _picker.pickImage(
        source: source,
        imageQuality: 70,
        maxWidth: 600,
        maxHeight: 600,
      );
      if (picked != null && mounted) {
        setState(() {
          _customImageFile = File(picked.path);
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not pick image: $e')),
        );
      }
    }
  }

  void _showPickerOptions() {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.photo_library_rounded, color: AppTheme.primaryBlue),
                title: const Text('Choose from Gallery'),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickImage(ImageSource.gallery);
                },
              ),
              ListTile(
                leading: const Icon(Icons.camera_alt_rounded, color: AppTheme.primaryBlue),
                title: const Text('Take a Photo'),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickImage(ImageSource.camera);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _handleNext() async {
    if (_isUploading) return;
    final appState = context.read<AppState>();

    if (_customImageFile != null) {
      setState(() => _isUploading = true);
      try {
        final uid = appState.uid.isNotEmpty
            ? appState.uid
            : 'anon_${DateTime.now().millisecondsSinceEpoch}';
        final folder = widget.gender == 'Female' ? 'expert_avatars' : 'user_avatars';
        final rawBytes = await _customImageFile!.readAsBytes();
        var uploadBytes = rawBytes;
        String ext = 'jpg';
        String contentType = 'image/jpeg';

        // Extra safeguard: downscale if file is still larger than 300 KB
        if (rawBytes.lengthInBytes > 300 * 1024) {
          final codec = await ui.instantiateImageCodec(rawBytes, targetWidth: 512);
          final frame = await codec.getNextFrame();
          final byteData = await frame.image.toByteData(format: ui.ImageByteFormat.png);
          frame.image.dispose();
          if (byteData != null) {
            uploadBytes = byteData.buffer.asUint8List();
            ext = 'png';
            contentType = 'image/png';
          }
        }

        final ref = FirebaseStorage.instance
            .ref()
            .child(folder)
            .child('${uid}_${DateTime.now().millisecondsSinceEpoch}.$ext');

        await ref.putData(
          uploadBytes,
          SettableMetadata(
            contentType: contentType,
            cacheControl: 'public, max-age=86400',
          ),
        );
        final downloadUrl = await ref.getDownloadURL();
        appState.setAvatarUrl(downloadUrl);
        appState.setAvatarIndex(_selectedIndex);
      } catch (e) {
        if (mounted) {
          setState(() => _isUploading = false);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Image upload failed: $e')),
          );
        }
        return;
      }
      if (mounted) {
        setState(() => _isUploading = false);
      }
    } else {
      appState.setAvatarUrl(null);
      appState.setAvatarIndex(_selectedIndex);
    }

    widget.onNext();
  }

  @override
  Widget build(BuildContext context) {
    final prefix = widget.gender == 'Female' ? 'female' : 'male';
    final bool hasCustom = _customImageFile != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Title
        const Text(
          'Choose your',
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w500,
            color: AppTheme.textGrey,
          ),
        ),
        const Text(
          'Avatar',
          style: TextStyle(
            fontSize: 32,
            fontWeight: FontWeight.bold,
            color: AppTheme.textBlack,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Select an avatar or upload your own photo.',
          style: TextStyle(
            fontSize: 14,
            color: AppTheme.textGrey,
          ),
        ),
        const SizedBox(height: 16),

        // Manual Photo Upload Bar
        GestureDetector(
          onTap: _showPickerOptions,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: hasCustom
                  ? AppTheme.primaryBlue.withValues(alpha: 0.08)
                  : AppTheme.inputBg,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: hasCustom ? AppTheme.primaryBlue : Colors.grey.shade300,
                width: hasCustom ? 2 : 1,
              ),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 26,
                  backgroundColor: AppTheme.primaryBlue.withValues(alpha: 0.12),
                  backgroundImage: hasCustom ? FileImage(_customImageFile!) : null,
                  child: hasCustom
                      ? null
                      : const Icon(
                          Icons.add_a_photo_rounded,
                          color: AppTheme.primaryBlue,
                          size: 24,
                        ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        hasCustom ? 'Custom Photo Selected' : 'Upload Your Photo',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.textBlack,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        hasCustom
                            ? 'Tap to change photo'
                            : 'Choose from Gallery or Camera',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppTheme.textGrey,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: AppTheme.textGrey,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),

        // Grid
        Expanded(
          child: GridView.builder(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 24,
              mainAxisSpacing: 24,
            ),
            itemCount: 6,
            itemBuilder: (context, index) {
              final avatarIndex = index + 1;
              final isSelected = !hasCustom && _selectedIndex == avatarIndex;
              final assetPath = 'assets/avatars/${prefix}_$avatarIndex.png';

              return GestureDetector(
                onTap: () {
                  setState(() {
                    _customImageFile = null;
                    _selectedIndex = avatarIndex;
                  });
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: isSelected ? AppTheme.primaryBlue : Colors.transparent,
                      width: 4,
                    ),
                    boxShadow: isSelected
                        ? [
                            BoxShadow(
                              color: AppTheme.primaryBlue.withValues(alpha: 0.3),
                              blurRadius: 15,
                              spreadRadius: 5,
                            )
                          ]
                        : null,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(4.0),
                    child: CircleAvatar(
                      backgroundImage: ResizeImage(AssetImage(assetPath), width: 200),
                      backgroundColor: AppTheme.inputBg,
                    ),
                  ),
                ),
              );
            },
          ),
        ),

        // Next button
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: ElevatedButton(
            onPressed: _isUploading ? null : _handleNext,
            child: _isUploading
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Text('Next'),
          ),
        ),
      ],
    );
  }
}
