import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:steriaf/pages/main_page.dart';
import 'package:steriaf/steria_provider.dart';

void main() {
  runApp(
    MultiProvider(
      providers: [ChangeNotifierProvider(create: (_) => HouseProvider())],
      child: const SteriaApp(),
    ),
  );
}

class SteriaApp extends StatelessWidget {
  const SteriaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Steria',
      theme: ThemeData(
        primarySwatch: Colors.grey,
        textTheme: const TextTheme(titleLarge: TextStyle(color: Colors.red)),
        visualDensity: VisualDensity.adaptivePlatformDensity,
      ),
      initialRoute: '/',
      routes: {
        '/': (context) => const StartPage(),
        '/houseInfo': (context) => const MainPage(),
      },
    );
  }
}
