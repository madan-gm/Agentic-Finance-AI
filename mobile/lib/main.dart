import 'package:flutter/material.dart';
import 'screens/auth_screen.dart';
import 'screens/home_screen.dart';
import 'services/api_service.dart';

void main() => runApp(const AgenticFinanceApp());

class AgenticFinanceApp extends StatelessWidget {
  const AgenticFinanceApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Agentic Finance AI',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF7565DF), brightness: Brightness.dark),
          useMaterial3: true),
      home: const AuthGate(),
    );
  }
}

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  Map<String, dynamic>? _user;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _restoreSession();
  }

  Future<void> _restoreSession() async {
    try {
      final user = await ApiService.currentUser();
      if (mounted) setState(() => _user = user);
    } on StateError {
      // No saved access token is a normal first-launch state.
    } catch (_) {
      // Preserve a valid token when the API cannot be reached temporarily.
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_user == null) {
      return AuthScreen(
          onAuthenticated: (user) => setState(() => _user = user));
    }
    return HomeScreen(onLogout: () => setState(() => _user = null));
  }
}
