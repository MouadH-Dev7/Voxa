import 'package:flutter/material.dart' hide Text;

import 'package:voxa/app/localization/localized_text.dart';
import 'package:provider/provider.dart';

import '../../../app/theme/app_colors.dart';
import '../../../providers/player_provider.dart';

class SleepTimerScreen extends StatelessWidget {
  const SleepTimerScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final player = context.watch<PlayerProvider>();
    final remaining = player.sleepRemaining;

    Widget preset(int minutes) {
      return OutlinedButton(
        onPressed: () {
          player.setSleepTimer(Duration(minutes: minutes));
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('تم ضبط المؤقت: $minutes دقيقة')),
          );
        },
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.onSurface,
          side: const BorderSide(color: AppColors.outlineVariant),
          padding: const EdgeInsets.symmetric(vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: Text('$minutes دقيقة'),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(title: const Text('مؤقت النوم')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: AppColors.surfaceContainer,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.outlineVariant),
            ),
            child: Column(
              children: [
                Icon(
                  Icons.bedtime,
                  size: 48,
                  color: remaining != null
                      ? AppColors.primary
                      : AppColors.onSurfaceVariant,
                ),
                const SizedBox(height: 12),
                Text(
                  remaining != null ? 'سيتوقف التشغيل بعد' : 'لا يوجد مؤقت نشط',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.onSurfaceVariant),
                ),
                const SizedBox(height: 8),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    remaining != null ? _fmt(remaining) : '--:--',
                    style: const TextStyle(
                      color: AppColors.onSurface,
                      fontSize: 40,
                      fontWeight: FontWeight.w500,
                      fontFamily: 'IBMPlexMono',
                    ),
                  ),
                ),
                if (remaining != null) ...[
                  const SizedBox(height: 16),
                  FilledButton.tonal(
                    onPressed: () {
                      player.cancelSleepTimer();
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('تم إلغاء المؤقت')),
                      );
                    },
                    child: const Text('إلغاء المؤقت'),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 24),
          const Text(
            'مدة سريعة',
            style: TextStyle(
              color: AppColors.onSurface,
              fontSize: 16,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final m in [10, 20, 30, 45, 60, 90]) preset(m),
            ],
          ),
          const SizedBox(height: 20),
          OutlinedButton.icon(
            onPressed: () => _custom(context, player),
            icon: const Icon(Icons.timer_outlined),
            label: const Text('تحديد مدة مخصصة'),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
          ),
        ],
      ),
    );
  }

  void _custom(BuildContext context, PlayerProvider player) {
    final c = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceContainerHigh,
        title: const Text(
          'مدة مخصصة (بالدقائق)',
          style: TextStyle(color: AppColors.onSurface),
        ),
        content: TextField(
          controller: c,
          keyboardType: TextInputType.number,
          autofocus: true,
          style: const TextStyle(color: AppColors.onSurface),
          decoration: InputDecoration(hintText: tr(context, 'مثال: 25')),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              final n = int.tryParse(c.text.trim());
              if (n == null || n <= 0) return;
              player.setSleepTimer(Duration(minutes: n));
              Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('تم ضبط المؤقت: $n دقيقة')),
              );
            },
            child: const Text('تأكيد'),
          ),
        ],
      ),
    );
  }

  static String _fmt(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (h > 0) return '$h:$m:$s';
    return '$m:$s';
  }
}
