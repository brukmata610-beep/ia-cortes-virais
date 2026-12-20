import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ia_cortes_virais/core/errors/app_exception.dart';
import 'package:ia_cortes_virais/features/projects/new_project_page.dart';
import 'package:ia_cortes_virais/features/projects/project_uploader.dart';
import 'package:ia_cortes_virais/features/projects/video_picker.dart';

class FakePicker implements VideoPicker {
  FakePicker(this.video);

  final PickedVideo? video;

  @override
  Future<PickedVideo?> pick() async => video;
}

class FakeUploader implements ProjectUploader {
  FakeUploader({this.error, this.waitForCancel = false});

  final Exception? error;
  final bool waitForCancel;
  int calls = 0;
  String? title;
  String? filename;

  @override
  Future<String> upload({
    required File file,
    required String filename,
    required String title,
    required UploadToken token,
    required UploadProgress onProgress,
  }) async {
    calls++;
    this.title = title;
    this.filename = filename;
    onProgress(50, 100);

    if (waitForCancel) {
      while (!token.isCancelled) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      throw const UploadCancelled();
    }
    if (error != null) throw error!;

    onProgress(100, 100);
    return 'p1';
  }
}

PickedVideo video({String name = 'minha-live.mp4', int size = 5 * 1024 * 1024}) {
  return PickedVideo(file: File('/tmp/$name'), name: name, sizeBytes: size);
}

Future<void> openPage(
  WidgetTester tester, {
  required VideoPicker picker,
  required ProjectUploader uploader,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      NewProjectPage(picker: picker, uploader: uploader),
                ),
              ),
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('abrir'));
  await tester.pumpAndSettle();
}

void main() {
  test('formatBytes usa vírgula e a unidade certa', () {
    expect(formatBytes(512), '512 B');
    expect(formatBytes(5 * 1024 * 1024), '5,0 MB');
    expect(formatBytes(3 * 1024 * 1024 * 1024), '3,0 GB');
  });

  test('titleFromFilename tira a extensão', () {
    expect(titleFromFilename('minha-live.mp4'), 'minha-live');
    expect(titleFromFilename('semextensao'), 'semextensao');
  });

  testWidgets('pede para escolher um vídeo antes de enviar', (tester) async {
    final uploader = FakeUploader();
    await openPage(tester, picker: FakePicker(video()), uploader: uploader);

    await tester.tap(find.text('Enviar vídeo'));
    await tester.pump();

    expect(find.text('Escolha um vídeo primeiro.'), findsOneWidget);
    expect(uploader.calls, 0);
  });

  testWidgets('mostra o vídeo escolhido e sugere o título', (tester) async {
    await openPage(
      tester,
      picker: FakePicker(video()),
      uploader: FakeUploader(),
    );

    await tester.tap(find.text('Escolher vídeo'));
    await tester.pumpAndSettle();

    expect(find.text('minha-live.mp4'), findsOneWidget);
    expect(find.text('5,0 MB'), findsOneWidget);
    expect(find.text('Trocar vídeo'), findsOneWidget);
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, 'minha-live');
  });

  testWidgets('recusa formato que o servidor não aceita', (tester) async {
    await openPage(
      tester,
      picker: FakePicker(video(name: 'documento.pdf')),
      uploader: FakeUploader(),
    );

    await tester.tap(find.text('Escolher vídeo'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Formato não aceito'), findsOneWidget);
    expect(find.text('Nenhum vídeo escolhido'), findsOneWidget);
  });

  testWidgets('envia o vídeo e volta para a tela anterior', (tester) async {
    final uploader = FakeUploader();
    await openPage(tester, picker: FakePicker(video()), uploader: uploader);

    await tester.tap(find.text('Escolher vídeo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enviar vídeo'));
    await tester.pumpAndSettle();

    expect(uploader.calls, 1);
    expect(uploader.title, 'minha-live');
    expect(uploader.filename, 'minha-live.mp4');
    expect(find.text('Novo projeto'), findsNothing);
    expect(
      find.text('Upload concluído. O projeto entrou na fila.'),
      findsOneWidget,
    );
  });

  testWidgets('mostra o erro do servidor e continua na tela', (tester) async {
    final uploader = FakeUploader(
      error: const AppException('Você já tem 2 projetos em andamento.'),
    );
    await openPage(tester, picker: FakePicker(video()), uploader: uploader);

    await tester.tap(find.text('Escolher vídeo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enviar vídeo'));
    await tester.pumpAndSettle();

    expect(find.text('Você já tem 2 projetos em andamento.'), findsOneWidget);
    expect(find.text('Enviar vídeo'), findsOneWidget);
  });

  testWidgets('o botão cancelar interrompe o envio', (tester) async {
    final uploader = FakeUploader(waitForCancel: true);
    await openPage(tester, picker: FakePicker(video()), uploader: uploader);

    await tester.tap(find.text('Escolher vídeo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enviar vídeo'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));

    expect(find.text('Enviando... 50%'), findsOneWidget);

    await tester.tap(find.text('Cancelar envio'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();

    expect(find.text('Envio cancelado.'), findsOneWidget);
    expect(find.text('Enviar vídeo'), findsOneWidget);
  });
}
