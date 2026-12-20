import 'package:flutter/material.dart';

import '../../core/errors/app_exception.dart';
import 'project.dart';
import 'projects_repository.dart';

class ProjectsPage extends StatefulWidget {
  const ProjectsPage({super.key, required this.repository});

  final ProjectsRepository repository;

  @override
  State<ProjectsPage> createState() => _ProjectsPageState();
}

class _ProjectsPageState extends State<ProjectsPage> {
  late final Stream<List<Project>> _projects;

  @override
  void initState() {
    super.initState();
    _projects = widget.repository.watchProjects();
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _confirmCancel(Project project) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Cancelar projeto?'),
        content: Text(
          'O projeto "${project.title}" será cancelado e o envio ou o '
          'processamento será interrompido.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Voltar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Cancelar projeto'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    try {
      final message = await widget.repository.cancelProject(project.id);
      if (!mounted) return;
      _showMessage(message);
    } on AppException catch (e) {
      if (!mounted) return;
      _showMessage(e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Project>>(
      stream: _projects,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'Não foi possível carregar os projetos.\n${snapshot.error}',
                textAlign: TextAlign.center,
              ),
            ),
          );
        }

        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }

        final projects = snapshot.data!;
        if (projects.isEmpty) {
          return const _EmptyState();
        }

        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          itemCount: projects.length,
          separatorBuilder: (_, __) => const SizedBox(height: 12),
          itemBuilder: (context, index) {
            final project = projects[index];
            return _ProjectCard(
              project: project,
              onCancel: () => _confirmCancel(project),
            );
          },
        );
      },
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.video_library_outlined, size: 56),
            SizedBox(height: 16),
            Text(
              'Nenhum projeto ainda',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            SizedBox(height: 8),
            Text(
              'Toque em "Novo projeto" para enviar uma live.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _ProjectCard extends StatelessWidget {
  const _ProjectCard({required this.project, required this.onCancel});

  final Project project;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    project.title,
                    style: Theme.of(context).textTheme.titleMedium,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Chip(label: Text(project.statusLabel)),
              ],
            ),
            if (project.isActive) ...[
              const SizedBox(height: 8),
              LinearProgressIndicator(value: project.progress / 100),
              if (project.currentStage != null) ...[
                const SizedBox(height: 4),
                Text(project.currentStage!),
              ],
            ],
            if (project.status == ProjectStatus.failed &&
                project.errorMessage != null) ...[
              const SizedBox(height: 8),
              Text(
                project.errorMessage!,
                style: TextStyle(color: colors.error),
              ),
            ],
            if (project.canCancel)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: onCancel,
                  icon: const Icon(Icons.close),
                  label: const Text('Cancelar'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
