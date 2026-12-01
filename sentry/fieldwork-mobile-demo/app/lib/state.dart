// App state: the session, the cached workspace, the offline queue and
// the telemetry settings. The screens read it with AppState.of(context).
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/widgets.dart';

import 'api.dart';
import 'model.dart';
import 'storage.dart';
import 'telemetry/telemetry.dart';

enum SyncState { online, offline, syncing }

enum ToastTone { success, error, info }

class Toast {
  Toast(this.message, this.tone);
  final String message;
  final ToastTone tone;
}

class RunResult {
  const RunResult({this.entityId, required this.queued});
  final String? entityId;
  final bool queued;
}

String _uuid() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
      '${h.substring(16, 20)}-${h.substring(20)}';
}

class AppState extends ChangeNotifier with WidgetsBindingObserver {
  AppState({required this.consent});

  final DeviceStorage _storage = DeviceStorage.instance;

  bool booting = true;
  Session? session;
  Snapshot? data;
  bool offline = false;
  List<QueuedAction> queue = const [];
  SyncState sync = SyncState.online;
  bool consent;
  bool replay = true;
  Toast? toast;
  String workspace = 'field';
  bool _flushing = false;
  Timer? _toastTimer;
  Timer? _flushTimer;

  bool get office => session?.user.office ?? false;
  bool get field => workspace == 'field';
  String get telemetryStatus => telemetry.status;

  static AppState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;

  /// For callbacks: reads the state without a rebuild dependency.
  static AppState read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;

  String _queueKey(String id) => 'queue-$id';
  String _snapshotKey(String id) => 'snapshot-$id';

  void notify(String message, [ToastTone tone = ToastTone.info]) {
    toast = Toast(message, tone);
    _toastTimer?.cancel();
    _toastTimer = Timer(const Duration(milliseconds: 5500), () {
      toast = null;
      notifyListeners();
    });
    notifyListeners();
  }

