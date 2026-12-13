import 'package:flutter_test/flutter_test.dart';
import 'package:ia_cortes_virais/features/projects/project.dart';

void main() {
  test('lê um projeto a partir do JSON do banco', () {
    final project = Project.fromJson({
      'id': 'p1',
      'title': 'Minha live',
      'status': 'transcribing',
      'progress': 42,
      'cancel_requested': false,
      'current_stage': 'Transcrevendo',
      'error_message': null,
      'created_at': '2026-12-13T10:00:00+00:00',
    });

    expect(project.id, 'p1');
    expect(project.title, 'Minha live');
    expect(project.status, ProjectStatus.transcribing);
    expect(project.progress, 42);
    expect(project.statusLabel, 'Transcrevendo');
    expect(project.isActive, isTrue);
    expect(project.canCancel, isTrue);
    expect(project.createdAt, isNotNull);
  });

  test('status desconhecido não quebra o app', () {
    final project = Project.fromJson({'id': 'p2', 'status': 'algo-novo'});

    expect(project.status, ProjectStatus.unknown);
    expect(project.isActive, isFalse);
    expect(project.title, '');
  });

  test('projeto concluído ou cancelando não pode ser cancelado', () {
    final done = Project.fromJson({'id': 'a', 'status': 'done'});
    final canceling = Project.fromJson({
      'id': 'b',
      'status': 'rendering',
      'cancel_requested': true,
    });

    expect(done.canCancel, isFalse);
    expect(done.statusLabel, 'Concluído');
    expect(canceling.canCancel, isFalse);
    expect(canceling.statusLabel, 'Cancelando');
  });
}
