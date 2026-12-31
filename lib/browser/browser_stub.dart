/// Outside of a browser there is no page to leave.
void leaveFor(Uri page) {}

/// Outside of a browser there is no address bar.
void replaceAddress(Uri address) {}

bool canShareLink(Uri link) => false;
Future<void> shareLink(Uri link) =>
    throw UnsupportedError('Web Share unavailable');
