import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/updates/app_restarter.dart';
import 'package:pnote/updates/code_push.dart';
import 'package:pnote/updates/update_service.dart';

class _FakePush implements CodePushService {
  _FakePush(this.status, {this.downloads = true, this.available = true});
  PatchStatus status;
  bool downloads;
  bool available;
  int checks = 0;
  int downloadsDone = 0;

  @override
  bool get isAvailable => available;
  @override
  Future<int?> installedPatch() async => 3;
  @override
  Future<PatchStatus> check() async {
    checks++;
    return status;
  }

  @override
  Future<bool> download() async {
    downloadsDone++;
    return downloads;
  }
}

class _FakeRestarter implements AppRestarter {
  int restarts = 0;
  @override
  bool get canRestart => true;
  @override
  Future<bool> relaunches() async => true;
  @override
  Future<void> restart() async => restarts++;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('hay parche: lo baja solo y avisa de que está listo', () async {
    final push = _FakePush(PatchStatus.outdated);
    final u = UpdateService(codePush: push, restarter: _FakeRestarter());
    await u.check();
    expect(push.downloadsDone, 1);
    expect(u.status, UpdateStatus.ready);
    expect(u.patch, 3);
    expect(u.showBanner, isTrue);
    u.dismiss();
    expect(u.showBanner, isFalse);
    // Listo y esperando al reinicio: no vuelve a preguntar.
    await u.check(force: true);
    expect(push.checks, 1);
  });

  test('sin red falla, y no pregunta otra vez hasta pasado un rato', () async {
    final push = _FakePush(PatchStatus.failed);
    final u = UpdateService(codePush: push, restarter: _FakeRestarter());
    await u.check();
    expect(u.status, UpdateStatus.failed);
    await u.check();
    expect(push.checks, 1);
    await u.check(force: true);
    expect(push.checks, 2);
  });

  test('si la descarga falla no se ofrece reiniciar', () async {
    final push = _FakePush(PatchStatus.outdated, downloads: false);
    final u = UpdateService(codePush: push, restarter: _FakeRestarter());
    await u.check();
    expect(u.status, UpdateStatus.failed);
    expect(u.showBanner, isFalse);
  });

  test('una build sin Shorebird no hace nada', () async {
    final push = _FakePush(PatchStatus.outdated, available: false);
    final u = UpdateService(codePush: push, restarter: _FakeRestarter());
    u.start();
    await u.check(force: true);
    expect(push.checks, 0);
    expect(u.status, UpdateStatus.unavailable);
  });
}
