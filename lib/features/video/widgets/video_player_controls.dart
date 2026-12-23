import 'package:flutter/material.dart' hide Text;

import 'package:voxa/app/localization/localized_text.dart';

import '../models/video_playback_state.dart';
import '../utils/video_time_format.dart';

/// VLC-inspired player controls.
///
/// Layout:
/// - Top bar: close, title, settings.
/// - Center: large play/pause button.
/// - Timeline near the bottom with current/remaining time labels.
/// - Bottom row: More, Fullscreen, Play/Pause, Skip back, Skip forward
///   (all real actions; no fake Cast/Playlist controls).
class VideoPlayerControls extends StatelessWidget {
  final VideoPlaybackState state;
  final VoidCallback onClose;
  final VoidCallback onTogglePlay;
  final VoidCallback onToggleFullscreen;
  final VoidCallback onToggleOrientationLock;
  final ValueChanged<double> onSeek;
  final VoidCallback onSkipBack;
  final VoidCallback onSkipForward;
  final VoidCallback onOpenMore;
  final VoidCallback onShowSettings;

  const VideoPlayerControls({
    super.key,
    required this.state,
    required this.onClose,
    required this.onTogglePlay,
    required this.onToggleFullscreen,
    required this.onToggleOrientationLock,
    required this.onSeek,
    required this.onSkipBack,
    required this.onSkipForward,
    required this.onOpenMore,
    required this.onShowSettings,
  });

  @override
  Widget build(BuildContext context) {
    final duration = state.duration;
    final progress = duration > Duration.zero
        ? (state.position.inMilliseconds / duration.inMilliseconds)
              .clamp(0.0, 1.0)
              .toDouble()
        : 0.0;

    return Column(
      children: [
        // Top bar with subtle gradient.
        Container(
          height: 56,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xAA000000), Color(0x00000000)],
            ),
          ),
          child: Row(
            children: [
              IconButton(
                onPressed: onClose,
                tooltip: tr(context, 'إغلاق'),
                color: Colors.white,
                icon: const Icon(Icons.arrow_back_rounded),
              ),
              Expanded(
                child: Text(
                  state.video?.effectiveTitle ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 15),
                ),
              ),
              IconButton(
                onPressed: onShowSettings,
                tooltip: tr(context, 'إعدادات المشغّل'),
                color: Colors.white,
                icon: const Icon(Icons.tune_rounded),
              ),
            ],
          ),
        ),
        const Spacer(),
        // Center play/pause button.
        Center(
          child: _CenterPlayButton(
            isPlaying: state.isPlaying,
            onPressed: onTogglePlay,
          ),
        ),
        const Spacer(),
        // Timeline + bottom row.
        Container(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x00000000), Color(0xAA000000)],
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(
                      formatVideoTime(state.position),
                      maxLines: 1,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      formatVideoTime(duration),
                      maxLines: 1,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              _VlcTimeline(progress: progress, onSeek: onSeek),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _ToolbarButton(
                    onPressed: onOpenMore,
                    tooltip: tr(context, 'المزيد'),
                    icon: Icons.more_horiz,
                  ),
                  _ToolbarButton(
                    onPressed: onToggleOrientationLock,
                    tooltip: state.isOrientationLocked
                        ? 'تحرير الاتجاه'
                        : 'تثبيت الاتجاه',
                    icon: state.isOrientationLocked
                        ? Icons.screen_lock_rotation_rounded
                        : Icons.screen_rotation_rounded,
                    highlighted: state.isOrientationLocked,
                  ),
                  _ToolbarButton(
                    onPressed: onToggleFullscreen,
                    tooltip: state.isFullscreen
                        ? 'خروج من ملء الشاشة'
                        : 'ملء الشاشة',
                    icon: state.isFullscreen
                        ? Icons.fullscreen_exit_rounded
                        : Icons.fullscreen_rounded,
                  ),
                  _ToolbarButton(
                    onPressed: onSkipBack,
                    tooltip: tr(context, 'إرجاع 10 ثوانٍ'),
                    icon: Icons.replay_10_rounded,
                  ),
                  _CenterPlayButtonSmall(
                    isPlaying: state.isPlaying,
                    onPressed: onTogglePlay,
                  ),
                  _ToolbarButton(
                    onPressed: onSkipForward,
                    tooltip: tr(context, 'تقديم 10 ثوانٍ'),
                    icon: Icons.forward_10_rounded,
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ToolbarButton extends StatelessWidget {
  final VoidCallback onPressed;
  final String tooltip;
  final IconData icon;
  final bool highlighted;

  const _ToolbarButton({
    required this.onPressed,
    required this.tooltip,
    required this.icon,
    this.highlighted = false,
  });

  @override
  Widget build(BuildContext context) {
    final color = highlighted ? const Color(0xFFFF8800) : Colors.white;
    return IconButton(
      onPressed: onPressed,
      tooltip: tr(context, tooltip),
      color: color,
      iconSize: 21,
      padding: const EdgeInsets.all(4),
      constraints: const BoxConstraints.tightFor(width: 42, height: 42),
      visualDensity: VisualDensity.compact,
      icon: Icon(icon),
    );
  }
}

class _CenterPlayButton extends StatelessWidget {
  final bool isPlaying;
  final VoidCallback onPressed;

  const _CenterPlayButton({required this.isPlaying, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: tr(context, isPlaying ? 'إيقاف مؤقت' : 'تشغيل'),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(32),
        child: Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2),
            color: const Color(0x33000000),
          ),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 150),
            child: Icon(
              isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
              key: ValueKey<bool>(isPlaying),
              color: Colors.white,
              size: 36,
            ),
          ),
        ),
      ),
    );
  }
}

class _CenterPlayButtonSmall extends StatelessWidget {
  final bool isPlaying;
  final VoidCallback onPressed;

  const _CenterPlayButtonSmall({
    required this.isPlaying,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onPressed,
      tooltip: tr(context, isPlaying ? 'إيقاف مؤقت' : 'تشغيل'),
      color: Colors.white,
      iconSize: 34,
      padding: const EdgeInsets.all(4),
      constraints: const BoxConstraints.tightFor(width: 42, height: 42),
      visualDensity: VisualDensity.compact,
      icon: AnimatedSwitcher(
        duration: const Duration(milliseconds: 150),
        child: Icon(
          isPlaying
              ? Icons.pause_circle_filled_rounded
              : Icons.play_circle_filled_rounded,
          key: ValueKey<bool>(isPlaying),
        ),
      ),
    );
  }
}

/// VLC-style seek timeline: tappable and draggable.
///
/// The orange (#FF8800) played portion is shown while the remainder is
/// translucent white. Seeking is clamped by the provider's `seekTo`.
class _VlcTimeline extends StatelessWidget {
  final double progress;
  final ValueChanged<double> onSeek;

  const _VlcTimeline({required this.progress, required this.onSeek});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        double clampFraction(double dx) => (dx / width).clamp(0.0, 1.0);
        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTapDown: (details) =>
              onSeek(clampFraction(details.localPosition.dx)),
          onHorizontalDragUpdate: (details) =>
              onSeek(clampFraction(details.localPosition.dx)),
          child: SizedBox(
            height: 32,
            child: Center(
              child: SizedBox(
                height: 5,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.white24,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      width: progress * width,
                      child: Container(
                        decoration: BoxDecoration(
                          color: const Color(0xFFFF8800),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    Positioned(
                      left: (progress * width) - 6,
                      top: -4,
                      child: Container(
                        width: 12,
                        height: 12,
                        decoration: const BoxDecoration(
                          color: Color(0xFFFF8800),
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
