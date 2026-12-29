import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/app_state.dart';
import 'package:pnote/updates/release_installer.dart';
import 'package:pnote/updates/release_manifest.dart';
import 'package:pnote/updates/release_service.dart';
import 'package:pnote/ui/update_ui.dart';

void main() {
  testWidgets('el aviso solo instala al pulsar «Aggiorna», y se puede quitar', (
    tester,
  ) async {
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('app.pnote/updater'),
      (c) async {
        calls.add(c.method);
        return null;
      },
    );
    final state = AppState();
    final asset = ReleaseAsset(
      version: '1.0.0',
      build: 9,
      url: Uri.parse('https://x.test/a'),
      size: 1,
      sha256: '0' * 64,
    );
    final service = ReleaseService(
      installer: const MacInstaller(),
      enabled: true,
    )..release = asset;
    service.status = ReleaseStatus.available;
    state.releases = service;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: UpdateBanner(state: state)),
      ),
    );
    expect(find.text('Nuova versione disponibile'), findsOneWidget);
    expect(calls, isEmpty);
    await tester.tap(find.text('Aggiorna'));
    await tester.pumpAndSettle();
    expect(calls, ['update']);
    await tester.tap(find.byTooltip('Non ora'));
    await tester.pumpAndSettle();
    expect(find.text('Nuova versione disponibile'), findsNothing);
  });
}
