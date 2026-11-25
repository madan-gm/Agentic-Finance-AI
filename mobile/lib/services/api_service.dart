import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

// Android emulator: 10.0.2.2 reaches the host computer's localhost.
// Physical device: replace with your computer's LAN IP address.
const String apiBaseUrl = 'http://10.0.2.2:8000/api';

class ApiService {
  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  static Future<Map<String, dynamic>> register({
    required String name,
    required String email,
    required String password,
  }) =>
      _authenticate('/auth/register', {
        'name': name,
        'email': email,
        'password': password,
      });

  static Future<Map<String, dynamic>> login({
    required String email,
    required String password,
  }) =>
      _authenticate('/auth/login', {'email': email, 'password': password});

  static Future<Map<String, dynamic>> _authenticate(
    String endpoint,
    Map<String, String> payload,
  ) async {
    final response = await http
        .post(
          Uri.parse('$apiBaseUrl$endpoint'),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json'
          },
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 10));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(_errorMessage(response));
    }
    final result = jsonDecode(response.body) as Map<String, dynamic>;
    await _storage.write(
        key: 'access_token', value: result['access_token'] as String);
    return result['user'] as Map<String, dynamic>;
  }

  static Future<Map<String, dynamic>> currentUser() async {
    final token = await _storage.read(key: 'access_token');
    if (token == null) throw StateError('No saved session');
    final response = await http.get(
      Uri.parse('$apiBaseUrl/auth/me'),
      headers: {'Accept': 'application/json', 'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 10));
    if (response.statusCode == 401 || response.statusCode == 403) {
      await logout();
      throw Exception('Your session expired. Please sign in again.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(_errorMessage(response));
    }
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  static Future<void> logout() => _storage.delete(key: 'access_token');

  static Future<Map<String, String>> _headers() async {
    final token = await _storage.read(key: 'access_token');
    if (token == null) throw StateError('Sign in to continue.');
    return {'Accept': 'application/json', 'Authorization': 'Bearer $token'};
  }

  static Future<List<dynamic>> getTransactions() async {
    final response = await http
        .get(Uri.parse('$apiBaseUrl/transactions'), headers: await _headers())
        .timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) throw Exception(_errorMessage(response));
    return jsonDecode(response.body) as List<dynamic>;
  }

  static String _errorMessage(http.Response response) {
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic> && decoded['detail'] is String) {
        return decoded['detail'] as String;
      }
    } catch (_) {
      // Fall back to the status code when the server does not return JSON.
    }
    return 'Request failed (${response.statusCode}).';
  }
}
