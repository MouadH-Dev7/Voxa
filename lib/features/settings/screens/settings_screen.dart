import 'package:flutter/material.dart' hide Text;

import 'package:voxa/app/localization/localized_text.dart';
import 'package:provider/provider.dart';

import '../../../app/theme/app_colors.dart';
import '../../../core/widgets/confirm_dialog.dart';
import '../../../providers/settings_provider.dart';
import '../../../providers/library_provider.dart';
import '../../import/screens/import_center_screen.dart';
import 'about_screens.dart';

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
      color: context.colors.surface,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 32),
        children: [
          Text(
            tr(context, 'الإعدادات'),
            style: TextStyle(
              color: context.colors.onSurface,
              fontSize: 26,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            tr(context, 'خصص تجربتك في Voxa'),
            style: TextStyle(
              color: context.colors.onSurfaceVariant,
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
                trailing: Text(
                  'MP3, M4A, WAV, FLAC, AAC, OGG',
                  style: TextStyle(
                    color: context.colors.onSurfaceVariant,
                    fontSize: 12,
                  ),
                ),
              ),
              _Tile(
                icon: Icons.storage,
                title: tr(context, 'الفهرس المحلي'),
                trailing: Text(
                  tr(context, '${lib.tracks.length} ملف'),
                  style: TextStyle(
                    color: context.colors.onSurfaceVariant,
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
                    dropdownColor: context.colors.surfaceContainerHigh,
                    style: TextStyle(
                      color: context.colors.onSurface,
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
              _NavTile(
                icon: Icons.restart_alt_rounded,
                title: tr(context, 'إعادة ضبط الإعدادات'),
                subtitle: tr(
                  context,
                  'يعيد الإعدادات للافتراضي دون حذف مكتبتك أو قوائمك',
                ),
                onTap: () async {
                  final confirmed = await showConfirmDialog(
                    context,
                    title: 'إعادة ضبط الإعدادات',
                    message: 'سيتم إعادة جميع الإعدادات إلى القيم الافتراضية دون المساس بالملفات أو المفضلة أو القوائم.',
                    cancelLabel: 'إلغاء',
                    confirmLabel: 'إعادة الضبط',
                    destructive: true,
                  );
                  if (!confirmed || !context.mounted) return;
                  await settings.resetToDefaults();
                },
              ),
            ],
          ),

          const SizedBox(height: 18),
          _SectionLabel(tr(context, 'حول التطبيق')),
          _Card(
            children: [
              _Tile(
                icon: Icons.privacy_tip_outlined,
                title: tr(context, 'الخصوصية'),
                subtitle: tr(
                  context,
                  'التشغيل محلي بالكامل؛ وتُستخدم الشبكة فقط عند استيراد روابط أو YouTube بمبادرة منك',
                ),
                trailing: Icon(
                  Icons.verified_user,
                  color: context.colors.success,
                  size: 20,
                ),
              ),
              _NavTile(
                icon: Icons.info_outline,
                title: tr(context, 'عن تطبيق Voxa'),
                subtitle: tr(context, 'اكتشف مشغل الوسائط ومزاياه'),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const AboutAppScreen()),
                ),
              ),
              _NavTile(
                icon: Icons.business_outlined,
                title: tr(context, 'عن الشركة'),
                subtitle: tr(context, 'تعرّف على BM Software Solutions'),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const AboutCompanyScreen()),
                ),
              ),
            ],
          ),

          if (lib.error != null) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: context.colors.errorContainer.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '${tr(context, 'خطأ في الفحص')}: ${lib.error}',
                style: TextStyle(color: context.colors.error, fontSize: 12),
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
      style: TextStyle(
        color: context.colors.onSurfaceVariant,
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
      color: context.colors.surfaceContainer,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (int i = 0; i < children.length; i++) ...[
            children[i],
            if (i != children.length - 1)
              Divider(height: 1, color: context.colors.outlineVariant),
          ],
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  const _Tile({
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
  });
  @override
  Widget build(BuildContext context) {
    final titleText = subtitle == null
        ? Text(
            title,
            style: TextStyle(color: context.colors.onSurface, fontSize: 15),
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(color: context.colors.onSurface, fontSize: 15),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle!,
                style: TextStyle(
                  color: context.colors.onSurfaceVariant,
                  fontSize: 13,
                  height: 1.5,
                ),
              ),
            ],
          );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (trailing == null || constraints.maxWidth >= 340) {
            return Row(
              children: [
                Icon(icon, color: context.colors.onSurfaceVariant, size: 22),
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
                child: Icon(
                  icon,
                  color: context.colors.onSurfaceVariant,
                  size: 22,
                ),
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
          Icon(icon, color: context.colors.onSurfaceVariant, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: context.colors.onSurface,
                    fontSize: 15,
                  ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    style: TextStyle(
                      color: context.colors.onSurfaceVariant,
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
            activeThumbColor: context.colors.onPrimary,
            activeTrackColor: context.colors.primary,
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
            Icon(icon, color: context.colors.onSurfaceVariant, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: context.colors.onSurface,
                      fontSize: 15,
                    ),
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      style: TextStyle(
                        color: context.colors.onSurfaceVariant,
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
              color: context.colors.onSurfaceVariant,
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
        dropdownColor: context.colors.surfaceContainerHigh,
        style: TextStyle(color: context.colors.onSurface, fontSize: 13),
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
          ? context.colors.primaryContainer
          : context.colors.surfaceContainerHigh,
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
                    ? context.colors.primary
                    : context.colors.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  style: TextStyle(
                    color: selected
                        ? context.colors.onSurface
                        : context.colors.onSurfaceVariant,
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
