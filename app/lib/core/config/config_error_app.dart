import 'package:flutter/material.dart';

/// Tela mostrada quando o app foi gerado sem as configurações necessárias.
class ConfigErrorApp extends StatelessWidget {
  const ConfigErrorApp({super.key, required this.missing, this.error});

  final List<String> missing;
  final String? error;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'IA Cortes Virais',
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF6C4DFF),
        useMaterial3: true,
      ),
      home: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.settings_suggest, size: 48),
                const SizedBox(height: 16),
                const Text(
                  'Configuração incompleta',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Este app foi gerado sem as configurações abaixo. '
                  'Gere o APK novamente informando cada uma com --dart-define.',
                ),
                const SizedBox(height: 12),
                for (final name in missing) Text('• $name'),
                if (error != null) ...[
                  const SizedBox(height: 12),
                  Text(error!),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
