import 'dart:io';

import 'package:file_picker/file_picker.dart';

import '../../core/errors/app_exception.dart';

/// Vídeo escolhido pelo usuário.
class PickedVideo {
  const PickedVideo({
    required this.file,
    required this.name,
    required this.sizeBytes,
  });

  final File file;
  final String name;
  final int sizeBytes;
}

/// Abstração do seletor de arquivos, para os testes usarem um de mentira.
abstract class VideoPicker {
  /// Devolve null se o usuário desistir de escolher.
  Future<PickedVideo?> pick();
}

class FilePickerVideoPicker implements VideoPicker {
  const FilePickerVideoPicker();

  @override
  Future<PickedVideo?> pick() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.video,
      allowMultiple: false,
    );
    if (result == null || result.files.isEmpty) return null;

    final picked = result.files.single;
    final path = picked.path;
    if (path == null) {
      throw const AppException('Não foi possível acessar o arquivo escolhido.');
    }

    final file = File(path);
    return PickedVideo(
      file: file,
      name: picked.name,
      sizeBytes: await file.length(),
    );
  }
}
