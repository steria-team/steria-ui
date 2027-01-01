import 'package:steriaf/api/owner_http.dart' show publicGuest;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/account/account.dart';
import 'package:steriaf/bloc/house/house.dart';
import 'package:steriaf/ui/glass/glass_surface.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/glass/glass_widgets.dart';
import 'building_sheet_navigation.dart';

/// The heading of what can still be found out. The same in every city.
class CardCompletionTitle extends StatelessWidget {
  const CardCompletionTitle({super.key});

  @override
  Widget build(BuildContext context) => publicGuest || BuildingSheetNavigationScope.maybeOf(context)!=null
    ? const SizedBox.shrink() : Padding(
    padding: const EdgeInsets.only(top: 14, bottom: 2),
    child: Semantics(
      header: true,
      child: const Text(
        'Дополнить карточку',
        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
      ),
    ),
  );
}

/// A button of the building card in both designs.
class CardAction extends StatelessWidget {
  const CardAction(this.title, this.onTap, {super.key});

  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<GlassColors>();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: colors == null
          ? OutlinedButton(
              onPressed: onTap,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(44, 44),
                visualDensity: VisualDensity.standard,
                tapTargetSize: MaterialTapTargetSize.padded,
              ),
              child: Text(title),
            )
          : Pressable(
              onTap: onTap,
              child: GlassSurface(
                radius: 22,
                blur: false,
                minTint: .75,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Center(
                  child: Text(
                    title,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: colors.accent,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

/// One invitation for a guest, however many searches the card offers.
class CardSignIn extends StatelessWidget {
  const CardSignIn({super.key, required this.house, this.showMessage = true});

  final HouseData house;
  final bool showMessage;

  @override
  Widget build(BuildContext context) {
    final account = context.watch<AccountCubit>();
    if (publicGuest || account.state.signedIn) return const SizedBox.shrink();
    return Column(
      key: const ValueKey('card-sign-in'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 6),
        if (showMessage) const Text('Войдите, чтобы искать недостающие сведения.'),
        for (final provider in account.state.providers)
          CardAction(
            'Войти через ${provider.title}',
            () => account.signIn(provider, house: house.signInTarget),
          ),
      ],
    );
  }
}
