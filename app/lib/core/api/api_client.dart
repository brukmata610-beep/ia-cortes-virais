import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../errors/app_exception.dart';

typedef TokenProvider = String? Function();

/// Cliente da API do servidor (FastAPI). Envia o token do Supabase quando
/// a rota exige login e converte falhas em [AppException] legíveis.
class ApiClient {
  ApiClient({
    required String baseUrl,
    TokenProvider? tokenProvider,
    http.Client? httpClient,
  })  : _baseUrl = baseUrl.endsWith('/')
            ? baseUrl.substring(0, baseUrl.length - 1)
            : baseUrl,
        _tokenProvider = tokenProvider,
        _http = httpClient ?? http.Client();

  final String _baseUrl;
  final TokenProvider? _tokenProvider;
  final http.Client _http;

  /// Tempo longo de propósito: no plano gratuito do servidor, a primeira
  /// chamada depois de um período parado pode levar cerca de 1 minuto.
  static const Duration _timeout = Duration(seconds: 90);

  Future<Map<String, dynamic>> get(
    String path, {
    bool authenticated = false,
  }) {
    return _request('GET', path, authenticated: authenticated);
  }

  Future<Map<String, dynamic>> post(
    String path, {
    Object? body,
    bool authenticated = false,
  }) {
    return _request('POST', path, body: body, authenticated: authenticated);
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Object? body,
    required bool authenticated,
  }) async {
    final headers = <String, String>{'Accept': 'application/json'};

    if (body != null) {
      headers['Content-Type'] = 'application/json; charset=utf-8';
    }

    if (authenticated) {
      final token = _tokenProvider?.call();
      if (token == null || token.isEmpty) {
        throw const AppException('Sessão expirada. Entre novamente.');
      }
      headers['Authorization'] = 'Bearer $token';
    }

    final uri = Uri.parse('$_baseUrl$path');

    try {
      final http.Response response;
      if (method == 'POST') {
        response = await _http
            .post(
              uri,
              headers: headers,
              body: body == null ? null : jsonEncode(body),
            )
            .timeout(_timeout);
      } else {
        response = await _http.get(uri, headers: headers).timeout(_timeout);
      }
      return _decode(response);
    } on TimeoutException {
      throw const AppException(
        'O servidor demorou para responder. Tente novamente.',
      );
    } on SocketException {
      throw const AppException(
        'Sem conexão com o servidor. Verifique sua internet.',
      );
    } on http.ClientException {
      throw const AppException(
        'Sem conexão com o servidor. Verifique sua internet.',
      );
    }
  }

  Map<String, dynamic> _decode(http.Response response) {
    Object? body;
    try {
      body = response.bodyBytes.isEmpty
          ? null
          : jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      body = null;
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (body is Map<String, dynamic>) return body;
      throw const AppException('Resposta inesperada do servidor.');
    }

    throw AppException(_errorMessage(response.statusCode, body));
  }

  String _errorMessage(int status, Object? body) {
    if (body is Map<String, dynamic>) {
      final error = body['error'];
      if (error is Map<String, dynamic> && error['message'] is String) {
        return error['message'] as String;
      }
    }
    if (status == 401) return 'Sessão inválida ou expirada. Entre novamente.';
    return 'Erro no servidor ($status).';
  }
}
