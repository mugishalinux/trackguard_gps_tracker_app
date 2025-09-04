import 'package:dio/dio.dart';

class ApiClient {
  ApiClient._();
  static final I = ApiClient._();

  // IMPORTANT: when testing on a REAL DEVICE, do NOT use "localhost".
  // Use your computer's LAN IP, e.g. "http://192.168.1.10:8000"
  // static const String baseUrl = 'http://192.168.1.64:8000';
  static const String baseUrl = 'http://172.20.10.3:8000';

  final Dio dio = Dio(
    BaseOptions(
      baseUrl: baseUrl,
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 12),
      headers: {
        'accept': '*/*',
        'Content-Type': 'application/json',
      },
    ),
  );

  void setAuthToken(String? token) {
    if (token == null || token.isEmpty) {
      dio.options.headers.remove('Authorization');
    } else {
      dio.options.headers['Authorization'] = 'Bearer $token';
    }
  }
}
