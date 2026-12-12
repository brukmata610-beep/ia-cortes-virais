import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/errors/app_exception.dart';
import '../auth/auth_repository.dart';

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.repository,
    required this.api,
    required this.email,
  });

  final AuthRepository repository;
  final ApiClient api;
  final String email;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  bool _checking = false;
  bool _serverOk = false;
  String? _serverStatus;

  Future<void> _checkServer() async {
    setState(() {
      _checking = true;
      _serverOk = false;
      _serverStatus = null;
    });

    try {
      final health = await widget.api.get('/health');
      final me = await widget.api.get('/me', authenticated: true);
      if (!mounted) return;
      setState(() {
        _serverOk = true;
        _serverStatus = 'Servidor ${health['status']} '
            '(versão ${health['version']}). '
            'Autenticado como ${me['email'] ?? me['id']}.';
      });
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() {
        _serverOk = false;
        _serverStatus = e.message;
      });
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _signOut() async {
    try {
      await widget.repository.signOut();
    } on AppException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('IA Cortes Virais'),
        actions: [
          IconButton(
            tooltip: 'Sair',
            icon: const Icon(Icons.logout),
            onPressed: _signOut,
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Conectado como',
                style: Theme.of(context).textTheme.labelLarge,
              ),
              Text(
                widget.email,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 24),
              const Text(
                'A criação de projetos e cortes será adicionada nas '
                'próximas etapas. Por enquanto, você pode testar a '
                'comunicação com o servidor.',
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: _checking ? null : _checkServer,
                icon: _checking
                    ? const SizedBox(
                        height: 18,
                        width: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.wifi_tethering),
                label: const Text('Testar conexão com o servidor'),
              ),
              if (_serverStatus != null) ...[
                const SizedBox(height: 16),
                Text(
                  _serverStatus!,
                  style: TextStyle(
                    color: _serverOk ? colors.primary : colors.error,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
