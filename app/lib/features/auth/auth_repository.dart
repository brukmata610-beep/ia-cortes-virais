import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/errors/app_exception.dart';

/// Conversa com o Supabase Auth (cadastro, login e saída).
class AuthRepository {
  AuthRepository(this._client);

  final SupabaseClient _client;

  Session? get currentSession => _client.auth.currentSession;

  Stream<AuthState> get authChanges => _client.auth.onAuthStateChange;

  Future<void> signIn({required String email, required String password}) async {
    try {
      await _client.auth.signInWithPassword(email: email, password: password);
    } on AuthException catch (e) {
      throw AppException(_translate(e.message));
    } on Exception {
      throw const AppException(
        'Não foi possível conectar. Verifique sua internet.',
      );
    }
  }

  /// Retorna true quando o Supabase exige confirmar o e-mail antes de entrar.
  Future<bool> signUp({required String email, required String password}) async {
    try {
      final response =
          await _client.auth.signUp(email: email, password: password);
      return response.session == null;
    } on AuthException catch (e) {
      throw AppException(_translate(e.message));
    } on Exception {
      throw const AppException(
        'Não foi possível conectar. Verifique sua internet.',
      );
    }
  }

  Future<void> signOut() async {
    try {
      await _client.auth.signOut();
    } on AuthException catch (e) {
      throw AppException(_translate(e.message));
    } on Exception {
      throw const AppException('Não foi possível sair. Tente novamente.');
    }
  }

  String _translate(String message) {
    final text = message.toLowerCase();
    if (text.contains('invalid login credentials')) {
      return 'E-mail ou senha incorretos.';
    }
    if (text.contains('email not confirmed')) {
      return 'Confirme seu e-mail antes de entrar.';
    }
    if (text.contains('already registered')) {
      return 'Este e-mail já está cadastrado.';
    }
    if (text.contains('password should be at least')) {
      return 'A senha precisa ter pelo menos 6 caracteres.';
    }
    if (text.contains('rate limit')) {
      return 'Muitas tentativas. Aguarde um pouco e tente de novo.';
    }
    return message;
  }
}