  /// Restores the saved session. The SDKs have already started.
  Future<void> boot() async {
    WidgetsBinding.instance.addObserver(this);
    try {
      final saved = await _storage.readSession();
      if (saved != null) {
        await _activate(Session.fromJson(_decode(saved)));
      }
    } on Exception catch (e) {
      notify('The app could not restore this session: $e', ToastTone.error);
    } finally {
      booting = false;
      notifyListeners();
    }
    _flushTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      final life = WidgetsBinding.instance.lifecycleState;
      if (life == null || life == AppLifecycleState.resumed) {
        telemetry.background('workspace sync', flush);
      }
    });
  }

  Json _decode(String text) =>
      Map<String, dynamic>.from(jsonDecode(text) as Map);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) flush();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _flushTimer?.cancel();
    _toastTimer?.cancel();
    super.dispose();
  }

  Future<void> _saveQueue(List<QueuedAction> value, Session owner) async {
    if (identical(session, owner)) {
      queue = value;
      notifyListeners();
    }
    await _storage.write(
      _queueKey(owner.user.id),
      value.map((q) => q.toJson()).toList(),
    );
  }

  Future<void> refresh() async {
    final current = session;
    if (current == null || offline) {
      if (current != null) {
        sync = SyncState.offline;
        notifyListeners();
      }
      return;
    }
    try {
      final result = await trpcQuery('sync.snapshot', current.token);
      if (!identical(session, current)) return;
      data = Snapshot(Map<String, dynamic>.from(result as Map));
      sync = SyncState.online;
      notifyListeners();
      try {
        await _storage.write(_snapshotKey(current.user.id), result);
      } on Exception {
        if (identical(session, current)) {
          notify(
            'Workspace loaded, but could not be saved for offline use.',
            ToastTone.error,
          );
        }
      }
      telemetry.ready();
    } on ApiException catch (error) {
      if (!identical(session, current)) return;
      sync = SyncState.offline;
      notifyListeners();
      if (error.code == 'UNAUTHORIZED') {
        notify(
          'Your session expired. Sign in again. Queued actions remain on '
          'this device.',
          ToastTone.error,
        );
      }
    }
  }

  Future<void> _activate(Session next) async {
    await _storage.writeSession(jsonEncode(next.toJson()));
    try {
      await telemetry.user(next.user);
    } on Exception {
      // Telemetry must not stop the sign-in.
    }
    session = next;
    data = null;
    workspace = next.user.office ? 'office' : 'field';
    notifyListeners();
    final cached = await _storage.read(_snapshotKey(next.user.id));
    final pending = await _storage.read(_queueKey(next.user.id));
    if (!identical(session, next)) return;
    if (cached is Map) data = Snapshot(Map<String, dynamic>.from(cached));
    queue = pending is List
        ? pending
              .map((e) => QueuedAction.fromJson(Map<String, dynamic>.from(e)))
              .toList()
        : const [];
    notifyListeners();
    await refresh();
    await flush();
  }

  Future<void> login(String profile) async {
    final result = await authPost('/api/auth/login', {
      'profile': profile,
      'code': 'demo',
    });
    await _activate(_session(result));
  }

  /// Starts the demo phone sign-in. No text message is sent.
  Future<String> requestOtp(String profile) async {
    final result = await authPost('/api/auth/otp/phone', {'profile': profile});
    return result['challengeId'] as String;
  }

  Future<void> loginOtp(String challengeId, String code) async {
    final result = await authPost('/api/auth/otp/verify', {
      'challengeId': challengeId,
      'code': code,
    });
    await _activate(_session(result));
  }

  Session _session(Json result) => Session(
    result['token'] as String,
    User(Map<String, dynamic>.from(result['user'] as Map)),
  );

  Future<void> logout() async {
    session = null;
    data = null;
    queue = const [];
    notifyListeners();
    await _storage.clearSession();
    try {
      await telemetry.user(null);
    } on Exception {
      // Telemetry must not stop the sign-out.
    }
  }

  void setOffline(bool value) {
    offline = value;
    if (value) sync = SyncState.offline;
    notifyListeners();
    if (!value) flush();
  }

  void setWorkspace(String value) {
    workspace = value;
    telemetry.action('Workspace changed', {'workspace': value});
    notifyListeners();
  }

  /// Sends the queued actions in order. A rejected action stops the queue
  /// for review; a transport failure keeps it for the next try.
  Future<void> flush() async {
    final current = session;
    if (current == null || offline || _flushing) return;
    _flushing = true;
    sync = SyncState.syncing;
    notifyListeners();
    try {
      while (identical(session, current) && queue.isNotEmpty && !offline) {
        final item = queue.first;
        try {
          await trpcMutation('workflow.execute', current.token, {
            'requestId': item.requestId,
            'command': item.command,
          });
          if (!identical(session, current)) return;
          await _saveQueue(
            queue.where((q) => q.requestId != item.requestId).toList(),
            current,
          );
          telemetry.action('Offline action synchronized', {
            'operation': item.type,
          });
        } on ApiException catch (error) {
          if (!identical(session, current)) return;
          if (!error.retryable) {
            await _saveQueue(
              queue
                  .map(
                    (q) => q.requestId == item.requestId
                        ? q.withError(error.message)
                        : q,
                  )
                  .toList(),
              current,
            );
          }
          sync = SyncState.offline;
          notifyListeners();
          break;
        }
      }
      await refresh();
    } finally {
      _flushing = false;
    }
  }

  /// Runs a workflow command. Offline, or behind queued actions, it waits
  /// in the queue. A rule failure throws, so the button shows the reason.
  Future<RunResult> run(Json command) async {
    final current = session;
    if (current == null) throw ApiException('Sign in to continue.');
    final type = command['type'] as String;
    final requestId = _uuid();
    telemetry.action('Workflow submitted', {
      'operation': type,
      'business_role': current.user.role,
    });
    Object? result;
    try {
      if (offline || queue.isNotEmpty) {
        throw ApiException('The action will wait for synchronization.');
      }
      result = await telemetry.operation(
        type,
        requestId,
        () => trpcMutation('workflow.execute', current.token, {
          'requestId': requestId,
          'command': command,
        }),
      );
    } on ApiException catch (error, stack) {
      if (!error.retryable) {
        telemetry.error(error, stack, {'operation': type});
        rethrow;
      }
      if (!identical(session, current)) {
        throw ApiException(
          'The profile changed before this action could be saved.',
        );
      }
      if (queue.length >= 50) {
        throw ApiException(
          'Synchronize the pending actions before you add more.',
        );
      }
      await _saveQueue([
        ...queue,
        QueuedAction(
          requestId,
          command,
          DateTime.now().toUtc().toIso8601String(),
        ),
      ], current);
      sync = SyncState.offline;
      notify(
        'Saved on this device. The server will validate this action when '
        'you reconnect.',
      );
      return const RunResult(queued: true);
    }
    final entityId = result is Map ? result['entityId'] as String? : null;
    telemetry.action('Workflow completed', {
      'operation': type,
      'entity_id': ?entityId,
    });
    await refresh();
    return RunResult(entityId: entityId, queued: false);
  }

  Future<void> discard(String requestId) async {
    final current = session;
    if (current == null) return;
    await _saveQueue(
      queue.where((q) => q.requestId != requestId).toList(),
      current,
    );
  }

  Future<void> setConsent(bool allowed) async {
    await telemetry.consent(allowed);
    await _storage.write('consent', allowed);
    consent = allowed;
    notify(
      allowed
          ? 'Telemetry collection is enabled when credentials are configured.'
          : 'Telemetry collection is paused.',
    );
  }

  Future<void> setReplay(bool record) async {
    await telemetry.replay(record);
    replay = record;
    notifyListeners();
  }

  /// The stored consent choice. The default is to allow collection.
  static Future<bool> storedConsent() async =>
      await DeviceStorage.instance.read('consent') != false;
}

/// Gives the screens access to the [AppState].
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child})
    : super(notifier: state);
}
