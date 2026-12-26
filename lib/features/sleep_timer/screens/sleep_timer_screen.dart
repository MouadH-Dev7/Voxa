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
    final atEndOfTrack = player.sleepAtEndOfTrack;
    final active = remaining != null || atEndOfTrack;

    Widget preset(int minutes) {
      return OutlinedButton(
        onPressed: () {
          player.setSleepTimer(Duration(minutes: minutes));
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              duration: const Duration(seconds: 2),
              persist: false,
              content: Text('تم ضبط المؤقت: $minutes دقيقة'),
            ),
          );
        },
        style: OutlinedButton.styleFrom(
          foregroundColor: context.colors.onSurface,
          side: BorderSide(color: context.colors.outlineVariant),
          padding: const EdgeInsets.symmetric(vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: Text('$minutes دقيقة'),
      );
    }

    return Scaffold(
      backgroundColor: context.colors.surface,
      appBar: AppBar(title: const Text('مؤقت النوم')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: context.colors.surfaceContainer,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: context.colors.outlineVariant),
            ),
            child: Column(
              children: [
                Icon(
                  Icons.bedtime,
                  size: 48,
                  color: active
                      ? context.colors.primary
                      : context.colors.onSurfaceVariant,
                ),
                const SizedBox(height: 12),
                Text(
                  remaining != null
                      ? 'سيتوقف التشغيل بعد'
                      : atEndOfTrack
                      ? 'سيتوقف بعد انتهاء المقطع الحالي'
                      : 'لا يوجد مؤقت نشط',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: context.colors.onSurfaceVariant),
                ),
                const SizedBox(height: 8),
                if (remaining != null)
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      _fmt(remaining),
                      style: TextStyle(
                        color: context.colors.onSurface,
                        fontSize: 40,
                        fontWeight: FontWeight.w500,
                        fontFamily: 'IBMPlexMono',
                      ),
                    ),
                  )
                else if (atEndOfTrack)
                  Text(
                    player.current?.titleOrUnknown ?? 'المقطع الحالي',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: context.colors.onSurface,
                      fontSize: 18,
                      fontWeight: FontWeight.w500,
                    ),
                  )
                else
                  Text(
                    '--:--',
                    style: TextStyle(
                      color: context.colors.onSurface,
                      fontSize: 40,
                      fontWeight: FontWeight.w500,
                      fontFamily: 'IBMPlexMono',
                    ),
                  ),
                if (active) ...[
                  const SizedBox(height: 16),
                  FilledButton.tonal(
                    onPressed: () {
                      player.cancelSleepTimer();
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          duration: Duration(seconds: 2),
                          persist: false,
                          content: Text('تم إلغاء المؤقت'),
                        ),
                      );
                    },
                    child: const Text('إلغاء المؤقت'),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 24),
          Text(
            'مدة سريعة',
            style: TextStyle(
              color: context.colors.onSurface,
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
            onPressed: player.setSleepAtEndOfTrack,
            icon: Icon(
              atEndOfTrack ? Icons.check_circle : Icons.music_note_outlined,
            ),
            label: const Text('إيقاف عند نهاية المقطع الحالي'),
            style: OutlinedButton.styleFrom(
              foregroundColor: atEndOfTrack
                  ? context.colors.onPrimaryContainer
                  : context.colors.onSurface,
              backgroundColor: atEndOfTrack
                  ? context.colors.primaryContainer
                  : null,
              side: BorderSide(
                color: atEndOfTrack
                    ? context.colors.primary
                    : context.colors.outlineVariant,
              ),
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
          ),
          const SizedBox(height: 12),
          Container(
            decoration: BoxDecoration(
              color: context.colors.surfaceContainer,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: context.colors.outlineVariant),
            ),
            child: SwitchListTile(
              value: player.sleepFadeOut,
              onChanged: player.setSleepFadeOut,
              title: const Text('تلاشي تدريجي (5 ثوانٍ)'),
              subtitle: const Text('يخفت الصوت تدريجيًا قبل التوقف.'),
            ),
          ),
          const SizedBox(height: 12),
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

  Future<void> _custom(BuildContext context, PlayerProvider player) async {
    final controller = TextEditingController();
    String? error;
    final minutes = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) {
          void submit() {
            final n = int.tryParse(controller.text.trim());
            if (n == null || n <= 0 || n > 24 * 60) {
              setState(() => error = tr(ctx, 'أدخل مدة صحيحة بالدقائق.'));
              return;
            }
            Navigator.pop(ctx, n);
          }

          return AlertDialog(
            backgroundColor: context.colors.surfaceContainerHigh,
            title: Text(
              'مدة مخصصة (بالدقائق)',
              style: TextStyle(color: context.colors.onSurface),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: controller,
                  keyboardType: TextInputType.number,
                  autofocus: true,
                  onSubmitted: (_) => submit(),
                  style: TextStyle(color: context.colors.onSurface),
                  decoration: InputDecoration(hintText: tr(ctx, 'مثال: 25')),
                ),
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    error!,
                    style: TextStyle(color: context.colors.error, fontSize: 12),
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('إلغاء'),
              ),
              FilledButton(onPressed: submit, child: const Text('تأكيد')),
            ],
          );
        },
      ),
    );
    controller.dispose();
    if (minutes == null) return;
    player.setSleepTimer(Duration(minutes: minutes));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 2),
        persist: false,
        content: Text('تم ضبط المؤقت: $minutes دقيقة'),
      ),
    );
  }

  static String _fmt(Duration d) {
    final total = d.inSeconds;
    final h = total ~/ 3600;
    final m = ((total % 3600) ~/ 60).toString().padLeft(2, '0');
    final s = (total % 60).toString().padLeft(2, '0');
    if (h > 0) return '$h:$m:$s';
    return '$m:$s';
  }
}
