import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../theme/tokens.dart' hide AppColors;
import 'track_artwork.dart';

/// Shared Hero tag for a track's artwork. One Hero per player surface carries
/// this tag; the artwork crossfade lives *inside* the Hero so outgoing copies
/// can never create a second Hero with the same tag.
String artworkHeroTag(int trackId) => 'voxa-artwork-$trackId';

/// Key for the artwork shown in the Hero overlay while a flight is in progress.
const Key artworkHeroFlightKey = ValueKey<String>('voxa-artwork-hero-flight');

/// Album artwork with a single stable Hero plus an inner track crossfade.
///
/// The Hero tag follows the current track id, so there is never more than one
/// Hero for this surface in a route. On track changes the old and new covers
/// crossfade inside the same Hero; on navigation the flight shuttle renders a
/// clean cover/placeholder so missing artwork never flashes.
class ArtworkHero extends StatelessWidget {
  final int trackId;
  final double? width;
  final double? height;
  final double borderRadius;
  final Color placeholderColor;
  final BoxFit fit;

  const ArtworkHero({
    super.key,
    required this.trackId,
    required this.borderRadius,
    required this.placeholderColor,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
  });

  @override
  Widget build(BuildContext context) {
    final reduce = AppMotion.of(context).reduce;
    return HeroMode(
      enabled: !reduce,
      child: Hero(
        tag: artworkHeroTag(trackId),
        curve: AppCurves.standard,
        reverseCurve: AppCurves.exit,
        flightShuttleBuilder: _buildFlightShuttle,
        child: _ArtworkHeroContent(
          trackId: trackId,
          width: width,
          height: height,
          borderRadius: borderRadius,
          placeholderColor: placeholderColor,
          fit: fit,
        ),
      ),
    );
  }
}

class _ArtworkHeroContent extends StatelessWidget {
  final int trackId;
  final double? width;
  final double? height;
  final double borderRadius;
  final Color placeholderColor;
  final BoxFit fit;

  const _ArtworkHeroContent({
    required this.trackId,
    required this.width,
    required this.height,
    required this.borderRadius,
    required this.placeholderColor,
    required this.fit,
  });

  @override
  Widget build(BuildContext context) {
    final reduce = AppMotion.of(context).reduce;
    final duration = reduce ? Duration.zero : AppDurations.medium;
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: AnimatedSwitcher(
        duration: duration,
        reverseDuration: duration,
        switchInCurve: AppCurves.standard,
        switchOutCurve: AppCurves.exit,
        layoutBuilder: _artworkSwitcherLayout,
        child: _ArtworkLayer(
          key: ValueKey<int>(trackId),
          trackId: trackId,
          width: width,
          height: height,
          placeholderColor: placeholderColor,
          fit: fit,
        ),
      ),
    );
  }
}

class _ArtworkLayer extends StatelessWidget {
  final int trackId;
  final double? width;
  final double? height;
  final Color placeholderColor;
  final BoxFit fit;

  const _ArtworkLayer({
    super.key,
    required this.trackId,
    required this.width,
    required this.height,
    required this.placeholderColor,
    required this.fit,
  });

  @override
  Widget build(BuildContext context) {
    return TrackArtwork(
      id: trackId,
      fit: fit,
      width: width,
      height: height,
      fadeIn: true,
      placeholder: _ArtworkPlaceholder(
        color: placeholderColor,
        width: width,
        height: height,
      ),
    );
  }
}

Widget _artworkSwitcherLayout(
  Widget? currentChild,
  List<Widget> previousChildren,
) {
  return Stack(
    alignment: Alignment.center,
    children: [...previousChildren, ?currentChild],
  );
}

Widget _buildFlightShuttle(
  BuildContext flightContext,
  Animation<double> animation,
  HeroFlightDirection flightDirection,
  BuildContext fromHeroContext,
  BuildContext toHeroContext,
) {
  final fromContent =
      (fromHeroContext.widget as Hero).child as _ArtworkHeroContent;
  final toContent = (toHeroContext.widget as Hero).child as _ArtworkHeroContent;
  return AnimatedBuilder(
    key: artworkHeroFlightKey,
    animation: animation,
    builder: (context, _) {
      final t = animation.value.clamp(0.0, 1.0);
      final radius =
          lerpDouble(fromContent.borderRadius, toContent.borderRadius, t) ??
          toContent.borderRadius;
      final placeholderColor =
          Color.lerp(
            fromContent.placeholderColor,
            toContent.placeholderColor,
            t,
          ) ??
          toContent.placeholderColor;
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: TrackArtwork(
          id: toContent.trackId,
          fit: toContent.fit,
          placeholder: _ArtworkPlaceholder(color: placeholderColor),
        ),
      );
    },
  );
}

/// Fills its bounds with the artwork placeholder. The note icon scales with
/// the available side (24 at mini size, 96 at Now Playing size), so the Hero
/// shuttle matches both endpoints and grows without a visible jump.
class _ArtworkPlaceholder extends StatelessWidget {
  final Color color;
  final double? width;
  final double? height;

  const _ArtworkPlaceholder({required this.color, this.width, this.height});

  @override
  Widget build(BuildContext context) {
    final w = width != null && width!.isFinite && width! > 0 ? width : null;
    final h = height != null && height!.isFinite && height! > 0 ? height : null;
    return SizedBox(
      width: w,
      height: h,
      child: ColoredBox(
        color: color,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final double side;
            if (w != null && h != null) {
              side = math.min(w, h);
            } else if (constraints.hasBoundedWidth &&
                constraints.hasBoundedHeight) {
              side = math.min(constraints.maxWidth, constraints.maxHeight);
            } else {
              side = 192;
            }
            final iconSize = (side * 0.5).clamp(24.0, 96.0).toDouble();
            return Center(
              child: Icon(
                Icons.music_note,
                color: Theme.of(context).colorScheme.primary,
                size: iconSize,
              ),
            );
          },
        ),
      ),
    );
  }
}
