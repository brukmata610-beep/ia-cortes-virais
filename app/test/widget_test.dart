import 'package:flutter_test/flutter_test.dart';
import 'package:ia_cortes_virais/core/config/config_error_app.dart';

void main() {
  testWidgets('mostra as configurações que estão faltando', (tester) async {
    await tester.pumpWidget(
      const ConfigErrorApp(missing: ['SUPABASE_URL', 'API_URL']),
    );

    expect(find.text('Configuração incompleta'), findsOneWidget);
    expect(find.text('• SUPABASE_URL'), findsOneWidget);
    expect(find.text('• API_URL'), findsOneWidget);
  });
}
