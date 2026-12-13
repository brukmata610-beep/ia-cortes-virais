enum ProjectStatus {
  uploading,
  queued,
  transcribing,
  analyzing,
  rendering,
  done,
  failed,
  canceled,
  unknown,
}

/// Um projeto de cortes, como está gravado na tabela `projects`.
class Project {
  const Project({
    required this.id,
    required this.title,
    required this.status,
    required this.progress,
    required this.cancelRequested,
    this.currentStage,
    this.errorMessage,
    this.createdAt,
  });

  factory Project.fromJson(Map<String, dynamic> json) {
    final statusName = json['status'] as String?;
    return Project(
      id: json['id'] as String,
      title: (json['title'] as String?) ?? '',
      status: ProjectStatus.values.firstWhere(
        (s) => s.name == statusName,
        orElse: () => ProjectStatus.unknown,
      ),
      progress: (json['progress'] as num?)?.toInt() ?? 0,
      cancelRequested: json['cancel_requested'] as bool? ?? false,
      currentStage: json['current_stage'] as String?,
      errorMessage: json['error_message'] as String?,
      createdAt:
          DateTime.tryParse((json['created_at'] as String?) ?? '')?.toLocal(),
    );
  }

  final String id;
  final String title;
  final ProjectStatus status;
  final int progress;
  final bool cancelRequested;
  final String? currentStage;
  final String? errorMessage;
  final DateTime? createdAt;

  /// True enquanto o projeto ainda está em andamento.
  bool get isActive => const {
        ProjectStatus.uploading,
        ProjectStatus.queued,
        ProjectStatus.transcribing,
        ProjectStatus.analyzing,
        ProjectStatus.rendering,
      }.contains(status);

  bool get canCancel => isActive && !cancelRequested;

  String get statusLabel {
    if (isActive && cancelRequested) return 'Cancelando';
    switch (status) {
      case ProjectStatus.uploading:
        return 'Enviando';
      case ProjectStatus.queued:
        return 'Na fila';
      case ProjectStatus.transcribing:
        return 'Transcrevendo';
      case ProjectStatus.analyzing:
        return 'Analisando';
      case ProjectStatus.rendering:
        return 'Gerando cortes';
      case ProjectStatus.done:
        return 'Concluído';
      case ProjectStatus.failed:
        return 'Falhou';
      case ProjectStatus.canceled:
        return 'Cancelado';
      case ProjectStatus.unknown:
        return 'Desconhecido';
    }
  }
}
