import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// Play/pause glyph that reflects the supplied player state only.
///
/// The parent passes the real playback state (including changes made from a
/// notification or another surface), so there is no local toggled state that
/// can drift. The swap is a short fade/scale with no overshoot.
class PlayPauseIcon extends StatelessWidget {
  final bool isPlaying;
  final double? size;
  final Color? color;
  final IconData playIcon;
  final IconData pauseIcon;

  const PlayPauseIcon({
    super.key,
    required this.isPlaying,
    this.size,
    this.color,
    this.playIcon = Icons.play_arrow_rounded,
    this.pauseIcon = Icons.pause_rounded,
  });

  @override
  Widget build(BuildContext context) {
    final reduce = AppMotion.of(context).reduce;
    final duration = reduce ? Duration.zero : AppDurations.fast;
    return AnimatedSwitcher(
      duration: duration,
      reverseDuration: duration,
      switchInCurve: AppCurves.standard,
      switchOutCurve: AppCurves.exit,
      transitionBuilder: (child, animation) {
        return FadeTransition(
          opacity: animation,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.9, end: 1).animate(animation),
            child: child,
          ),
        );
      },
      layoutBuilder: (currentChild, previousChildren) {
        return Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [...previousChildren, ?currentChild],
        );
      },
      child: Icon(
        isPlaying ? pauseIcon : playIcon,
        key: ValueKey<bool>(isPlaying),
        size: size,
        color: color,
      ),
    );
  }
}
