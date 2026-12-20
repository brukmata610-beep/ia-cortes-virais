import 'package:flutter/material.dart';

import '../../core/errors/app_exception.dart';
import 'project_uploader.dart';
import 'video_picker.dart';

/// Limites iguais aos do servidor.
const int maxUploadBytes = 2 * 1024 * 1024 * 1024;
const Set<String> allowedExtensions = {'.mp4', '.mov', '.mkv', '.webm', '.m4v'};

String formatBytes(int bytes) {
  const units = ['B', 'KB', 'MB', 'GB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final text = unit == 0 ? value.toStringAsFixed(0) : value.toStringAsFixed(1);
  return '${text.replaceAll('.', ',')} ${units[unit]}';
}

String titleFromFilename(String name) {
  final dot = name.lastIndexOf('.');
  return dot > 0 ? name.substring(0, dot) : name;
}

class NewProjectPage extends StatefulWidget {
  const NewProjectPage({
    super.key,
    required this.picker,
    required this.uploader,
  });

  final VideoPicker picker;
  final ProjectUploader uploader;

  @override
  State<NewProjectPage> createState() => _NewProjectPageState();
}

class _NewProjectPageState extends State<NewProjectPage> {
  final _titleController = TextEditingController();

  PickedVideo? _video;
  UploadToken? _token;
  bool _picking = false;
  bool _uploading = false;
  bool _cancelling = false;
  double _progress = 0;
  String? _error;

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  String? _validate(PickedVideo video) {
    final dot = video.name.lastIndexOf('.');
    final extension = dot < 0 ? '' : video.name.substring(dot).toLowerCase();
    if (!allowedExtensions.contains(extension)) {
      return 'Formato não aceito. Use MP4, MOV, MKV, WEBM ou M4V.';
    }
    if (video.sizeBytes <= 0) return 'O arquivo está vazio.';
    if (video.sizeBytes > maxUploadBytes) {
      return 'O vídeo tem ${formatBytes(video.sizeBytes)}. O limite é 2 GB.';
    }
    return null;
  }

  Future<void> _pickVideo() async {
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final video = await widget.picker.pick();
      if (video == null || !mounted) return;

      final problem = _validate(video);
      if (problem != null) {
        setState(() => _error = problem);
        return;
      }

      setState(() {
        _video = video;
        if (_titleController.text.trim().isEmpty) {
          _titleController.text = titleFromFilename(video.name);
        }
      });
    } on AppException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _send() async {
    final video = _video;
    if (video == null) {
      setState(() => _error = 'Escolha um vídeo primeiro.');
      return;
    }
    final title = _titleController.text.trim();
    if (title.isEmpty) {
      setState(() => _error = 'Informe um título.');
      return;
    }

    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final token = UploadToken();
    setState(() {
      _token = token;
      _uploading = true;
      _cancelling = false;
      _progress = 0;
      _error = null;
    });

    try {
      await widget.uploader.upload(
        file: video.file,
        filename: video.name,
        title: title,
        token: token,
        onProgress: (sent, total) {
          if (mounted) {
            setState(() => _progress = total == 0 ? 0 : sent / total);
          }
        },
      );
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Upload concluído. O projeto entrou na fila.'),
        ),
      );
      if (mounted) navigator.pop();
    } on UploadCancelled {
      if (mounted) setState(() => _error = 'Envio cancelado.');
    } on AppException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) {
        setState(() {
          _uploading = false;
          _cancelling = false;
          _token = null;
        });
      }
    }
  }

  void _cancelUpload() {
    _token?.cancel();
    setState(() => _cancelling = true);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final video = _video;

    return PopScope(
      canPop: !_uploading,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Cancele o envio antes de sair.')),
          );
        }
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Novo projeto')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              TextField(
                controller: _titleController,
                enabled: !_uploading,
                maxLength: 200,
                decoration: const InputDecoration(
                  labelText: 'Título do projeto',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (video == null)
                        const Text('Nenhum vídeo escolhido')
                      else ...[
                        Text(
                          video.name,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(formatBytes(video.sizeBytes)),
                      ],
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: (_uploading || _picking) ? null : _pickVideo,
                        icon: _picking
                            ? const SizedBox(
                                height: 18,
                                width: 18,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.video_file),
                        label: Text(
                          _picking
                              ? 'Preparando arquivo...'
                              : (video == null
                                  ? 'Escolher vídeo'
                                  : 'Trocar vídeo'),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Formatos: MP4, MOV, MKV, WEBM ou M4V. '
                        'Tamanho máximo: 2 GB.',
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              if (_uploading) ...[
                LinearProgressIndicator(value: _progress),
                const SizedBox(height: 8),
                Text(
                  _cancelling
                      ? 'Cancelando...'
                      : 'Enviando... ${(_progress * 100).round()}%',
                ),
                const SizedBox(height: 4),
                Text(
                  'Mantenha o app aberto e a tela ligada até terminar.',
                  style: Theme.of(context).textTheme.labelSmall,
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _cancelling ? null : _cancelUpload,
                  icon: const Icon(Icons.close),
                  label: const Text('Cancelar envio'),
                ),
              ] else
                FilledButton.icon(
                  onPressed: _picking ? null : _send,
                  icon: const Icon(Icons.cloud_upload),
                  label: const Text('Enviar vídeo'),
                ),
              if (_error != null) ...[
                const SizedBox(height: 16),
                Text(_error!, style: TextStyle(color: colors.error)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
