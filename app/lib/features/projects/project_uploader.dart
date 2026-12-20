import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import '../../core/api/api_client.dart';
import '../../core/errors/app_exception.dart';

/// Lançada quando o usuário cancela o envio.
class UploadCancelled implements Exception {
  const UploadCancelled();
}

/// Permite cancelar um envio em andamento.
class UploadToken {
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  void cancel() => _cancelled = true;
}

typedef UploadProgress = void Function(int sentBytes, int totalBytes);

abstract class ProjectUploader {
  /// Cria o projeto, envia o vídeo em partes e coloca o projeto na fila.
  /// Devolve o id do projeto criado.
  Future<String> upload({
    required File file,
    required String filename,
    required String title,
    required UploadToken token,
    required UploadProgress onProgress,
  });
}

class ApiProjectUploader implements ProjectUploader {
  ApiProjectUploader({
    required ApiClient api,
    http.Client? httpClient,
    this.retryDelay = const Duration(seconds: 2),
  })  : _api = api,
        _http = httpClient ?? http.Client();

  final ApiClient _api;
  final http.Client _http;

  /// Espera entre tentativas de uma mesma parte (multiplicada pelo nº da tentativa).
  final Duration retryDelay;

  static const int _maxAttempts = 3;
  static const Duration _partTimeout = Duration(minutes: 10);

  @override
  Future<String> upload({
    required File file,
    required String filename,
    required String title,
    required UploadToken token,
    required UploadProgress onProgress,
  }) async {
    final totalBytes = await file.length();
    if (totalBytes <= 0) {
      throw const AppException('O arquivo está vazio.');
    }

    final created = await _api.post(
      '/projects',
      body: {
        'title': title,
        'filename': filename,
        'size_bytes': totalBytes,
      },
      authenticated: true,
    );

    final projectId = created['project_id'];
    final partSize = created['part_size_bytes'];
    final partCount = created['part_count'];
    if (projectId is! String ||
        partSize is! int ||
        partCount is! int ||
        partSize <= 0 ||
        partCount <= 0) {
      throw const AppException('Resposta inesperada do servidor.');
    }

    final parts = await _sendParts(
      projectId: projectId,
      file: file,
      totalBytes: totalBytes,
      partSize: partSize,
      partCount: partCount,
      token: token,
      onProgress: onProgress,
    );

    // Se esta chamada falhar, o projeto NÃO é cancelado: o servidor pode ter
    // concluído o envio mesmo sem o app receber a resposta.
    await _api.post(
      '/projects/$projectId/upload/complete',
      body: {'parts': parts},
      authenticated: true,
    );
    return projectId;
  }

  Future<List<Map<String, Object>>> _sendParts({
    required String projectId,
    required File file,
    required int totalBytes,
    required int partSize,
    required int partCount,
    required UploadToken token,
    required UploadProgress onProgress,
  }) async {
    final parts = <Map<String, Object>>[];
    try {
      onProgress(0, totalBytes);
      for (var number = 1; number <= partCount; number++) {
        if (token.isCancelled) throw const UploadCancelled();

        final start = (number - 1) * partSize;
        final end = math.min(start + partSize, totalBytes);
        final etag = await _uploadPart(
          projectId: projectId,
          number: number,
          file: file,
          start: start,
          end: end,
          token: token,
        );
        parts.add({'part_number': number, 'etag': etag});
        onProgress(end, totalBytes);
      }
      if (token.isCancelled) throw const UploadCancelled();
      return parts;
    } on UploadCancelled {
      await _cancelProject(projectId);
      rethrow;
    } on AppException {
      await _cancelProject(projectId);
      rethrow;
    }
  }

  Future<String> _uploadPart({
    required String projectId,
    required int number,
    required File file,
    required int start,
    required int end,
    required UploadToken token,
  }) async {
    AppException? lastError;
    for (var attempt = 1; attempt <= _maxAttempts; attempt++) {
      if (token.isCancelled) throw const UploadCancelled();
      try {
        // Pede um link novo a cada tentativa (o anterior pode ter expirado).
        final info = await _api.get(
          '/projects/$projectId/upload/parts/$number',
          authenticated: true,
        );
        final url = info['url'];
        if (url is! String) {
          throw const AppException('Resposta inesperada do servidor.');
        }
        return await _putPart(Uri.parse(url), file, start, end);
      } on AppException catch (e) {
        lastError = e;
        if (attempt < _maxAttempts) {
          await Future<void>.delayed(retryDelay * attempt);
        }
      }
    }
    throw lastError ?? const AppException('Falha ao enviar o vídeo.');
  }

  /// Envia uma parte lendo o arquivo aos poucos (sem carregar tudo na memória).
  Future<String> _putPart(Uri uri, File file, int start, int end) async {
    final request = http.StreamedRequest('PUT', uri)
      ..contentLength = end - start;
    final piped = file.openRead(start, end).pipe(request.sink);
    piped.ignore();

    try {
      final streamed = await _http.send(request).timeout(_partTimeout);
      final response = await http.Response.fromStream(streamed);
      await piped;

      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw AppException(
          'O armazenamento recusou o envio (${response.statusCode}).',
        );
      }
      final etag = response.headers['etag'];
      if (etag == null || etag.isEmpty) {
        throw const AppException(
          'O armazenamento não devolveu a confirmação da parte.',
        );
      }
      return etag;
    } on TimeoutException {
      throw const AppException('O envio demorou demais. Tente novamente.');
    } on SocketException {
      throw const AppException(
        'Sem conexão com a internet durante o envio.',
      );
    } on http.ClientException {
      throw const AppException(
        'Sem conexão com a internet durante o envio.',
      );
    } on FileSystemException {
      throw const AppException('Não foi possível ler o arquivo do vídeo.');
    }
  }

  Future<void> _cancelProject(String projectId) async {
    try {
      await _api.post('/projects/$projectId/cancel', authenticated: true);
    } on Object {
      // Sem internet agora: o usuário ainda pode cancelar pela lista de projetos.
    }
  }
}
