import 'dart:ui' show lerpDouble;
import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'package:flutter/material.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/bloc/city/city_identity.dart';
import 'package:steriaf/ui/widgets/house_image.dart';

import 'glass_surface.dart';
import 'glass_theme.dart';

/// Stable across list reorderings and independent of the display name.
/// A text-only result deliberately cannot opt into a photo flight.
String? houseMorphIdentity(HouseData house) {
  final photo = house.photo;
  if (photo == null) return null;
  final feature = house.featureId?.trim();
  if (CityIdentity.featureCities.contains(house.cityId)) {
    // Match the exact, backend-proxied published photo contract of the city feed.
    // Local examples and textual search results must not invent a flight.
    if (feature == null ||
        !CityIdentity.acceptsFeature(house.cityId, feature) ||
        photo.url !=
            '/v1/photo/${house.cityId}-${sha256.convert(utf8.encode('${house.cityId}/$feature')).toString().substring(0, 16)}' ||
        !(photo.page.scheme == 'https' && photo.page.host == 'commons.wikimedia.org' ||
          house.cityId == 'msk' && house.districtId == 'mytishchi' &&
              photo.isReviewedDomofoto) ||
        photo.author.trim().isEmpty ||
        photo.license.trim().isEmpty) {
      return null;
    }
    return '${house.cityId}:feature:$feature';
  }
  if (house.cityId != 'spb') return null;
  if (feature != null && feature.isNotEmpty) {
    return '${house.cityId}:feature:$feature';
  }
  final address = house.shortAddress
      .toLowerCase()
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (address.isEmpty) return null;
  return '${house.cityId}:address:$address';
}

/// A live refresh may legitimately replace a verified fact or image. Do not
/// animate a stale value/image back to its old feed card in that case.
bool houseMorphEndpointsMatch(HouseData seed, HouseData current) {
  final identity = houseMorphIdentity(seed);
  return identity != null &&
      identity == houseMorphIdentity(current) &&
      seed.name == current.name &&
      (seed.year ?? '') == (current.year ?? '') &&
      seed.photo!.url == current.photo!.url &&
      seed.photo!.asset == current.photo!.asset &&
      seed.photo!.page == current.photo!.page;
}

/// Every part of a house travels on its own sibling Hero. No nested Heroes or
/// cloned detail routes; only the actual image, glass and two shared text runs.
Object houseMorphTag(String identity, String part) =>
    ('steria.house', identity, part);

bool houseMorphEnabled(BuildContext context, String? identity) =>
    identity != null && !MediaQuery.disableAnimationsOf(context);

Tween<Rect?> _rect(Rect? begin, Rect? end) => RectTween(begin: begin, end: end);

double _progress(Animation<double> animation, HeroFlightDirection direction) =>
    (direction == HeroFlightDirection.push
            ? animation.value
            : 1 - animation.value)
        .clamp(0.0, 1.0);

/// Reuses the exact same photo provider in the flight; the corner shape
/// interpolates from the search card into the top of the detail page.
class GlassHousePhotoHero extends StatelessWidget {
  const GlassHousePhotoHero({
    super.key,
    required this.identity,
    required this.photo,
    required this.radius,
    this.height,
    this.onReady,
  });

  final String? identity;
  final HousePhoto photo;
  final BorderRadius radius;
  final double? height;
  final VoidCallback? onReady;

  @override
  Widget build(BuildContext context) {
    final endpoint = _PhotoEndpoint(
      photo: photo,
      radius: radius,
      height: height,
      onReady: onReady,
    );
    if (!houseMorphEnabled(context, identity)) return endpoint;
    return Hero(
      tag: houseMorphTag(identity!, 'photo'),
      curve: GlassMotion.curve,
      createRectTween: _rect,
      transitionOnUserGestures: true,
      flightShuttleBuilder: (context, animation, direction, from, to) {
        final old = (from.widget as Hero).child as _PhotoEndpoint;
        final next = (to.widget as Hero).child as _PhotoEndpoint;
        return AnimatedBuilder(
          animation: animation,
          child: HouseImage(photo: old.photo),
          builder: (context, child) => ClipRRect(
            key: const ValueKey('house-morph-photo-flight'),
            borderRadius: BorderRadius.lerp(
              old.radius,
              next.radius,
              _progress(animation, direction),
            )!,
            child: child,
          ),
        );
      },
      child: endpoint,
    );
  }
}

