import 'package:material_ui/material_ui.dart';

import 'controllers/vpn_controller.dart';
import 'pages/home_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final controller = VpnController();
  await controller.initialize();
  runApp(EasyClashApp(controller: controller));
}

class EasyClashApp extends StatelessWidget {
  const EasyClashApp({super.key, required this.controller});

  final VpnController controller;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'EasyClash',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.system,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF1D6FE8),
        useMaterial3: true,
        brightness: Brightness.light,
      ),
      darkTheme: ThemeData(
        colorSchemeSeed: const Color(0xFF1D6FE8),
        useMaterial3: true,
        brightness: Brightness.dark,
      ),
      home: HomePage(controller: controller),
    );
  }
}
