import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../services/supabase_admin_service.dart';
import '../../../widgets/common/cinema_image.dart';
import 'media_upload_field.dart';

/// Live TV Channels & EPG Programs Manager tab.
class LiveTvManagerTab extends StatefulWidget {
  const LiveTvManagerTab({super.key});

  @override
  State<LiveTvManagerTab> createState() => _LiveTvManagerTabState();
}

class _LiveTvManagerTabState extends State<LiveTvManagerTab> {
  final SupabaseAdminService _admin = SupabaseAdminService();
  bool _isLoading = true;
  String? _error;
  List<Map<String, dynamic>> _channels = [];
  String? _selectedChannelId;

  @override
  void initState() {
    super.initState();
    _loadChannels();
  }

  Future<void> _loadChannels() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final list = await _admin.fetchAllChannelsWithPrograms();
      if (mounted) {
        setState(() {
          _channels = list;
          _isLoading = false;
          if (_selectedChannelId == null && list.isNotEmpty) {
            _selectedChannelId = list.first['id'].toString();
          }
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

  Future<void> _openChannelEditor([Map<String, dynamic>? existing]) async {
    final isNew = existing == null;
    final idCtrl = TextEditingController(
      text: existing?['id']?.toString() ??
          'ch_${DateTime.now().millisecondsSinceEpoch}',
    );
    final numCtrl = TextEditingController(
        text: (existing?['number'] ?? (_channels.length + 101)).toString());
    final nameCtrl =
        TextEditingController(text: existing?['name']?.toString() ?? '');
    final catCtrl = TextEditingController(
        text: existing?['category']?.toString() ?? 'Sports');
    final logoCtrl =
        TextEditingController(text: existing?['logo_url']?.toString() ?? '');
    final streamCtrl =
        TextEditingController(text: existing?['stream_url']?.toString() ?? '');
    final viewersCtrl = TextEditingController(
        text: (existing?['current_viewers'] ?? 1200).toString());
    final colorCtrl = TextEditingController(
        text: (existing?['theme_color_hex'] ?? '#E50914').toString());
    bool isActive = existing?['is_active'] != false;
    bool saving = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: AppColors.surfaceDark,
          title: Text(
            isNew ? 'Add Live TV Channel' : 'Edit "${existing['name']}"',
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
                      Expanded(
                        child: TextField(
                          controller: idCtrl,
                          enabled: isNew,
                          decoration:
                              const InputDecoration(labelText: 'Channel ID'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      SizedBox(
                        width: 100,
                        child: TextField(
                          controller: numCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'CH #'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: nameCtrl,
                          decoration:
                              const InputDecoration(labelText: 'Channel Name *'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: catCtrl,
                          decoration:
                              const InputDecoration(labelText: 'Category'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: viewersCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                              labelText: 'Active Viewers'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: colorCtrl,
                          decoration:
                              const InputDecoration(labelText: 'Theme Hex'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  MediaUploadField(
                    controller: logoCtrl,
                    label: 'Channel Logo',
                    hintText: 'https://... or upload to media/channels',
                    bucketFolder: 'channels',
                  ),
                  const SizedBox(height: 12),
                  MediaUploadField(
                    controller: streamCtrl,
                    label: 'Live Stream URL (.m3u8 / .mp4)',
                    hintText: 'https://...m3u8 or upload MP4',
                    bucketFolder: 'videos',
                    isVideo: true,
                  ),
                  const SizedBox(height: 10),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Channel Active (Visible in Live TV)'),
                    value: isActive,
                    onChanged: (v) => setDialogState(() => isActive = v),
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
                      if (nameCtrl.text.trim().isEmpty) return;
                      setDialogState(() => saving = true);
                      await _admin.upsertChannel({
                        'id': idCtrl.text.trim(),
                        'number': int.tryParse(numCtrl.text.trim()) ?? 101,
                        'name': nameCtrl.text.trim(),
                        'category': catCtrl.text.trim(),
                        'logo_url': logoCtrl.text.trim(),
                        'stream_url': streamCtrl.text.trim(),
                        'current_viewers':
                            int.tryParse(viewersCtrl.text.trim()) ?? 0,
                        'theme_color_hex': colorCtrl.text.trim(),
                        'is_active': isActive,
                      });
                      if (ctx.mounted) Navigator.pop(ctx);
                      await _loadChannels();
                    },
              child: Text(saving ? 'Saving...' : 'Save Channel'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openProgramEditor(String channelId,
      [Map<String, dynamic>? existing]) async {
    final isNew = existing == null;
    final idCtrl = TextEditingController(
      text: existing?['id']?.toString() ??
          'prog_${DateTime.now().millisecondsSinceEpoch}',
    );
    final titleCtrl =
        TextEditingController(text: existing?['title']?.toString() ?? '');
    final descCtrl = TextEditingController(
        text: existing?['description']?.toString() ?? '');
    final startCtrl = TextEditingController(
        text: existing?['start_time']?.toString() ?? '20:00');
    final endCtrl = TextEditingController(
        text: existing?['end_time']?.toString() ?? '21:30');
    final catCtrl = TextEditingController(
        text: existing?['category']?.toString() ?? 'Sports');
    final resCtrl = TextEditingController(
        text: existing?['resolution']?.toString() ?? '4K HDR');
    bool isLiveNow = existing?['is_live_now'] == true;
    bool saving = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: AppColors.surfaceDark,
          title: Text(
            isNew ? 'Add EPG Program' : 'Edit Program',
            style: AppTypography.titleLarge,
          ),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: titleCtrl,
                    decoration:
                        const InputDecoration(labelText: 'Program Title *'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: descCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(labelText: 'Description'),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: startCtrl,
                          decoration:
                              const InputDecoration(labelText: 'Start Time'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: endCtrl,
                          decoration:
                              const InputDecoration(labelText: 'End Time'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: resCtrl,
                          decoration:
                              const InputDecoration(labelText: 'Quality'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: catCtrl,
                          decoration:
                              const InputDecoration(labelText: 'Category'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('LIVE NOW'),
                        value: isLiveNow,
                        onChanged: (v) =>
                            setDialogState(() => isLiveNow = v),
                      ).build(ctx),
                    ],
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
                      await _admin.upsertProgram({
                        'id': idCtrl.text.trim(),
                        'channel_id': channelId,
                        'title': titleCtrl.text.trim(),
                        'description': descCtrl.text.trim(),
                        'start_time': startCtrl.text.trim(),
                        'end_time': endCtrl.text.trim(),
                        'progress': isLiveNow ? 0.5 : 0.0,
                        'is_live_now': isLiveNow,
                        'category': catCtrl.text.trim(),
                        'resolution': resCtrl.text.trim(),
                      });
                      if (ctx.mounted) Navigator.pop(ctx);
                      await _loadChannels();
                    },
              child: Text(saving ? 'Saving...' : 'Save Program'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final selectedChannel = _channels.firstWhere(
      (c) => c['id'].toString() == _selectedChannelId,
      orElse: () => _channels.isNotEmpty ? _channels.first : {},
    );
    final programs = (selectedChannel['live_programs'] as List?) ?? [];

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
                    Text('Live TV Channels & EPG Schedule',
                        style: AppTypography.h2),
                    const SizedBox(height: 4),
                    Text(
                      '${_channels.length} channels configured in Supabase',
                      style: AppTypography.bodyMedium
                          .copyWith(color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.noirWhite,
                  foregroundColor: AppColors.background,
                ),
                onPressed: () => _openChannelEditor(),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Add Channel'),
              ),
            ],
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
                    : LayoutBuilder(
                        builder: (context, constraints) {
                          final isWide = constraints.maxWidth > 860;
                          final channelList = _buildChannelList();
                          final epgPanel = _buildEpgPanel(
                              selectedChannel, programs);

                          if (isWide) {
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(child: channelList),
                                const SizedBox(width: 20),
                                Expanded(flex: 2, child: epgPanel),
                              ],
                            );
                          }
                          return Column(
                            children: [
                              Expanded(child: channelList),
                              const SizedBox(height: 16),
                              Expanded(child: epgPanel),
                            ],
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildChannelList() {
    if (_channels.isEmpty) {
      return Center(
        child: Text(
          'No Live TV channels yet.',
          style: AppTypography.bodyMedium.copyWith(color: AppColors.textMuted),
        ),
      );
    }

    return ListView.separated(
      itemCount: _channels.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final ch = _channels[index];
        final isSelected = ch['id'].toString() == _selectedChannelId;
        return InkWell(
          onTap: () => setState(() => _selectedChannelId = ch['id'].toString()),
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: isSelected ? AppColors.cardSurface : AppColors.surfaceDark,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color:
                    isSelected ? AppColors.noirWhite : AppColors.glassBorder,
              ),
            ),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: CinemaImage(
                      imageUrl: (ch['logo_url'] ?? '').toString(),
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'CH ${ch['number']} • ${ch['name']}',
                        style: AppTypography.titleMedium,
                      ),
                      Text(
                        '${ch['category']} • ${ch['current_viewers'] ?? 0} viewers',
                        style: AppTypography.bodySmall
                            .copyWith(color: AppColors.textMuted),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.edit_rounded, size: 18),
                  onPressed: () => _openChannelEditor(ch),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline_rounded,
                      color: AppColors.error, size: 18),
                  onPressed: () async {
                    await _admin.deleteChannel(ch['id'].toString());
                    if (_selectedChannelId == ch['id'].toString()) {
                      _selectedChannelId = null;
                    }
                    await _loadChannels();
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildEpgPanel(
      Map<String, dynamic> selectedChannel, List<dynamic> programs) {
    if (selectedChannel.isEmpty) {
      return const SizedBox.shrink();
    }
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.surfaceDark,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.glassBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'EPG Schedule — ${selectedChannel['name']}',
                  style: AppTypography.titleLarge,
                ),
              ),
              OutlinedButton.icon(
                onPressed: () =>
                    _openProgramEditor(selectedChannel['id'].toString()),
                icon: const Icon(Icons.add_rounded, size: 16),
                label: const Text('Add Program'),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: programs.isEmpty
                ? Center(
                    child: Text(
                      'No EPG programs scheduled for this channel.',
                      style: AppTypography.bodyMedium
                          .copyWith(color: AppColors.textMuted),
                    ),
                  )
                : ListView.separated(
                    itemCount: programs.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, idx) {
                      final p = Map<String, dynamic>.from(programs[idx] as Map);
                      final isLive = p['is_live_now'] == true;
                      return Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.cardSurface,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: isLive
                                ? AppColors.liveRed.withValues(alpha: 0.6)
                                : AppColors.glassBorder,
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      if (isLive) ...[
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: AppColors.liveRed,
                                            borderRadius:
                                                BorderRadius.circular(4),
                                          ),
                                          child: Text(
                                            'LIVE',
                                            style: AppTypography.badge.copyWith(
                                                color: AppColors.noirWhite,
                                                fontSize: 9),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                      ],
                                      Expanded(
                                        child: Text(
                                          (p['title'] ?? '').toString(),
                                          style: AppTypography.titleMedium,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${p['start_time']} - ${p['end_time']} • ${p['resolution'] ?? 'HD'}',
                                    style: AppTypography.bodySmall
                                        .copyWith(color: AppColors.textMuted),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.edit_rounded, size: 18),
                              onPressed: () => _openProgramEditor(
                                  selectedChannel['id'].toString(), p),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline_rounded,
                                  color: AppColors.error, size: 18),
                              onPressed: () async {
                                await _admin.deleteProgram(p['id'].toString());
                                await _loadChannels();
                              },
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
