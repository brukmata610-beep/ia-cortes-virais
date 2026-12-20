import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'core/api/api_client.dart';
import 'core/config/app_config.dart';
import 'core/config/config_error_app.dart';
import 'features/auth/auth_repository.dart';
import 'features/projects/project_uploader.dart';
import 'features/projects/projects_repository.dart';
import 'features/projects/video_picker.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final missing = AppConfig.missing;
  if (missing.isNotEmpty) {
    runApp(ConfigErrorApp(missing: missing));
    return;
  }

  try {
    await Supabase.initialize(
      url: AppConfig.supabaseUrl,
      anonKey: AppConfig.supabaseAnonKey,
    );
  } catch (e) {
    runApp(
      ConfigErrorApp(
        missing: const [],
        error: 'Não foi possível iniciar o Supabase: $e',
      ),
    );
    return;
  }

  final client = Supabase.instance.client;
  final repository = AuthRepository(client);
  final api = ApiClient(
    baseUrl: AppConfig.apiUrl,
    tokenProvider: () => client.auth.currentSession?.accessToken,
  );
  final projects = SupabaseProjectsRepository(client: client, api: api);
  final uploader = ApiProjectUploader(api: api);

  runApp(
    IaCortesViraisApp(
      repository: repository,
      api: api,
      projects: projects,
      uploader: uploader,
      picker: const FilePickerVideoPicker(),
    ),
  );
}
