import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../services/supabase_admin_service.dart';

/// Shared Noir helper field for entering a media URL (e.g. Mux `.m3u8` or image URL)
/// OR directly picking a file and uploading it to the Supabase Storage `media` bucket.
class MediaUploadField extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  final String hintText;
  final String bucketFolder;
  final bool isVideo;

  const MediaUploadField({
    super.key,
    required this.controller,
    required this.label,
    required this.hintText,
    required this.bucketFolder,
    this.isVideo = false,
  });

  @override
  State<MediaUploadField> createState() => _MediaUploadFieldState();
}

class _MediaUploadFieldState extends State<MediaUploadField> {
  final SupabaseAdminService _admin = SupabaseAdminService();
  bool _isUploading = false;
  String? _uploadStatus;

  Future<void> _pickAndUpload() async {
    setState(() {
      _isUploading = true;
      _uploadStatus = null;
    });

    try {
      final allowedExt = widget.isVideo
          ? ['mp4', 'mov', 'webm', 'm4v']
          : ['jpg', 'jpeg', 'png', 'webp'];

      final PlatformFile? file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: allowedExt,
      );

      if (file == null) {
        if (mounted) {
          setState(() => _isUploading = false);
        }
        return;
      }

      final bytes = await file.readAsBytes();
      final ext = file.name.split('.').last.toLowerCase();
      final contentType = _mimeForExtension(ext, isVideo: widget.isVideo);

      final publicUrl = await _admin.uploadToMediaBucket(
        folder: widget.bucketFolder,
        fileName: file.name,
        bytes: bytes,
        contentType: contentType,
      );

      widget.controller.text = publicUrl;
      if (mounted) {
        setState(() {
          _isUploading = false;
          _uploadStatus = 'Uploaded to media/${widget.bucketFolder}';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isUploading = false;
          _uploadStatus = 'Upload failed: $e';
        });
      }
    }
  }

  static String _mimeForExtension(String ext, {required bool isVideo}) {
    if (isVideo) {
      switch (ext) {
        case 'webm':
          return 'video/webm';
        case 'mov':
          return 'video/quicktime';
        default:
          return 'video/mp4';
      }
    }
    switch (ext) {
      case 'png':
        return 'image/png';
      case 'webp':
        return 'image/webp';
      default:
        return 'image/jpeg';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.label,
          style: AppTypography.bodySmall.copyWith(
            color: AppColors.textSecondary,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: widget.controller,
                style: AppTypography.bodyMedium.copyWith(
                  color: AppColors.textPrimary,
                ),
                decoration: InputDecoration(
                  hintText: widget.hintText,
                  hintStyle: AppTypography.bodySmall.copyWith(
                    color: AppColors.textMuted,
                  ),
                  filled: true,
                  fillColor: AppColors.background,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 12,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: AppColors.glassBorder),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: AppColors.glassBorder),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(
                      color: AppColors.noirWhite,
                      width: 1.5,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              height: 44,
              child: OutlinedButton.icon(
                onPressed: _isUploading ? null : _pickAndUpload,
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.noirWhite,
                  backgroundColor: AppColors.cardSurface,
                  side: const BorderSide(color: AppColors.glassBorderBright),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                icon: _isUploading
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.noirWhite,
                        ),
                      )
                    : Icon(
                        widget.isVideo
                            ? Icons.video_file_rounded
                            : Icons.cloud_upload_rounded,
                        size: 18,
                      ),
                label: Text(
                  _isUploading ? 'Uploading...' : 'Upload',
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.noirWhite,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ),
        if (_uploadStatus != null) ...[
          const SizedBox(height: 4),
          Text(
            _uploadStatus!,
            style: AppTypography.bodySmall.copyWith(
              color: _uploadStatus!.startsWith('Upload failed')
                  ? AppColors.error
                  : AppColors.success,
              fontSize: 11,
            ),
          ),
        ],
      ],
    );
  }
}
