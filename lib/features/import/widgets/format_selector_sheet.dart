import 'package:flutter/material.dart' hide Text;

import 'package:voxa/app/localization/localized_text.dart';

import '../../../app/theme/app_colors.dart';
import '../../../core/services/media_source.dart';

/// Format selection bottom sheet with separate audio and video sections.
///
/// Only options that the resolver marked as supported are selectable. Unsupported
/// video rows stay visible but disabled with an explicit reason, because the
/// source genuinely offers that stream while Voxa cannot combine it safely.
/// Tapping a row only selects it; the download starts from "بدء التنزيل".
class FormatSelectorSheet extends StatefulWidget {
  final ResolvedMediaSource source;
  final MediaFormatOption? initialSelection;

  const FormatSelectorSheet({
    super.key,
    required this.source,
    this.initialSelection,
  });

  static Future<MediaFormatOption?> show(
    BuildContext context, {
    required ResolvedMediaSource source,
    MediaFormatOption? initialSelection,
  }) {
    return showModalBottomSheet<MediaFormatOption>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.colors.surfaceContainerHigh,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => FormatSelectorSheet(
        source: source,
        initialSelection: initialSelection,
      ),
    );
  }

  @override
  State<FormatSelectorSheet> createState() => _FormatSelectorSheetState();
}

class _FormatSelectorSheetState extends State<FormatSelectorSheet> {
  MediaFormatOption? _selected;

  List<MediaFormatOption> get _audioOptions => widget.source.audioFormats
      .where((f) => f.isSupported)
      .toList(growable: false);

  List<MediaFormatOption> get _videoOptions =>
      widget.source.videoFormats.toList(growable: false);

  List<MediaFormatOption> get _supportedVideoOptions =>
      _videoOptions.where((f) => f.isSupported).toList(growable: false);

  @override
  void initState() {
    super.initState();
    final initial = widget.initialSelection;
    if (initial != null && initial.isSupported) {
      _selected = initial;
      return;
    }
    _selected =
        _bestAudio(_audioOptions) ??
        _bestMuxedVideo(_supportedVideoOptions) ??
        (_audioOptions.isNotEmpty ? _audioOptions.first : null) ??
        (_supportedVideoOptions.isNotEmpty
            ? _supportedVideoOptions.first
            : null);
  }

  @override
  Widget build(BuildContext context) {
    final audioOptions = _audioOptions;
    final videoOptions = _supportedVideoOptions;
    final unavailableVideoCount = _videoOptions.length - videoOptions.length;
    final hasAnyUsable = audioOptions.isNotEmpty || videoOptions.isNotEmpty;

    final subtitleParts = <String>[
      widget.source.title,
      if (widget.source.duration != null)
        _formatDuration(widget.source.duration!),
    ];

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.88,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: context.colors.outlineVariant,
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'اختر الصيغة للتنزيل',
                      style: TextStyle(
                        color: context.colors.onSurface,
                        fontSize: 18,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitleParts.join(' • '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.colors.onSurfaceVariant,
                        fontSize: 13,
                      ),
                    ),
                    if (hasAnyUsable) ...[
                      const SizedBox(height: 6),
                      Text(
                        _countsSummary(
                          context,
                          audioOptions.length,
                          videoOptions.length,
                        ),
                        style: TextStyle(
                          color: context.colors.primary,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    if (!hasAnyUsable)
                      const _NoFormatsState()
                    else ...[
                      if (audioOptions.isNotEmpty) ...[
                        const _SectionHeader(
                          title: 'تنزيل الصوت',
                          subtitle: 'احفظ الصوت للاستماع إليه من مكتبة Voxa.',
                          icon: Icons.music_note_rounded,
                        ),
                        const SizedBox(height: 8),
                        for (final option in audioOptions) ...[
                          _FormatOptionCard(
                            option: option,
                            selected: _isSameOption(option, _selected),
                            title: tr(context, option.label),
                            metaParts: _audioMetaParts(context, option),
                            descriptor: _audioDescriptor(context, option),
                            onTap: () => _select(option),
                          ),
                          const SizedBox(height: 10),
                        ],
                      ],
                      if (videoOptions.isNotEmpty) ...[
                        if (audioOptions.isNotEmpty) const SizedBox(height: 6),
                        const _SectionHeader(
                          title: 'تنزيل الفيديو',
                          subtitle: 'احفظ الفيديو مع الصوت لمشاهدته لاحقًا.',
                          icon: Icons.movie_rounded,
                        ),
                        const SizedBox(height: 8),
                        for (final option in videoOptions) ...[
                          _FormatOptionCard(
                            option: option,
                            selected: _isSameOption(option, _selected),
                            title: tr(context, option.label),
                            metaParts: _videoMetaParts(context, option),
                            descriptor: _videoDescriptor(context, option),
                            onTap: () => _select(option),
                          ),
                          const SizedBox(height: 10),
                        ],
                        if (unavailableVideoCount > 0)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Text(
                              tr(
                                context,
                                '$unavailableVideoCount صيغة فيديو غير متاحة على هذا الجهاز.',
                              ),
                              style: TextStyle(
                                color: context.colors.onSurfaceVariant,
                                fontSize: 12,
                                height: 1.4,
                              ),
                            ),
                          ),
                      ],
                      if (widget.source.moreFormatOptions.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        _MoreFormatsSection(
                          options: widget.source.moreFormatOptions,
                        ),
                      ],
                    ],
                  ],
                ),
              ),
              if (hasAnyUsable) ...[
                const SizedBox(height: 12),
                Divider(height: 1, color: context.colors.outlineVariant),
                const SizedBox(height: 12),
                _SelectionSummary(selected: _selected),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        onPressed: _selected == null
                            ? null
                            : () => Navigator.pop(context, _selected),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.download_rounded, size: 20),
                            SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                'بدء التنزيل',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      tooltip: tr(context, 'إلغاء'),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  void _select(MediaFormatOption option) {
    if (!option.isSupported) return;
    setState(() => _selected = option);
  }

