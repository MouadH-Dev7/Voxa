import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';

import 'package:voxa/app/localization/localized_text.dart';

import '../../../app/theme/app_colors.dart';

class AboutAppScreen extends StatelessWidget {
  const AboutAppScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return _AboutPage(
      title: tr(context, 'عن تطبيق Voxa'),
      icon: Icons.graphic_eq_rounded,
      brand: 'Voxa',
      tagline: tr(context, 'صوتك. عالمك.'),
      description: tr(
        context,
        'يجمع Voxa مكتبة الصوت والفيديو في تجربة واحدة هادئة وسهلة الاستخدام.',
      ),
      sections: [
        _AboutSection(
          icon: Icons.library_music_outlined,
          title: tr(context, 'مكتبتك في مكان واحد'),
          body: tr(
            context,
            'تصفّح ملفات الصوت على جهازك، ونظّم المفضلة وقوائم التشغيل بسهولة.',
          ),
        ),
        _AboutSection(
          icon: Icons.play_circle_outline_rounded,
          title: tr(context, 'استمع وشاهد بطريقتك'),
          body: tr(
            context,
            'استخدم مشغّل الصوت ومشغّل الفيديو مع أدوات تحكم مصممة لتكون واضحة وسهلة الوصول.',
          ),
        ),
        _AboutSection(
          icon: Icons.download_outlined,
          title: tr(context, 'استيراد واضح'),
          body: tr(
            context,
            'عاين الروابط المدعومة، واطّلع على الصيغ المتاحة، ثم اختر ما تريد حفظه.',
          ),
        ),
      ],
    );
  }
}

class AboutCompanyScreen extends StatelessWidget {
  const AboutCompanyScreen({super.key});

  static const _email = 'bmsoftwaresolutions0@gmail.com';

  Future<void> _copyEmail(BuildContext context) async {
    await Clipboard.setData(const ClipboardData(text: _email));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(tr(context, 'تم نسخ البريد الإلكتروني'))),
      );
  }

  @override
  Widget build(BuildContext context) {
    return _AboutPage(
      title: tr(context, 'عن الشركة'),
      icon: Icons.business_center_outlined,
      brand: 'BM Software Solutions',
      tagline: tr(context, 'نصنع تجارب رقمية مفيدة وواضحة'),
      description: tr(
        context,
        'تطوّر BM Software Solutions منتجات رقمية تساعد على جعل المهام اليومية أبسط، مع اهتمام بالتصميم المدروس والميزات العملية وتجربة استخدام موثوقة.',
      ),
      sections: [
        _AboutSection(
          icon: Icons.lightbulb_outline_rounded,
          title: tr(context, 'رؤيتنا'),
          body: tr(
            context,
            'تقديم برمجيات سهلة الفهم، مريحة في الاستخدام، وتضيف قيمة حقيقية لحياة الناس.',
          ),
        ),
        _AboutSection(
          icon: Icons.handshake_outlined,
          title: tr(context, 'تواصل معنا'),
          body: tr(
            context,
            'للاستفسارات والملاحظات والتعاون، راسل فريق BM Software Solutions.',
          ),
        ),
      ],
      footer: _EmailCard(onPressed: () => _copyEmail(context)),
    );
  }
}

class _AboutPage extends StatelessWidget {
  final String title;
  final IconData icon;
  final String brand;
  final String tagline;
  final String description;
  final List<_AboutSection> sections;
  final Widget? footer;

  const _AboutPage({
    required this.title,
    required this.icon,
    required this.brand,
    required this.tagline,
    required this.description,
    required this.sections,
    this.footer,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.colors.surface,
      appBar: AppBar(title: Text(title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
        children: [
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: context.colors.surfaceContainer,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: context.colors.outlineVariant),
            ),
            child: Column(
              children: [
                Container(
                  width: 68,
                  height: 68,
                  decoration: BoxDecoration(
                    color: context.colors.primaryContainer,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Icon(
                    icon,
                    size: 34,
                    color: context.colors.onPrimaryContainer,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  brand,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: context.colors.onSurface,
                    fontSize: 23,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  tagline,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: context.colors.primary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  description,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: context.colors.onSurfaceVariant,
                    fontSize: 14,
                    height: 1.7,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          for (final section in sections) ...[
            _SectionCard(section: section),
            const SizedBox(height: 12),
          ],
          if (footer != null) ...[const SizedBox(height: 4), footer!],
        ],
      ),
    );
  }
}

class _AboutSection {
  final IconData icon;
  final String title;
  final String body;

  const _AboutSection({
    required this.icon,
    required this.title,
    required this.body,
  });
}

class _SectionCard extends StatelessWidget {
  final _AboutSection section;

  const _SectionCard({required this.section});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.colors.surfaceContainer,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: context.colors.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(section.icon, color: context.colors.primary, size: 23),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  section.title,
                  style: TextStyle(
                    color: context.colors.onSurface,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  section.body,
                  style: TextStyle(
                    color: context.colors.onSurfaceVariant,
                    fontSize: 13,
                    height: 1.55,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EmailCard extends StatelessWidget {
  final VoidCallback onPressed;

  const _EmailCard({required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return FilledButton.tonalIcon(
      onPressed: onPressed,
      icon: const Icon(Icons.email_outlined),
      label: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(tr(context, 'راسلنا')),
          const SizedBox(height: 3),
          const Directionality(
            textDirection: TextDirection.ltr,
            child: SelectableText(
              AboutCompanyScreen._email,
              style: TextStyle(fontSize: 12),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            tr(context, 'اضغط لنسخ البريد الإلكتروني'),
            style: TextStyle(
              fontSize: 11,
              color: context.colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
      style: FilledButton.styleFrom(
        foregroundColor: context.colors.onSurface,
        backgroundColor: context.colors.surfaceContainerHigh,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
    );
  }
}
