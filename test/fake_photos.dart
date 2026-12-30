import 'dart:async';
import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

/// Answers every photo request with one picture: tests have no network.
void useFakePhotos() {
  final bytes = File('test/photo.jpg').readAsBytesSync();
  imageCache.clear();
  debugNetworkImageHttpClientProvider = () => _Client(bytes);
  addTearDown(() {
    debugNetworkImageHttpClientProvider = null;
    imageCache.clear();
  });
}

class _Client extends Fake implements HttpClient {
  _Client(this.bytes);
  final List<int> bytes;

  @override
  set autoUncompress(bool value) {}

  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _Request(bytes);
}

class _Request extends Fake implements HttpClientRequest {
  _Request(this.bytes);
  final List<int> bytes;

  @override
  Future<HttpClientResponse> close() async => _Response(bytes);
}

class _Response extends Fake implements HttpClientResponse {
  _Response(this.bytes);
  final List<int> bytes;

  @override
  int get statusCode => HttpStatus.ok;

  @override
  int get contentLength => bytes.length;

  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) =>
      Stream.value(bytes).listen(onData,
          onError: onError, onDone: onDone, cancelOnError: cancelOnError);
}
