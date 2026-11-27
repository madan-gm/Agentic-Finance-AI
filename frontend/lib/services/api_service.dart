import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

class ApiService {
  static const String _webBaseUrl = 'http://127.0.0.1:8000';
  static const String _androidBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2:8000',
  );
  static const String _configuredBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
  );
  static String get baseUrl => _configuredBaseUrl.isNotEmpty
      ? _configuredBaseUrl
      : kIsWeb
      ? _webBaseUrl
      : _androidBaseUrl;
  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  Future<String?> get _token => _storage.read(key: 'access_token');

  Future<Map<String, dynamic>> register({
    required String name,
    required String email,
    required String password,
  }) => _authenticate('/auth/register', {
    'name': name,
    'email': email,
    'password': password,
  });

  Future<Map<String, dynamic>> login({
    required String email,
    required String password,
  }) => _authenticate('/auth/login', {'email': email, 'password': password});

  Future<Map<String, dynamic>> _authenticate(
    String path,
    Map<String, String> payload,
  ) async {
    final response = await http
        .post(
          Uri.parse('$baseUrl/api$path'),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 10));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(_errorMessage(response));
    }
    final result = jsonDecode(response.body) as Map<String, dynamic>;
    await _storage.write(
      key: 'access_token',
      value: result['access_token'] as String,
    );
    return result['user'] as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> currentUser() async {
    final token = await _token;
    if (token == null) throw StateError('No saved session');
    final response = await http
        .get(
          Uri.parse('$baseUrl/api/auth/me'),
          headers: {
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
        )
        .timeout(const Duration(seconds: 10));
    if (response.statusCode == 401 || response.statusCode == 403) {
      await logout();
      throw Exception('Your session expired. Please sign in again.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(_errorMessage(response));
    }
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<void> logout() => _storage.delete(key: 'access_token');

  Future<Map<String, String>> _authorizedHeaders({
    bool jsonBody = false,
  }) async {
    final token = await _token;
    if (token == null) throw StateError('Sign in to continue.');
    return {
      if (jsonBody) 'Content-Type': 'application/json',
      'Accept': 'application/json',
      'Authorization': 'Bearer $token',
    };
  }

  Future<Map<String, dynamic>> _authorizedObjectResponse(
    http.Response response,
  ) async {
    if (response.statusCode == 401 || response.statusCode == 403) {
      await logout();
      throw Exception('Session expired. Please sign in again.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(_errorMessage(response));
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Expected a JSON object response.');
    }
    return decoded;
  }

  // GET: Fetch all transactions.
  Future<List<Map<String, dynamic>>> fetchTransactions() async {
    final response = await http
        .get(
          Uri.parse('$baseUrl/api/transactions'),
          headers: await _authorizedHeaders(),
        )
        .timeout(const Duration(seconds: 10));

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(_errorMessage(response));
    }

    final decoded = jsonDecode(response.body);

    final List<dynamic> items;
    if (decoded is List<dynamic>) {
      items = decoded;
    } else if (decoded is Map<String, dynamic> &&
        decoded['transactions'] is List<dynamic>) {
      items = decoded['transactions'] as List<dynamic>;
    } else {
      throw const FormatException('Expected a JSON array of transactions.');
    }

    return items
        .map((item) {
          if (item is! Map<String, dynamic>) {
            throw const FormatException(
              'Expected each transaction to be a JSON object.',
            );
          }

          return item;
        })
        .toList(growable: true);
  }

  // POST: Create a transaction.
  Future<Map<String, dynamic>> createTransaction({
    required String date,
    required String description,
    required double amount,
    required String type,
    required String category,
  }) async {
    if (type != 'income' && type != 'expense') {
      throw ArgumentError.value(
        type,
        'type',
        'Transaction type must be income or expense.',
      );
    }

    final response = await http
        .post(
          Uri.parse('$baseUrl/api/transactions'),
          headers: await _authorizedHeaders(jsonBody: true),
          body: jsonEncode({
            'date': date,
            'description': description,
            'amount': amount,
            'type': type,
            'category': category,
          }),
        )
        .timeout(const Duration(seconds: 10));

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(_errorMessage(response));
    }

    final decoded = jsonDecode(response.body);

    if (decoded is Map<String, dynamic>) {
      return decoded;
    }

    throw Exception('Unexpected transaction response');
  }

  // DELETE: Remove a transaction.
  Future<void> deleteTransaction(String transactionId) async {
    final response = await http
        .delete(
          Uri.parse(
            '$baseUrl/api/transactions/${Uri.encodeComponent(transactionId)}',
          ),
          headers: await _authorizedHeaders(),
        )
        .timeout(const Duration(seconds: 10));

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(_errorMessage(response));
    }
  }

  Future<int> deleteTransactionsByMonth({
    required int month,
    required int year,
  }) async {
    if (month < 1 || month > 12) {
      throw ArgumentError.value(
        month,
        'month',
        'Month must be between 1 and 12.',
      );
    }
    if (year < 1900 || year > 9999) {
      throw ArgumentError.value(
        year,
        'year',
        'Year must be between 1900 and 9999.',
      );
    }

    final uri = Uri.parse(
      '$baseUrl/api/transactions/by-month',
    ).replace(queryParameters: {'month': '$month', 'year': '$year'});
    final response = await http
        .delete(uri, headers: await _authorizedHeaders())
        .timeout(const Duration(seconds: 20));
    final result = await _authorizedObjectResponse(response);
    if (result['deleted_count'] is! int) {
      throw const FormatException('Unexpected month deletion response.');
    }
    return result['deleted_count'] as int;
  }

  Future<Map<String, dynamic>> previewTransactionsCsv({
    required String fileName,
    required Uint8List bytes,
  }) async {
    final request = http.MultipartRequest(
      'POST',
      Uri.parse('$baseUrl/api/transactions/import/preview'),
    );
    request.headers.addAll(await _authorizedHeaders());
    request.files.add(
      http.MultipartFile.fromBytes('file', bytes, filename: fileName),
    );
    final streamedResponse = await request.send().timeout(
      const Duration(seconds: 30),
    );
    final response = await http.Response.fromStream(
      streamedResponse,
    ).timeout(const Duration(seconds: 30));
    final result = await _authorizedObjectResponse(response);
    if (result['valid_rows'] is! List ||
        result['invalid_rows'] is! List ||
        result['summary'] is! Map<String, dynamic>) {
      throw const FormatException('Unexpected CSV preview response.');
    }
    return result;
  }

  Future<Map<String, dynamic>> importTransactionsCsv({
    required List<Map<String, dynamic>> records,
  }) async {
    final response = await http
        .post(
          Uri.parse('$baseUrl/api/transactions/import'),
          headers: await _authorizedHeaders(jsonBody: true),
          body: jsonEncode({'records': records}),
        )
        .timeout(const Duration(seconds: 30));
    final result = await _authorizedObjectResponse(response);
    if (result['imported_records'] is! int ||
        result['skipped_duplicates'] is! int ||
        result['invalid_records'] is! int ||
        result['errors'] is! List) {
      throw const FormatException('Unexpected CSV import response.');
    }
    return result;
  }

  Future<Map<String, dynamic>> fetchBudgets({
    required int year,
    required int month,
  }) async {
    final uri = Uri.parse(
      '$baseUrl/api/budgets',
    ).replace(queryParameters: {'year': '$year', 'month': '$month'});
    final response = await http
        .get(uri, headers: await _authorizedHeaders())
        .timeout(const Duration(seconds: 10));
    final result = await _authorizedObjectResponse(response);
    if (result['budgets'] is! List || result['warnings'] is! List) {
      throw const FormatException('Unexpected budget overview response.');
    }
    return result;
  }

  Future<Map<String, dynamic>> createBudget({
    required int year,
    required int month,
    required String category,
    required String amount,
  }) async {
    final response = await http
        .post(
          Uri.parse('$baseUrl/api/budgets'),
          headers: await _authorizedHeaders(jsonBody: true),
          body: jsonEncode({
            'year': year,
            'month': month,
            'category': category,
            'amount': amount,
          }),
        )
        .timeout(const Duration(seconds: 10));
    return _authorizedObjectResponse(response);
  }

  Future<Map<String, dynamic>> updateBudget({
    required String budgetId,
    required String amount,
    required bool confirmChange,
  }) async {
    final response = await http
        .put(
          Uri.parse('$baseUrl/api/budgets/${Uri.encodeComponent(budgetId)}'),
          headers: await _authorizedHeaders(jsonBody: true),
          body: jsonEncode({'amount': amount, 'confirm_change': confirmChange}),
        )
        .timeout(const Duration(seconds: 10));
    return _authorizedObjectResponse(response);
  }

  Future<Map<String, dynamic>> askAssistant(String message) async {
    final response = await http
        .post(
          Uri.parse('$baseUrl/api/assistant/ask'),
          headers: await _authorizedHeaders(jsonBody: true),
          body: jsonEncode({'message': message}),
        )
        .timeout(const Duration(seconds: 20));
    return _authorizedObjectResponse(response);
  }

  String _errorMessage(http.Response response) {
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
