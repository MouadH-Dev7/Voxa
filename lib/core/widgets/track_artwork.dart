import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:on_audio_query/on_audio_query.dart';

import '../theme/tokens.dart';

/// Track artwork loader with an in-memory, bounded cache.
///
/// `QueryArtworkWidget` from `on_audio_query` is stateless and re-issues a
/// platform-channel query on every rebuild. Widgets such as the mini player
/// and Now Playing rebuild on each playback position tick, so the same artwork
/// was queried and decoded several times per second. This widget queries each
/// track once, shares in-flight requests, and keeps the resulting bytes in a
/// small LRU-ish cache so rebuilds only re-use the already decoded image.
class TrackArtwork extends StatefulWidget {
  final int id;
  final ArtworkType type;
  final BoxFit fit;
  final Widget? placeholder;

  /// Whether a resolved image fades in over its placeholder. Used only by the
  /// player surfaces so list artwork never animates while scrolling.
  final bool fadeIn;

  /// Explicit box size. `on_audio_query` returns artwork at `size: 300`; without
  /// a size the `Image` would take its intrinsic 300px width and overflow rows
  /// such as the mini player (whose placeholder is only 48px wide).
  final double? width;
  final double? height;

  const TrackArtwork({
    super.key,
    required this.id,
    this.type = ArtworkType.AUDIO,
    this.fit = BoxFit.cover,
    this.placeholder,
    this.width,
    this.height,
    this.fadeIn = false,
  });

  @override
  State<TrackArtwork> createState() => _TrackArtworkState();
}

class _TrackArtworkState extends State<TrackArtwork> {
  static final OnAudioQuery _query = OnAudioQuery();
  static final Map<String, Uint8List?> _cache = <String, Uint8List?>{};
  static final Map<String, Future<Uint8List?>> _pending =
      <String, Future<Uint8List?>>{};
  static const int _maxCacheEntries = 80;

  String get _key => '${widget.type.index}:${widget.id}';

  Uint8List? _bytes;
  bool _resolved = false;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant TrackArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id || oldWidget.type != widget.type) {
      _bytes = null;
      _resolved = false;
      _resolve();
    }
  }

  Future<Uint8List?> _fetch() async {
    try {
      return await _query.queryArtwork(
        widget.id,
        widget.type,
        format: ArtworkFormat.JPEG,
        size: 300,
      );
    } catch (_) {
      return null;
    }
  }

  void _apply(Uint8List? bytes) {
    if (!mounted) return;
    setState(() {
      _bytes = bytes;
      _resolved = true;
    });
  }

  void _resolve() {
    final key = _key;
    if (_cache.containsKey(key)) {
      _bytes = _cache[key];
      _resolved = true;
      return;
    }

    var pending = _pending[key];
    if (pending == null) {
      pending = _fetch();
      _pending[key] = pending;
      pending.whenComplete(() => _pending.remove(key));
      pending.then((bytes) {
        _cache[key] = bytes;
        if (_cache.length > _maxCacheEntries) {
          _cache.remove(_cache.keys.first);
        }
      });
    }
    pending.then(_apply);
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    if (!_resolved || bytes == null || bytes.isEmpty) {
      return widget.placeholder ?? const SizedBox.shrink();
    }
    // Decode at (roughly) the display size instead of the native artwork
    // resolution: the mini player and list rows only need ~48-124 logical
    // pixels, and decoding a 300px JPEG for each rebuild wastes memory.
    // Width only: album art may not be square, and decoding with both
    // cacheWidth and cacheHeight would distort it before BoxFit is applied.
    return LayoutBuilder(
      builder: (context, constraints) {
        final decodeWidth = _decodeWidth(context, constraints);
        final image = Image.memory(
          bytes,
          width: widget.width,
          height: widget.height,
          fit: widget.fit,
          gaplessPlayback: true,
          filterQuality: FilterQuality.low,
          cacheWidth: decodeWidth,
        );
        if (!widget.fadeIn) return image;
        final reduce = AppMotion.of(context).reduce;
        return TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0, end: 1),
          duration: reduce ? Duration.zero : AppDurations.medium,
          curve: AppCurves.standard,
          builder: (context, opacity, child) =>
              Opacity(opacity: opacity, child: child),
          child: image,
        );
      },
    );
  }

  /// Physical-pixel width to decode at, or null when the box is unbounded
  /// (then the artwork's native size is used).
  int? _decodeWidth(BuildContext context, BoxConstraints constraints) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    double? logical;
    final width = widget.width;
    final height = widget.height;
    if (width != null && width.isFinite && width > 0) {
      logical = width;
    } else if (height != null && height.isFinite && height > 0) {
      logical = height;
    } else if (constraints.maxWidth.isFinite &&
        constraints.maxHeight.isFinite) {
      logical = math.min(constraints.maxWidth, constraints.maxHeight);
    } else if (constraints.maxWidth.isFinite) {
      logical = constraints.maxWidth;
    } else if (constraints.maxHeight.isFinite) {
      logical = constraints.maxHeight;
    }
    if (logical == null || logical <= 0) return null;
    // `on_audio_query` caps artwork at 300px, so decoding wider is wasted.
    return (logical * dpr).round().clamp(48, 300);
  }
}
