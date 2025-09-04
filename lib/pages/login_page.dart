import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../services/api_client.dart';
import '../services/auth_storage.dart';
import 'tracker_page.dart';

class LoginPage extends StatefulWidget {
  static const routeName = '/login';
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  static const kPrimary = Color(0xFF3A7AFE);

  final _phone = TextEditingController();
  final _password = TextEditingController();
  bool _loading = false;
  bool _showPass = false;

  InputDecoration _dec(String hint, {Widget? suffix}) => InputDecoration(
    hintText: hint,
    filled: true,
    fillColor: const Color(0xFFF2F4F7),
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)),
    focusedBorder: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(12)), borderSide: BorderSide(color: kPrimary, width: 1.4)),
    suffixIcon: suffix,
  );

  Future<void> _login() async {
    final phone = _phone.text.trim();
    final pass  = _password.text;

    if (phone.isEmpty || pass.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter phone and password')));
      return;
    }

    setState(() => _loading = true);
    try {
      final res = await ApiClient.I.dio.post(
        '/user/auth/login/user',
        data: {'phone': phone, 'password': pass},
      );

      // Expected:
      // {
      //   "id": 23742,
      //   "status": 1,
      //   "names": "h placide",
      //   "access_level": "client",
      //   "jwtToken": "..."
      // }
      final m = res.data as Map<String, dynamic>;
      final token = (m['jwtToken'] ?? '').toString();
      final userId = (m['id'] is int) ? (m['id'] as int) : int.tryParse('${m['id']}') ?? 0;
      if (token.isEmpty || userId == 0) throw Exception('Invalid login response');

      await AuthStorage.saveSession(token: token, userId: userId);
      ApiClient.I.setAuthToken(token);

      if (!mounted) return;
      Navigator.pushNamedAndRemoveUntil(context, TrackerPage.routeName, (_) => false);
    } on DioException catch (e) {
      final msg = e.response?.data is Map && e.response?.data['message'] != null
          ? e.response?.data['message'].toString()
          : (e.message ?? 'Login failed');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg!)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Login')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Sign in', style: theme.textTheme.headlineMedium?.copyWith(color: kPrimary, fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            Text('Phone', style: theme.textTheme.labelLarge),
            const SizedBox(height: 6),
            TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: _dec('07xxxxxxxx')),
            const SizedBox(height: 14),
            Text('Password', style: theme.textTheme.labelLarge),
            const SizedBox(height: 6),
            TextField(
              controller: _password,
              obscureText: !_showPass,
              decoration: _dec('********',
                suffix: IconButton(
                  icon: Icon(_showPass ? Icons.visibility : Icons.visibility_off),
                  onPressed: () => setState(() => _showPass = !_showPass),
                ),
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _loading ? null : _login,
                style: ButtonStyle(
                  backgroundColor: MaterialStateProperty.all(kPrimary),
                  foregroundColor: MaterialStateProperty.all(Colors.white),
                  padding: MaterialStateProperty.all(const EdgeInsets.symmetric(vertical: 14)),
                  shape: MaterialStateProperty.all(RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                ),
                child: _loading
                    ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Text('Sign in'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
