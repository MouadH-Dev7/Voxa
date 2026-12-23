import 'package:flutter/material.dart' hide Text;

import 'package:voxa/app/localization/localized_text.dart';
import 'package:provider/provider.dart';

import '../../../app/theme/app_colors.dart';
import '../../../providers/settings_provider.dart';
import '../../../providers/library_provider.dart';
import '../../equalizer/screens/equalizer_screen.dart';
import '../../import/screens/import_center_screen.dart';
import '../../sleep_timer/screens/sleep_timer_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final lib = context.watch<LibraryProvider>();
    final s = settings.settings;
    final lastScan = lib.loading
        ? tr(context, 'جارٍ الفحص...')
        : '${tr(context, 'آخر فحص')}: '
              '${lib.lastScan != null ? tr(context, _timeAgo(lib.lastScan!)) : tr(context, 'لم يتم بعد')}';

    return Container(
      color: AppColors.surface,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 32),
        children: [
          Text(
            tr(context, 'الإعدادات'),
            style: const TextStyle(
              color: AppColors.onSurface,
              fontSize: 26,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            tr(context, 'خصص تجربتك في Voxa'),
            style: const TextStyle(
              color: AppColors.onSurfaceVariant,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 20),

          _SectionLabel(tr(context, 'المظهر')),
          _Card(
            children: [
              Padding(
                padding: const EdgeInsets.all(14),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _ThemeChip(
                      icon: Icons.dark_mode_rounded,
                      label: tr(context, 'داكن'),
                      selected: settings.appearanceMode == 'dark',
                      onTap: () => settings.setAppearanceMode('dark'),
                    ),
                    _ThemeChip(
                      icon: Icons.light_mode_rounded,
                      label: tr(context, 'فاتح'),
                      selected: settings.appearanceMode == 'light',
                      onTap: () => settings.setAppearanceMode('light'),
                    ),
                    _ThemeChip(
                      icon: Icons.brightness_auto_rounded,
                      label: tr(context, 'النظام'),
                      selected: settings.appearanceMode == 'system',
                      onTap: () => settings.setAppearanceMode('system'),
                    ),
                    _ThemeChip(
                      icon: Icons.contrast_rounded,
                      label: tr(context, 'أسود نقي (AMOLED)'),
                      selected: settings.appearanceMode == 'amoled',
                      onTap: () => settings.setAppearanceMode('amoled'),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 18),
          _SectionLabel(tr(context, 'تشغيل الصوت')),
          _Card(
            children: [
              _NavTile(
                icon: Icons.graphic_eq,
                title: tr(context, 'معدل الصوت (Equalizer)'),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const EqualizerScreen()),
                ),
              ),
              _NavTile(
                icon: Icons.bedtime,
                title: tr(context, 'مؤقت النوم'),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const SleepTimerScreen()),
                ),
              ),
            ],
          ),

          const SizedBox(height: 18),
          _SectionLabel(tr(context, 'مكتبة الملفات')),
          _Card(
            children: [
              _NavTile(
                icon: Icons.download_rounded,
                title: tr(context, 'مركز استيراد الوسائط'),
                subtitle: tr(
                  context,
                  'معاينة الروابط والملفات وإدارة التنزيلات',
                ),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const ImportCenterScreen()),
                ),
              ),
              _NavTile(
                icon: Icons.folder_open,
                title: tr(context, 'فحص مجلدات الصوت والوسائط'),
                subtitle: lastScan,
                onTap: lib.loading ? null : lib.refresh,
              ),
              _Tile(
                icon: Icons.audio_file,
                title: tr(context, 'الصيغ المدعومة'),
                trailing: const Text(
                  'MP3, M4A, WAV, FLAC, AAC, OGG',
                  style: TextStyle(
                    color: AppColors.onSurfaceVariant,
                    fontSize: 12,
                  ),
                ),
              ),
              _Tile(
                icon: Icons.storage,
                title: tr(context, 'الفهرس المحلي'),
                trailing: Text(
                  tr(context, '${lib.tracks.length} ملف'),
                  style: const TextStyle(
                    color: AppColors.onSurfaceVariant,
                    fontSize: 13,
                    fontFamily: 'IBMPlexMono',
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 18),
          _SectionLabel(tr(context, 'الاستيراد')),
          _Card(
            children: [
              _SwitchTile(
                icon: Icons.share_rounded,
                title: tr(context, 'بدء الاستيراد تلقائياً عند المشاركة'),
                subtitle: tr(context, 'عند الإيقاف يُفتح المركز بالرابط فقط'),
                value: s.importAutoStartOnShare,
                onChanged: (v) => settings.setImportAutoStartOnShare(v),
              ),
              _SwitchTile(
                icon: Icons.folder_rounded,
                title: tr(context, 'حفظ الصوت في مجلد Music المشترك'),
                subtitle: tr(context, 'عند الإيقاف يُحفظ في مجلد Voxa الخاص'),
                value: s.importSaveToSharedMusic,
                onChanged: (v) => settings.setImportSaveToSharedMusic(v),
              ),
              _SwitchTile(
                icon: Icons.smart_display_rounded,
                title: tr(context, 'تفعيل تنزيل YouTube (تجريبي)'),
                subtitle: tr(
                  context,
                  'يستخرج مسارات الصوت/الفيديو المتاحة؛ قد تختلف الإتاحة حسب قيود المصدر',
                ),
                value: s.importEnableYoutubeDownload,
                onChanged: (v) => settings.setImportEnableYoutubeDownload(v),
              ),
              _Tile(
                icon: Icons.video_collection_rounded,
                title: tr(context, 'عدد تنزيلات الفيديو المتزامنة'),
                trailing: _NumberDropdown(
                  value: s.importMaxConcurrentVideos.clamp(1, 4),
                  options: const [1, 2, 3, 4],
                  onChanged: settings.setImportMaxConcurrentVideos,
                ),
              ),
              _Tile(
                icon: Icons.audiotrack_rounded,
                title: tr(context, 'عدد تنزيلات الصوت المتزامنة'),
                trailing: _NumberDropdown(
                  value: s.importMaxConcurrentAudios.clamp(1, 3),
                  options: const [1, 2, 3],
                  onChanged: settings.setImportMaxConcurrentAudios,
                ),
              ),
            ],
          ),

          const SizedBox(height: 18),
          _SectionLabel(tr(context, 'عام')),
          _Card(
            children: [
              _Tile(
                icon: Icons.language,
                title: tr(context, 'اللغة'),
                trailing: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    isExpanded: true,
                    value:
                        const {
                          'ar',
                          'en',
                          'fr',
                          'system',
                        }.contains(s.languageCode)
                        ? s.languageCode
                        : 'ar',
                    dropdownColor: AppColors.surfaceContainerHigh,
                    style: const TextStyle(
                      color: AppColors.onSurface,
                      fontSize: 13,
                    ),
                    selectedItemBuilder: (context) => [
                      for (final label in [
                        tr(context, 'العربية (RTL)'),
                        'English',
                        'Français',
                        tr(context, 'النظام'),
                      ])
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    items: [
                      DropdownMenuItem(
                        value: 'ar',
                        child: Text(tr(context, 'العربية (RTL)')),
                      ),
                      const DropdownMenuItem(
                        value: 'en',
                        child: Text('English'),
                      ),
                      const DropdownMenuItem(
                        value: 'fr',
                        child: Text('Français'),
                      ),
                      DropdownMenuItem(
                        value: 'system',
                        child: Text(tr(context, 'النظام')),
                      ),
                    ],
                    onChanged: (v) {
                      if (v != null) settings.setLanguage(v);
                    },
                  ),
                ),
              ),
              _SwitchTile(
                icon: Icons.vibration_rounded,
                title: tr(context, 'الاهتزاز'),
                value: s.hapticsEnabled,
                onChanged: (v) => settings.setHapticsEnabled(v),
              ),
              _SwitchTile(
                icon: Icons.animation_rounded,
                title: tr(context, 'تقليل الحركة'),
                value: s.reduceAnimations,
                onChanged: (v) => settings.setReduceAnimations(v),
              ),
            ],
          ),

          const SizedBox(height: 18),
          _SectionLabel(tr(context, 'حول التطبيق')),
          _Card(
            children: [
              _Tile(
                icon: Icons.privacy_tip_outlined,
                title: tr(context, 'الخصوصية (محلي 100%)'),
                trailing: const Icon(
                  Icons.verified_user,
                  color: AppColors.success,
                  size: 20,
                ),
              ),
              _Tile(
                icon: Icons.info_outline,
                title: tr(context, 'عن تطبيق Voxa'),
                trailing: const Text(
                  'v1.0.0',
                  style: TextStyle(
                    color: AppColors.onSurfaceVariant,
                    fontSize: 13,
                    fontFamily: 'IBMPlexMono',
                  ),
                ),
              ),
            ],
          ),

          if (lib.error != null) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.errorContainer.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '${tr(context, 'خطأ في الفحص')}: ${lib.error}',
                style: const TextStyle(color: AppColors.error, fontSize: 12),
              ),
            ),
          ],
        ],
      ),
    );
  }

  static String _timeAgo(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'الآن';
    if (d.inMinutes < 60) return 'قبل ${d.inMinutes} دقيقة';
    if (d.inHours < 24) return 'قبل ${d.inHours} ساعة';
    return 'قبل ${d.inDays} يوم';
  }
}

