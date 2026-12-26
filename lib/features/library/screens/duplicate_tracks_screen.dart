import 'package:flutter/material.dart' hide Text;

import 'package:provider/provider.dart';
import 'package:voxa/app/localization/localized_text.dart';

import '../../../app/theme/app_colors.dart';
import '../../../core/services/library_path_utils.dart';
import '../../../data/models/models.dart';
import '../../../providers/library_provider.dart';
import '../../../providers/playlists_provider.dart';
import '../utils/library_query.dart';

class DuplicateTracksScreen extends StatefulWidget {
  const DuplicateTracksScreen({super.key});

  @override
  State<DuplicateTracksScreen> createState() => _DuplicateTracksScreenState();
}

class _DuplicateTracksScreenState extends State<DuplicateTracksScreen> {
  final Map<String, int> _selectedKeep = <String, int>{};
  String? _busyKey;

  PlaylistsProvider? _maybePlaylists(BuildContext context) {
    try {
      return context.read<PlaylistsProvider>();
    } catch (_) {
      return null;
    }
  }

  int _keeperIdFor(DuplicateGroup group) {
    final saved = _selectedKeep[group.key];
    if (saved != null && group.tracks.any((t) => t.id == saved)) {
      return saved;
    }
    return group.tracks.first.id;
  }

  Future<void> _mergeGroup(DuplicateGroup group) async {
    if (_busyKey != null) return;
    final library = context.read<LibraryProvider>();
    final playlists = _maybePlaylists(context);
    final keeperId = _keeperIdFor(group);
    final keeper = group.tracks.firstWhere(
      (t) => t.id == keeperId,
      orElse: () => group.tracks.first,
    );
    final removed = group.tracks.where((t) => t.id != keeperId).toList();
    setState(() => _busyKey = group.key);
    try {
      final merged = await library.mergeDuplicateGroup(group, keep: keeper);
      if (!mounted) return;
      if (merged != null) {
        for (final track in removed) {
          await playlists?.replaceTrackId(track.id, merged.id);
        }
        if (!mounted) return;
        setState(() => _selectedKeep.remove(group.key));
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 2),
            persist: false,
            content: Text(tr(context, 'تم دمج الملفات المكررة.')),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busyKey = null);
    }
  }

  Future<void> _mergeAll() async {
    if (_busyKey != null) return;
    final library = context.read<LibraryProvider>();
    final playlists = _maybePlaylists(context);
    final snapshot = List<DuplicateGroup>.of(library.duplicateGroups);
    if (snapshot.isEmpty) return;
    final replacements = <(int, int)>[
      for (final group in snapshot)
        for (final track in group.tracks.skip(1))
          (track.id, group.tracks.first.id),
    ];
    setState(() => _busyKey = 'all');
    try {
      final count = await library.mergeAllDuplicateGroups();
      if (!mounted) return;
      for (final (fromId, toId) in replacements) {
        await playlists?.replaceTrackId(fromId, toId);
      }
      if (!mounted) return;
      setState(_selectedKeep.clear);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          persist: false,
          content: Text(
            count > 0
                ? tr(context, 'تم دمج الملفات المكررة.')
                : tr(context, 'لا توجد ملفات مكررة'),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busyKey = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryProvider>();
    final groups = library.duplicateGroups;
    final busy = _busyKey != null || library.loading;
    return Scaffold(
      backgroundColor: context.colors.surface,
      appBar: AppBar(
        title: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.3,
          child: const Text('الملفات المكررة'),
        ),
        actions: [
          if (groups.isNotEmpty)
            IconButton(
              tooltip: tr(context, 'دمج الكل'),
              onPressed: busy ? null : _mergeAll,
              icon: Icon(
                Icons.merge_type_rounded,
                color: context.colors.primary,
              ),
            ),
        ],
      ),
      body: groups.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.check_circle_outline_rounded,
                      size: 52,
                      color: context.colors.primary,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'لا توجد ملفات مكررة',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: context.colors.onSurface,
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'لم يتم العثور على ملفات صوتية مكررة في المكتبة.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: context.colors.onSurfaceVariant,
                        fontSize: 13,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              itemCount: groups.length + 1,
              itemBuilder: (context, i) {
                if (i == 0) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (busy)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: LinearProgressIndicator(
                              minHeight: 2,
                              color: context.colors.primary,
                              backgroundColor:
                                  context.colors.surfaceContainerHigh,
                            ),
                          ),
                        Text(
                          tr(
                            context,
                            'تم العثور على ${groups.length} مجموعة من الملفات المكررة',
                          ),
                          style: TextStyle(
                            color: context.colors.onSurface,
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'الدمج يزيل النسخ المكررة من مكتبة Voxa فقط دون حذف الملفات من الجهاز.',
                          style: TextStyle(
                            color: context.colors.onSurfaceVariant,
                            fontSize: 13,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'اختر النسخة التي تريد الإبقاء عليها ثم اضغط دمج.',
                          style: TextStyle(
                            color: context.colors.onSurfaceVariant,
                            fontSize: 13,
                            height: 1.5,
                          ),
                        ),
                      ],
                    ),
                  );
                }
                final group = groups[i - 1];
                return _DuplicateGroupCard(
                  group: group,
                  selectedId: _keeperIdFor(group),
                  merging: _busyKey == group.key,
                  disabled: busy,
                  onSelect: (id) {
                    setState(() => _selectedKeep[group.key] = id);
                  },
                  onMerge: () => _mergeGroup(group),
                );
              },
            ),
    );
  }
}

