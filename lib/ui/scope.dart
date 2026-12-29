import 'package:flutter/widgets.dart';

import '../app_state.dart';
import '../data/store.dart';
import '../sync/sync_service.dart';

/// Da acceso al estado de la app en todo el árbol.
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child})
    : super(notifier: state);

  static AppState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
}

extension ScopeX on BuildContext {
  AppState get app => AppScope.of(this);
  Store get store => app.store!;
  SyncService get sync => app.sync!;
}
