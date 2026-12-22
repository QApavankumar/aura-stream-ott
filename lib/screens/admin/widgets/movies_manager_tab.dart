import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../services/supabase_admin_service.dart';
import '../../../widgets/common/cinema_image.dart';
import 'media_upload_field.dart';
import 'mux_video_upload_field.dart';

/// Movies & Hero Carousel Manager tab with instant flag toggles and full CRUD.
class MoviesManagerTab extends StatefulWidget {
  const MoviesManagerTab({super.key});

  @override
  State<MoviesManagerTab> createState() => _MoviesManagerTabState();
}

class _MoviesManagerTabState extends State<MoviesManagerTab> {
  final SupabaseAdminService _admin = SupabaseAdminService();
  final TextEditingController _searchCtrl = TextEditingController();
  bool _isLoading = true;
  String? _error;
  List<Map<String, dynamic>> _movies = [];
  String _query = '';
  String _selectedGenre = 'All';
  String _selectedYear = 'All';
  String _selectedStatus = 'All';

  @override
  void initState() {
    super.initState();
    _loadMovies();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadMovies() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final list = await _admin.fetchAllMovies();
      if (mounted) {
        setState(() {
          _movies = list;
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

  Future<void> _toggleFlag(
      Map<String, dynamic> movie, String field, bool currentVal) async {
    final id = movie['id'].toString();
    setState(() => movie[field] = !currentVal);
    try {
      await _admin.toggleMovieFlag(id, field, !currentVal);
    } catch (e) {
      setState(() => movie[field] = currentVal);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to update $field: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }

  Future<void> _deleteMovie(Map<String, dynamic> movie) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceDark,
        title: Text('Delete "${movie['title']}"?', style: AppTypography.titleLarge),
        content: Text(
          'This removes the movie (and any cascading seasons/episodes) from Supabase permanently.',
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
      await _admin.deleteMovie(movie['id'].toString());
      await _loadMovies();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Delete error: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }

  Future<void> _openMovieEditor([Map<String, dynamic>? existing]) async {
    final isNew = existing == null;
    final idCtrl = TextEditingController(
      text: existing?['id']?.toString() ??
          'mov_${DateTime.now().millisecondsSinceEpoch}',
    );
    final titleCtrl =
        TextEditingController(text: existing?['title']?.toString() ?? '');
    final synopsisCtrl =
        TextEditingController(text: existing?['synopsis']?.toString() ?? '');
    final backdropCtrl = TextEditingController(
        text: existing?['backdrop_url']?.toString() ?? '');
    final posterCtrl =
        TextEditingController(text: existing?['poster_url']?.toString() ?? '');
    final tabletHeroCtrl = TextEditingController(
        text: existing?['tablet_hero_url']?.toString() ?? '');
    final mobilePosterCtrl = TextEditingController(
        text: (existing?['mobile_hero_url'] ?? existing?['mobile_poster_url'])
                ?.toString() ??
            '');
    final trailerThumbCtrl = TextEditingController(
        text: existing?['trailer_thumbnail_url']?.toString() ?? '');
    final videoCtrl =
        TextEditingController(text: existing?['video_url']?.toString() ?? '');
    final trailerCtrl =
        TextEditingController(text: existing?['trailer_url']?.toString() ?? '');
    final priorityCtrl = TextEditingController(
        text: (existing?['display_priority'] ?? 100).toString());
    final genresCtrl = TextEditingController(
      text: ((existing?['genres'] as List?) ?? const ['Action', 'Drama'])
          .join(', '),
    );
    final yearCtrl = TextEditingController(
        text: (existing?['year'] ?? DateTime.now().year).toString());
    final ratingCtrl =
        TextEditingController(text: (existing?['rating'] ?? 8.5).toString());
    final maturityCtrl = TextEditingController(
        text: (existing?['maturity_rating'] ?? 'UA 13+').toString());
    final durationCtrl = TextEditingController(
        text: (existing?['duration'] ?? '2h 15m').toString());
    final badgeCtrl =
        TextEditingController(text: (existing?['badge'] ?? '').toString());

    bool isHero = existing?['is_hero'] == true;
    bool isPopular4k = existing?['is_popular_4k'] == true;
    bool isLiveMatch = existing?['is_live_match'] == true;
    bool isVip = existing?['is_vip'] == true;
    bool isFeatured = existing?['is_featured'] == true;
    bool isPublished = existing?['is_published'] != false;
    bool isSaving = false;
    String? muxAssetId = existing?['mux_asset_id']?.toString();
    String? muxPlaybackId = existing?['mux_playback_id']?.toString();
    String? muxUploadId = existing?['mux_upload_id']?.toString();
    String? muxStatus = existing?['mux_status']?.toString();

    final List<Map<String, String>> castList = ((existing?['cast_crew'] as List?) ?? [])
        .whereType<Map>()
        .map((c) => <String, String>{
              'name': (c['name'] ?? '').toString(),
              'character': (c['character'] ?? '').toString(),
              'avatarUrl': (c['avatarUrl'] ?? c['avatar_url'] ?? '').toString(),
            })
        .toList();
    final castNameCtrl = TextEditingController();
    final castRoleCtrl = TextEditingController();
    final castAvatarCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: AppColors.surfaceDark,
          title: Text(
            isNew ? 'Add New Movie / Series' : 'Edit "${existing['title']}"',
            style: AppTypography.h3,
          ),
          content: SizedBox(
            width: 680,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: idCtrl,
                          enabled: isNew,
                          decoration: const InputDecoration(
                            labelText: 'Movie ID (slug)',
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: titleCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Title *',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: synopsisCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(labelText: 'Synopsis'),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: genresCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Genres (comma separated)',
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: yearCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Year'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: ratingCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Rating'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: durationCtrl,
                          decoration:
                              const InputDecoration(labelText: 'Duration'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: maturityCtrl,
                          decoration:
                              const InputDecoration(labelText: 'Maturity'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: badgeCtrl,
                          decoration: const InputDecoration(
                              labelText: 'Badge (e.g. 4K HDR)'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  MediaUploadField(
                    controller: backdropCtrl,
                    label: 'Desktop Hero / Landscape Backdrop (16:9)',
                    hintText: 'https://... or upload to media/banners',
                    bucketFolder: 'banners',
                  ),
                  const SizedBox(height: 12),
                  MediaUploadField(
                    controller: posterCtrl,
                    label: 'Movie Poster Image (2:3)',
                    hintText: 'https://... or upload to media/posters',
                    bucketFolder: 'posters',
                  ),
                  const SizedBox(height: 12),
                  MediaUploadField(
                    controller: tabletHeroCtrl,
                    label: 'Tablet Hero Artwork (optional)',
                    hintText: 'https://... or upload to media/banners',
                    bucketFolder: 'banners',
                  ),
                  const SizedBox(height: 12),
                  MediaUploadField(
                    controller: mobilePosterCtrl,
                    label: 'Mobile Hero Artwork (optional)',
                    hintText: 'https://... or upload to media/posters',
                    bucketFolder: 'posters',
                  ),
                  const SizedBox(height: 12),
                  MediaUploadField(
                    controller: trailerThumbCtrl,
                    label: 'Trailer Thumbnail (16:9 optional)',
                    hintText: 'https://... or upload to media/banners',
                    bucketFolder: 'banners',
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: priorityCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                        labelText: 'Homepage Display Priority (lower = first)'),
                  ),
                  const SizedBox(height: 12),
                  MuxVideoUploadField(
                    controller: videoCtrl,
                    label: 'Full Movie Video (Mux Auto HLS / .m3u8 / .mp4)',
                    hintText: 'https://stream.mux.com/...m3u8 or paste URL',
                    targetType: 'movie',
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
                  const SizedBox(height: 12),
                  MediaUploadField(
                    controller: trailerCtrl,
                    label: 'Trailer Video URL (optional)',
                    hintText: 'https://...mp4 or upload to media/videos',
                    bucketFolder: 'videos',
                    isVideo: true,
                  ),
                  const SizedBox(height: 16),

                  Text(
                    'Home Placement & Badges',
                    style: AppTypography.bodySmall.copyWith(
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      FilterChip(
                        label: const Text('Hero Carousel'),
                        selected: isHero,
                        onSelected: (v) => setDialogState(() => isHero = v),
                      ),
                      FilterChip(
                        label: const Text('Popular 4K'),
                        selected: isPopular4k,
                        onSelected: (v) =>
                            setDialogState(() => isPopular4k = v),
                      ),
                      FilterChip(
                        label: const Text('Live Match'),
                        selected: isLiveMatch,
                        onSelected: (v) =>
                            setDialogState(() => isLiveMatch = v),
                      ),
                      FilterChip(
                        label: const Text('VIP Exclusive'),
                        selected: isVip,
                        onSelected: (v) => setDialogState(() => isVip = v),
                      ),
                      FilterChip(
                        label: const Text('Featured'),
                        selected: isFeatured,
                        onSelected: (v) => setDialogState(() => isFeatured = v),
                      ),
                      FilterChip(
                        label: const Text('Published'),
                        selected: isPublished,
                        onSelected: (v) =>
                            setDialogState(() => isPublished = v),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Cast & Crew Editor
                  Text(
                    'Cast & Crew (${castList.length})',
                    style: AppTypography.bodySmall.copyWith(
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (castList.isNotEmpty)
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: castList.asMap().entries.map((e) {
                        return Chip(
                          label: Text('${e.value['name']} (${e.value['character']})'),
                          onDeleted: () =>
                              setDialogState(() => castList.removeAt(e.key)),
                        );
                      }).toList(),
                    ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: castNameCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Actor Name',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: castRoleCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Character',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: castAvatarCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Avatar URL (opt)',
                            isDense: true,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Add Cast Member',
                        icon: const Icon(Icons.add_circle_outline_rounded),
                        onPressed: () {
                          if (castNameCtrl.text.trim().isEmpty) return;
                          setDialogState(() {
                            castList.add({
                              'name': castNameCtrl.text.trim(),
                              'character': castRoleCtrl.text.trim().isEmpty
                                  ? 'Cast'
                                  : castRoleCtrl.text.trim(),
                              'avatarUrl': castAvatarCtrl.text.trim(),
                            });
                            castNameCtrl.clear();
                            castRoleCtrl.clear();
                            castAvatarCtrl.clear();
                          });
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: isSaving ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.noirWhite,
                foregroundColor: AppColors.background,
              ),
              onPressed: isSaving
                  ? null
                  : () async {
                      if (titleCtrl.text.trim().isEmpty) return;
                      setDialogState(() => isSaving = true);
                      try {
                        final genres = genresCtrl.text
                            .split(',')
                            .map((s) => s.trim())
                            .where((s) => s.isNotEmpty)
                            .toList();

                        await _admin.upsertMovie({
                          'id': idCtrl.text.trim(),
                          'title': titleCtrl.text.trim(),
                          'synopsis': synopsisCtrl.text.trim(),
                          'backdrop_url': backdropCtrl.text.trim(),
                          'poster_url': posterCtrl.text.trim().isEmpty
                              ? backdropCtrl.text.trim()
                              : posterCtrl.text.trim(),
                          'tablet_hero_url': tabletHeroCtrl.text.trim(),
                          'mobile_poster_url': mobilePosterCtrl.text.trim(),
                          'mobile_hero_url': mobilePosterCtrl.text.trim(),
                          'trailer_thumbnail_url': trailerThumbCtrl.text.trim(),
                          'video_url': videoCtrl.text.trim(),
                          'trailer_url': trailerCtrl.text.trim(),
                          'mux_asset_id': muxAssetId,
                          'mux_playback_id': muxPlaybackId,
                          'mux_upload_id': muxUploadId,
                          'mux_status': muxStatus ?? 'ready',
                          'genres': genres,
                          'year': int.tryParse(yearCtrl.text.trim()) ?? 2025,
                          'rating':
                              double.tryParse(ratingCtrl.text.trim()) ?? 8.5,
                          'maturity_rating': maturityCtrl.text.trim(),
                          'duration': durationCtrl.text.trim(),
                          'badge': badgeCtrl.text.trim(),
                          'display_priority':
                              int.tryParse(priorityCtrl.text.trim()) ?? 100,
                          'is_hero': isHero,
                          'is_popular_4k': isPopular4k,
                          'is_live_match': isLiveMatch,
                          'is_vip': isVip,
                          'is_featured': isFeatured,
                          'is_published': isPublished,
                          'cast_crew': castList,
                        });
                        if (ctx.mounted) Navigator.pop(ctx);
                        await _loadMovies();
                      } catch (e) {
                        setDialogState(() => isSaving = false);
                        if (ctx.mounted) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            SnackBar(
                              content: Text('Save error: $e'),
                              backgroundColor: AppColors.error,
                            ),
                          );
                        }
                      }
                    },
              child: Text(isSaving ? 'Saving...' : 'Save Movie'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final allGenres = <String>{'All'};
    final allYears = <String>{'All'};
    for (final m in _movies) {
      if (m['genres'] is List) {
        for (final g in (m['genres'] as List)) {
          allGenres.add(g.toString());
        }
      }
      if (m['year'] != null) allYears.add(m['year'].toString());
    }

    final filtered = _movies.where((m) {
      if (_query.isNotEmpty) {
        final q = _query.toLowerCase();
        final match = (m['title'] ?? '').toString().toLowerCase().contains(q) ||
            (m['id'] ?? '').toString().toLowerCase().contains(q);
        if (!match) return false;
      }
      if (_selectedGenre != 'All') {
        final genres = ((m['genres'] as List?) ?? [])
            .map((e) => e.toString().toLowerCase());
        if (!genres.contains(_selectedGenre.toLowerCase())) return false;
      }
      if (_selectedYear != 'All' && m['year']?.toString() != _selectedYear) {
        return false;
      }
      if (_selectedStatus == 'Hero' && m['is_hero'] != true) return false;
      if (_selectedStatus == '4K' && m['is_popular_4k'] != true) return false;
      if (_selectedStatus == 'Live' && m['is_live_match'] != true) return false;
      if (_selectedStatus == 'VIP' && m['is_vip'] != true) return false;
      if (_selectedStatus == 'Featured' && m['is_featured'] != true) return false;
      return true;
    }).toList();

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 12,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Movies & Hero Carousel', style: AppTypography.h2),
                  const SizedBox(height: 4),
                  Text(
                    '${_movies.length} titles in Supabase movies table',
                    style: AppTypography.bodyMedium
                        .copyWith(color: AppColors.textSecondary),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 240,
                    child: TextField(
                      controller: _searchCtrl,
                      onChanged: (v) => setState(() => _query = v.trim()),
                      decoration: InputDecoration(
                        hintText: 'Filter by title or ID...',
                        prefixIcon: const Icon(Icons.search_rounded, size: 18),
                        filled: true,
                        fillColor: AppColors.surfaceDark,
                        contentPadding:
                            const EdgeInsets.symmetric(vertical: 10),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide:
                              const BorderSide(color: AppColors.glassBorder),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.noirWhite,
                      foregroundColor: AppColors.background,
                    ),
                    onPressed: () => _openMovieEditor(),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Add Movie'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Genre, Year & Status Filters
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              SizedBox(
                width: 170,
                child: DropdownButtonFormField<String>(
                  initialValue: allGenres.contains(_selectedGenre)
                      ? _selectedGenre
                      : 'All',
                  dropdownColor: AppColors.cardSurface,
                  decoration: const InputDecoration(
                    labelText: 'Genre',
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  ),
                  items: allGenres
                      .map((g) => DropdownMenuItem(value: g, child: Text(g)))
                      .toList(),
                  onChanged: (v) =>
                      setState(() => _selectedGenre = v ?? 'All'),
                ),
              ),
              SizedBox(
                width: 120,
                child: DropdownButtonFormField<String>(
                  initialValue:
                      allYears.contains(_selectedYear) ? _selectedYear : 'All',
                  dropdownColor: AppColors.cardSurface,
                  decoration: const InputDecoration(
                    labelText: 'Year',
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  ),
                  items: allYears
                      .map((y) => DropdownMenuItem(value: y, child: Text(y)))
                      .toList(),
                  onChanged: (v) => setState(() => _selectedYear = v ?? 'All'),
                ),
              ),
              SizedBox(
                width: 140,
                child: DropdownButtonFormField<String>(
                  initialValue: _selectedStatus,
                  dropdownColor: AppColors.cardSurface,
                  decoration: const InputDecoration(
                    labelText: 'Status',
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  ),
                  items: const ['All', 'Hero', '4K', 'Live', 'VIP', 'Featured']
                      .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                      .toList(),
                  onChanged: (v) =>
                      setState(() => _selectedStatus = v ?? 'All'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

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
                    : ListView.separated(
                        itemCount: filtered.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 12),
                        itemBuilder: (context, index) {
                          final m = filtered[index];
                          final isHero = m['is_hero'] == true;
                          final is4k = m['is_popular_4k'] == true;
                          final isLive = m['is_live_match'] == true;
                          final isVip = m['is_vip'] == true;
                          final hasVideo = (m['video_url'] ?? '')
                              .toString()
                              .trim()
                              .isNotEmpty;

                          return Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceDark,
                              borderRadius: BorderRadius.circular(12),
                              border:
                                  Border.all(color: AppColors.glassBorder),
                            ),
                            child: Wrap(
                              spacing: 14,
                              runSpacing: 12,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              alignment: WrapAlignment.spaceBetween,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(6),
                                      child: SizedBox(
                                        width: 84,
                                        height: 54,
                                        child: CinemaImage(
                                          imageUrl: (m['backdrop_url'] ??
                                                  m['poster_url'] ??
                                                  '')
                                              .toString(),
                                          fit: BoxFit.cover,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 14),
                                    SizedBox(
                                      width: 240,
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            (m['title'] ?? 'Untitled')
                                                .toString(),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: AppTypography.titleLarge,
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            '${m['id']} • ${m['year'] ?? ''} • ${hasVideo ? 'Stream Ready' : 'No Video URL'}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: AppTypography.bodySmall
                                                .copyWith(
                                              color: hasVideo
                                                  ? AppColors.textMuted
                                                  : AppColors.kidsModeAmber,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),

                                // Quick Toggles
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [
                                    _FlagChip(
                                      label: 'Hero',
                                      active: isHero,
                                      onTap: () =>
                                          _toggleFlag(m, 'is_hero', isHero),
                                    ),
                                    _FlagChip(
                                      label: '4K',
                                      active: is4k,
                                      onTap: () => _toggleFlag(
                                          m, 'is_popular_4k', is4k),
                                    ),
                                    _FlagChip(
                                      label: 'Live',
                                      active: isLive,
                                      onTap: () => _toggleFlag(
                                          m, 'is_live_match', isLive),
                                    ),
                                    _FlagChip(
                                      label: 'VIP',
                                      active: isVip,
                                      onTap: () =>
                                          _toggleFlag(m, 'is_vip', isVip),
                                    ),
                                  ],
                                ),

                                // Actions
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip: 'Edit Movie',
                                      icon: const Icon(Icons.edit_rounded,
                                          size: 20),
                                      onPressed: () => _openMovieEditor(m),
                                    ),
                                    IconButton(
                                      tooltip: 'Delete Movie',
                                      icon: const Icon(
                                        Icons.delete_outline_rounded,
                                        color: AppColors.error,
                                        size: 20,
                                      ),
                                      onPressed: () => _deleteMovie(m),
                                    ),
                                  ],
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

class _FlagChip extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _FlagChip({
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: active ? AppColors.noirWhite : AppColors.cardSurface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: active ? AppColors.noirWhite : AppColors.glassBorder,
          ),
        ),
        child: Text(
          label,
          style: AppTypography.badge.copyWith(
            color: active ? AppColors.background : AppColors.textMuted,
            fontSize: 10,
          ),
        ),
      ),
    );
  }
}
