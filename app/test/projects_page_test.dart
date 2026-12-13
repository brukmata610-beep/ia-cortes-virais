import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ia_cortes_virais/core/errors/app_exception.dart';
import 'package:ia_cortes_virais/features/projects/project.dart';
import 'package:ia_cortes_virais/features/projects/projects_page.dart';
import 'package:ia_cortes_virais/features/projects/projects_repository.dart';

class FakeProjectsRepository implements ProjectsRepository {
  FakeProjectsRepository(this._projects, {this.cancelError});

  final List<Project> _projects;
  final String? cancelError;
  final List<String> cancelled = [];

  @override
  Stream<List<Project>> watchProjects() => Stream.value(_projects);

  @override
  Future<String> cancelProject(String projectId) async {
    if (cancelError != null) throw AppException(cancelError!);
    cancelled.add(projectId);
    return 'Projeto cancelado.';
  }
}

Widget wrap(ProjectsRepository repository) {
  return MaterialApp(
    home: Scaffold(body: ProjectsPage(repository: repository)),
  );
}

const _active = Project(
  id: 'p1',
  title: 'Minha live',
  status: ProjectStatus.uploading,
  progress: 0,
  cancelRequested: false,
);

const _finished = Project(
  id: 'p2',
  title: 'Live antiga',
  status: ProjectStatus.done,
  progress: 100,
  cancelRequested: false,
);

void main() {
  testWidgets('mostra o aviso quando não há projetos', (tester) async {
    await tester.pumpWidget(wrap(FakeProjectsRepository([])));
    await tester.pumpAndSettle();

    expect(find.text('Nenhum projeto ainda'), findsOneWidget);
  });

  testWidgets('lista os projetos com status e botão de cancelar',
      (tester) async {
    await tester.pumpWidget(
      wrap(FakeProjectsRepository([_active, _finished])),
    );
    await tester.pumpAndSettle();

    expect(find.text('Minha live'), findsOneWidget);
    expect(find.text('Live antiga'), findsOneWidget);
    expect(find.text('Enviando'), findsOneWidget);
    expect(find.text('Concluído'), findsOneWidget);
    expect(find.text('Cancelar'), findsOneWidget);
  });

  testWidgets('cancela o projeto depois de confirmar', (tester) async {
    final repository = FakeProjectsRepository([_active, _finished]);
    await tester.pumpWidget(wrap(repository));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(find.text('Cancelar projeto?'), findsOneWidget);

    await tester.tap(find.text('Cancelar projeto'));
    await tester.pumpAndSettle();

    expect(repository.cancelled, ['p1']);
    expect(find.text('Projeto cancelado.'), findsOneWidget);
  });

  testWidgets('não cancela se o usuário voltar', (tester) async {
    final repository = FakeProjectsRepository([_active]);
    await tester.pumpWidget(wrap(repository));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Voltar'));
    await tester.pumpAndSettle();

    expect(repository.cancelled, isEmpty);
  });

  testWidgets('mostra a mensagem de erro do servidor', (tester) async {
    final repository = FakeProjectsRepository(
      [_active],
      cancelError: 'Este projeto já foi finalizado.',
    );
    await tester.pumpWidget(wrap(repository));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar projeto'));
    await tester.pumpAndSettle();

    expect(find.text('Este projeto já foi finalizado.'), findsOneWidget);
  });
}
