import 'package:flutter/material.dart';
import 'package:trackguard_gps_tracker_app/services/auth_storage.dart';
import 'services/api_client.dart';
import 'pages/login_page.dart';
import 'pages/tracker_page.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const TrackerApp());
}

class TrackerApp extends StatelessWidget {
  const TrackerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Tracker App',
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF3A7AFE),
        useMaterial3: true,
      ),
      home: const _Root(),
      routes: {
        LoginPage.routeName: (_) => const LoginPage(),
        TrackerPage.routeName: (_) => const TrackerPage(),
      },
    );
  }
}

class _Root extends StatefulWidget {
  const _Root();

  @override
  State<_Root> createState() => _RootState();
}

class _RootState extends State<_Root> {
  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    final logged = await AuthStorage.isLoggedIn();
    final token = await AuthStorage.getToken();
    ApiClient.I.setAuthToken(token);

    if (!mounted) return;
    if (logged) {
      Navigator.pushReplacementNamed(context, TrackerPage.routeName);
    } else {
      Navigator.pushReplacementNamed(context, LoginPage.routeName);
    }
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(child: CircularProgressIndicator()),
    );
  }
}
