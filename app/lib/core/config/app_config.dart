/// Configurações injetadas na hora de gerar o app, com --dart-define.
/// Nenhuma chave secreta pode ficar aqui: só a URL e a chave pública do Supabase.
class AppConfig {
  const AppConfig._();

  static const String supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const String supabaseAnonKey =
      String.fromEnvironment('SUPABASE_ANON_KEY');
  static const String apiUrl = String.fromEnvironment('API_URL');

  /// Nomes das configurações que não foram informadas.
  static List<String> get missing => [
        if (supabaseUrl.isEmpty) 'SUPABASE_URL',
        if (supabaseAnonKey.isEmpty) 'SUPABASE_ANON_KEY',
        if (apiUrl.isEmpty) 'API_URL',
      ];
}