class _PhotoEndpoint extends StatelessWidget {
  const _PhotoEndpoint({
    required this.photo,
    required this.radius,
    this.height,
    this.onReady,
  });

  final HousePhoto photo;
  final BorderRadius radius;
  final double? height;
  final VoidCallback? onReady;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: radius,
    child: HouseImage(photo: photo, height: height,onReady:onReady),
  );
}

/// The pane owns only its glass, while the title and year are separate
/// siblings above it. This lets the pane resize without hiding or duplicating
/// the shared text. The flight paints lightweight glass with no backdrop blur.
class GlassHouseMorphPanel extends StatelessWidget {
  const GlassHouseMorphPanel({
    super.key,
    required this.identity,
    required this.radius,
    required this.minTint,
    required this.padding,
    required this.child,
    this.shadow = true,
    this.blur = true,
    this.backdrop,
    this.solidColor,
  });

  final String? identity;
  final double radius;
  final double minTint;
  final EdgeInsetsGeometry padding;
  final Widget child;
  final bool shadow;
  final bool blur;
  final Widget? backdrop;
  /// Full building pages end on an opaque, top-rounded facts page.
  final Color? solidColor;

  @override
  Widget build(BuildContext context) {
    if (!houseMorphEnabled(context, identity)) {
      if(solidColor case final color?)return DecoratedBox(
        decoration:BoxDecoration(color:color,borderRadius:BorderRadius.vertical(top:Radius.circular(radius))),
        child:Padding(padding:padding,child:child));
      return GlassSurface(
        radius: radius,
        minTint: minTint,
        padding: padding,
        shadow: shadow,
        blur: blur,
        backdrop: backdrop,
        child: child,
      );
    }
    final cachedBackdrop =
        backdrop != null && !MediaQuery.highContrastOf(context);
    return Stack(
      fit: StackFit.passthrough,
      children: [
        // Keep the already blurred card photo mounted outside the Hero;
        // returning to the list must not re-render that expensive image.
        if (cachedBackdrop)
          Positioned.fill(
            child: GlassHouseMorphReveal(
              identity: identity,
              source: true,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(radius),
                child: backdrop!,
              ),
            ),
          ),
        Positioned.fill(
          child: Hero(
            tag: houseMorphTag(identity!, 'panel'),
            curve: GlassMotion.curve,
            createRectTween: _rect,
            transitionOnUserGestures: true,
            flightShuttleBuilder: (context, animation, direction, from, to) {
              final old = (from.widget as Hero).child as _PanelEndpoint;
              final next = (to.widget as Hero).child as _PanelEndpoint;
              return AnimatedBuilder(
                animation: animation,
                builder: (context, child) {
                  final t = _progress(animation, direction);
                  if(old.solidColor!=null||next.solidColor!=null)return DecoratedBox(
                    key:const ValueKey('house-morph-panel-flight'),
                    decoration:BoxDecoration(
                      color:Color.lerp(old.solidColor??GlassColors.of(context).glass,next.solidColor??GlassColors.of(context).glass,t),
                      borderRadius:BorderRadius.lerp(
                        old.solidColor==null?BorderRadius.circular(old.radius):BorderRadius.vertical(top:Radius.circular(old.radius)),
                        next.solidColor==null?BorderRadius.circular(next.radius):BorderRadius.vertical(top:Radius.circular(next.radius)),t)),
                    child:const SizedBox.expand());
                  return GlassSurface(
                    key: const ValueKey('house-morph-panel-flight'),
                    radius: lerpDouble(old.radius, next.radius, t)!,
                    minTint:
                        (lerpDouble(old.minTint, next.minTint, t)! +
                                .18 * 4 * t * (1 - t))
                            .clamp(0.0, 1.0),
                    blur: false,
                    shadow: false,
                    child: const SizedBox.expand(),
                  );
                },
              );
            },
            child: _PanelEndpoint(
              radius: radius,
              minTint: minTint,
              shadow: shadow,
              blur: !cachedBackdrop && blur,
              solidColor:solidColor,
            ),
          ),
        ),
        Padding(padding: padding, child: child),
      ],
    );
  }
}