  static String _countsSummary(
    BuildContext context,
    int audioCount,
    int videoCount,
  ) {
    final audioPart = tr(
      context,
      audioCount == 1
          ? '1 صيغة صوتية'
          : (audioCount == 2 ? '2 صيغة صوتية' : '$audioCount صيغة صوتية'),
    );
    final videoPart = tr(
      context,
      videoCount == 1
          ? '1 فيديو'
          : (videoCount == 2 ? '2 فيديو' : '$videoCount فيديو'),
    );
    return '$audioPart • $videoPart';
  }

  static MediaFormatOption? _bestAudio(List<MediaFormatOption> options) {
    MediaFormatOption? best;
    for (final option in options) {
      if (option.id != MediaFormatId.m4a) continue;
      if (best == null || (option.bitrateBps ?? 0) > (best.bitrateBps ?? 0)) {
        best = option;
      }
    }
    if (best != null) return best;
    for (final option in options) {
      if (best == null || (option.bitrateBps ?? 0) > (best.bitrateBps ?? 0)) {
        best = option;
      }
    }
    return best;
  }

  static MediaFormatOption? _bestMuxedVideo(List<MediaFormatOption> options) {
    MediaFormatOption? best;
    for (final option in options) {
      if (!option.isSupported || option.needsMux || option.unsupportedForMux) {
        continue;
      }
      if (best == null || _heightOf(option) > _heightOf(best)) {
        best = option;
      }
    }
    return best;
  }

  static int _heightOf(MediaFormatOption option) {
    final text = '${option.qualityLabel ?? ''} ${option.label}';
    final match = RegExp(r'(\d+)\s*p', caseSensitive: false).firstMatch(text);
    return int.tryParse(match?.group(1) ?? '') ?? 0;
  }

  static bool _isSameOption(MediaFormatOption a, MediaFormatOption? b) {
    if (b == null) return false;
    return identical(a, b) ||
        (a.id == b.id &&
            a.extension == b.extension &&
            a.qualityLabel == b.qualityLabel &&
            a.downloadUrl == b.downloadUrl);
  }

  static List<String> _audioMetaParts(
    BuildContext context,
    MediaFormatOption option,
  ) {
    final descriptor = _audioDescriptor(context, option);
    final codec = _audioCodec(option);
    final size = _sizeLabel(context, option);
    return [
      if (_bitrateLabel(option) != null) _bitrateLabel(option)!,
      ?size,
      if (codec != null && !descriptor.contains(codec)) codec,
    ];
  }

