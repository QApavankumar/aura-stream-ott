import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../services/supabase_admin_service.dart';
import '../../../widgets/common/cinema_image.dart';
import 'media_upload_field.dart';
import 'mux_video_upload_field.dart';

/// Series, Seasons & Episodes Manager tab.
class SeasonsEpisodesTab extends StatefulWidget {
  const SeasonsEpisodesTab({super.key});

  @override
  State<SeasonsEpisodesTab> createState() => _SeasonsEpisodesTabState();
}

class _SeasonsEpisodesTabState extends State<SeasonsEpisodesTab> {
  final SupabaseAdminService _admin = SupabaseAdminService();
  bool _isLoadingMovies = true;
  bool _isLoadingSeasons = false;
  List<Map<String, dynamic>> _movies = [];
  String? _selectedMovieId;
  List<Map<String, dynamic>> _seasons = [];

  @override
  void initState() {
    super.initState();
    _loadMovies();
  }

  Future<void> _loadMovies() async {
    setState(() => _isLoadingMovies = true);
    try {
      final list = await _admin.fetchAllMovies();
      if (mounted) {
        setState(() {
          _movies = list;
          _isLoadingMovies = false;
          if (_selectedMovieId == null && list.isNotEmpty) {
            _selectedMovieId = list.first['id'].toString();
          }
        });
        if (_selectedMovieId != null) {
          await _loadSeasons();
        }
      }
    } catch (_) {
      if (mounted) setState(() => _isLoadingMovies = false);
    }
  }

  Future<void> _loadSeasons() async {
    if (_selectedMovieId == null) return;
    setState(() => _isLoadingSeasons = true);
    try {
      final data = await _admin.fetchSeasonsWithEpisodes(_selectedMovieId!);
      if (mounted) {
        setState(() {
          _seasons = data;
          _isLoadingSeasons = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoadingSeasons = false);
    }
  }

  Future<void> _addSeasonDialog() async {
    if (_selectedMovieId == null) return;
    final numCtrl =
        TextEditingController(text: '${_seasons.length + 1}');
    final titleCtrl =
        TextEditingController(text: 'Season ${_seasons.length + 1}');

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceDark,
        title: Text('Add Season', style: AppTypography.titleLarge),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: numCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Season Number'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: titleCtrl,
              decoration: const InputDecoration(labelText: 'Season Title'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.noirWhite,
              foregroundColor: AppColors.background,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Create Season'),
          ),
        ],
      ),
    );

