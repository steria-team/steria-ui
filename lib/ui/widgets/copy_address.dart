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

/// The address is readable text; copying is its own labelled, focusable
/// control. In particular the neighboring evidence badge is not nested
/// inside another button.
class CopyAddressValue extends StatelessWidget {
  const CopyAddressValue({
    super.key,
    required this.address,
    required this.style,
    required this.icon,
    this.iconColor,
  });

  final String address;
  final TextStyle style;
  final IconData icon;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Скопировать адрес: $address',
    button: true,
    onTap: () => copyAddress(context, address),
    excludeSemantics: true,
    child: Tooltip(
      message: 'Скопировать адрес',
      child: TextButton(
        key: const ValueKey('house-copy-address'),
        onPressed: () => copyAddress(context, address),
        style: TextButton.styleFrom(
          alignment: Alignment.centerLeft,
          padding: EdgeInsets.zero,
          minimumSize: const Size(44, 44),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(child: Text(address, style: style)),
            const SizedBox(width: 8),
            Icon(icon, size: 20, color: iconColor),
          ],
        ),
      ),
    ),
  );
}
