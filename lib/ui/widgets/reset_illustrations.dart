import 'package:flutter/material.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';

import 'package:steriaf/bloc/house/house.dart';

const String resetIllustrationsTitle = 'Сбросить рисунки ИИ';

/// Asks for the code of the owner and removes all drawings on the backend.
Future<void> resetIllustrations(BuildContext context) => showDialog<void>(
  context: context,
  animationStyle: MediaQuery.disableAnimationsOf(context)
      ? AnimationStyle.noAnimation
      : null,
  builder: (_) => const _ResetDialog(),
);

class _ResetDialog extends StatefulWidget {
  const _ResetDialog();

  @override
  State<_ResetDialog> createState() => _ResetDialogState();
}

class _ResetDialogState extends State<_ResetDialog> {
  final _code = TextEditingController();
  bool _busy = false;
  bool _done = false;
  String? _problem;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _reset() async {
    if (_busy || _code.text.isEmpty) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    final problem = await HouseRepository().resetIllustrations(_code.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _done = problem == null;
      _problem = switch (problem) {
        null => null,
        ResetProblem.wrongCode => 'Неверный код',
        ResetProblem.turnedOff => 'Сброс выключен: на сервере не задан код',
        ResetProblem.failed => 'Не получилось, попробуйте ещё раз',
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final dialog = _done
        ? AlertDialog(
            title: const Text('Рисунки удалены'),
            content: const Text(
              'Новый рисунок можно создать вручную в карточке здания. Открытие карточки не запускает генерацию.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Готово'),
              ),
            ],
          )
        : AlertDialog(
            title: const Text('$resetIllustrationsTitle?'),
            scrollable: true,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Рисунки всех зданий удалятся у всех, вернуть их '
                  'нельзя. Каждый новый рисунок стоит денег.',
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _code,
                  obscureText: true,
                  enabled: !_busy,
                  autocorrect: false,
                  enableSuggestions: false,
                  onSubmitted: (_) => _reset(),
                  decoration: InputDecoration(
                    labelText: 'Код владельца',
                    errorText: _problem,
                    errorMaxLines: 3,
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Отмена'),
              ),
              TextButton(
                onPressed: _busy ? null : _reset,
                child: _busy
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Удалить'),
              ),
            ],
          );
    final colors = Theme.of(context).extension<GlassColors>();
    if (colors == null) return dialog;
    return Theme(
      data: Theme.of(context).copyWith(
        dialogTheme: DialogThemeData(
          backgroundColor: colors.glass.withValues(alpha: .96),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(32),
          ),
        ),
      ),
      child: dialog,
    );
  }
}
