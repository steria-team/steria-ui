import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

/// Opens [page] instead of the app, in the same tab: a new one would be blocked
/// on phones, and the way back leads here anyway.
void leaveFor(Uri page) => web.window.location.assign(page.toString());

/// Changes the address bar without loading anything.
void replaceAddress(Uri address) =>
    web.window.history.replaceState(web.window.history.state, '', '$address');

/// Check support synchronously so a clipboard fallback remains in the
/// original user gesture. Only the public building URL is supplied.
bool canShareLink(Uri link) {
  final navigator = web.window.navigator;
  if (!navigator.has('share')) return false;
  try {
    return !navigator.has('canShare') ||
        navigator.canShare(web.ShareData(url: link.toString()));
  } catch (_) {
    return false;
  }
}

Future<void> shareLink(Uri link) async {
  await web.window.navigator.share(web.ShareData(url: link.toString())).toDart;
}
