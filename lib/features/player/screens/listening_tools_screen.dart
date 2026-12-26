import 'package:flutter/material.dart' hide Text;

import 'package:voxa/app/localization/localized_text.dart';
import 'package:provider/provider.dart';

import '../../../app/theme/app_colors.dart';
import '../../../providers/player_provider.dart';

class ListeningToolsScreen extends StatelessWidget {
  const ListeningToolsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerProvider>();
    final hasTrack = player.current != null;
    return Scaffold(
      backgroundColor: context.colors.surface,
      appBar: AppBar(title: const Text('أدوات الاستماع')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          _SectionLabel('سرعة التشغيل'),
          _Card(
            children: [
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.speed_rounded,
                          color: context.colors.onSurfaceVariant,
                          size: 22,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'سرعة التشغيل',
                            style: TextStyle(
                              color: context.colors.onSurface,
                              fontSize: 15,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          formatPlaybackSpeed(player.speed),
                          textDirection: TextDirection.ltr,
                          style: TextStyle(
                            color: context.colors.primary,
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                            fontFamily: 'IBMPlexMono',
                          ),
                        ),
                      ],
                    ),
                    Slider(
                      value: player.speed.clamp(
                        PlayerProvider.minSpeed,
                        PlayerProvider.maxSpeed,
                      ),
                      min: PlayerProvider.minSpeed,
                      max: PlayerProvider.maxSpeed,
                      divisions: 30,
                      label: formatPlaybackSpeed(player.speed),
                      onChanged: (value) {
                        player.setSpeed(value);
                      },
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final preset in PlayerProvider.speedPresets)
                          ChoiceChip(
                            label: Text(
                              formatPlaybackSpeed(preset),
                              textDirection: TextDirection.ltr,
                            ),
                            selected: (player.speed - preset).abs() < 0.001,
                            onSelected: (_) => player.setSpeed(preset),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          _SectionLabel('تكرار A-B'),
          _Card(
            children: [
              Padding(
                padding: const EdgeInsets.all(14),
                child: !hasTrack
                    ? Text(
                        'اختر مقطعًا من المكتبة أولًا.',
                        style: TextStyle(
                          color: context.colors.onSurfaceVariant,
                          fontSize: 13,
                        ),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: _PointTile(
                                  label: 'النقطة A',
                                  value: player.abStart,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: _PointTile(
                                  label: 'النقطة B',
                                  value: player.abEnd,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                onPressed: () {
                                  if (!player.setAbStart()) {
                                    _snack(
                                      context,
                                      'اختر مقطعًا من المكتبة أولًا.',
                                    );
                                  }
                                },
                                icon: const Icon(
                                  Icons.first_page_rounded,
                                  size: 18,
                                ),
                                label: const Text('تعيين A'),
                              ),
                              OutlinedButton.icon(
                                onPressed: () {
                                  final ok = player.setAbEnd();
                                  if (ok) return;
                                  _snack(
                                    context,
                                    player.abStart != null
                                        ? 'يجب أن تكون النقطة B بعد النقطة A.'
                                        : 'حدد النقطة A أولًا.',
                                  );
                                },
                                icon: const Icon(
                                  Icons.last_page_rounded,
                                  size: 18,
                                ),
                                label: const Text('تعيين B'),
                              ),
                              if (player.abRepeatActive)
                                TextButton.icon(
                                  onPressed: player.clearAbRepeat,
                                  icon: const Icon(
                                    Icons.close_rounded,
                                    size: 18,
                                  ),
                                  label: const Text('إلغاء تكرار A-B'),
                                ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Text(
                            player.abRepeatActive
                                ? 'تكرار A-B نشط'
                                : 'حدد النقطتين A و B لبدء التكرار.',
                            style: TextStyle(
                              color: player.abRepeatActive
                                  ? context.colors.primary
                                  : context.colors.onSurfaceVariant,
                              fontSize: 13,
                              fontWeight: player.abRepeatActive
                                  ? FontWeight.w500
                                  : FontWeight.w400,
                            ),
                          ),
                        ],
                      ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          _SectionLabel('الإشارات المرجعية'),
          _Card(
            children: [
              Padding(
                padding: const EdgeInsets.all(14),
                child: !hasTrack
                    ? Text(
                        'اختر مقطعًا من المكتبة أولًا.',
                        style: TextStyle(
                          color: context.colors.onSurfaceVariant,
                          fontSize: 13,
                        ),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'أضف إشارة مرجعية عند الموضع الحالي للعودة إليه بسرعة.',
                            style: TextStyle(
                              color: context.colors.onSurfaceVariant,
                              fontSize: 13,
                              height: 1.5,
                            ),
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              onPressed: () async {
                                final added = await player.addBookmark();
                                if (!context.mounted) return;
                                _snack(
                                  context,
                                  added ? 'تمت إضافة الإشارة المرجعية.' : 'توجد إشارة مرجعية عند هذا الموضع بالفعل.',
                                );
                              },
                              icon: const Icon(Icons.bookmark_add_outlined),
                              label: const Text('إضافة إشارة مرجعية'),
                            ),
                          ),
                          const SizedBox(height: 12),
                          if (player.bookmarks.isEmpty)
                            Text(
                              'لا توجد إشارات مرجعية لهذا المقطع.',
                              style: TextStyle(
                                color: context.colors.onSurfaceVariant,
                                fontSize: 13,
                              ),
                            )
                          else
                            for (final bookmark in player.bookmarks)
                              _BookmarkRow(
                                key: ValueKey<int>(bookmark.inMilliseconds),
                                position: bookmark,
                                onJump: () => player.jumpToBookmark(bookmark),
                                onDelete: () async {
                                  await player.removeBookmark(bookmark);
                                  if (!context.mounted) return;
                                  _snack(context, 'تم حذف الإشارة المرجعية.');
                                },
                              ),
                        ],
                      ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String text;

  const _SectionLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(bottom: 8, start: 4),
      child: Text(
        text,
        style: TextStyle(
          color: context.colors.onSurfaceVariant,
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  final List<Widget> children;

  const _Card({required this.children});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.colors.surfaceContainer,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}

class _PointTile extends StatelessWidget {
  final String label;
  final Duration? value;

  const _PointTile({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final hasValue = value != null;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: context.colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: hasValue
              ? context.colors.primary
              : context.colors.outlineVariant,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: context.colors.onSurfaceVariant,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              hasValue ? _fmt(value!) : '--:--',
              textDirection: TextDirection.ltr,
              style: TextStyle(
                color: context.colors.onSurface,
                fontSize: 18,
                fontWeight: FontWeight.w500,
                fontFamily: 'IBMPlexMono',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BookmarkRow extends StatelessWidget {
  final Duration position;
  final VoidCallback onJump;
  final VoidCallback onDelete;

  const _BookmarkRow({
    super.key,
    required this.position,
    required this.onJump,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(Icons.bookmark_rounded, size: 20, color: context.colors.primary),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            _fmt(position),
            textDirection: TextDirection.ltr,
            style: TextStyle(
              color: context.colors.onSurface,
              fontSize: 15,
              fontFamily: 'IBMPlexMono',
            ),
          ),
        ),
        IconButton(
          tooltip: tr(context, 'الانتقال إلى الإشارة المرجعية'),
          onPressed: onJump,
          icon: Icon(Icons.play_arrow_rounded, color: context.colors.primary),
        ),
        IconButton(
          tooltip: tr(context, 'حذف الإشارة المرجعية'),
          onPressed: onDelete,
          icon: Icon(
            Icons.delete_outline_rounded,
            color: context.colors.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

void _snack(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      duration: const Duration(seconds: 2),
      persist: false,
      content: Text(tr(context, message)),
    ),
  );
}

String _fmt(Duration d) {
  final total = d.inSeconds;
  final h = total ~/ 3600;
  final m = ((total % 3600) ~/ 60).toString().padLeft(2, '0');
  final s = (total % 60).toString().padLeft(2, '0');
  if (h > 0) return '$h:$m:$s';
  return '$m:$s';
}
