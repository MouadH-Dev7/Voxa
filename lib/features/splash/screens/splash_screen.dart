import 'dart:async';

import 'package:flutter/material.dart' hide Text;
import 'package:voxa/app/localization/localized_text.dart';

import '../../../app/theme/app_colors.dart';
import '../../home/screens/home_shell.dart';

/// Launch screen: one flat surface, the flat brand mark centered and the
/// wordmark. A single short entrance: the tile settles, the waveform bars
/// rise one after another, then the wordmark rises into place. No loop.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _intro;
  late final Animation<double> _logoFade;
  late final Animation<double> _logoScale;
  late final Animation<double> _wordFade;
  late final Animation<Offset> _wordSlide;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _intro = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
    _logoFade = CurvedAnimation(
      parent: _intro,
      curve: const Interval(0, 0.35, curve: Curves.easeOut),
    );
    _logoScale = Tween<double>(begin: 0.96, end: 1).animate(
      CurvedAnimation(
        parent: _intro,
        curve: const Interval(0, 0.45, curve: Curves.easeOutCubic),
      ),
    );
    _wordFade = CurvedAnimation(
      parent: _intro,
      curve: const Interval(0.42, 1, curve: Curves.easeOut),
    );
    _wordSlide = Tween<Offset>(begin: const Offset(0, 0.35), end: Offset.zero)
        .animate(
          CurvedAnimation(
            parent: _intro,
            curve: const Interval(0.42, 1, curve: Curves.easeOutCubic),
          ),
        );
    _intro.forward();
    _timer = Timer(const Duration(milliseconds: 2200), _goNext);
  }

  void _goNext() {
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 500),
        pageBuilder: (_, animation, _) => const HomeShell(),
        transitionsBuilder: (_, animation, _, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
          );
          return FadeTransition(opacity: curved, child: child);
        },
      ),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    _intro.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final size = MediaQuery.sizeOf(context);
    final logoSize = size.width < 420 ? 96.0 : 112.0;

    return Scaffold(
      backgroundColor: AppColors.surface,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ScaleTransition(
                  scale: reduce ? const AlwaysStoppedAnimation(1) : _logoScale,
                  child: FadeTransition(
                    opacity: reduce
                        ? const AlwaysStoppedAnimation(1)
                        : _logoFade,
                    child: Container(
                      width: logoSize,
                      height: logoSize,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: AppColors.surfaceContainer,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: AppColors.outlineVariant),
                      ),
                      child: _LogoMark(
                        size: logoSize,
                        animation: reduce
                            ? const AlwaysStoppedAnimation(1)
                            : _intro,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                FadeTransition(
                  opacity: reduce ? const AlwaysStoppedAnimation(1) : _wordFade,
                  child: SlideTransition(
                    position: reduce
                        ? const AlwaysStoppedAnimation(Offset.zero)
                        : _wordSlide,
                    child: const Text(
                      'Voxa',
                      style: TextStyle(
                        color: AppColors.onSurface,
                        fontSize: 38,
                        fontWeight: FontWeight.w500,
                        height: 1.1,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LogoMark extends StatelessWidget {
  final double size;
  final Animation<double> animation;

  const _LogoMark({required this.size, required this.animation});

  // The brand idea, flat: a V next to a short waveform, one solid accent.
  static const _barHeights = [0.30, 0.55, 0.80, 0.48, 0.26];

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Text(
              'V',
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                color: AppColors.primary,
                fontSize: size * 0.40,
                fontWeight: FontWeight.w500,
                height: 1,
              ),
            ),
            SizedBox(width: size * 0.06),
            AnimatedBuilder(
              animation: animation,
              builder: (context, _) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    for (var i = 0; i < _barHeights.length; i++) _bar(i),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _bar(int index) {
    // Each bar starts a little later than the previous one and grows from a
    // quarter height to its full height with one ease-out.
    final start = 0.12 + index * 0.08;
    final t = ((animation.value - start) / 0.32).clamp(0.0, 1.0);
    final factor = 0.25 + 0.75 * Curves.easeOutCubic.transform(t);
    return Container(
      width: size * 0.030,
      height: size * _barHeights[index] * 0.52 * factor,
      margin: EdgeInsets.symmetric(horizontal: size * 0.010),
      decoration: BoxDecoration(
        color: AppColors.primary,
        borderRadius: BorderRadius.circular(99),
      ),
    );
  }
}
