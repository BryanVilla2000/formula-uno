import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:funo_mobile/ui/car_viewer.dart';
import 'package:material_ui/material_ui.dart';
import 'package:model_viewer_plus/model_viewer_plus.dart';
import 'package:webview_flutter/webview_flutter.dart' show JavaScriptMessage;

/// En las pruebas no hay WebView: el servidor interno del visor se queda
/// "arrancando" para que no intente crearlo.
base class _NoServer extends IOOverrides {
  @override
  Future<ServerSocket> serverSocketBind(dynamic address, int port,
          {int backlog = 0, bool v6Only = false, bool shared = false}) =>
      Completer<ServerSocket>().future;
}

void main() {
  setUp(() => IOOverrides.global = _NoServer());
  tearDown(() => IOOverrides.global = null);

  Future<void> show(WidgetTester tester, {required bool available}) =>
      tester.pumpWidget(
          MaterialApp(home: CarViewer(modelAvailable: available)));

  testWidgets('si falta el modelo se muestra la imagen fija', (tester) async {
    await show(tester, available: false);
    expect(find.byType(ModelViewer), findsNothing);
    expect(find.byType(Image), findsOneWidget);
  });

  testWidgets('si el visor avisa de un error se cambia a la imagen fija',
      (tester) async {
    await show(tester, available: true);
    final viewer = tester.widget<ModelViewer>(find.byType(ModelViewer));
    expect(find.byType(Image), findsNothing);

    viewer.javascriptChannels!.single
        .onMessageReceived(const JavaScriptMessage(message: 'error'));
    await tester.pump();

    expect(find.byType(ModelViewer), findsNothing);
    expect(find.byType(Image), findsOneWidget);
  });
}
