import 'package:material_ui/material_ui.dart';

import 'screens/editor_screen.dart';

void main() {
  runApp(const DartEditorApp());
}

class DartEditorApp extends StatelessWidget {
  const DartEditorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Dart Code Editor',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0175C2), // Dart blue
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const EditorScreen(),
    );
  }
}