  static List<String> _videoMetaParts(
    BuildContext context,
    MediaFormatOption option,
  ) {
    final quality = (option.qualityLabel ?? '').trim();
    final size = _sizeLabel(context, option);
    // The container is already part of the row title (e.g. `MP4 (720p)`), so
    // only add metadata the title does not already communicate.
    return [
      if (quality.isNotEmpty && !option.label.contains(quality))
        tr(context, quality),
      ?size,
      if (option.needsMux) tr(context, 'فيديو + صوت (دمج)'),
    ];
  }

  static String? _audioCodec(MediaFormatOption option) {
    final ext = option.extension.toLowerCase();
    if (option.id == MediaFormatId.m4a || ext == 'm4a' || ext == 'aac') {
      return 'AAC';
    }
    if (option.id == MediaFormatId.webm || ext == 'webm') return 'Opus';
    if (option.id == MediaFormatId.mp3 || ext == 'mp3') return 'MP3';
    return null;
  }

  static String? _bitrateLabel(MediaFormatOption option) {
    final bps = option.bitrateBps;
    if (bps == null || bps <= 0) return null;
    return '${(bps / 1000).round()} kbps';
  }

  static String? _sizeLabel(BuildContext context, MediaFormatOption option) {
    final bytes = option.estimatedBytes;
    if (bytes == null || bytes <= 0) return null;
    return '~${_formatBytes(context, bytes)}';
  }

  static String _audioDescriptor(
    BuildContext context,
    MediaFormatOption option,
  ) {
    final bps = option.bitrateBps;
    final kbps = bps != null && bps > 0 ? bps / 1000 : null;
    final isWebm =
        option.id == MediaFormatId.webm ||
        option.extension.toLowerCase() == 'webm';
    final String quality;
    if (kbps == null) {
      quality = option.id == MediaFormatId.m4a ? 'جودة عالية' : 'حجم صغير جدًا';
    } else if (kbps < 64) {
      quality = 'حجم صغير جدًا';
    } else if (kbps < 128) {
      quality = 'جودة عادية';
    } else if (kbps < 192) {
      quality = 'الأفضل للتشغيل على الهاتف';
    } else {
      quality = 'جودة عالية';
    }
    final localizedQuality = tr(context, quality);
    return isWebm ? '$localizedQuality • Opus' : localizedQuality;
  }

  static String _videoDescriptor(
    BuildContext context,
    MediaFormatOption option,
  ) {
    if (!option.isSupported) return tr(context, 'غير متاحة على هذا الجهاز');
    return tr(context, 'فيديو مع الصوت');
  }

  static String _formatDuration(Duration d) {
    final hours = d.inHours;
    final mins = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final secs = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$mins:$secs' : '$mins:$secs';
  }

  static String _formatBytes(BuildContext context, int bytes) {
    if (bytes < 1024) return tr(context, '$bytes بايت');
    final kb = bytes / 1024;
    if (kb < 1024) return tr(context, '${kb.toStringAsFixed(1)} ك.ب');
    final mb = kb / 1024;
    return tr(context, '${mb.toStringAsFixed(1)} م.ب');
  }
}

class _NoFormatsState extends StatelessWidget {
  const _NoFormatsState();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.colors.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'لا توجد صيغ متاحة',
            style: TextStyle(
              color: context.colors.onSurface,
              fontSize: 14,
              fontWeight: FontWeight.w500,
            ),
          ),
          SizedBox(height: 4),
          Text(
            'لم يتم العثور على صيغة يمكن تنزيلها لهذا المحتوى.',
            style: TextStyle(
              color: context.colors.onSurfaceVariant,
              fontSize: 13,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }
}

class _SelectionSummary extends StatelessWidget {
  final MediaFormatOption? selected;

  const _SelectionSummary({required this.selected});

