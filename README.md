# steriaf

A new Flutter project.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Lab: Write your first Flutter app](https://flutter.dev/docs/get-started/codelab)
- [Cookbook: Useful Flutter samples](https://flutter.dev/docs/cookbook)

For help getting started with Flutter, view our
[online documentation](https://flutter.dev/docs), which offers tutorials,
samples, guidance on mobile development, and a full API reference.

## Releases

Every release raises the version in `lib/app_version.dart` and `pubspec.yaml`,
and adds an entry at the top of `lib/data/releases.dart`. The app shows these
entries on the «Что нового» page. A release of the server alone gets an entry
with only `server`.

## Performance

`flutter test test/performance_test.dart` counts the work the glass design does:
frames while nothing happens, blurred panes, rebuilds while scrolling. CI runs it
with the other tests.

`tool/perf/bench.js` measures a release web build in Chromium with the screen of
an iPhone. Run it on two builds, on the same machine, to compare them:

    flutter build web --release --no-web-resources-cdn
    node tool/perf/bench.js build/web

## Foreground location for the bird map

On Android and iOS only the explicit «Птицы рядом» and location buttons request
a single fix. A nearby search sends coordinates and radius to the Steria API.
The app keeps the fix in memory for the map session. Denying permission leaves
the manual map-centre search available. The building map keeps its existing
provider, and the web client uses the browser's one-shot location API.

For iOS, pass the following environment variable when resolving Swift packages
and building the app. The geolocator_apple package reads it in Package.swift
to compile out the Always authorization path. Set it for Xcode and CI builds,
including archives.

    BYPASS_PERMISSION_LOCATION_ALWAYS=1 flutter build ios

Only the When In Use purpose string is required. Keep background location
capabilities disabled. Check both the granted and denied flows on a device.
