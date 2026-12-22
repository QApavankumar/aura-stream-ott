import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../services/mux_direct_uploader.dart';
import '../../../services/supabase_admin_service.dart';

/// Admin Portal Video Upload Field powered by Mux Direct Upload (auto HLS `.m3u8`).
/// Bypasses Supabase's 50 MB file cap and uploads video directly from browser
/// to Mux with live progress tracking & automatic transcoding status polling.
/// Keeps the manual URL field intact for external `.m3u8` / `.mp4` streams.
class MuxVideoUploadField extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  final String hintText;
  final String targetType; // 'movie' or 'episode'
  final String? targetId;
  final String? initialAssetId;
  final String? initialPlaybackId;
  final String? initialUploadId;
  final String? initialStatus;
  final void Function({
    String? assetId,
    String? playbackId,
    String? uploadId,
    String? status,
  })? onMuxMetadataChanged;

  const MuxVideoUploadField({
    super.key,
    required this.controller,
    required this.label,
    required this.hintText,
    required this.targetType,
    this.targetId,
    this.initialAssetId,
    this.initialPlaybackId,
    this.initialUploadId,
    this.initialStatus,
    this.onMuxMetadataChanged,
  });

  @override
  State<MuxVideoUploadField> createState() => _MuxVideoUploadFieldState();
}

class _MuxVideoUploadFieldState extends State<MuxVideoUploadField> {
  final SupabaseAdminService _admin = SupabaseAdminService();
  Timer? _pollTimer;
  MuxUploadCancelToken? _cancelToken;

  bool _isUploading = false;
  bool _isPolling = false;
  bool _isDeleting = false;
  double _uploadProgress = 0.0;
  String? _statusMessage;
  bool _hasError = false;

  String? _assetId;
  String? _playbackId;
  String? _uploadId;
  String? _muxStatus;

  @override
  void initState() {
    super.initState();
    _assetId = widget.initialAssetId;
    _playbackId = widget.initialPlaybackId;
    _uploadId = widget.initialUploadId;
    _muxStatus = widget.initialStatus;
    if ((_muxStatus == 'preparing' || _muxStatus == 'uploading') &&
        (_uploadId ?? '').isNotEmpty) {
      _startPolling(_uploadId!);
    }
  }

