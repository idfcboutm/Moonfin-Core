import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:jellyfin_preference/jellyfin_preference.dart';
import 'package:server_core/server_core.dart';

import '../../../../auth/repositories/server_repository.dart';
import '../../../../auth/repositories/session_repository.dart';
import '../../../../auth/repositories/user_repository.dart';
import '../../../../data/services/pin_guard.dart';
import '../../../../data/services/server_pin_service.dart';
import '../../../../di/providers.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../preference/user_preferences.dart';
import '../../../../util/platform_detection.dart';
import '../../../navigation/destinations.dart';
import '../../../widgets/pin_entry_dialog.dart';
import '../admin_draft.dart';

/// Also protect a physical TV whose layout has been changed in Settings.
bool get usesTvAdmin => PlatformDetection.isTV || PlatformDetection.isTvDevice;

// ServerRepository generates an installation-local UUID for each connection.
// Only Jellyfin can supply the server ID used in the private build binding.
typedef _LocalAccount = ({String serverKey, String userId});

/// A build may designate exactly one account. The digest is an allow-list
/// entry, never a credential. Jellyfin remains authoritative for every call.
class TvAdminBinding {
  const TvAdminBinding(this.digest);
  static const configured = TvAdminBinding(
    String.fromEnvironment('MOONBEST_TV_ADMIN_BINDING'),
  );
  final String digest;

  static String canonical(String? id) =>
      (id ?? '').trim().toLowerCase().replaceAll('-', '');

  bool matches(String? server, String? user) {
    final s = canonical(server);
    final u = canonical(user);
    if (digest.isEmpty || s.isEmpty || u.isEmpty) return false;
    return sha256.convert(utf8.encode('$s:$u')).toString() == digest;
  }

  /// A candidate for online verification, never sufficient to grant access.
  bool allowsLocal() => _localAccount() != null;

  _LocalAccount? _localAccount() {
    final di = GetIt.instance;
    if (digest.isEmpty ||
        !di.isRegistered<MediaServerClient>() ||
        !di.isRegistered<UserRepository>() ||
        !di.isRegistered<SessionRepository>() ||
        !di.isRegistered<UserPreferences>()) {
      return null;
    }
    final user = di<UserRepository>().currentUser;
    final session = di<SessionRepository>();
    final client = di<MediaServerClient>();
    if (user == null ||
        !user.isAdministrator ||
        session.state != SessionState.ready ||
        di<UserPreferences>().get(UserPreferences.kidsModeEnabled) ||
        client.serverType != ServerType.jellyfin ||
        user.serverId.isEmpty ||
        user.serverId != session.activeServerId ||
        user.id.isEmpty ||
        user.id != session.activeUserId ||
        user.id != client.userId) {
      return null;
    }
    return (serverKey: user.serverId, userId: user.id);
  }

  Future<bool> verify(MediaServerClient client) async {
    final account = _localAccount();
    if (account == null ||
        !identical(client, GetIt.instance<MediaServerClient>())) {
      return false;
    }
    final me = await client.usersApi.getCurrentUser();
    if (canonical(me.id) != canonical(account.userId) ||
        me.policy?.isAdministrator != true ||
        me.policy!.isDisabled) {
      return false;
    }
    final server = canonical(me.serverId).isNotEmpty
        ? me.serverId
        : (await client.systemApi.getPublicSystemInfo())['Id'] as String?;
    return matches(server, me.id) &&
        _localAccount() == account &&
        identical(client, GetIt.instance<MediaServerClient>());
  }
}

bool _changesAccess(ServerWebSocketMessage event) =>
    event is ServerEventMessage &&
    const {
      'UserUpdated',
      'UserDeleted',
      'UserPolicyUpdated',
      'UserConfigurationUpdated',
    }.contains(event.type);

/// Only ask Jellyfin about an eligible, locally consistent admin session.
final tvAdminMenuProvider = FutureProvider.autoDispose<bool>((ref) async {
  ref.watch(currentUserProvider);
  ref.watch(kidsModeProvider);
  const binding = TvAdminBinding.configured;
  if (!binding.allowsLocal()) return false;
  final session = GetIt.instance<SessionRepository>();
  final socket = ref.watch(socketHandlerProvider);
  final changes = session.stateStream.listen((_) => ref.invalidateSelf());
  final events = socket.events
      .where(_changesAccess)
      .listen((_) => ref.invalidateSelf());
  ref.onDispose(() {
    changes.cancel();
    events.cancel();
  });
  return binding
      .verify(GetIt.instance<MediaServerClient>())
      .timeout(const Duration(seconds: 10));
});

/// The protected navigator, dialogs, snackbars and Riverpod caches have
/// exactly the same lifetime. A profile change removes all of them at once.
class TvAdminGate extends ConsumerStatefulWidget {
  const TvAdminGate({
    super.key,
    required this.child,
    this.binding = TvAdminBinding.configured,
  });
  final Widget child;
  final TvAdminBinding binding;
  @override
  ConsumerState<TvAdminGate> createState() => _TvAdminGateState();
}