class _PanelEndpoint extends StatelessWidget {
  const _PanelEndpoint({
    required this.radius,
    required this.minTint,
    required this.shadow,
    required this.blur,
    this.solidColor,
  });

  final double radius;
  final double minTint;
  final bool shadow;
  final bool blur;
  final Color? solidColor;

  @override
  Widget build(BuildContext context) => solidColor!=null?DecoratedBox(
    decoration:BoxDecoration(color:solidColor,borderRadius:BorderRadius.vertical(top:Radius.circular(radius))),
    child:const SizedBox.expand()):GlassSurface(
    radius: radius,
    minTint: minTint,
    shadow: shadow,
    blur: blur,
    child: const SizedBox.expand(),
  );
}

/// Text remains a single run during the flight, rather than crossfading two
/// titles. Text style, position and width interpolate together.
class GlassHouseMorphText extends StatelessWidget {
  const GlassHouseMorphText({
    super.key,
    required this.identity,
    required this.part,
    required this.text,
    required this.style,
    this.maxLines,
    this.overflow,
    this.textAlign,
  });

  final String? identity;
  final String part;
  final String text;
  final TextStyle style;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    final endpoint = _TextEndpoint(
      text: text,
      style: style,
      maxLines: maxLines,
      overflow: overflow,
      textAlign:textAlign,
    );
    if (!houseMorphEnabled(context, identity) || text.isEmpty) return endpoint;
    return Hero(
      tag: houseMorphTag(identity!, part),
      curve: GlassMotion.curve,
      createRectTween: _rect,
      transitionOnUserGestures: true,
      flightShuttleBuilder: (context, animation, direction, from, to) {
        final old = (from.widget as Hero).child as _TextEndpoint;
        final next = (to.widget as Hero).child as _TextEndpoint;
        return AnimatedBuilder(
          animation: animation,
          builder: (context, child) {
            final t = _progress(animation, direction);
            final text = Text(
              old.text,
              style: TextStyle.lerp(old.style, next.style, t),
              maxLines: part == 'year'
                  ? 1
                  : (t < .5 ? old.maxLines : next.maxLines),
              softWrap: part != 'year',
              overflow: part == 'year'
                  ? TextOverflow.visible
                  : TextOverflow.ellipsis,
              textAlign:t<.5?old.textAlign:next.textAlign,
            );
            return Material(
              key: ValueKey('house-morph-$part-flight'),
              type: MaterialType.transparency,
              child: ClipRect(
                child: part == 'year'
                    ? FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.topLeft,
                        child: text,
                      )
                    : Align(alignment: Alignment.topLeft, child: text),
              ),
            );
          },
        );
      },
      child: endpoint,
    );
  }
}

class _TextEndpoint extends StatelessWidget {
  const _TextEndpoint({
    required this.text,
    required this.style,
    required this.maxLines,
    required this.overflow,
    this.textAlign,
  });

  final String text;
  final TextStyle style;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) =>
      Text(text, style: style, maxLines: maxLines, overflow: overflow,textAlign:textAlign);
}

/// Non-shared content stays put in its normal layout, but leaves the moving
/// card or appears behind it. This also follows an interactive reverse swipe.
class GlassHouseMorphReveal extends StatelessWidget {
  const GlassHouseMorphReveal({
    super.key,
    required this.identity,
    required this.child,
    this.source = false,
    this.revealStart = .30,
  });

  final String? identity;
  final Widget child;
  final bool source;
  final double revealStart;

  @override
  Widget build(BuildContext context) {
    if (!houseMorphEnabled(context, identity)) return child;
    final route = ModalRoute.of(context);
    final animation = source ? route?.secondaryAnimation : route?.animation;
    if (animation == null) return child;
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final raw = animation.value.clamp(0.0, 1.0);
        final progress =
            (animation.status == AnimationStatus.reverse
                    ? GlassMotion.curve.flipped
                    : GlassMotion.curve)
                .transform(raw);
        final opacity = source
            ? 1 - const Interval(0, .30).transform(progress)
            : Interval(
                revealStart,
                1,
                curve: Curves.easeOut,
              ).transform(progress);
        return ExcludeSemantics(
          excluding: opacity < .95,
          child: IgnorePointer(
            ignoring: opacity < .95,
            child: Opacity(opacity: opacity, child: child),
          ),
        );
      },
    );
  }
}
