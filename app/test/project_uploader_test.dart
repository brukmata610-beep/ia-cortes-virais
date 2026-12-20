import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ia_cortes_virais/core/api/api_client.dart';
import 'package:ia_cortes_virais/core/errors/app_exception.dart';
import 'package:ia_cortes_virais/features/projects/project_uploader.dart';

http.Response jsonResponse(Object body, [int status = 200]) {
  return http.Response.bytes(
    utf8.encode(jsonEncode(body)),
    status,
    headers: {'content-type': 'application/json'},
  );
}

File tempFile(int length) {
  final dir = Directory.systemTemp.createTempSync('uploader_test');
  addTearDown(() => dir.deleteSync(recursive: true));
  final file = File('${dir.path}/video.mp4');
  file.writeAsBytesSync(List<int>.generate(length, (i) => i % 256));
  return file;
}

/// Servidor e armazenamento de mentira. O servidor pede partes de 10 bytes.
class Harness {
  Harness({bool failFirstPutOfPart1 = false, bool storageDown = false}) {
    var part1Puts = 0;

    final apiClient = MockClient((request) async {
      final path = request.url.path;
      apiCalls.add('${request.method} $path');

      if (request.method == 'POST' && path == '/projects') {
        createBody = jsonDecode(request.body) as Map<String, dynamic>;
        return jsonResponse(
          {'project_id': 'p1', 'part_size_bytes': 10, 'part_count': 3},
          201,
        );
      }

      final part = RegExp(r'^/projects/p1/upload/parts/(\d+)$').firstMatch(path);
      if (part != null) {
        return jsonResponse({
          'part_number': int.parse(part.group(1)!),
          'url': 'http://storage.test/part/${part.group(1)}',
          'expires_in_seconds': 3600,
        });
      }

      if (path == '/projects/p1/upload/complete') {
        completeBody = jsonDecode(request.body) as Map<String, dynamic>;
        return jsonResponse({'status': 'queued', 'message': 'ok'});
      }

      if (path == '/projects/p1/cancel') {
        return jsonResponse({'status': 'canceled', 'message': 'Cancelado.'});
      }

      return http.Response('{}', 404);
    });

    final storageClient = MockClient((request) async {
      expect(request.method, 'PUT');
      // O token do usuário nunca pode ir para o armazenamento.
      expect(request.headers.containsKey('Authorization'), isFalse);
      putLengths.add(request.bodyBytes.length);

      final part = request.url.pathSegments.last;
      if (storageDown) return http.Response('erro', 500);
      if (failFirstPutOfPart1 && part == '1' && part1Puts++ == 0) {
        return http.Response('erro', 500);
      }
      return http.Response('', 200, headers: {'etag': '"etag-$part"'});
    });

    api = ApiClient(
      baseUrl: 'http://api.test',
      tokenProvider: () => 'tok',
      httpClient: apiClient,
    );
    uploader = ApiProjectUploader(
      api: api,
      httpClient: storageClient,
      retryDelay: Duration.zero,
    );
  }

  final apiCalls = <String>[];
  final putLengths = <int>[];
  Map<String, dynamic>? createBody;
  Map<String, dynamic>? completeBody;
  late final ApiClient api;
  late final ApiProjectUploader uploader;
}

void main() {
  test('envia o vídeo em partes e conclui o upload', () async {
    final h = Harness();
    final file = tempFile(25);
    final progress = <int>[];

    final id = await h.uploader.upload(
      file: file,
      filename: 'live.mp4',
      title: 'Minha live',
      token: UploadToken(),
      onProgress: (sent, total) => progress.add(sent),
    );

    expect(id, 'p1');
    expect(h.createBody, {
      'title': 'Minha live',
      'filename': 'live.mp4',
      'size_bytes': 25,
    });
    expect(h.putLengths, [10, 10, 5]);
    expect(progress, [0, 10, 20, 25]);
    expect(h.completeBody, {
      'parts': [
        {'part_number': 1, 'etag': '"etag-1"'},
        {'part_number': 2, 'etag': '"etag-2"'},
        {'part_number': 3, 'etag': '"etag-3"'},
      ],
    });
    expect(h.apiCalls.first, 'POST /projects');
    expect(h.apiCalls.last, 'POST /projects/p1/upload/complete');
  });

  test('cancelar no meio interrompe o envio e cancela o projeto', () async {
    final h = Harness();
    final token = UploadToken();

    await expectLater(
      h.uploader.upload(
        file: tempFile(25),
        filename: 'live.mp4',
        title: 'Minha live',
        token: token,
        onProgress: (sent, total) {
          if (sent >= 10) token.cancel();
        },
      ),
      throwsA(isA<UploadCancelled>()),
    );

    expect(h.putLengths, [10]);
    expect(h.apiCalls, contains('POST /projects/p1/cancel'));
    expect(h.apiCalls, isNot(contains('POST /projects/p1/upload/complete')));
  });

  test('repete a parte quando o armazenamento falha uma vez', () async {
    final h = Harness(failFirstPutOfPart1: true);

    final id = await h.uploader.upload(
      file: tempFile(25),
      filename: 'live.mp4',
      title: 'Minha live',
      token: UploadToken(),
      onProgress: (sent, total) {},
    );

    expect(id, 'p1');
    expect(h.putLengths, [10, 10, 10, 5]);
  });

  test('desiste depois de 3 tentativas e cancela o projeto', () async {
    final h = Harness(storageDown: true);

    await expectLater(
      h.uploader.upload(
        file: tempFile(25),
        filename: 'live.mp4',
        title: 'Minha live',
        token: UploadToken(),
        onProgress: (sent, total) {},
      ),
      throwsA(isA<AppException>()),
    );

    expect(h.putLengths.length, 3);
    expect(h.apiCalls, contains('POST /projects/p1/cancel'));
    expect(h.apiCalls, isNot(contains('POST /projects/p1/upload/complete')));
  });

  test('arquivo vazio é recusado sem falar com o servidor', () async {
    final h = Harness();

    await expectLater(
      h.uploader.upload(
        file: tempFile(0),
        filename: 'vazio.mp4',
        title: 'Vazio',
        token: UploadToken(),
        onProgress: (sent, total) {},
      ),
      throwsA(isA<AppException>()),
    );

    expect(h.apiCalls, isEmpty);
  });
}
