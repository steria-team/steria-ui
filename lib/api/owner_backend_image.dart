import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'owner_http.dart' as http;

/// Decodes only authenticated backend bytes. Never uses an HTML image URL,
/// query token, external host or browser download for private media. Keys are
/// different across verified owner lifetimes even for the same media path.
class OwnerBackendImage extends ImageProvider<OwnerBackendImage> {
  OwnerBackendImage(this.uri, this.policy) : generation = policy.generation;

  final Uri uri;
  final http.OwnerAccessTransport policy;
  final int generation;

  @override
  Future<OwnerBackendImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    OwnerBackendImage key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(
    codec: key._load(decode),
    scale: 1,
  );

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    void check() {
      if (http.OwnerAccessTransport.active != policy ||
          !policy.isCurrent(generation) ||
          !policy.owns(uri)) {
        throw StateError('Owner media access is not available');
      }
    }

    check();
    final result = await http.get(uri).timeout(const Duration(seconds: 20));
    check();
    if (result.statusCode != 200 || result.bodyBytes.isEmpty) {
      throw NetworkImageLoadException(statusCode: result.statusCode, uri: uri);
    }
    final buffer = await ui.ImmutableBuffer.fromUint8List(result.bodyBytes);
    try {
      check();
    } catch (_) {
      buffer.dispose();
      rethrow;
    }
    final codec = await decode(buffer);
    try {
      check();
    } catch (_) {
      codec.dispose();
      rethrow;
    }
    return codec;
  }

  @override
  bool operator ==(Object other) =>
      other is OwnerBackendImage &&
      other.uri == uri &&
      identical(other.policy, policy) &&
      other.generation == generation;

  @override
  int get hashCode => Object.hash(uri, identityHashCode(policy), generation);
}

/// Isolated existing widget tests can continue using the normal mocked
/// NetworkImage path. The production bootstrap installs the owner transport
/// before any backend photo or drawing widget can mount.
ImageProvider backendImage(Uri uri) {
  final policy = http.OwnerAccessTransport.active;
  return policy == null
      ? NetworkImage(uri.toString())
      : OwnerBackendImage(uri, policy);
}
