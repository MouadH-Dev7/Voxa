import 'package:flutter/material.dart' hide Text;

import 'package:voxa/app/localization/localized_text.dart';

import '../../../app/theme/app_colors.dart';

class EqualizerScreen extends StatefulWidget {
  const EqualizerScreen({super.key});
  @override
  State<EqualizerScreen> createState() => _EqualizerScreenState();
}

class _EqualizerScreenState extends State<EqualizerScreen> {
  bool enabled = true;
  String preset = 'مخصص';
  final List<String> presets = const [
    'مخصص',
    'مسطح',
    'تعزيز الجهير',
    'صوتي',
    'بوب',
    'روك',
    'كلاسيكي',
    'جاز',
  ];
  final List<String> bands = const [
    '60Hz',
    '230Hz',
    '910Hz',
    '3.6kHz',
    '14kHz',
  ];
  List<double> values = [3, 2, 0, 2, 4];

  void _applyPreset(String name) {
    setState(() {
      preset = name;
      switch (name) {
        case 'مسطح':
          values = [0, 0, 0, 0, 0];
          break;
        case 'تعزيز الجهير':
          values = [6, 4, 0, -1, 1];
          break;
        case 'صوتي':
          values = [-2, 0, 2, 4, 6];
          break;
        case 'بوب':
          values = [4, 2, -1, 3, 4];
          break;
        case 'روك':
          values = [-1, 2, 4, 2, -1];
          break;
        case 'كلاسيكي':
          values = [4, 2, -1, 2, 3];
          break;
        case 'جاز':
          values = [3, 1, 2, 2, 4];
          break;
        default:
          break;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(
        title: const Text('معدل الصوت'),
        actions: [
          IconButton(
            onPressed: () {
              setState(() {
                preset = 'مخصص';
                values = [0, 0, 0, 0, 0];
              });
            },
            tooltip: tr(context, 'إعادة ضبط'),
            icon: const Icon(Icons.restart_alt_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surfaceContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'تفعيل معدل الصوت',
                        style: TextStyle(
                          color: AppColors.onSurface,
                          fontWeight: FontWeight.w500,
                          fontSize: 16,
                        ),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'واجهة المعادل جاهزة. التأثير الصوتي الفعلي يعتمد على دعم الجهاز/المحرك.',
                        style: TextStyle(
                          color: AppColors.onSurfaceVariant,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
                Switch(
                  value: enabled,
                  onChanged: (v) => setState(() => enabled = v),
                  activeThumbColor: AppColors.onPrimaryContainer,
                  activeTrackColor: AppColors.primaryContainer,
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            'الإعدادات الجاهزة',
            style: TextStyle(color: AppColors.onSurfaceVariant, fontSize: 12),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 40,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: presets.length,
              separatorBuilder: (context, index) => const SizedBox(width: 8),
              itemBuilder: (context, i) {
                final p = presets[i];
                final selected = p == preset;
                return ChoiceChip(
                  label: Text(p),
                  selected: selected,
                  onSelected: (_) => _applyPreset(p),
                  selectedColor: AppColors.primaryContainer,
                  labelStyle: TextStyle(
                    color: selected
                        ? AppColors.onPrimaryContainer
                        : AppColors.onSurfaceVariant,
                  ),
                  backgroundColor: AppColors.surfaceContainerHigh,
                  side: BorderSide.none,
                  showCheckmark: false,
                );
              },
            ),
          ),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surfaceContainer,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.outlineVariant),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Expanded(
                      child: Text(
                        'النطاقات الخمسة (5-Band)',
                        style: TextStyle(
                          color: AppColors.onSurface,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    Text(
                      '-12dB / +12dB',
                      style: TextStyle(
                        color: AppColors.primary,
                        fontSize: 13,
                        fontFamily: 'IBMPlexMono',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                for (int i = 0; i < bands.length; i++) ...[
                  Row(
                    children: [
                      SizedBox(
                        width: 56,
                        child: Text(
                          bands[i],
                          style: const TextStyle(
                            color: AppColors.onSurfaceVariant,
                            fontSize: 13,
                            fontFamily: 'IBMPlexMono',
                          ),
                        ),
                      ),
                      Expanded(
                        child: Slider(
                          min: -12,
                          max: 12,
                          divisions: 24,
                          value: values[i],
                          onChanged: !enabled
                              ? null
                              : (v) => setState(() {
                                  values[i] = v;
                                  preset = 'مخصص';
                                }),
                        ),
                      ),
                      SizedBox(
                        width: 52,
                        child: Text(
                          '${values[i] > 0 ? '+' : ''}${values[i].round()}dB',
                          textAlign: TextAlign.end,
                          style: TextStyle(
                            color: values[i].round() == 0
                                ? AppColors.onSurfaceVariant
                                : AppColors.primary,
                            fontSize: 13,
                            fontFamily: 'IBMPlexMono',
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Row(
                    children: [
                      Icon(
                        Icons.info_outline,
                        color: AppColors.tertiary,
                        size: 18,
                      ),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'هذه واجهة إعداد المعادل فقط. معالجة الصوت الحقيقية تتطلب دعم Android Equalizer على الجهاز وقد تختلف حسب الجهاز.',
                          style: TextStyle(
                            color: AppColors.onSurfaceVariant,
                            fontSize: 13,
                            height: 1.55,
                          ),
                        ),
                      ),
                    ],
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
