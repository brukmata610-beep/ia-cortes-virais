import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/errors/app_exception.dart';
import '../auth/auth_repository.dart';
import '../projects/new_project_page.dart';
import '../projects/project_uploader.dart';
import '../projects/projects_page.dart';
import '../projects/projects_repository.dart';
import '../projects/video_picker.dart';

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.repository,
    required this.api,
    required this.projects,
    required this.uploader,
    required this.picker,
    required this.email,
  });

  final AuthRepository repository;
  final ApiClient api;
  final ProjectsRepository projects;
  final ProjectUploader uploader;
  final VideoPicker picker;
  final String email;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  bool _checking = false;

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 6)),
    );
  }

  Future<void> _checkServer() async {
    setState(() => _checking = true);
    try {
      final health = await widget.api.get('/health');
      final me = await widget.api.get('/me', authenticated: true);
      _showMessage(
        'Servidor ${health['status']} (versão ${health['version']}). '
        'Autenticado como ${me['email'] ?? me['id']}.',
      );
    } on AppException catch (e) {
      _showMessage(e.message);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _signOut() async {
    try {
      await widget.repository.signOut();
    } on AppException catch (e) {
      _showMessage(e.message);
    }
  }

  void _openNewProject() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => NewProjectPage(
          picker: widget.picker,
          uploader: widget.uploader,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('IA Cortes Virais'),
            Text(
              widget.email,
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Testar conexão com o servidor',
            onPressed: _checking ? null : _checkServer,
            icon: _checking
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.wifi_tethering),
          ),
          IconButton(
            tooltip: 'Sair',
            icon: const Icon(Icons.logout),
            onPressed: _signOut,
          ),
        ],
      ),
      body: ProjectsPage(repository: widget.projects),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openNewProject,
        icon: const Icon(Icons.add),
        label: const Text('Novo projeto'),
      ),
    );
  }
}
