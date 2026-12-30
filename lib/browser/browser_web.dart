import 'package:web/web.dart' as web;

/// Opens [page] instead of the app, in the same tab: a new one would be blocked
/// on phones, and the way back leads here anyway.
void leaveFor(Uri page) => web.window.location.assign(page.toString());

/// Changes the address bar without loading anything.
void replaceAddress(Uri address) =>
    web.window.history.replaceState(web.window.history.state, '', '$address');
