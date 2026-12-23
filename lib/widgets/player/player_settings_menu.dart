import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:aura_stream/models/track_models.dart';
import 'package:aura_stream/theme/player_theme.dart';

enum _SettingsPage { root, quality, audio, captions }

/// Compact YouTube-style settings popover anchored bottom-right above the
/// player controls bar. Displays ONLY real tracks reported by the active stream:
///   Root -> Quality | Audio | Captions
/// Clicking any row drills into that setting's sub-panel with a back button.
class PlayerSettingsMenu extends StatefulWidget {
  final List<QualityOption> qualities;
  final QualityOption selectedQuality;
  final int maxAllowedHeight;
  final ValueChanged<QualityOption> onQualitySelected;
  final ValueChanged<QualityOption>? onLockedQualityTapped;

  final List<AudioTrackOption> audioTracks;
  final AudioTrackOption selectedAudio;
  final ValueChanged<AudioTrackOption> onAudioSelected;

  final List<SubtitleTrackOption> subtitleTracks;
  final SubtitleTrackOption selectedSubtitle;
  final ValueChanged<SubtitleTrackOption> onSubtitleSelected;

  final VoidCallback onClose;

  const PlayerSettingsMenu({
    super.key,
    required this.qualities,
    required this.selectedQuality,
    required this.maxAllowedHeight,
    required this.onQualitySelected,
    this.onLockedQualityTapped,
    required this.audioTracks,
    required this.selectedAudio,
    required this.onAudioSelected,
    required this.subtitleTracks,
    required this.selectedSubtitle,
    required this.onSubtitleSelected,
    required this.onClose,
  });

  @override
  State<PlayerSettingsMenu> createState() => _PlayerSettingsMenuState();
}

class _PlayerSettingsMenuState extends State<PlayerSettingsMenu> {
  _SettingsPage _page = _SettingsPage.root;

