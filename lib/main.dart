import 'package:material_ui/material_ui.dart';

import 'ui/connect_screen.dart';

void main() {
  runApp(const CarCheckApp());
}

class CarCheckApp extends StatelessWidget {
  const CarCheckApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'CarCheck',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.indigo,
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      // The whole app is Persian, so lay it out right-to-left.
      builder: (context, child) =>
          Directionality(textDirection: TextDirection.rtl, child: child!),
      home: const ConnectScreen(),
    );
  }
}
