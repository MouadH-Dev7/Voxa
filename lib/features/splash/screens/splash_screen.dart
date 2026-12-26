import 'dart:async';

import 'package:flutter/material.dart' hide Text;
import 'package:voxa/app/localization/localized_text.dart';

import '../../../core/services/share_coordinator.dart';
import '../../home/screens/home_shell.dart';
import '../../import/screens/import_center_screen.dart';

/// Launch screen: B2 aqua mark on a dark surface with the Voxa wordmark.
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
  bool _navigated = false;

  @override
  void initState() {
    super.initState();
    ShareIntentCoordinator.splashActive = true;
    ShareIntentCoordinator.onSkipSplash = _goNextImmediate;
    _intro = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _logoFade = CurvedAnimation(
      parent: _intro,
      curve: const Interval(0, 0.45, curve: Curves.easeOut),
    );
    _logoScale = Tween<double>(begin: 0.96, end: 1).animate(
      CurvedAnimation(
        parent: _intro,
        curve: const Interval(0, 0.55, curve: Curves.easeOutCubic),
      ),
    );
    _wordFade = CurvedAnimation(
      parent: _intro,
      curve: const Interval(0.35, 1, curve: Curves.easeOut),
    );
    _wordSlide = Tween<Offset>(begin: const Offset(0, 0.2), end: Offset.zero)
        .animate(
          CurvedAnimation(
            parent: _intro,
            curve: const Interval(0.35, 1, curve: Curves.easeOutCubic),
          ),
        );
    _intro.forward();
    _timer = Timer(const Duration(milliseconds: 1800), _goNext);
  }

  void _goNextImmediate() {
    _timer?.cancel();
    _goNext(skipAnimation: true);
  }

  void _goNext({bool skipAnimation = false}) {
    if (_navigated || !mounted) return;
    _navigated = true;
    if (identical(ShareIntentCoordinator.onSkipSplash, _goNextImmediate)) {
      ShareIntentCoordinator.splashActive = false;
      ShareIntentCoordinator.onSkipSplash = null;
    }
    final openImport = ShareIntentCoordinator.consumePendingImportOpen();
    final reduce =
        skipAnimation || (MediaQuery.maybeOf(context)?.disableAnimations ?? false);
    final navigator = Navigator.of(context);
    navigator.pushReplacement(
      PageRouteBuilder<void>(
        transitionDuration: reduce
            ? Duration.zero
            : const Duration(milliseconds: 320),
        pageBuilder: (_, animation, _) => const HomeShell(),
        transitionsBuilder: (_, animation, _, child) {
          if (reduce) return child;
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
            reverseCurve: Curves.easeInCubic,
          );
          return FadeTransition(opacity: curved, child: child);
        },
      ),
    );
    if (openImport) {
      ShareIntentCoordinator.markImportRouteOpen(true);
      navigator
          .push(MaterialPageRoute<void>(builder: (_) => const ImportCenterScreen()))
          .whenComplete(() => ShareIntentCoordinator.markImportRouteOpen(false));
    }
  }

  @override
  void dispose() {
    if (identical(ShareIntentCoordinator.onSkipSplash, _goNextImmediate)) {
      ShareIntentCoordinator.splashActive = false;
      ShareIntentCoordinator.onSkipSplash = null;
    }
    _timer?.cancel();
    _intro.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final scheme = Theme.of(context).colorScheme;
    // Splash uses the dark brand surface in both modes for a consistent launch.
    final bg = scheme.brightness == Brightness.dark
        ? scheme.surface
        : const Color(0xFF141312);
    final wordColor = scheme.brightness == Brightness.dark
        ? scheme.onSurface
        : const Color(0xFFEDE7DC);
    final size = MediaQuery.sizeOf(context);
    final markSize = size.width < 420 ? 112.0 : 128.0;

    return Scaffold(
      backgroundColor: bg,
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
                    child: _B2Mark(size: markSize),
                  ),
                ),
                const SizedBox(height: 24),
                FadeTransition(
                  opacity: reduce ? const AlwaysStoppedAnimation(1) : _wordFade,
                  child: SlideTransition(
                    position: reduce
                        ? const AlwaysStoppedAnimation(Offset.zero)
                        : _wordSlide,
                    child: Text(
                      'Voxa',
                      style: TextStyle(
                        color: wordColor,
                        fontSize: 38,
                        fontWeight: FontWeight.w500,
                        height: 1.1,
                        letterSpacing: 0,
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

class _B2Mark extends StatelessWidget {
  final double size;
  const _B2Mark({required this.size});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: const _B2SymbolPainter(color: Color(0xFF17E9C4)),
      ),
    );
  }
}

/// B2 "Meter V" symbol from design-system/voxa/logo/b2-kit/symbol-b2-aqua.svg.
class _B2SymbolPainter extends CustomPainter {
  final Color color;
  const _B2SymbolPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 256.0;
    canvas.scale(scale, scale);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final path = Path()
      // top bar
      ..moveTo(41.403, 74)
      ..lineTo(16, 30)
      ..lineTo(62.188, 30)
      ..lineTo(87.591, 74)
      ..lineTo(168.409, 74)
      ..lineTo(193.812, 30)
      ..lineTo(240, 30)
      ..lineTo(214.597, 74)
      ..close()
      // middle bar
      ..moveTo(74.89, 132)
      ..lineTo(49.486, 88)
      ..lineTo(95.674, 88)
      ..lineTo(121.078, 132)
      ..lineTo(134.922, 132)
      ..lineTo(160.326, 88)
      ..lineTo(206.514, 88)
      ..lineTo(181.11, 132)
      ..close()
      // bottom point
      ..moveTo(82.973, 146)
      ..lineTo(173.027, 146)
      ..lineTo(128, 223.99)
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _B2SymbolPainter oldDelegate) =>
      oldDelegate.color != color;
}