    if (saved == true) {
      await _admin.createSeason(
        movieId: _selectedMovieId!,
        seasonNumber: int.tryParse(numCtrl.text.trim()) ?? (_seasons.length + 1),
        seasonTitle: titleCtrl.text.trim(),
      );
      await _loadSeasons();
    }
  }

  Future<void> _openEpisodeEditor(
    String seasonId, {
    Map<String, dynamic>? existing,
    int nextNumber = 1,
  }) async {
    final epNumCtrl = TextEditingController(
      text: (existing?['episode_number'] ?? nextNumber).toString(),
    );
    final titleCtrl =
        TextEditingController(text: existing?['title']?.toString() ?? '');
    final durationCtrl = TextEditingController(
        text: existing?['duration']?.toString() ?? '45m');
    final synopsisCtrl =
        TextEditingController(text: existing?['synopsis']?.toString() ?? '');
    final thumbCtrl = TextEditingController(
        text: existing?['thumbnail_url']?.toString() ?? '');
    final videoCtrl =
        TextEditingController(text: existing?['video_url']?.toString() ?? '');
    bool saving = false;
    String? muxAssetId = existing?['mux_asset_id']?.toString();
    String? muxPlaybackId = existing?['mux_playback_id']?.toString();
    String? muxUploadId = existing?['mux_upload_id']?.toString();
    String? muxStatus = existing?['mux_status']?.toString();

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: AppColors.surfaceDark,
          title: Text(
            existing == null ? 'Add Episode' : 'Edit Episode',
            style: AppTypography.titleLarge,
          ),
          content: SizedBox(
            width: 580,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      SizedBox(
                        width: 110,
                        child: TextField(
                          controller: epNumCtrl,
                          keyboardType: TextInputType.number,
                          decoration:
                              const InputDecoration(labelText: 'Ep #'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: titleCtrl,
                          decoration:
                              const InputDecoration(labelText: 'Episode Title'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      SizedBox(
                        width: 110,
                        child: TextField(
                          controller: durationCtrl,
                          decoration:
                              const InputDecoration(labelText: 'Duration'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: synopsisCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(labelText: 'Synopsis'),
                  ),
                  const SizedBox(height: 14),
                  MediaUploadField(
                    controller: thumbCtrl,
                    label: 'Episode Thumbnail',
                    hintText: 'https://... or upload to media/episodes',
                    bucketFolder: 'episodes',
                  ),
                  const SizedBox(height: 12),
                  MuxVideoUploadField(
                    controller: videoCtrl,
                    label: 'Episode Video (Mux Auto HLS / .m3u8 / .mp4)',
                    hintText: 'https://stream.mux.com/...m3u8 or paste URL',
                    targetType: 'episode',
                    targetId: existing?['id']?.toString(),
                    initialAssetId: muxAssetId,
                    initialPlaybackId: muxPlaybackId,
                    initialUploadId: muxUploadId,
                    initialStatus: muxStatus,
                    onMuxMetadataChanged: ({
                      assetId,
                      playbackId,
                      uploadId,
                      status,
                    }) {
                      muxAssetId = assetId;
                      muxPlaybackId = playbackId;
                      muxUploadId = uploadId;
                      muxStatus = status;
                    },
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.noirWhite,
                foregroundColor: AppColors.background,
              ),
              onPressed: saving
                  ? null
                  : () async {
                      if (titleCtrl.text.trim().isEmpty) return;
                      setDialogState(() => saving = true);
                      final payload = <String, dynamic>{
                        'season_id': seasonId,
                        'episode_number':
                            int.tryParse(epNumCtrl.text.trim()) ?? nextNumber,
                        'title': titleCtrl.text.trim(),
                        'duration': durationCtrl.text.trim(),
                        'synopsis': synopsisCtrl.text.trim(),
                        'thumbnail_url': thumbCtrl.text.trim(),
                        'video_url': videoCtrl.text.trim(),
                        'mux_asset_id': muxAssetId,
                        'mux_playback_id': muxPlaybackId,
                        'mux_upload_id': muxUploadId,
                        'mux_status': muxStatus ?? 'ready',
                      };
                      if (existing?['id'] != null) {
                        payload['id'] = existing!['id'];
                      }
                      await _admin.upsertEpisode(payload);
                      if (ctx.mounted) Navigator.pop(ctx);
                      await _loadSeasons();
                    },
              child: Text(saving ? 'Saving...' : 'Save Episode'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 14,
            runSpacing: 12,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Series, Seasons & Episodes', style: AppTypography.h2),
                  const SizedBox(height: 4),
                  Text(
                    'Attach seasons & episode streams to any title in Supabase',
                    style: AppTypography.bodyMedium
                        .copyWith(color: AppColors.textSecondary),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!_isLoadingMovies && _movies.isNotEmpty)
                    SizedBox(
                      width: 280,
                      child: DropdownButtonFormField<String>(
                        initialValue: _selectedMovieId,
                        dropdownColor: AppColors.cardSurface,
                        decoration: InputDecoration(
                          labelText: 'Select Title / Series',
                          filled: true,
                          fillColor: AppColors.surfaceDark,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        items: _movies.map((m) {
                          return DropdownMenuItem<String>(
                            value: m['id'].toString(),
                            child: Text(
                              (m['title'] ?? m['id']).toString(),
                              overflow: TextOverflow.ellipsis,
                            ),
                          );
                        }).toList(),
                        onChanged: (val) {
                          if (val == null) return;
                          setState(() => _selectedMovieId = val);
                          _loadSeasons();
                        },
                      ),
                    ),
                  const SizedBox(width: 12),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.noirWhite,
                      foregroundColor: AppColors.background,
                    ),
                    onPressed: _selectedMovieId == null ? null : _addSeasonDialog,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Add Season'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 20),

          Expanded(
            child: _isLoadingMovies || _isLoadingSeasons
                ? const Center(
                    child: CircularProgressIndicator(color: AppColors.noirWhite),
                  )
                : _seasons.isEmpty
                    ? Center(
                        child: Text(
                          'No seasons created for this title yet. Click "Add Season" to begin.',
                          style: AppTypography.bodyMedium
                              .copyWith(color: AppColors.textMuted),
                        ),
                      )
                    : ListView.separated(
                        itemCount: _seasons.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 16),
                        itemBuilder: (context, idx) {
                          final season = _seasons[idx];
                          final eps = (season['episodes'] as List?) ?? [];
                          return Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceDark,
                              borderRadius: BorderRadius.circular(12),
                              border:
                                  Border.all(color: AppColors.glassBorder),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        'Season ${season['season_number']} — ${season['season_title']}',
                                        style: AppTypography.titleLarge,
                                      ),
                                    ),
                                    OutlinedButton.icon(
                                      onPressed: () => _openEpisodeEditor(
                                        season['id'].toString(),
                                        nextNumber: eps.length + 1,
                                      ),
                                      icon: const Icon(Icons.add_rounded,
                                          size: 16),
                                      label: const Text('Add Episode'),
                                    ),
                                    const SizedBox(width: 8),
                                    IconButton(
                                      tooltip: 'Delete Season',
                                      icon: const Icon(
                                        Icons.delete_outline_rounded,
                                        color: AppColors.error,
                                      ),
                                      onPressed: () async {
                                        await _admin.deleteSeason(
                                            season['id'].toString());
                                        await _loadSeasons();
                                      },
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                if (eps.isEmpty)
                                  Text(
                                    'No episodes added to this season.',
                                    style: AppTypography.bodySmall
                                        .copyWith(color: AppColors.textMuted),
                                  )
                                else
                                  ...eps.map((rawEp) {
                                    final ep = Map<String, dynamic>.from(
                                        rawEp as Map);
                                    return Container(
                                      margin: const EdgeInsets.only(bottom: 8),
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                        color: AppColors.cardSurface,
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                            color: AppColors.glassBorder),
                                      ),
                                      child: Row(
                                        children: [
                                          ClipRRect(
                                            borderRadius:
                                                BorderRadius.circular(4),
                                            child: SizedBox(
                                              width: 72,
                                              height: 42,
                                              child: CinemaImage(
                                                imageUrl:
                                                    (ep['thumbnail_url'] ?? '')
                                                        .toString(),
                                                fit: BoxFit.cover,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  'E${ep['episode_number']}: ${ep['title']}',
                                                  style:
                                                      AppTypography.titleMedium,
                                                ),
                                                Text(
                                                  '${ep['duration'] ?? ''} • ${(ep['video_url'] ?? '').toString().isNotEmpty ? 'Stream Linked' : 'Missing Video URL'}',
                                                  style: AppTypography.bodySmall
                                                      .copyWith(
                                                    color: AppColors.textMuted,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          IconButton(
                                            icon: const Icon(Icons.edit_rounded,
                                                size: 18),
                                            onPressed: () => _openEpisodeEditor(
                                              season['id'].toString(),
                                              existing: ep,
                                            ),
                                          ),
                                          IconButton(
                                            icon: const Icon(
                                              Icons.delete_outline_rounded,
                                              color: AppColors.error,
                                              size: 18,
                                            ),
                                            onPressed: () async {
                                              await _admin.deleteEpisode(
                                                  ep['id'].toString());
                                              await _loadSeasons();
                                            },
                                          ),
                                        ],
                                      ),
                                    );
                                  }),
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
