import 'package:flutter/material.dart' hide Text;

import 'package:voxa/app/localization/localized_text.dart';

import '../../../app/theme/app_colors.dart';

class VideoPermissionState extends StatelessWidget {
  final bool permanentlyDenied;
  final VoidCallback onRequest;
  final VoidCallback onOpenSettings;

  const VideoPermissionState({
    super.key,
    required this.permanentlyDenied,
    required this.onRequest,
    required this.onOpenSettings,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: context.colors.tertiaryContainer.withValues(alpha: 0.2),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.video_settings_outlined,
                color: context.colors.tertiary,
                size: 32,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'يلزم الوصول إلى الفيديوهات',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: context.colors.onSurface,
                fontSize: 17,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              permanentlyDenied
                  ? 'تم رفض الإذن نهائيًا. افتح إعدادات التطبيق وامنح إذن الفيديوهات لعرض مكتبتك.'
                  : 'تسمح Voxa بقراءة ملفات الفيديو الموجودة على جهازك لعرضها في المكتبة. لا يتم تعديل أو حذف أي فيديو.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: context.colors.onSurfaceVariant,
                fontSize: 12.5,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 16),
            if (permanentlyDenied)
              FilledButton.icon(
                onPressed: onOpenSettings,
                icon: const Icon(Icons.settings_rounded, size: 18),
                label: const Text('فتح الإعدادات'),
              )
            else
              FilledButton.icon(
                onPressed: onRequest,
                icon: const Icon(Icons.lock_open_rounded, size: 18),
                label: const Text('السماح بالوصول'),
              ),
          ],
        ),
      ),
    );
  }
}
