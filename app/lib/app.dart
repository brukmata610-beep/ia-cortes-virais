import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/api/api_client.dart';
import 'features/auth/auth_repository.dart';
import 'features/auth/login_page.dart';
import 'features/home/home_page.dart';
import 'features/projects/projects_repository.dart';

class IaCortesViraisApp extends StatelessWidget {
  const IaCortesViraisApp({
    super.key,
    required this.repository,
    required this.api,
    required this.projects,
  });

  final AuthRepository repository;
  final ApiClient api;
  final ProjectsRepository projects;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'IA Cortes Virais',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF6C4DFF),
        useMaterial3: true,
      ),
      home: StreamBuilder<AuthState>(
        stream: repository.authChanges,
        builder: (context, snapshot) {
          final session = snapshot.data?.session ?? repository.currentSession;
          if (session == null) {
            return LoginPage(repository: repository);
          }
          return HomePage(
            repository: repository,
            api: api,
            projects: projects,
            email: session.user.email ?? '',
          );
        },
      ),
    );
  }
}