class _SectionLabel extends StatelessWidget {
  final String text;
  const _SectionLabel(this.text);
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.only(bottom: 8, start: 4),
    child: Text(
      text,
      style: const TextStyle(
        color: AppColors.onSurfaceVariant,
        fontSize: 13,
        fontWeight: FontWeight.w500,
      ),
    ),
  );
}

class _Card extends StatelessWidget {
  final List<Widget> children;
  const _Card({required this.children});
  @override
  Widget build(BuildContext context) {
    // Material is the painted surface so the InkWell in _NavTile paints its
    // ripple on this card instead of behind it.
    return Material(
      color: AppColors.surfaceContainer,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (int i = 0; i < children.length; i++) ...[
            children[i],
            if (i != children.length - 1)
              const Divider(height: 1, color: AppColors.outlineVariant),
          ],
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  final IconData icon;
  final String title;
  final Widget? trailing;
  const _Tile({required this.icon, required this.title, this.trailing});
  @override
  Widget build(BuildContext context) {
    final titleText = Text(
      title,
      style: const TextStyle(color: AppColors.onSurface, fontSize: 15),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (trailing == null || constraints.maxWidth >= 340) {
            return Row(
              children: [
                Icon(icon, color: AppColors.onSurfaceVariant, size: 22),
                const SizedBox(width: 12),
                Expanded(flex: trailing == null ? 1 : 2, child: titleText),
                if (trailing != null) ...[
                  const SizedBox(width: 8),
                  Flexible(
                    flex: 3,
                    child: Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: trailing!,
                    ),
                  ),
                ],
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(icon, color: AppColors.onSurfaceVariant, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    titleText,
                    const SizedBox(height: 8),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: trailing!,
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SwitchTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  const _SwitchTile({
    required this.icon,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(
        children: [
          Icon(icon, color: AppColors.onSurfaceVariant, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: AppColors.onSurface,
                    fontSize: 15,
                  ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    style: const TextStyle(
                      color: AppColors.onSurfaceVariant,
                      fontSize: 13,
                      height: 1.55,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Switch(
            value: value,
            onChanged: onChanged,
            activeThumbColor: AppColors.onPrimary,
            activeTrackColor: AppColors.primary,
          ),
        ],
      ),
    );
  }
}

class _NavTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  const _NavTile({
    required this.icon,
    required this.title,
    this.subtitle,
    this.onTap,
  });
  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Icon(icon, color: AppColors.onSurfaceVariant, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: AppColors.onSurface,
                      fontSize: 15,
                    ),
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      style: const TextStyle(
                        color: AppColors.onSurfaceVariant,
                        fontSize: 13,
                        height: 1.55,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              Directionality.of(context) == TextDirection.rtl
                  ? Icons.chevron_left
                  : Icons.chevron_right,
              color: AppColors.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

class _NumberDropdown extends StatelessWidget {
  final int value;
  final List<int> options;
  final ValueChanged<int> onChanged;
  const _NumberDropdown({
    required this.value,
    required this.options,
    required this.onChanged,
  });
  @override
  Widget build(BuildContext context) {
    final current = options.contains(value) ? value : options.first;
    return DropdownButtonHideUnderline(
      child: DropdownButton<int>(
        value: current,
        isDense: true,
        dropdownColor: AppColors.surfaceContainerHigh,
        style: const TextStyle(color: AppColors.onSurface, fontSize: 13),
        items: [
          for (final option in options)
            DropdownMenuItem<int>(
              value: option,
              child: Text('$option', textDirection: TextDirection.ltr),
            ),
        ],
        onChanged: (next) {
          if (next != null) onChanged(next);
        },
      ),
    );
  }
}

class _ThemeChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _ThemeChip({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected
          ? AppColors.primaryContainer
          : AppColors.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                selected ? Icons.check_circle_rounded : icon,
                size: 18,
                color: selected
                    ? AppColors.primary
                    : AppColors.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  style: TextStyle(
                    color: selected
                        ? AppColors.onSurface
                        : AppColors.onSurfaceVariant,
                    fontWeight: FontWeight.w500,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
