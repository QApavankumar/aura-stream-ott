import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../services/supabase_admin_service.dart';
import '../../../widgets/common/cinema_image.dart';

/// Supabase Storage (`media` bucket) Explorer & Direct Uploader tab.
class MediaStorageTab extends StatefulWidget {
  const MediaStorageTab({super.key});

  @override
  State<MediaStorageTab> createState() => _MediaStorageTabState();
}

class _MediaStorageTabState extends State<MediaStorageTab> {
  static const List<String> _folders = [
    'banners',
    'posters',
    'videos',
    'episodes',
    'channels',
  ];

  final SupabaseAdminService _admin = SupabaseAdminService();
  String _selectedFolder = 'banners';
  bool _isLoading = true;
  bool _isUploading = false;
  List<FileObject> _files = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadFolder();
  }

  Future<void> _loadFolder() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final files = await _admin.listMediaBucketFiles(_selectedFolder);
      if (mounted) {
        setState(() {
          _files = files;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _uploadNewFile() async {
    setState(() => _isUploading = true);
    try {
      final isVideoFolder = _selectedFolder == 'videos';
      final PlatformFile? file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: isVideoFolder
            ? ['mp4', 'mov', 'webm', 'm4v']
            : ['jpg', 'jpeg', 'png', 'webp', 'mp4'],
      );

      if (file == null) {
        if (mounted) setState(() => _isUploading = false);
        return;
      }

      final bytes = await file.readAsBytes();
      final ext = file.name.split('.').last.toLowerCase();
      final mime = _mimeFromExt(ext);
      await _admin.uploadToMediaBucket(
        folder: _selectedFolder,
        fileName: file.name,
        bytes: bytes,
        contentType: mime,
      );

      if (mounted) {
        setState(() => _isUploading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Uploaded ${file.name} to media/$_selectedFolder'),
            backgroundColor: AppColors.success,
          ),
        );
        await _loadFolder();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isUploading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Upload error: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }

  static String _mimeFromExt(String ext) {
    switch (ext) {
      case 'mp4':
      case 'm4v':
        return 'video/mp4';
      case 'webm':
        return 'video/webm';
      case 'mov':
        return 'video/quicktime';
      case 'png':
        return 'image/png';
      case 'webp':
        return 'image/webp';
      default:
        return 'image/jpeg';
    }
  }

  Future<void> _replaceFile(FileObject existingFile) async {
    setState(() => _isUploading = true);
    try {
      final isVideoFolder = _selectedFolder == 'videos';
      final PlatformFile? picked = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: isVideoFolder
            ? ['mp4', 'mov', 'webm', 'm4v']
            : ['jpg', 'jpeg', 'png', 'webp', 'mp4'],
      );
      if (picked == null) {
        if (mounted) setState(() => _isUploading = false);
        return;
      }
      final bytes = await picked.readAsBytes();
      final ext = existingFile.name.split('.').last.toLowerCase();
      await _admin.replaceMediaBucketFile(
        folder: _selectedFolder,
        existingFileName: existingFile.name,
        bytes: bytes,
        contentType: _mimeFromExt(ext),
      );
      if (mounted) {
        setState(() => _isUploading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Replaced $_selectedFolder/${existingFile.name}'),
            backgroundColor: AppColors.success,
          ),
        );
        await _loadFolder();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isUploading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Replace failed: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }

  Future<void> _deleteFile(FileObject file) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceDark,
        title: Text('Delete File?', style: AppTypography.titleLarge),
        content: Text(
          'Permanently delete "$_selectedFolder/${file.name}" from Supabase Storage?',
          style: AppTypography.bodyMedium,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    try {
      await _admin.deleteMediaBucketFile(_selectedFolder, file.name);
      await _loadFolder();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Delete failed: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Storage: media Bucket', style: AppTypography.h2),
                    const SizedBox(height: 4),
                    Text(
                      'Upload posters, hero banners, episode thumbnails, channel logos & MP4 videos directly to Supabase Storage',
                      style: AppTypography.bodyMedium.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.noirWhite,
                  foregroundColor: AppColors.background,
                ),
                onPressed: _isUploading ? null : _uploadNewFile,
                icon: _isUploading
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.background,
                        ),
                      )
                    : const Icon(Icons.cloud_upload_rounded, size: 18),
                label: Text(_isUploading
                    ? 'Uploading...'
                    : 'Upload to $_selectedFolder'),
              ),
            ],
          ),
          const SizedBox(height: 18),

          // Folder switcher pills
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: _folders.map((folder) {
              final selected = folder == _selectedFolder;
              return ChoiceChip(
                label: Text('media/$folder'),
                selected: selected,
                selectedColor: AppColors.noirWhite,
                backgroundColor: AppColors.cardSurface,
                labelStyle: AppTypography.bodySmall.copyWith(
                  color: selected ? AppColors.background : AppColors.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
                onSelected: (_) {
                  setState(() => _selectedFolder = folder);
                  _loadFolder();
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 20),

          Expanded(
            child: _isLoading
                ? const Center(
                    child: CircularProgressIndicator(color: AppColors.noirWhite),
                  )
                : _error != null
                    ? Center(
                        child: Text(_error!,
                            style: const TextStyle(color: AppColors.error)),
                      )
                    : _files.isEmpty
                        ? Center(
                            child: Text(
                              'No files in media/$_selectedFolder yet.',
                              style: AppTypography.bodyMedium.copyWith(
                                color: AppColors.textMuted,
                              ),
                            ),
                          )
                        : ListView.separated(
                            itemCount: _files.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 10),
                            itemBuilder: (context, index) {
                              final f = _files[index];
                              final url = _admin.getMediaPublicUrl(
                                  _selectedFolder, f.name);
                              final isImage = _selectedFolder != 'videos' &&
                                  !f.name.toLowerCase().endsWith('.mp4');
                              final sizeBytes = (f.metadata?['size'] ?? 0) as num;
                              final sizeLabel = sizeBytes > 1024 * 1024
                                  ? '${(sizeBytes / (1024 * 1024)).toStringAsFixed(2)} MB'
                                  : '${(sizeBytes / 1024).toStringAsFixed(1)} KB';

                              return Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: AppColors.surfaceDark,
                                  borderRadius: BorderRadius.circular(10),
                                  border:
                                      Border.all(color: AppColors.glassBorder),
                                ),
                                child: Row(
                                  children: [
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(6),
                                      child: SizedBox(
                                        width: 64,
                                        height: 44,
                                        child: isImage
                                            ? CinemaImage(
                                                imageUrl: url,
                                                fit: BoxFit.cover,
                                              )
                                            : Container(
                                                color: AppColors.cardSurface,
                                                child: const Icon(
                                                  Icons.video_file_rounded,
                                                  color: AppColors.noirWhite,
                                                ),
                                              ),
                                      ),
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            f.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: AppTypography.titleMedium,
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '$sizeLabel • $url',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: AppTypography.bodySmall
                                                .copyWith(
                                              color: AppColors.textMuted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'Copy Public URL',
                                      icon: const Icon(Icons.copy_rounded,
                                          size: 18),
                                      onPressed: () {
                                        Clipboard.setData(
                                            ClipboardData(text: url));
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                          const SnackBar(
                                            content: Text('Public URL copied'),
                                          ),
                                        );
                                      },
                                    ),
                                    IconButton(
                                      tooltip: 'Replace File (Keep URL)',
                                      icon: const Icon(
                                          Icons.swap_horiz_rounded,
                                          size: 20),
                                      onPressed: _isUploading
                                          ? null
                                          : () => _replaceFile(f),
                                    ),
                                    IconButton(
                                      tooltip: 'Delete File',
                                      icon: const Icon(
                                        Icons.delete_outline_rounded,
                                        color: AppColors.error,
                                        size: 20,
                                      ),
                                      onPressed: () => _deleteFile(f),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
          ),
        ],
      ),
    );
  }
}
