import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/api/api_client.dart';
import 'project.dart';

/// Acesso aos projetos. É uma classe abstrata para os testes poderem
/// trocar o Supabase por uma lista de mentira.
abstract class ProjectsRepository {
  /// Lista os projetos do usuário e se atualiza em tempo real.
  Stream<List<Project>> watchProjects();

  /// Cancela o projeto e devolve a mensagem do servidor.
  Future<String> cancelProject(String projectId);
}

class SupabaseProjectsRepository implements ProjectsRepository {
  SupabaseProjectsRepository({
    required SupabaseClient client,
    required ApiClient api,
  })  : _client = client,
        _api = api;

  final SupabaseClient _client;
  final ApiClient _api;

  @override
  Stream<List<Project>> watchProjects() {
    return _client
        .from('projects')
        .stream(primaryKey: ['id'])
        .order('created_at', ascending: false)
        .map((rows) => rows.map(Project.fromJson).toList());
  }

  @override
  Future<String> cancelProject(String projectId) async {
    final response = await _api.post(
      '/projects/$projectId/cancel',
      authenticated: true,
    );
    return (response['message'] as String?) ?? 'Cancelamento solicitado.';
  }
}
