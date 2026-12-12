import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ia_cortes_virais/core/api/api_client.dart';
import 'package:ia_cortes_virais/core/errors/app_exception.dart';

void main() {
  test('get devolve o JSON quando a resposta é 200', () async {
    final client = MockClient((request) async {
      expect(request.url.toString(), 'http://localhost:8000/health');
      return http.Response(
        '{"status":"ok"}',
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    final api = ApiClient(baseUrl: 'http://localhost:8000/', httpClient: client);

    final body = await api.get('/health');

    expect(body['status'], 'ok');
  });

  test('envia o token quando authenticated é true', () async {
    String? recebido;
    final client = MockClient((request) async {
      recebido = request.headers['Authorization'];
      return http.Response('{"id":"u1"}', 200);
    });
    final api = ApiClient(
      baseUrl: 'http://localhost:8000',
      tokenProvider: () => 'token-abc',
      httpClient: client,
    );

    await api.get('/me', authenticated: true);

    expect(recebido, 'Bearer token-abc');
  });

  test('sem token em rota autenticada lança AppException', () async {
    final api = ApiClient(
      baseUrl: 'http://localhost:8000',
      tokenProvider: () => null,
      httpClient: MockClient((_) async => http.Response('{}', 200)),
    );

    await expectLater(
      api.get('/me', authenticated: true),
      throwsA(isA<AppException>()),
    );
  });

  test('usa a mensagem de erro enviada pela API', () async {
    final client = MockClient(
      (request) async => http.Response.bytes(
        utf8.encode(
          '{"error":{"status":401,"message":"Sessão inválida ou expirada."}}',
        ),
        401,
        headers: {'content-type': 'application/json'},
      ),
    );
    final api = ApiClient(baseUrl: 'http://localhost:8000', httpClient: client);

    await expectLater(
      api.get('/me'),
      throwsA(
        isA<AppException>().having(
          (e) => e.message,
          'message',
          'Sessão inválida ou expirada.',
        ),
      ),
    );
  });

  test('falha de rede vira mensagem amigável', () async {
    final client = MockClient((_) async => throw http.ClientException('falha'));
    final api = ApiClient(baseUrl: 'http://localhost:8000', httpClient: client);

    await expectLater(
      api.get('/health'),
      throwsA(
        isA<AppException>().having(
          (e) => e.message,
          'message',
          contains('Sem conexão'),
        ),
      ),
    );
  });
}
