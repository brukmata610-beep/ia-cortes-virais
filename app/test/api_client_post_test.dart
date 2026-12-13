import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ia_cortes_virais/core/api/api_client.dart';
import 'package:ia_cortes_virais/core/errors/app_exception.dart';

void main() {
  test('post envia o JSON, o token e devolve a resposta', () async {
    late http.Request recebido;
    final client = MockClient((request) async {
      recebido = request;
      return http.Response.bytes(
        utf8.encode('{"message":"Projeto cancelado."}'),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    final api = ApiClient(
      baseUrl: 'http://localhost:8000',
      tokenProvider: () => 'token-abc',
      httpClient: client,
    );

    final body = await api.post(
      '/projects/p1/cancel',
      body: {'motivo': 'teste'},
      authenticated: true,
    );

    expect(body['message'], 'Projeto cancelado.');
    expect(recebido.method, 'POST');
    expect(recebido.url.toString(), 'http://localhost:8000/projects/p1/cancel');
    expect(recebido.headers['Authorization'], 'Bearer token-abc');
    expect(recebido.headers['Content-Type'], contains('application/json'));
    expect(jsonDecode(recebido.body), {'motivo': 'teste'});
  });

  test('post devolve a mensagem de erro enviada pela API', () async {
    final client = MockClient(
      (request) async => http.Response.bytes(
        utf8.encode(
          '{"error":{"status":409,"message":"Este projeto já foi finalizado."}}',
        ),
        409,
        headers: {'content-type': 'application/json'},
      ),
    );
    final api = ApiClient(
      baseUrl: 'http://localhost:8000',
      tokenProvider: () => 'token',
      httpClient: client,
    );

    await expectLater(
      api.post('/projects/p1/cancel', authenticated: true),
      throwsA(
        isA<AppException>().having(
          (e) => e.message,
          'message',
          'Este projeto já foi finalizado.',
        ),
      ),
    );
  });
}