  int _qualityHeightFor(QualityOption q) {
    final id = q.id.toLowerCase();
    if (id == 'auto') return 0;
    final match = RegExp(r'(\d{3,4})').firstMatch(q.badge);
    if (id.contains('4k') || q.badge.toUpperCase().contains('4K')) return 2160;
    if (match != null) return int.tryParse(match.group(1)!) ?? 0;
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // Tap outside menu to dismiss cleanly
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onClose,
            child: const ColoredBox(color: Colors.transparent),
          ),
        ),
        Positioned(
          right: 20,
          bottom: 78,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: 264,
              maxWidth: 300,
              maxHeight: 340,
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                child: Material(
                  color: const Color(0xE8121216),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(
                      color: Colors.white.withValues(alpha: 0.14),
                      width: 1,
                    ),
                  ),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: switch (_page) {
                      _SettingsPage.root => _buildRoot(),
                      _SettingsPage.quality => _buildQualityList(),
                      _SettingsPage.audio => _buildAudioList(),
                      _SettingsPage.captions => _buildCaptionsList(),
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRoot() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildRootRow(
          icon: Icons.tune_rounded,
          title: 'Quality',
          value: widget.selectedQuality.badge,
          onTap: () => setState(() => _page = _SettingsPage.quality),
        ),
        _buildRootRow(
          icon: Icons.graphic_eq_rounded,
          title: 'Audio',
          value: widget.selectedAudio.label,
          onTap: () => setState(() => _page = _SettingsPage.audio),
        ),
        _buildRootRow(
          icon: Icons.closed_caption_outlined,
          title: 'Captions',
          value: widget.selectedSubtitle.id == 'off'
              ? 'Off'
              : widget.selectedSubtitle.label,
          onTap: () => setState(() => _page = _SettingsPage.captions),
        ),
      ],
    );
  }

  Widget _buildRootRow({
    required IconData icon,
    required String title,
    required String value,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Icon(icon, size: 19, color: PlayerTheme.textMain),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  color: PlayerTheme.textMain,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            Flexible(
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: PlayerTheme.textMuted,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(width: 4),
            const Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: PlayerTheme.textMuted,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSubHeader(String title) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: () => setState(() => _page = _SettingsPage.root),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            child: Row(
              children: [
                const Icon(
                  Icons.chevron_left_rounded,
                  size: 20,
                  color: PlayerTheme.textMain,
                ),
                const SizedBox(width: 6),
                Text(
                  title,
                  style: const TextStyle(
                    color: PlayerTheme.textMain,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
        Divider(height: 1, color: Colors.white.withValues(alpha: 0.1)),
      ],
    );
  }

  Widget _buildOptionRow({
    required String label,
    String? subtitle,
    required bool isSelected,
    bool isLocked = false,
    String? lockTag,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            SizedBox(
              width: 22,
              child: isSelected && !isLocked
                  ? const Icon(
                      Icons.check_rounded,
                      size: 17,
                      color: Colors.white,
                    )
                  : isLocked
                      ? const Icon(
                          Icons.lock_rounded,
                          size: 15,
                          color: Color(0xFFF59E0B),
                        )
                      : null,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isLocked
                          ? Colors.white.withValues(alpha: 0.6)
                          : PlayerTheme.textMain,
                      fontSize: 13,
                      fontWeight:
                          isSelected ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                  if (subtitle != null && subtitle.isNotEmpty)
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: PlayerTheme.textMuted,
                        fontSize: 11,
                      ),
                    ),
                ],
              ),
            ),
            if (isLocked && lockTag != null)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFF59E0B).withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  lockTag,
                  style: const TextStyle(
                    color: Color(0xFFFDE68A),
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildNote(String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
      child: Text(
        text,
        style: const TextStyle(
          color: PlayerTheme.textMuted,
          fontSize: 11,
          height: 1.35,
        ),
      ),
    );
  }

  Widget _buildQualityList() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildSubHeader('Quality'),
        ...widget.qualities.map((q) {
          final isSelected = q.id == widget.selectedQuality.id;
          final requiredHeight = _qualityHeightFor(q);
          final isLocked = requiredHeight > widget.maxAllowedHeight;
          final lockTag = requiredHeight >= 2160 ? 'PREMIUM 4K' : 'SUPER';
          return _buildOptionRow(
            label: q.label,
            subtitle: q.id == 'auto' ? q.resolution : null,
            isSelected: isSelected,
            isLocked: isLocked,
            lockTag: lockTag,
            onTap: () {
              if (isLocked) {
                widget.onLockedQualityTapped?.call(q);
                return;
              }
              widget.onQualitySelected(q);
              widget.onClose();
            },
          );
        }),
        if (widget.qualities.length <= 1)
          _buildNote('Adaptive quality only for this stream.'),
      ],
    );
  }

  Widget _buildAudioList() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildSubHeader('Audio'),
        ...widget.audioTracks.map((a) {
          final isSelected = a.id == widget.selectedAudio.id;
          return _buildOptionRow(
            label: a.label,
            subtitle: a.languageCode.isNotEmpty &&
                    a.languageCode.toLowerCase() != 'und'
                ? a.languageCode.toUpperCase()
                : null,
            isSelected: isSelected,
            onTap: () {
              widget.onAudioSelected(a);
              widget.onClose();
            },
          );
        }),
        if (widget.audioTracks.length <= 1)
          _buildNote('Only 1 audio track available in this stream.'),
      ],
    );
  }

  Widget _buildCaptionsList() {
    final hasRealCaptions =
        widget.subtitleTracks.any((s) => s.id != 'off');
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildSubHeader('Captions'),
        ...widget.subtitleTracks.map((s) {
          final isSelected = s.id == widget.selectedSubtitle.id;
          return _buildOptionRow(
            label: s.label,
            subtitle: s.languageCode.isNotEmpty &&
                    s.languageCode.toLowerCase() != 'und'
                ? s.languageCode.toUpperCase()
                : null,
            isSelected: isSelected,
            onTap: () {
              widget.onSubtitleSelected(s);
              widget.onClose();
            },
          );
        }),
        if (!hasRealCaptions)
          _buildNote('No captions available for this video.'),
      ],
    );
  }
}