  @override
  void dispose() {
    _cancelToken?.cancel();
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _pickAndUploadToMux() async {
    setState(() {
      _hasError = false;
      _statusMessage = null;
      _uploadProgress = 0;
    });

    try {
      final PickedMuxVideo? file = await pickVideoFileForMux();
      if (file == null) return;

      final cancelToken = MuxUploadCancelToken();
      _cancelToken = cancelToken;

      setState(() {
        _isUploading = true;
        _statusMessage =
            'Preparing resumable upload for ${file.name} (${formatMuxBytes(file.sizeBytes)})...';
      });

      final uploadData = await _admin.createMuxDirectUpload(
        targetType: widget.targetType,
        targetId: widget.targetId,
      );

      if (cancelToken.isCancelled) {
        throw const MuxUploadCancelledException();
      }

      final uploadId = (uploadData['uploadId'] ?? '').toString();
      final uploadUrl = (uploadData['uploadUrl'] ?? '').toString();
      if (uploadId.isEmpty || uploadUrl.isEmpty) {
        throw Exception('Mux did not return a valid direct upload URL.');
      }

      _uploadId = uploadId;
      _muxStatus = 'uploading';
      widget.onMuxMetadataChanged?.call(
        uploadId: uploadId,
        assetId: _assetId,
        playbackId: _playbackId,
        status: 'uploading',
      );

      if (mounted) {
        setState(() {
          _statusMessage =
              'Uploading ${file.name} — 0 B / ${formatMuxBytes(file.sizeBytes)} (0%)';
        });
      }

      await uploadPickedVideoToMuxUrl(
        uploadUrl: uploadUrl,
        file: file,
        cancelToken: cancelToken,
        onProgress: (p, uploaded, total) {
          if (mounted) {
            setState(() {
              _uploadProgress = p;
              _statusMessage =
                  'Uploading ${file.name} — ${formatMuxBytes(uploaded)} / ${formatMuxBytes(total)} (${(p * 100).round()}%)';
            });
          }
        },
      );

      _cancelToken = null;
      if (!mounted) return;
      setState(() {
        _isUploading = false;
        _muxStatus = 'preparing';
        _statusMessage = 'Upload complete! Transcoding adaptive HLS on Mux...';
      });
      _startPolling(uploadId);
    } on MuxUploadCancelledException {
      _cancelToken = null;
      if (!mounted) return;
      setState(() {
        _isUploading = false;
        _hasError = false;
        _muxStatus = _assetId != null ? 'ready' : null;
        _statusMessage = 'Upload cancelled.';
      });
    } catch (e) {
      _cancelToken = null;
      if (!mounted) return;
      setState(() {
        _isUploading = false;
        _hasError = true;
        _muxStatus = 'errored';
        _statusMessage = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  void _startPolling(String uploadId) {
    _pollTimer?.cancel();
    setState(() => _isPolling = true);
    var attempts = 0;

    Future<void> check() async {
      attempts += 1;
      try {
        final data = await _admin.fetchMuxUploadStatus(
          uploadId: uploadId,
          targetType: widget.targetType,
          targetId: widget.targetId,
        );
        if (!mounted) return;

        final status = (data['status'] ?? 'preparing').toString();
        final assetId = data['assetId']?.toString();
        final playbackId = data['playbackId']?.toString();
        final playbackUrl = data['playbackUrl']?.toString();

        _assetId = assetId ?? _assetId;
        _playbackId = playbackId ?? _playbackId;
        _muxStatus = status;

        widget.onMuxMetadataChanged?.call(
          uploadId: uploadId,
          assetId: _assetId,
          playbackId: _playbackId,
          status: status,
        );

        if (status == 'ready' && playbackUrl != null && playbackUrl.isNotEmpty) {
          _pollTimer?.cancel();
          widget.controller.text = playbackUrl;
          setState(() {
            _isPolling = false;
            _hasError = false;
            _statusMessage = 'Ready! Adaptive HLS (.m3u8) linked automatically.';
          });
        } else if (status == 'errored') {
          _pollTimer?.cancel();
          setState(() {
            _isPolling = false;
            _hasError = true;
            _statusMessage = 'Mux failed to process this video. Please try another file.';
          });
        } else if (attempts >= 240) {
          _pollTimer?.cancel();
          setState(() {
            _isPolling = false;
            _statusMessage =
                'Still transcoding on Mux. Save now — click Check Status or reopen Edit later to auto-fill the URL.';
          });
        }
      } catch (_) {
        if (attempts >= 240 && mounted) {
          _pollTimer?.cancel();
          setState(() {
            _isPolling = false;
            _statusMessage =
                'Could not reach status endpoint. Save now — click Check Status or reopen Edit to retry.';
          });
        }
      }
    }

    check();
    _pollTimer = Timer.periodic(const Duration(seconds: 5), (_) => check());
  }

  Future<void> _deleteCurrentAsset() async {
    final assetId = _assetId;
    if (assetId == null || assetId.isEmpty) return;
    setState(() => _isDeleting = true);
    try {
      await _admin.deleteMuxAsset(assetId);
      if (!mounted) return;
      _assetId = null;
      _playbackId = null;
      _uploadId = null;
      _muxStatus = 'ready';
      widget.controller.clear();
      widget.onMuxMetadataChanged?.call(
        assetId: null,
        playbackId: null,
        uploadId: null,
        status: 'ready',
      );
      setState(() {
        _isDeleting = false;
        _hasError = false;
        _statusMessage = 'Video asset removed from Mux (quota freed).';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isDeleting = false;
        _hasError = true;
        _statusMessage = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isMuxUrl = widget.controller.text.contains('stream.mux.com');
    final hasAsset = (_assetId ?? '').isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                widget.label,
                style: AppTypography.bodySmall.copyWith(
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (isMuxUrl || _muxStatus == 'preparing' || _muxStatus == 'uploading')
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: (_muxStatus == 'errored'
                          ? AppColors.error
                          : _muxStatus == 'preparing' || _muxStatus == 'uploading'
                              ? const Color(0xFFF59E0B)
                              : const Color(0xFF34D399))
                      .withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  _muxStatus == 'preparing'
                      ? 'TRANSCODING HLS'
                      : _muxStatus == 'uploading'
                          ? 'UPLOADING'
                          : _muxStatus == 'errored'
                              ? 'ERROR'
                              : 'MUX • ADAPTIVE HLS',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 390,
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
            SizedBox(
              height: 44,
              child: OutlinedButton.icon(
                onPressed: (_isUploading || _isPolling) ? null : _pickAndUploadToMux,
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFFDE68A),
                  backgroundColor: const Color(0xFFF59E0B).withValues(alpha: 0.12),
                  side: BorderSide(
                    color: const Color(0xFFF59E0B).withValues(alpha: 0.6),
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                icon: (_isUploading || _isPolling)
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Color(0xFFFDE68A),
                        ),
                      )
                    : const Icon(Icons.cloud_upload_rounded, size: 18),
                label: Text(
                  _isUploading
                      ? '${(_uploadProgress * 100).round()}%'
                      : _isPolling
                          ? 'Processing...'
                          : 'Upload to Mux',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5,
                  ),
                ),
              ),
            ),
            if (_isUploading)
              SizedBox(
                height: 44,
                child: OutlinedButton.icon(
                  onPressed: () => _cancelToken?.cancel(),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.error,
                    side: BorderSide(
                      color: AppColors.error.withValues(alpha: 0.6),
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  icon: const Icon(Icons.close_rounded, size: 17),
                  label: const Text(
                    'Cancel',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              ),
            if (!_isUploading &&
                !_isPolling &&
                (_uploadId ?? '').isNotEmpty &&
                (_muxStatus == 'preparing' || _muxStatus == 'uploading'))
              SizedBox(
                height: 44,
                child: OutlinedButton.icon(
                  onPressed: () => _startPolling(_uploadId!),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.noirWhite,
                    side: const BorderSide(color: AppColors.glassBorderBright),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  icon: const Icon(Icons.refresh_rounded, size: 17),
                  label: const Text(
                    'Check Status',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              ),
            if (hasAsset && !_isUploading)
              IconButton(
                tooltip: 'Delete video from Mux (free quota)',
                onPressed: _isDeleting ? null : _deleteCurrentAsset,
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  color: AppColors.error,
                  size: 20,
                ),
              ),
          ],
        ),
        if (_isUploading) ...[
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: _uploadProgress > 0 ? _uploadProgress : null,
              minHeight: 5,
              backgroundColor: AppColors.cardSurface,
              valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFFF59E0B)),
            ),
          ),
        ],
        if (_statusMessage != null) ...[
          const SizedBox(height: 5),
          Text(
            _statusMessage!,
            style: AppTypography.bodySmall.copyWith(
              color: _hasError
                  ? AppColors.error
                  : _muxStatus == 'ready'
                      ? AppColors.success
                      : const Color(0xFFFDE68A),
              fontSize: 11.5,
            ),
          ),
        ],
      ],
    );
  }
}
