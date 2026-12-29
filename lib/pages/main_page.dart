import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:steriaf/steria_provider.dart';
import 'package:steriaf/ui_components/components.dart' as ui;

class MainPage extends StatelessWidget {
  const MainPage({super.key});

  Widget _getPageOfState(StatePage statePage) {
    switch (statePage) {
      case StatePage.loadingPage:
        return const ui.LoadingCardWidget();
      case StatePage.errorPage:
        return const ui.ErrorCardWidget();
      case StatePage.homePage:
        return const ui.HouseCardInfoWidget();
    }
  }

  @override
  Widget build(BuildContext context) {
    final statePage = context.watch<HouseProvider>().currentState;

    return Scaffold(
      backgroundColor: Theme.of(context).primaryColor,
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20.0),
        child: ListView(
          children: <Widget>[
            const SizedBox(height: 20.0),
            const ui.SearchBlockWidget(),
            _getPageOfState(statePage),
            const ui.VersionInfoWidget(),
          ],
        ),
      ),
    );
  }
}

class StartPage extends StatelessWidget {
  const StartPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).primaryColor,
      body: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 20.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[ui.SearchBlockWidget(), ui.VersionInfoWidget()],
        ),
      ),
    );
  }
}
