import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'src/app.dart';
import 'src/rust/frb_generated.dart';
import 'src/ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await RustLib.init();
  runApp(const ProviderScope(child: MonitoryApp()));
}

class MonitoryApp extends StatelessWidget {
  const MonitoryApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '析微',
      debugShowCheckedModeBanner: false,
      theme: buildMonitoryTheme(Brightness.light, null),
      darkTheme: buildMonitoryTheme(Brightness.dark, null),
      themeMode: ThemeMode.system,
      home: const RootShell(),
    );
  }
}