class _DuplicateGroupCard extends StatelessWidget {
  final DuplicateGroup group;
  final int selectedId;
  final bool merging;
  final bool disabled;
  final ValueChanged<int> onSelect;
  final VoidCallback onMerge;

  const _DuplicateGroupCard({
    required this.group,
    required this.selectedId,
    required this.merging,
    required this.disabled,
    required this.onSelect,
    required this.onMerge,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: context.colors.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.colors.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
            child: Row(
              children: [
                Icon(
                  Icons.copy_all_rounded,
                  size: 18,
                  color: context.colors.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    tr(context, 'نسخ متعددة (${group.count})'),
                    style: TextStyle(
                      color: context.colors.onSurface,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: context.colors.outlineVariant),
          for (final track in group.tracks)
            _DuplicateTrackTile(
              track: track,
              selected: track.id == selectedId,
              onTap: disabled ? null : () => onSelect(track.id),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: FilledButton.icon(
                onPressed: disabled ? null : onMerge,
                icon: merging
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: context.colors.onPrimary,
                        ),
                      )
                    : const Icon(Icons.merge_type_rounded, size: 18),
                label: const Text('دمج المكرر'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DuplicateTrackTile extends StatelessWidget {
  final Track track;
  final bool selected;
  final VoidCallback? onTap;

  const _DuplicateTrackTile({
    required this.track,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final folder = realFolderPathForTrack(track);
    final format = trackFormatKey(track).toUpperCase();
    final size = track.fileSizeBytes;
    final meta = <String>[
      track.artistOrUnknown,
      if (format.isNotEmpty && format != 'OTHER') format,
      if (track.duration.inSeconds > 0) _fmtDuration(track.duration),
      if (size != null && size > 0) _fmtBytes(size),
    ].join(' • ');
    return InkWell(
      key: ValueKey<String>('duplicate-track-${track.id}'),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 22,
                color: selected
                    ? context.colors.primary
                    : context.colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    track.titleOrUnknown,
                    autoDirection: true,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.colors.onSurface,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    meta,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.colors.onSurfaceVariant,
                      fontSize: 12,
                    ),
                  ),
                  if (folder != null && folder.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      folder,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.colors.onSurfaceVariant,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _fmtDuration(Duration d) {
  final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  if (d.inHours > 0) return '${d.inHours}:$m:$s';
  return '$m:$s';
}

String _fmtBytes(int bytes) {
  if (bytes >= 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }
  if (bytes >= 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  if (bytes >= 1024) {
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
  }
  return '$bytes B';
}