class _TvAdminGateState extends ConsumerState<TvAdminGate>
    with WidgetsBindingObserver {
  final _di = GetIt.instance;
  final _subscriptions = <StreamSubscription<dynamic>>[];
  final _pinNavigator = GlobalKey<NavigatorState>();
  late final MediaServerClient _client;
  late final _LocalAccount _account;
  Timer? _timer;
  bool _granted = false, _closed = false, _failed = false;
  int _revision = 0;
  bool _askingPin = false;
  bool _recheckAfterPin = false;
  UserPreferences? _prefs;

  @override
  void initState() {
    super.initState();
    final account = widget.binding._localAccount();
    if (account == null) {
      _leave();
      return;
    }
    _account = account;
    _client = _di<MediaServerClient>();
    _prefs = _di<UserPreferences>()..addListener(_checkLocal);
    WidgetsBinding.instance.addObserver(this);
    final socket = ref.read(socketHandlerProvider);
    _subscriptions.addAll([
      _di<SessionRepository>().stateStream.listen((state) {
        if (state != SessionState.ready) {
          _leave();
        } else {
          _checkLocal();
        }
      }),
      _di<UserRepository>().currentUserStream.listen((user) {
        if (user == null ||
            !user.isAdministrator ||
            user.serverId != _account.serverKey ||
            user.id != _account.userId) {
          _leave();
        } else {
          _checkLocal();
        }
      }),
      socket.events.where(_changesAccess).listen((_) => _check()),
      socket.connections.listen((_) => _check()),
    ]);
    _check();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _timer?.cancel();
    }
  }

  bool get _sameSession =>
      widget.binding._localAccount() == _account &&
      identical(_client, _di<MediaServerClient>());

  void _checkLocal() {
    if (!_closed && !_sameSession) _leave();
  }

  Future<bool> _pin() async {
    final user = _di<UserRepository>().currentUser!;
    final guard = PinGuard.forAccount(
      store: _di<PreferenceStore>(),
      service: _di<ServerPinService>(),
      userId: user.id,
      server: _di<ServerRepository>().getServer(user.serverId),
      accessToken: _client.accessToken,
    );
    await guard.refresh();
    if (!mounted || _closed || !_sameSession) return false;
    if (!guard.pin.isPinEnabled) return true;
    await WidgetsBinding.instance.endOfFrame;
    final ctx = _pinNavigator.currentState?.overlay?.context;
    if (ctx == null || !ctx.mounted || _closed) return false;
    final passed = await showDialog<bool>(
      context: ctx,
      barrierDismissible: false,
      useRootNavigator: false,
      builder: (context) => FittedBox(
        fit: BoxFit.scaleDown,
        child: SizedBox(
          width: 550,
          child: PinEntryDialog(
            mode: PinEntryMode.verify,
            onVerifyAsync: guard.verify,
            lockoutRemaining: () => guard.pin.lockoutRemaining,
            title: AppLocalizations.of(context).tvAdministration,
          ),
        ),
      ),
    );
    return passed == true && !_closed && mounted && await _verify();
  }

  Future<bool> _verify() =>
      widget.binding.verify(_client).timeout(const Duration(seconds: 10));

  Future<void> _check() async {
    if (!mounted || _closed) return;
    if (_askingPin) {
      _recheckAfterPin = true;
      return;
    }
    final revision = ++_revision;
    _timer?.cancel();
    if (_failed) setState(() => _failed = false);
    try {
      final verified = await _verify();
      if (!mounted || _closed || revision != _revision) return;
      if (!verified || !_sameSession) return _leave();
      if (!_granted) {
        _askingPin = true;
        _recheckAfterPin = false;
        final unlocked = await _pin();
        if (unlocked &&
            _recheckAfterPin &&
            !_closed &&
            mounted &&
            !await _verify()) {
          return _leave();
        }
        _askingPin = false;
        if (!mounted || _closed || revision != _revision) return;
        if (!unlocked || !_sameSession) return _leave();
        setState(() => _granted = true);
      }
      // Some Jellyfin versions don't broadcast policy changes.
      _timer = Timer(const Duration(minutes: 1), _check);
    } catch (_) {
      if (!mounted || _closed || revision != _revision) return;
      _askingPin = false;
      if (_granted) return _leave();
      setState(() => _failed = true);
    }
  }

  void _leave() {
    if (!mounted || _closed) return;
    _timer?.cancel();
    _closed = true;
    if (_granted) AdminDraft.active.value = null;
    setState(() => _granted = false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final router = GoRouter.of(context);
      if (router.routerDelegate.currentConfiguration.uri.path.startsWith(
        '/admin',
      )) {
        router.go(Destinations.home);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    for (final s in _subscriptions) {
      s.cancel();
    }
    _prefs?.removeListener(_checkLocal);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_closed) return const Material();
    if (_granted && _sameSession) {
      return _AdminSession(child: widget.child);
    }
    if (_failed) {
      final l = AppLocalizations.of(context);
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l.adminDashboardLoadFailed),
              FilledButton(
                autofocus: true,
                onPressed: _check,
                child: Text(l.retry),
              ),
              TextButton(onPressed: _leave, child: Text(l.cancel)),
            ],
          ),
        ),
      );
    }
    return Navigator(
      key: _pinNavigator,
      onGenerateRoute: (_) => MaterialPageRoute<void>(
        builder: (_) =>
            const Scaffold(body: Center(child: CircularProgressIndicator())),
      ),
    );
  }
}

class _AdminSession extends StatefulWidget {
  const _AdminSession({required this.child});
  final Widget child;
  @override
  State<_AdminSession> createState() => _AdminSessionState();
}

class _AdminSessionState extends State<_AdminSession> {
  late final container = ProviderContainer(
    overrides: [
      socketHandlerProvider.overrideWithValue(
        ProviderScope.containerOf(
          context,
          listen: false,
        ).read(socketHandlerProvider),
      ),
    ],
  );
  @override
  void dispose() {
    container.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => UncontrolledProviderScope(
    container: container,
    child: ScaffoldMessenger(child: widget.child),
  );
}
