import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Copies the [address] and says so. Call it right from a tap: Safari lets a
/// page write to the clipboard only then.
Future<void> copyAddress(BuildContext context, String address) async {
  final messenger = ScaffoldMessenger.of(context);
  String message;
  try {
    await Clipboard.setData(ClipboardData(text: address));
    message = 'Адрес скопирован';
  } catch (_) {
    message = 'Не удалось скопировать адрес';
  }
  messenger
    ..removeCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
}
