import 'package:flutter/material.dart' hide Text;

import 'package:voxa/app/localization/localized_text.dart';

import '../services/video_gesture_controller.dart';
import '../utils/video_time_format.dart';

/// VLC-style gesture feedback. Indicators appear only while a gesture is
/// active — they are never a persistent on-screen bar.
///
/// - Brightness: physical left vertical pill.
/// - Volume: physical right vertical pill.
/// - Seek: centered badge with the projected target.
class VideoGestureOverlay extends StatelessWidget {
  final VideoGestureType type;
  final double level;
  final Duration from;
  final Duration to;

  const VideoGestureOverlay({
    super.key,
    required this.type,
    required this.level,
    this.from = Duration.zero,
    this.to = Duration.zero,
  });

  @override
  Widget build(BuildContext context) {
    switch (type) {
      case VideoGestureType.volume:
        return _SideLevelOverlay(
          alignment: Alignment.centerRight,
          level: level,
          label: 'الصوت',
          icon: level <= 0.001
              ? Icons.volume_off_rounded
              : level < 0.5
              ? Icons.volume_down_rounded
              : Icons.volume_up_rounded,
        );
      case VideoGestureType.brightness:
        return _SideLevelOverlay(
          alignment: Alignment.centerLeft,
          level: level,
          label: 'السطوع',
          icon: level >= 1.0
              ? Icons.brightness_high_rounded
              : Icons.brightness_6_rounded,
        );
      case VideoGestureType.seek:
        return _SeekBadge(from: from, to: to);
      case VideoGestureType.longPress:
        return _LongPressOverlay(speed: level);
    }
  }
}

class _SideLevelOverlay extends StatelessWidget {
  final Alignment alignment;
  final double level;
  final String label;
  final IconData icon;

  const _SideLevelOverlay({
    required this.alignment,
    required this.level,
    required this.label,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final height = (MediaQuery.sizeOf(context).height * 0.30)
        .clamp(136.0, 196.0)
        .toDouble();
    final fill = level.clamp(0.0, 1.0);
    final percent = (level.clamp(0.0, 1.25) * 100).round();
    return Align(
      alignment: alignment,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Container(
          width: 44,
          height: height,
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
          decoration: BoxDecoration(
            color: const Color(0xD916171B),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
          ),
          child: Column(
            children: [
              Icon(icon, color: Colors.white, size: 18),
              const SizedBox(height: 6),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '$percent%',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 7),
              Expanded(child: _VerticalFillBar(value: fill)),
              const SizedBox(height: 7),
              Flexible(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white70, fontSize: 9),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _VerticalFillBar extends StatelessWidget {
  final double value;

  const _VerticalFillBar({required this.value});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(3),
      child: ColoredBox(
        color: Colors.white.withValues(alpha: 0.18),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: FractionallySizedBox(
            heightFactor: value.clamp(0.0, 1.0),
            widthFactor: 1,
            child: const ColoredBox(color: Color(0xFFFF8800)),
          ),
        ),
      ),
    );
  }
}

class _SeekBadge extends StatelessWidget {
  final Duration from;
  final Duration to;

  const _SeekBadge({required this.from, required this.to});

  @override
  Widget build(BuildContext context) {
    final forward = to >= from;
    final icon = forward
        ? Icons.fast_forward_rounded
        : Icons.fast_rewind_rounded;
    final label = forward ? 'تقديم' : 'ترجيع';
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xB3000000),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white24),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white, size: 22),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                '$label ${formatVideoTime(from)} → ${formatVideoTime(to)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 13),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LongPressOverlay extends StatelessWidget {
  final double speed;

  const _LongPressOverlay({required this.speed});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xB3000000),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white24),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.speed_rounded, color: Colors.white, size: 22),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                '$speed×',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 13),
              ),
            ),
            const SizedBox(width: 8),
            const Flexible(
              child: Text(
                'مؤقت',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: Colors.white70),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