  @override
  Widget build(BuildContext context) {
    final option = selected;
    if (option == null) {
      return Text(
        'اختر صيغة للمتابعة.',
        style: TextStyle(color: context.colors.onSurfaceVariant, fontSize: 12),
      );
    }
    final quality = (option.qualityLabel ?? '').trim();
    final parts = [
      tr(context, option.label),
      if (quality.isNotEmpty) tr(context, quality),
      if (option.estimatedBytes != null && option.estimatedBytes! > 0)
        '~${_FormatSelectorSheetState._formatBytes(context, option.estimatedBytes!)}',
    ];
    return Row(
      children: [
        Icon(
          Icons.check_circle_rounded,
          color: context.colors.success,
          size: 16,
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            '${tr(context, 'المحدد')}: ${parts.join(' • ')}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: context.colors.onSurface,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;

  const _SectionHeader({
    required this.title,
    required this.subtitle,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: context.colors.primary),
        const SizedBox(width: 6),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: context.colors.primary,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(
                  color: context.colors.onSurfaceVariant,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _FormatOptionCard extends StatelessWidget {
  final MediaFormatOption option;
  final bool selected;
  final String title;
  final List<String> metaParts;
  final String descriptor;
  final VoidCallback? onTap;

  const _FormatOptionCard({
    required this.option,
    required this.selected,
    required this.title,
    required this.metaParts,
    required this.descriptor,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = option.isSupported && onTap != null;
    final isAudio = option.mediaKind == MediaTrackKind.audio;
    final borderColor = selected
        ? context.colors.primary
        : context.colors.outlineVariant.withValues(alpha: 0.7);

    return Material(
      color: selected
          ? context.colors.primaryContainer.withValues(alpha: 0.14)
          : context.colors.surfaceContainer,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: enabled ? onTap : null,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: borderColor, width: selected ? 1.5 : 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: selected
                          ? context.colors.primaryContainer.withValues(
                              alpha: 0.3,
                            )
                          : context.colors.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Icon(
                      isAudio ? Icons.audiotrack_rounded : Icons.movie_rounded,
                      size: 20,
                      color: enabled
                          ? context.colors.primary
                          : context.colors.outline,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: enabled
                            ? context.colors.onSurface
                            : context.colors.onSurfaceVariant,
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    selected
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    color: selected
                        ? context.colors.primary
                        : context.colors.onSurfaceVariant,
                    size: 22,
                  ),
                ],
              ),
              const SizedBox(height: 9),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _MetaPill(
                    icon: isAudio
                        ? Icons.graphic_eq_rounded
                        : Icons.videocam_rounded,
                    text: isAudio ? 'صوت' : 'فيديو',
                  ),
                  for (final part in metaParts) _MetaPill(text: part),
                ],
              ),
              const SizedBox(height: 7),
              Text(
                descriptor,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: context.colors.onSurfaceVariant,
                  fontSize: 13,
                  height: 1.35,
                ),
              ),
              if (!enabled && (option.unavailableReason ?? '').isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  option.unavailableReason!,
                  style: TextStyle(color: context.colors.error, fontSize: 11),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MetaPill extends StatelessWidget {
  final String text;
  final IconData? icon;

  const _MetaPill({required this.text, this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: context.colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: context.colors.onSurfaceVariant),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              text,
              style: TextStyle(
                color: context.colors.onSurfaceVariant,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Collapsed raw format pool: codec, container and kind per row.
class _MoreFormatsSection extends StatelessWidget {
  final List<MediaFormatOption> options;

  const _MoreFormatsSection({required this.options});

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: EdgeInsets.zero,
        iconColor: context.colors.primary,
        collapsedIconColor: context.colors.onSurfaceVariant,
        title: Text(
          tr(context, 'المزيد من الصيغ (${options.length})'),
          style: TextStyle(
            color: context.colors.onSurface,
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
        children: [
          for (final option in options) _MoreFormatRow(option: option),
        ],
      ),
    );
  }
}

class _MoreFormatRow extends StatelessWidget {
  final MediaFormatOption option;

  const _MoreFormatRow({required this.option});

  @override
  Widget build(BuildContext context) {
    final isAudio = option.mediaKind == MediaTrackKind.audio;
    final kind = isAudio
        ? 'صوت'
        : option.needsMux
        ? 'فيديو فقط (دمج)'
        : 'فيديو + صوت';
    final meta = [
      option.extension.toUpperCase(),
      if ((option.codec ?? '').isNotEmpty) option.codec!,
      tr(context, kind),
      if (option.bitrateBps != null)
        '${(option.bitrateBps! / 1000).round()} kbps',
      if (option.estimatedBytes != null)
        '~${_FormatSelectorSheetState._formatBytes(context, option.estimatedBytes!)}',
    ].join(' • ');
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        isAudio ? Icons.audiotrack_rounded : Icons.movie_rounded,
        size: 18,
        color: option.isSupported
            ? context.colors.primary
            : context.colors.outline,
      ),
      title: Text(
        tr(context, option.label),
        style: TextStyle(color: context.colors.onSurface, fontSize: 13),
      ),
      subtitle: Text(
        meta,
        style: TextStyle(color: context.colors.onSurfaceVariant, fontSize: 11),
      ),
    );
  }
}
