import 'package:flutter/material.dart';
import 'package:steriaf/bloc/appearance/appearance_state.dart';

typedef MapCategoryPaint = ({Color color, double fill, double stroke, IconData icon});

MapCategoryPaint mapCategoryStyle(SteriaMapStyle style, bool? info, bool dark) {
  final icon = switch (info) { true => Icons.location_on, false => Icons.location_on_outlined, null => Icons.help_outline };
  final (color, fill, stroke) = switch ((style, dark, info)) {
    (SteriaMapStyle.osm, _, true) => (dark ? const Color(0xff5ee5c4) : const Color(0xff00796b), .55, 2.6),
    (SteriaMapStyle.osm, _, false) => (dark ? const Color(0xffb4bfcc) : const Color(0xff536373), .18, 1.4),
    (SteriaMapStyle.osm, _, null) => (dark ? const Color(0xffd8b883) : const Color(0xff806342), .10, 1.2),
    (SteriaMapStyle.paper, false, true) => (const Color(0xffb4512f), .38, 1.5),
    (SteriaMapStyle.paper, true, true) => (const Color(0xffeb9465), .38, 1.5),
    (SteriaMapStyle.paper, false, false) => (const Color(0xff7d6a52), .14, 1.0),
    (SteriaMapStyle.paper, true, false) => (const Color(0xffb8a78c), .12, 1.0),
    (SteriaMapStyle.paper, false, null) => (const Color(0xff3f6d73), .10, 1.2),
    (SteriaMapStyle.paper, true, null) => (const Color(0xff8fb9bd), .10, 1.2),
    (SteriaMapStyle.calm, false, true) => (const Color(0xff0b8f80), .34, 1.6),
    (SteriaMapStyle.calm, true, true) => (const Color(0xff5ed9c0), .32, 1.5),
    (SteriaMapStyle.calm, false, false) => (const Color(0xff6f7f90), .14, 1.0),
    (SteriaMapStyle.calm, true, false) => (const Color(0xff9aa7b6), .12, 1.0),
    (SteriaMapStyle.calm, false, null) => (const Color(0xff9a6b1f), .10, 1.2),
    (SteriaMapStyle.calm, true, null) => (const Color(0xffd8b883), .10, 1.2),
    (SteriaMapStyle.plan, false, true) => (const Color(0xffd23f2b), .50, 1.4),
    (SteriaMapStyle.plan, true, true) => (const Color(0xffffc063), .42, 1.5),
    (SteriaMapStyle.plan, false, false) => (const Color(0xff5f6873), .25, 1.0),
    (SteriaMapStyle.plan, true, false) => (const Color(0xffa9c6e6), .14, 1.0),
    (SteriaMapStyle.plan, false, null) => (const Color(0xff7a5cc0), .10, 1.2),
    (SteriaMapStyle.plan, true, null) => (const Color(0xffc3a8f0), .10, 1.2),
  };
  return (color: color, fill: fill, stroke: stroke, icon: icon);
}

String mapStyleAsset(SteriaMapStyle style, bool dark) => 'asset://lib/data/map_styles/${style.name}-${dark ? 'dark' : 'light'}.json';

typedef MapSwatch = ({Color land, Color water, Color road, Color building});
MapSwatch mapSwatch(SteriaMapStyle style, bool dark) {
  final (land, water, road, building) = switch ((style, dark)) {
    (SteriaMapStyle.paper, false) => (0xfff7efdf, 0xffa5c6c9, 0xfffffaf0, 0xffecdcc0),
    (SteriaMapStyle.paper, true) => (0xff25211d, 0xff24505a, 0xff574c40, 0xff332d27),
    (SteriaMapStyle.calm, false) => (0xfff3f2ee, 0xffa9d3ea, 0xffffffff, 0xffe6e3dc),
    (SteriaMapStyle.calm, true) => (0xff1d2026, 0xff1b4463, 0xff434a57, 0xff292d35),
    (SteriaMapStyle.plan, false) => (0xfff1f2f4, 0xffdbe3e8, 0xffffffff, 0xffc3c7cc),
    (SteriaMapStyle.plan, true) => (0xff0f2138, 0xff0a1829, 0xff1a3554, 0xff1f3d60),
    (SteriaMapStyle.osm, false) => (0xffe6e4df, 0xffaad3df, 0xfff5f4f0, 0xffd4cfc6),
    (SteriaMapStyle.osm, true) => (0xff22252b, 0xff2f4858, 0xff50525b, 0xff373b3e),
  };
  return (land: Color(land), water: Color(water), road: Color(road), building: Color(building));
}
