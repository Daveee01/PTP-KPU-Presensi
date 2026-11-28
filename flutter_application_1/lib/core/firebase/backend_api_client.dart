import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../data/workspace_repository.dart';

/// Fallback server client calling the local/hosted Next.js Admin Server API
/// when Firebase Cloud Functions are not deployed (e.g. Firebase Spark plan).
class BackendApiClient {
  static const String _configuredBase = String.fromEnvironment('BACKEND_API_URL');

  static String get baseUrl {
    if (_configuredBase.isNotEmpty) {
      return _configuredBase.replaceAll(RegExp(r'/$'), '');
    }
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:3000';
    }
    return 'http://127.0.0.1:3000';
  }

  static Future<Map<String, dynamic>> postJson(
    String path,
    Map<String, dynamic> body,
  ) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw const StorageException('Sesi login tidak aktif. Silakan masuk kembali.');
    }
    final token = await user.getIdToken();
    final uri = Uri.parse('$baseUrl$path');

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final request = await client.postUrl(uri);
      request.headers.set(HttpHeaders.contentTypeHeader, 'application/json; charset=utf-8');
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      request.add(utf8.encode(jsonEncode(body)));

      final response = await request.close().timeout(const Duration(seconds: 15));
      final rawBody = await response.transform(utf8.decoder).join();
      Map<String, dynamic> parsed = {};
      try {
        final decoded = jsonDecode(rawBody);
        if (decoded is Map<String, dynamic>) parsed = decoded;
      } catch (_) {}

      if (response.statusCode < 200 || response.statusCode >= 300 || parsed['success'] != true) {
        throw StorageException(
          parsed['message']?.toString() ??
              'Permintaan ke server gagal (HTTP ${response.statusCode}).',
        );
      }
      return parsed;
    } on StorageException {
      rethrow;
    } catch (_) {
      throw const StorageException(
        'Tidak dapat terhubung ke server lokal (pastikan Portal Admin npm run dev sedang berjalan).',
      );
    } finally {
      client.close();
    }
  }
}
