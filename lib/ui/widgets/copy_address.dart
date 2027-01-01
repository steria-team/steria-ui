import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'steria_feedback.dart';
import 'press_feedback.dart';

Future<bool> _writeAddress(String address) async {
  try {
    await Clipboard.setData(ClipboardData(text: address));
    return true;
  } catch (_) {
    return false;
  }
}

/// Copies the [address] from a tap, and reports the outcome for other callers.
Future<void> copyAddress(BuildContext context, String address) async {
  final success = await _writeAddress(address);
  if (context.mounted) {
    showSteriaNotice(context,
        success ? 'Адрес скопирован' : 'Не удалось скопировать адрес');
  }
}

/// The address is readable text; copying is its own labelled, focusable
/// control. The same button acknowledges successful copying for two seconds,
/// without losing keyboard focus or covering the reading area with a toast.
class CopyAddressValue extends StatefulWidget {
  const CopyAddressValue({
    super.key,
    required this.address,
    required this.style,
    required this.icon,
    this.iconColor,this.heading,
  });

  final String address;
  final TextStyle style;
  final IconData icon;
  final Color? iconColor;
  final String? heading;

  @override
  State<CopyAddressValue> createState() => _CopyAddressValueState();
}

class _CopyAddressValueState extends State<CopyAddressValue> {
  bool _copied = false;
  Timer? _reset;
  int _attempt = 0;

  Future<void> _copy() async {
    final attempt = ++_attempt;
    final address = widget.address;
    // Safari requires the clipboard call in the user gesture, before any
    // animation or asynchronous delay.
    final success = await _writeAddress(address);
    if (!mounted || attempt != _attempt || address != widget.address) return;
    _reset?.cancel();
    if (!success) {
      if (_copied) setState(() => _copied = false);
      showSteriaNotice(context, 'Не удалось скопировать адрес');
      return;
    }
    if (!_copied) setState(() => _copied = true);
    _reset = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  void didUpdateWidget(covariant CopyAddressValue oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.address != widget.address) {
      ++_attempt;
      _reset?.cancel();
      _copied = false;
    }
  }

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Tooltip(
      message: 'Скопировать адрес',
      excludeFromSemantics: true,
      child: SteriaPressable(
        key: const ValueKey('house-copy-address'),
        label: 'Скопировать адрес: ${widget.address}',
        semanticValue: _copied ? 'Адрес скопирован' : null,
        semanticLiveRegion: _copied,
        onTap: _copy,
        scale: 1,
        highlight: true,
        child: ExcludeSemantics(child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(child: widget.heading==null?Text(widget.address,style:widget.style):
              Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
                Text(widget.heading!,style:TextStyle(fontSize:13,height:1.25,color:Theme.of(context).colorScheme.onSurfaceVariant)),
                Text(widget.address,style:widget.style.copyWith(height:1.22)),
              ])),
            const SizedBox(width: 8),
            Icon(
              _copied ? Icons.check : widget.icon,
              key: _copied ? const ValueKey('house-copy-address-confirmed') : null,
              size: 20,
              color: widget.iconColor ?? Theme.of(context).colorScheme.primary,
            ),
          ],
        )),
      ),
  );
}
