import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';
import 'screens/login_screen.dart';
import 'services/router_controller.dart';

void main() {
  runApp(
    ChangeNotifierProvider(
      create: (_) => RouterController(),
      child: const HaresAlShabakaApp(),
    ),
  );
}

class HaresAlShabakaApp extends StatelessWidget {
  const HaresAlShabakaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'حارس الشبكة',
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar', 'EG'),
      supportedLocales: const [Locale('ar', 'EG'), Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0B1221),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF007BFF),
          secondary: Color(0xFF00D2FF),
          tertiary: Color(0xFF00E676),
          surface: Color(0xFF131D33),
        ),
        cardTheme: CardTheme(
          color: const Color(0xFF131D33),
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: Colors.white.withOpacity(0.06)),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xFF0B1221),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: Colors.white.withOpacity(0.12)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: Colors.white.withOpacity(0.12)),
          ),
        ),
        useMaterial3: true,
      ),
      home: const LoginScreen(),
    );
  }
}
