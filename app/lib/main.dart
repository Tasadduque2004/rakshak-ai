import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'firebase_options.dart';
import 'screens/auth_screen.dart';
import 'screens/home_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  runApp(const RakshakApp());
}

class RakshakApp extends StatefulWidget {
  const RakshakApp({super.key});

  @override
  State<RakshakApp> createState() => _RakshakAppState();
}

class _RakshakAppState extends State<RakshakApp> {
  bool _guestMode = false;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Rakshak AI',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorSchemeSeed: Colors.redAccent,
      ),
      home: StreamBuilder<User?>(
        stream: FirebaseAuth.instance.authStateChanges(),
        builder: (context, snapshot) {
          if (snapshot.hasData || _guestMode) {
            return const HomeScreen();
          }
          return AuthScreen(
            onGuestContinue: () => setState(() => _guestMode = true),
          );
        },
      ),
    );
  }
}
