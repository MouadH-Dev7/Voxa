import 'package:flutter/material.dart' hide Text;

import 'package:voxa/app/localization/localized_text.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../app/theme/app_colors.dart';
import '../models/video_classification.dart';
import '../models/video_item.dart';
import '../models/video_organization_override.dart';
import '../providers/video_organization_provider.dart';

Future<void> showVideoClassificationEditor(
  BuildContext context,
  VideoItem video,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.colors.surfaceContainerHigh,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (_) => _VideoClassificationEditor(video: video),
  );
}

class _VideoClassificationEditor extends StatefulWidget {
  final VideoItem video;

  const _VideoClassificationEditor({required this.video});

  @override
  State<_VideoClassificationEditor> createState() =>
      _VideoClassificationEditorState();
}

class _VideoClassificationEditorState
    extends State<_VideoClassificationEditor> {
  late VideoClassificationType _type;
  late final TextEditingController _title;
  late final TextEditingController _year;
  late final TextEditingController _series;
  late final TextEditingController _season;
  late final TextEditingController _episode;
  late final TextEditingController _episodeTitle;
  late final List<String> _existingSeries;
  late final bool _hasOverride;
  String? _error;

  @override
  void initState() {
    super.initState();
    final organization = context.read<VideoOrganizationProvider>();
    final automatic =
        organization.result.classificationFor(widget.video.id) ??
        VideoClassification(
          videoId: widget.video.id,
          type: VideoClassificationType.unclassified,
          confidence: 0,
          normalizedTitle: '',
          displayTitle: widget.video.effectiveTitle,
        );
    final override = organization.overrideFor(widget.video.id);
    _hasOverride = override != null;
    _type = override?.type ?? automatic.type;
    _title = TextEditingController(
      text: override?.title ?? automatic.displayTitle,
    );
    _year = TextEditingController(
      text: '${override?.releaseYear ?? automatic.releaseYear ?? ''}',
    );
    _series = TextEditingController(
      text: override?.seriesTitle ?? automatic.seriesTitle ?? '',
    );
    _season = TextEditingController(
      text: '${override?.seasonNumber ?? automatic.seasonNumber ?? ''}',
    );
    _episode = TextEditingController(
      text: '${override?.episodeNumber ?? automatic.episodeNumber ?? ''}',
    );
    _episodeTitle = TextEditingController(
      text: override?.episodeTitle ?? automatic.episodeTitle ?? '',
    );
    _existingSeries = organization.result.series
        .map((s) => s.title)
        .toList(growable: false);
  }

  @override
  void dispose() {
    _title.dispose();
    _year.dispose();
    _series.dispose();
    _season.dispose();
    _episode.dispose();
    _episodeTitle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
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
                'تنظيم الفيديو',
                style: TextStyle(
                  color: context.colors.onSurface,
                  fontSize: 18,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                widget.video.effectiveTitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: context.colors.onSurfaceVariant,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _TypeChip(
                    label: 'فيلم',
                    icon: Icons.movie_rounded,
                    selected: _type == VideoClassificationType.movie,
                    onTap: () =>
                        setState(() => _type = VideoClassificationType.movie),
                  ),
                  _TypeChip(
                    label: 'حلقة من مسلسل',
                    icon: Icons.tv_rounded,
                    selected: _type == VideoClassificationType.seriesEpisode,
                    onTap: () => setState(
                      () => _type = VideoClassificationType.seriesEpisode,
                    ),
                  ),
                  _TypeChip(
                    label: 'غير مصنف',
                    icon: Icons.help_outline_rounded,
                    selected: _type == VideoClassificationType.unclassified,
                    onTap: () => setState(
                      () => _type = VideoClassificationType.unclassified,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (_type == VideoClassificationType.movie) ...[
                _field(
                  _title,
                  'عنوان الفيلم',
                  fieldKey: const Key('video-editor-title'),
                ),
                const SizedBox(height: 10),
                _field(
                  _year,
                  'سنة الإصدار (اختياري)',
                  fieldKey: const Key('video-editor-year'),
                  keyboardType: TextInputType.number,
                  digitsOnly: true,
                ),
              ],
              if (_type == VideoClassificationType.seriesEpisode) ...[
                _field(
                  _series,
                  'اسم المسلسل',
                  fieldKey: const Key('video-editor-series'),
                ),
                if (_existingSeries.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final name in _existingSeries)
                        ActionChip(
                          label: Text(name),
                          onPressed: () => setState(() {
                            _series.text = name;
                          }),
                          backgroundColor: context.colors.surfaceContainer,
                          side: BorderSide(
                            color: context.colors.outlineVariant,
                          ),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _field(
                        _season,
                        'الموسم',
                        fieldKey: const Key('video-editor-season'),
                        keyboardType: TextInputType.number,
                        digitsOnly: true,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _field(
                        _episode,
                        'الحلقة',
                        fieldKey: const Key('video-editor-episode'),
                        keyboardType: TextInputType.number,
                        digitsOnly: true,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _field(
                  _episodeTitle,
                  'عنوان الحلقة (اختياري)',
                  fieldKey: const Key('video-editor-episode-title'),
                ),
              ],
              if (_type == VideoClassificationType.unclassified)
                Padding(
                  padding: EdgeInsets.symmetric(vertical: 6),
                  child: Text(
                    'سيبقى الفيديو في قسم «غير مصنف» ويمكنك تنظيمه لاحقًا.',
                    style: TextStyle(
                      color: context.colors.onSurfaceVariant,
                      fontSize: 13,
                      height: 1.5,
                    ),
                  ),
                ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: TextStyle(color: context.colors.error, fontSize: 12),
                ),
              ],
              const SizedBox(height: 14),
              Row(
                children: [
                  if (_hasOverride)
                    OutlinedButton.icon(
                      onPressed: () async {
                        await context
                            .read<VideoOrganizationProvider>()
                            .clearOverride(widget.video.id);
                        if (context.mounted) Navigator.pop(context);
                      },
                      icon: const Icon(Icons.restart_alt_rounded, size: 17),
                      label: const Text('إعادة تعيين'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: context.colors.onSurfaceVariant,
                        side: BorderSide(color: context.colors.outlineVariant),
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('إلغاء'),
                  ),
                  const SizedBox(width: 4),
                  FilledButton(onPressed: _save, child: const Text('حفظ')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    Key? fieldKey,
    TextInputType? keyboardType,
    bool digitsOnly = false,
  }) {
    return TextField(
      key: fieldKey,
      controller: controller,
      keyboardType: keyboardType,
      inputFormatters: digitsOnly
          ? [FilteringTextInputFormatter.digitsOnly]
          : null,
      style: TextStyle(color: context.colors.onSurface, fontSize: 13),
      decoration: InputDecoration(
        labelText: tr(context, label),
        labelStyle: TextStyle(
          color: context.colors.onSurfaceVariant,
          fontSize: 13,
        ),
        filled: true,
        fillColor: context.colors.surfaceContainer,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 10,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: context.colors.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: context.colors.primary),
        ),
      ),
    );
  }

  Future<void> _save() async {
    final title = _title.text.trim();
    final yearText = _year.text.trim();
    final year = yearText.isEmpty ? null : int.tryParse(yearText);
    final series = _series.text.trim();
    final season = _season.text.trim().isEmpty
        ? null
        : int.tryParse(_season.text.trim());
    final episode = _episode.text.trim().isEmpty
        ? null
        : int.tryParse(_episode.text.trim());

    if (_type == VideoClassificationType.movie) {
      if (title.isEmpty) {
        setState(() => _error = 'أدخل عنوان الفيلم.');
        return;
      }
      if (yearText.isNotEmpty &&
          (year == null || year < 1888 || year > DateTime.now().year + 1)) {
        setState(() => _error = 'سنة الإصدار غير صالحة.');
        return;
      }
    }
    if (_type == VideoClassificationType.seriesEpisode) {
      if (series.isEmpty) {
        setState(() => _error = 'أدخل اسم المسلسل.');
        return;
      }
      if (season != null && season < 0) {
        setState(() => _error = 'رقم الموسم غير صالح.');
        return;
      }
      if (episode != null && episode < 0) {
        setState(() => _error = 'رقم الحلقة غير صالح.');
        return;
      }
    }

    final override = VideoOrganizationOverride(
      videoId: widget.video.id,
      type: _type,
      title: switch (_type) {
        VideoClassificationType.movie => title,
        VideoClassificationType.seriesEpisode =>
          _episodeTitle.text.trim().isEmpty ? null : _episodeTitle.text.trim(),
        VideoClassificationType.unclassified => null,
      },
      seriesTitle: _type == VideoClassificationType.seriesEpisode
          ? series
          : null,
      seasonNumber: _type == VideoClassificationType.seriesEpisode
          ? season
          : null,
      episodeNumber: _type == VideoClassificationType.seriesEpisode
          ? episode
          : null,
      episodeTitle: _type == VideoClassificationType.seriesEpisode
          ? (_episodeTitle.text.trim().isEmpty
                ? null
                : _episodeTitle.text.trim())
          : null,
      releaseYear: _type == VideoClassificationType.movie ? year : null,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    await context.read<VideoOrganizationProvider>().setOverride(override);
    if (mounted) Navigator.pop(context);
  }
}

class _TypeChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _TypeChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      selected: selected,
      onSelected: (_) => onTap(),
      avatar: Icon(
        icon,
        size: 16,
        color: selected
            ? context.colors.primary
            : context.colors.onSurfaceVariant,
      ),
      label: Text(label),
      labelStyle: TextStyle(
        color: selected ? context.colors.primary : context.colors.onSurface,
        fontSize: 13,
        fontWeight: FontWeight.w500,
      ),
      selectedColor: context.colors.primaryContainer.withValues(alpha: 0.25),
      backgroundColor: context.colors.surfaceContainer,
      side: BorderSide(
        color: selected
            ? context.colors.primary
            : context.colors.outlineVariant,
      ),
      showCheckmark: false,
    );
  }
}
