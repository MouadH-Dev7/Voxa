import 'package:flutter/material.dart' hide Text;

import 'package:voxa/app/localization/localized_text.dart';

import '../models/video_playback_state.dart';
import '../models/video_player_settings.dart';
import '../models/video_track_info.dart';

import '../../../app/theme/app_colors.dart';

abstract class _SheetScaffold extends StatelessWidget {
  final String title;
  const _SheetScaffold({super.key, required this.title});

  List<Widget> buildRows(BuildContext context);

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.78,
        ),
        child: Material(
          color: context.colors.surfaceContainerLow,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: context.colors.outlineVariant,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: context.colors.onSurface,
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(children: buildRows(context)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class PlaybackSpeedSheet extends _SheetScaffold {
  final double selected;
  final ValueChanged<double> onSelected;

  const PlaybackSpeedSheet({
    super.key,
    required this.selected,
    required this.onSelected,
  }) : super(title: 'سرعة التشغيل');

  @override
  List<Widget> buildRows(BuildContext context) {
    return [
      for (final speed in videoPlaybackSpeeds)
        ListTile(
          leading: Icon(
            speed == selected
                ? Icons.check_circle
                : Icons.radio_button_unchecked,
            color: speed == selected
                ? context.colors.primary
                : context.colors.outline,
          ),
          title: Text(
            '${speed.toStringAsFixed(speed % 1 == 0 ? 1 : 2)}×',
            style: TextStyle(color: context.colors.onSurface),
          ),
          onTap: () {
            onSelected(speed);
            Navigator.pop(context);
          },
        ),
    ];
  }
}

class SubtitleSelectionSheet extends _SheetScaffold {
  final List<VideoSubtitleTrackInfo> tracks;
  final String? selectedId;
  final ValueChanged<String> onSelected;
  final VoidCallback onImport;

  const SubtitleSelectionSheet({
    super.key,
    required this.tracks,
    required this.selectedId,
    required this.onSelected,
    required this.onImport,
  }) : super(title: 'الترجمة');

  @override
  List<Widget> buildRows(BuildContext context) {
    final effective = selectedId ?? 'no';
    final all = <VideoSubtitleTrackInfo>[
      const VideoSubtitleTrackInfo(id: 'no', title: 'إيقاف الترجمة'),
      ...tracks,
    ];
    return [
      for (final track in all)
        ListTile(
          leading: Icon(
            track.id == effective
                ? Icons.check_circle
                : Icons.radio_button_unchecked,
            color: track.id == effective
                ? context.colors.primary
                : context.colors.outline,
          ),
          title: Text(
            track.displayLabel,
            style: TextStyle(color: context.colors.onSurface),
          ),
          subtitle: track.isExternal
              ? Text(
                  'ملف خارجي',
                  style: TextStyle(color: context.colors.onSurfaceVariant),
                )
              : null,
          onTap: () {
            onSelected(track.id);
            Navigator.pop(context);
          },
        ),
      Divider(color: context.colors.outlineVariant),
      ListTile(
        leading: Icon(
          Icons.add_box_outlined,
          color: context.colors.onSurfaceVariant,
        ),
        title: Text(
          'استيراد ملف ترجمة',
          style: TextStyle(color: context.colors.onSurface),
        ),
        subtitle: Text(
          'SRT / ASS / SSA / WebVTT',
          style: TextStyle(color: context.colors.onSurfaceVariant),
        ),
        onTap: () {
          Navigator.pop(context);
          onImport();
        },
      ),
    ];
  }
}

class AudioTrackSelectionSheet extends _SheetScaffold {
  final List<VideoAudioTrackInfo> tracks;
  final String? selectedId;
  final ValueChanged<String> onSelected;

  const AudioTrackSelectionSheet({
    super.key,
    required this.tracks,
    required this.selectedId,
    required this.onSelected,
  }) : super(title: 'المسار الصوتي');

  @override
  List<Widget> buildRows(BuildContext context) {
    final options = <VideoAudioTrackInfo>[
      const VideoAudioTrackInfo(id: 'auto', title: 'تلقائي'),
      ...tracks,
    ];
    final effective = selectedId ?? 'auto';
    return [
      for (final track in options)
        ListTile(
          leading: Icon(
            track.id == effective
                ? Icons.check_circle
                : Icons.radio_button_unchecked,
            color: track.id == effective
                ? context.colors.primary
                : context.colors.outline,
          ),
          title: Text(
            track.displayLabel,
            style: TextStyle(color: context.colors.onSurface),
          ),
          subtitle: track.detailLabel.isEmpty
              ? null
              : Text(
                  track.detailLabel,
                  style: TextStyle(color: context.colors.onSurfaceVariant),
                ),
          onTap: () {
            onSelected(track.id);
            Navigator.pop(context);
          },
        ),
    ];
  }
}

class VideoSettingsSheet extends _SheetScaffold {
  final VideoPlayerSettings settings;
  final ValueChanged<VideoPlayerSettings> onChanged;

  const VideoSettingsSheet({
    super.key,
    required this.settings,
    required this.onChanged,
  }) : super(title: 'إعدادات المشغّل');

  @override
  List<Widget> buildRows(BuildContext context) {
    return [
      _SwitchRow(
        label: 'تمكين الإيماءات',
        value: settings.gesturesEnabled,
        onChanged: (value) =>
            onChanged(settings.copyWith(gesturesEnabled: value)),
      ),
      _SwitchRow(
        label: 'إيماءة السطوع (اليسار)',
        value: settings.brightnessGestureEnabled,
        onChanged: (value) =>
            onChanged(settings.copyWith(brightnessGestureEnabled: value)),
      ),
      _SwitchRow(
        label: 'إيماءة الصوت (اليمين)',
        value: settings.volumeGestureEnabled,
        onChanged: (value) =>
            onChanged(settings.copyWith(volumeGestureEnabled: value)),
      ),
      _SwitchRow(
        label: 'إيماءة التقديم (الأفقية)',
        value: settings.seekGestureEnabled,
        onChanged: (value) =>
            onChanged(settings.copyWith(seekGestureEnabled: value)),
      ),
      ListTile(
        title: Text(
          'حساسية الإيماءات',
          style: TextStyle(color: context.colors.onSurface),
        ),
        subtitle: Slider(
          value: settings.gestureSensitivity,
          min: 0.25,
          max: 3.0,
          divisions: 11,
          label: '${settings.gestureSensitivity.toStringAsFixed(2)}×',
          onChanged: (value) =>
              onChanged(settings.copyWith(gestureSensitivity: value)),
        ),
      ),
      _DropdownRow<int>(
        title: 'إخفاء الأدوات بعد',
        subtitle: '${(settings.controlsHideTimeoutMs / 1000).round()} ثوانٍ',
        value: settings.controlsHideTimeoutMs,
        items: [
          for (final ms in const [2000, 3000, 5000, 8000, 10000])
            DropdownMenuItem<int>(
              value: ms,
              child: Text(
                '${ms ~/ 1000} ث',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: context.colors.onSurface),
              ),
            ),
        ],
        onChanged: (value) {
          if (value != null) {
            onChanged(settings.copyWith(controlsHideTimeoutMs: value));
          }
        },
      ),
      Divider(color: context.colors.outlineVariant),
      _DropdownRow<VideoFitMode>(
        title: 'نسبة الأبعاد',
        value: settings.fitMode,
        items: [
          for (final mode in VideoFitMode.values)
            DropdownMenuItem<VideoFitMode>(
              value: mode,
              child: Text(
                _fitLabel(mode),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: context.colors.onSurface),
              ),
            ),
        ],
        onChanged: (value) {
          if (value != null) onChanged(settings.copyWith(fitMode: value));
        },
      ),
    ];
  }
}

class _DropdownRow<T> extends StatelessWidget {
  final String title;
  final String? subtitle;
  final T value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;

  const _DropdownRow({
    required this.title,
    this.subtitle,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(color: context.colors.onSurface)),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    style: TextStyle(color: context.colors.onSurfaceVariant),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: DropdownButtonHideUnderline(
              child: DropdownButton<T>(
                value: value,
                isDense: true,
                isExpanded: true,
                dropdownColor: context.colors.surfaceContainerLow,
                items: items,
                onChanged: onChanged,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String _fitLabel(VideoFitMode mode) => switch (mode) {
  VideoFitMode.contain => 'احتواء',
  VideoFitMode.cover => 'تغطية',
  VideoFitMode.fitWidth => 'عرض',
  VideoFitMode.fitHeight => 'طول',
};

class _SwitchRow extends StatelessWidget {
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _SwitchRow({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      title: Text(label, style: TextStyle(color: context.colors.onSurface)),
      value: value,
      activeThumbColor: context.colors.primary,
      onChanged: onChanged,
    );
  }
}
