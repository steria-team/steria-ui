import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/house/house.dart';

/// In place of a drawing that nobody has asked for yet: a new one costs money,
/// so it takes an account.
class SignInPrompt extends StatelessWidget {
  const SignInPrompt({super.key, required this.house});

  final HouseData house;

  @override
  Widget build(BuildContext context) {
    final account = context.watch<AccountCubit>();
    const text = TextStyle(color: Colors.white, fontSize: 15);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.brush_outlined, size: 44, color: Colors.white70),
            const SizedBox(height: 8),
            Text(
              account.state.problem ??
                  (account.state.providers.isEmpty
                      ? 'Новые рисунки пока недоступны'
                      : 'Войдите, и ИИ нарисует это здание'),
              textAlign: TextAlign.center,
              style: text.copyWith(fontSize: 17, fontWeight: FontWeight.w600),
            ),
            if (account.state.providers.isNotEmpty) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  for (final provider in account.state.providers)
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: const Color(0xFF1C1C1E),
                        minimumSize: const Size(0, 44),
                        shape: const StadiumBorder(),
                      ),
                      onPressed: () => account.signIn(
                        provider,
                        house: house.fullAddress,
                      ),
                      child: Text('Войти через ${provider.title}'),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'Имя и почту мы не сохраняем',
                textAlign: TextAlign.center,
                style: text.copyWith(color: Colors.white70, fontSize: 13),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
