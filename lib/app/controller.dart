import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data' show BytesBuilder;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/client.dart';
import '../core/host.dart';
import '../core/identity.dart';
import '../core/pair_code.dart';
import '../core/protocol.dart';
import '../core/content.dart';
import '../core/image_content.dart';
import '../core/file_content.dart';
import '../core/zip_content.dart';
import '../core/version.dart';
import '../features/history/clipboard_history.dart';
import '../platform/clipboard_bridge.dart';
import '../platform/discovery.dart';
import '../platform/secure_vault.dart';
import '../platform/update_service.dart';

/// Stored identity or trust could not be read, e.g. after a password reset
/// made DPAPI data unreadable or the Android Keystore key was invalidated.
class StorageFailure implements Exception {
  StorageFailure(this.cause);
  final Object cause;
  @override
  String toString() => 'Secure storage is unavailable: $cause';
}

class _Publication {
  _Publication(
    this.message,
    this.automatic,
    this.revision,
    this.snapshot,
    this.files,
  );
  final Map<String, dynamic> message;
  final bool automatic;
  final int? revision;
  final ClipboardSnapshot snapshot;
  final FileContent? files;
  final age = Stopwatch()..start();
}

class _ClipboardOperationCancelled extends SessionException {
  _ClipboardOperationCancelled()
    : super('Clipboard operation cancelled. Try Copy again.', 'cancelled');
}

enum _ClipboardProtection {
  none,
  // The app left the screen with nothing unsent; cleared on return if the
  // clipboard did not change meanwhile.
  away,
  startupText,
  localCopy,
  offlineCopy,
  privateCopy,
  // Pairing material copied from Hopboard; never replaced by incoming items.
  invitation,
  publication,
  conflict,
  unknown,
}

class AppController extends ChangeNotifier {
  AppController({
    required this.identity,
    required this.trust,
    required this.clipboard,
    required this.discovery,
    required this.preferences,
    UpdateService? updates,
    // Lets tests exercise phone behaviour on a desktop machine.
    this.mobileOverride,
  }) : updates = updates ?? UpdateService();
  final bool? mobileOverride;
  final UpdateService updates;
  String? newerVersion, hostUpdateNotice;
  bool updateDismissed = false, updateBusy = false;
  double? updateProgress;
  bool get updateAvailable => newerVersion != null && !updateDismissed;
  bool get canInstallUpdate => Platform.isWindows;
  final Identity identity;
  final TrustStore trust;
  final ClipboardBridge clipboard;
  final LanDiscovery discovery;
  final SharedPreferences preferences;

  String name = 'My device';
  String status = 'Ready to connect';
  String? error;
  bool busy = false;
  bool connected = false;
  SyncPolicy syncPolicy = SyncPolicy.bidirectional;
  bool automatic = false;
  bool automaticImages = false;
  bool automaticFiles = false;

  /// Two-way "newest copy wins": a live copy from another device always
  /// replaces this clipboard, discarding an unsent or conflicting local copy.
  /// Pairing invitations stay protected.
  bool newestWins = true;
  bool packagingFiles = false;
  Future<File>? _zipPreparation;
  bool _clearingFiles = false;
  int fileLimit = defaultItemBytes;
  int autoDownloadLimit = 256 * 1024 * 1024;
  final Map<Directory, DateTime> _outgoingZips = {};

  FileContent? _outgoingFiles;
  ReceivedFiles? _receivedFiles;
  String? _receivedFilesId;
  Future<ReceivedFiles>? _fileDownload;
  final Map<ReceivedFiles, DateTime> _fileCaches = {};
  final Map<ReceivedFiles, int> _cacheRevisions = {};
  Timer? _cacheSweep;
  bool get filesReady => _receivedFilesId == item?.id && _receivedFiles != null;
  bool get needsFileDownload => item?.kind == 'files' && !filesReady;

  bool paused = false;
  Timer? _pauseTimer;
  DateTime? pauseUntil;
  bool get supportsWindowsStartup => clipboard.supportsWindowsStartup;
  bool launchAtLogin = false;
  bool resumeHosting = false;
  bool allowVpn = false;
  Timer? _restoreHostTimer;
  bool _restoringHost = false;
  bool _quitting = false;
  bool keepScreenAwake = false;
  bool foreground = true;
  // Opt-in: keep receiving text while the app is not in front (Android).
  bool backgroundReceive = false;
  // The newest item this device has already shown, so reopening the app does
  // not write an old item over a newer local copy.
  String? _lastSeenItemId;
  bool _returnedFromAway = false;
  bool _keptSessionInBackground = false;
  bool _serviceRunning = false, _servicePaused = false;
  String? _serviceHost;
  bool _wroteInBackground = false;
  String? _lastWrittenText;
  int _baselineRetries = 0;
  Timer? _baselineRetry;
  // Clipboard change stamp (never contents) after our last write or when the
  // app was last in front; lets a background write spare a newer local copy.
  int? _backgroundStamp;
  bool _disposed = false;
  bool _externalSending = false;
  bool _connecting = false;
  bool _awaitingSnapshot = true;
  _ClipboardProtection _protection = _ClipboardProtection.unknown;
  int? _protectionRevision;
  bool _baselineReading = false;
  int _baselineGeneration = 0;
  bool get _resumeGuard =>
      _baselineReading || _protection != _ClipboardProtection.none;
  bool _localDirty = false;
  bool _clipboardReading = false;
  bool _clipboardReadAgain = false;
  bool _captureUnresolved = false;
  int _captureGeneration = 0;
  bool _clipboardNeedsReconcile = false;
  static const _captureBusyMessage =
      'Clipboard stayed busy. Copy again or use Paste & Send.';
  bool _rebindBusy = false;
  int _revision = 0;
  int? _observedRevision;
  String? _localPublicationItemId;
  int? _localPublicationRevision;
  int _connectionGeneration = 0;
  int _attempt = 0;
  String? _epoch;
  int _sequence = 0;
  int _displaySequence = -1;
  String? _displayEpoch;
  String? _lastHostId;
  String? _interfaceName;
  LocalHost? host;
  SessionClient? _client;
  SavedHost? selectedHost;
  Invitation? invitation;
  PairRequest? pendingPair;
  ClipItem? item;
  String itemStatus = 'No text shared yet';
  // Presentation follows the confirmed write status; inbox availability alone
  // never means that the operating-system clipboard is ready.
  bool get textReadyToPaste =>
      sharing &&
      item?.payload.isText == true &&
      !item!.expired &&
      itemStatus == 'Ready to paste';
  ClipboardSnapshot? conflictPayload;
  String? get conflictText => conflictPayload?.text;
  set conflictText(String? value) =>
      conflictPayload = value == null ? null : ClipboardSnapshot(value, 0);
  bool get hasConflict => conflictPayload != null;
  Uint8List? _outgoingPng, _receivedPng;
  String? _outgoingId, _receivedId;
  Uint8List? get receivedImage => _receivedId == item?.id
      ? _receivedPng
      : _outgoingId == item?.id
      ? _outgoingPng
      : null;
  int? imageProgress;
  int _downloadGeneration = 0;
  Future<Uint8List>? _download;
  Completer<void>? _imageReady;
  List<Map<String, dynamic>> members = [];
  List<LanInterface> interfaces = [];
  StreamSubscription<Map<String, dynamic>>? _sessionSub;
  StreamSubscription<PairRequest>? _pairSub;
  StreamSubscription<void>? _clipboardSub;
  StreamSubscription<List<String>>? _fileDropSub;
  StreamSubscription<String>? _actionSub;
  StreamSubscription<String>? _virtualSub;

  /// Item whose files are on this clipboard as virtual (streamed) files.
  String? _virtualId;
  final Map<int, int> _virtualReported = {};
  final Map<int, DateTime> _virtualReportedAt = {};
  Timer? _reconnect;
  Timer? _coalesce;
  Timer? _retry;
  Timer? _expire;
  Timer? _networkTimer;
  _Publication? _pending;
  ClipboardSnapshot? _candidate;
  Future<void> _application = Future.value();

  bool get hosting => host != null;
  bool get sharing => connected && !paused && active;
  bool get canSend => sharing && syncPolicy.canSend;
  bool get sending => _pending != null;
  bool get mobile => mobileOverride ?? (Platform.isIOS || Platform.isAndroid);

  /// A phone keeps its session while the app is hidden only when the user
  /// turned on background receive and the phone is not hosting.
  bool get _background => !foreground && backgroundReceive && mobile;
  bool get active => foreground || _background || _externalSending;
  bool get supportsBackgroundReceive =>
      mobile && clipboard.supportsBackgroundReceive;
  bool get canAutomatic => clipboard.supportsAutomatic;
  bool get canKeepHistory => !mobile && canAutomatic;
  bool historyEnabled = false;
  late final _history = ClipboardHistory(onChange: _notify);
  List<HistoryEntry> get historyEntries => _history.entries;
  int _historyGeneration = 0;
  int? _historyRevision;

  static Future<AppController> load() async {
    final vault = SecureVault();
    final Identity identity;
    final TrustStore trust;
    try {
      identity = await Identity.load(vault);
      trust = TrustStore(vault);
      await trust.load();
    } catch (error) {
      throw StorageFailure(error);
    }
    final controller = AppController(
      identity: identity,
      trust: trust,
      clipboard: ClipboardBridge(),
      discovery: LanDiscovery(),
      preferences: await SharedPreferences.getInstance(),
    );
    await controller.initialize();
    return controller;
  }

  /// Deletes this device's identity and every pairing so the app can start
  /// fresh. Other devices must forget this one and pair again.
  static Future<void> resetStorage() async {
    final vault = SecureVault();
    try {
      await vault.delete('trust.v1');
      await vault.delete('identity.v1');
    } catch (error) {
      // Keep offering the reset if deletion itself failed.
      throw StorageFailure(error);
    }
    if (Platform.isWindows) {
      final cache = await ClipboardBridge().receiveCache();
      await for (final entry in cache.list(followLinks: false)) {
        await entry.delete(recursive: true);
      }
    }
    final preferences = await SharedPreferences.getInstance();
    await preferences.remove('lastHost');
    await preferences.remove('hostSession');
  }

  Future<void> initialize({
    bool discover = true,
    bool loadInterfaces = true,
  }) async {
    name =
        preferences.getString('deviceName') ??
        (Platform.isWindows
            ? 'Windows PC'
            : Platform.isIOS
            ? 'iPhone'
            : 'Android phone');
    automatic = canAutomatic && (preferences.getBool('automatic') ?? false);
    backgroundReceive =
        supportsBackgroundReceive &&
        (preferences.getBool('backgroundReceive') ?? false);
    fileLimit = (preferences.getInt('fileLimit') ?? defaultItemBytes).clamp(
      16 * 1024 * 1024,
      defaultItemBytes,
    );
    autoDownloadLimit =
        (preferences.getInt('autoDownloadLimit') ?? 256 * 1024 * 1024).clamp(
          0,
          defaultItemBytes,
        );
    automaticFiles =
        clipboard.supportsFiles &&
        (preferences.getBool('automaticFiles') ?? false);
    if (clipboard.supportsFiles) {
      await clearReceivedFiles();
      _cacheSweep = Timer.periodic(
        const Duration(minutes: 1),
        (_) => unawaited(
          _sweepFileCaches().catchError((Object failure) {
            showError(failure);
          }),
        ),
      );
    }
    automaticImages =
        clipboard.supportsImages &&
        (preferences.getBool('automaticImages') ?? false);
    newestWins = preferences.getBool('newestWins') ?? true;
    allowVpn = preferences.getBool('allowVpn') ?? false;
    historyEnabled =
        canKeepHistory && (preferences.getBool('clipboardHistory') ?? false);
    _lastHostId = preferences.getString('lastHost');
    clipboard.onSendText = sendExternalText;
    await clipboard.initialize();
    if (supportsWindowsStartup) {
      resumeHosting = preferences.getBool('resumeHosting') ?? false;
      launchAtLogin = await clipboard.getLaunchAtLogin().catchError(
        (Object _) => false,
      );
    }
    _fileDropSub = clipboard.fileDrops.stream.listen((paths) {
      unawaited(
        sendFiles(paths).catchError((Object failure) {
          showError(failure);
        }),
      );
    });
    _virtualSub = clipboard.virtualRequests.stream.listen((id) {
      final current = item;
      // An app started pasting; download now if not already under way.
      if (current != null && current.id == id && _virtualId == id) {
        unawaited(_streamFiles(current));
      }
    });
    _clipboardSub = clipboard.changes.stream.listen((_) {
      // Native compare-and-set protects writes until this event is classified.
      unawaited(_clipboardChanged());
    });
    _actionSub = clipboard.actions.stream.listen((action) {
      if (action == 'pause') {
        unawaited(setPaused(!paused));
      } else if (action == 'pause5') {
        unawaited(setPaused(true, duration: const Duration(minutes: 5)));
      } else if (action == 'pause15') {
        unawaited(setPaused(true, duration: const Duration(minutes: 15)));
      } else if (action == 'pause60') {
        unawaited(setPaused(true, duration: const Duration(hours: 1)));
      } else if (action == 'stopBackground') {
        unawaited(setBackgroundReceive(false));
      } else if (action == 'quit') {
        unawaited(quit());
      } else if (action == 'networkChanged') {
        networkChanged();
      } else if (action.startsWith('pasted:')) {
        unawaited(
          sendText(action.substring(7)).catchError((Object e) {
            showError(e);
          }),
        );
      }
    });
    discovery.onChange = () {
      final saved = selectedHost;
      final nearby = saved == null ? null : discovery.hosts[saved.id];
      if (saved != null &&
          !saved.staticRoute &&
          nearby != null &&
          !connected &&
          !_connecting) {
        unawaited(_connect());
      }
      _notify();
    };
    if (loadInterfaces) {
      try {
        interfaces = await LanInterface.list(allowVpn: allowVpn);
      } catch (_) {}
    }
    if (discover) {
      try {
        await discovery.start();
      } catch (_) {
        status = 'Discovery unavailable · QR and manual join still work';
      }
    }
    final lastHost = trust.hosts[_lastHostId];
    if (lastHost != null) {
      unawaited(
        joinSaved(lastHost).catchError((Object failure) {
          showError(failure);
        }),
      );
    } else if (resumeHosting && preferences.containsKey('hostSession')) {
      unawaited(_restoreHost());
    }
    await clipboard.readyForSendRequests();
    _notify();
  }

  void _notify() {
    if (_disposed) return;
    notifyListeners();
    final trayStatus = paused ? 'Sharing paused' : status;
    unawaited(
      clipboard.updateTray(paused, trayStatus).catchError((Object _) {}),
    );
  }

  void showError(Object failure) {
    error = failure is SessionException
        ? failure.message
        : failure is FormatException
        ? failure.message.toString()
        : failure is SocketException
        ? 'Could not reach the device. Check Wi-Fi, local-network permission, and the Private-network firewall rule.'
        : 'The operation could not finish. Please try again.';
    _notify();
  }

  void dismissError() {
    error = null;
    _notify();
  }

  Future<void> rename(String value) async {
    final trimmed = value.trim();
    if (trimmed.isEmpty || trimmed.length > 64) {
      throw const FormatException('Use a device name of 1–64 characters.');
    }
    if (hosting || selectedHost != null) {
      throw SessionException(
        'Leave the current session before renaming this device.',
      );
    }
    name = trimmed;
    await preferences.setString('deviceName', name);
    _notify();
  }

  Future<void> startHost(LanInterface interface, {int port = defaultPort}) =>
      _startHost(interface, port);

  Future<void> _startHost(
    LanInterface interface,
    int port, {
    bool restoring = false,
  }) async {
    if (busy || _quitting) {
      return;
    }
    final generation = _connectionGeneration;
    busy = true;
    _notify();
    try {
      await _networkAccess();
      if (generation != _connectionGeneration || _disposed || _quitting) {
        return;
      }
      final binding = generation + 1;
      await _leave(rememberSession: restoring);
      final localHost = LocalHost(
        identity,
        trust,
        name,
        content: clipboard.supportsImages,
        allowVpn: allowVpn,
      );
      localHost.transfers.source = _imageSource;
      try {
        await localHost.start(interface.address, port);
      } catch (_) {
        await localHost.stop();
        rethrow;
      }
      if (_disposed ||
          _quitting ||
          binding != _connectionGeneration ||
          (restoring && !resumeHosting)) {
        await localHost.stop();
        return;
      }
      host = localHost;
      _interfaceName = interface.name;
      _epoch = localHost.engine.epoch;
      _sequence = localHost.engine.sequence;
      _displaySequence = -1;
      _displayEpoch = _epoch;
      _awaitingSnapshot = false;
      connected = true;
      status = 'Hosting on ${interface.address}';
      _sessionSub = localHost.events.stream.listen(_message);
      _pairSub = localHost.pairing.stream.listen((request) {
        pendingPair = request;
        _notify();
        unawaited(
          request.decision.whenComplete(() {
            if (pendingPair == request) pendingPair = null;
            _notify();
          }),
        );
      });
      await _rememberHostedSession();
      await _baseline();
      if (host != localHost || _disposed || _quitting) {
        return;
      }
      _message(localHost.engine.snapshot());
      try {
        await _advertiseHost(localHost, interface.address);
      } catch (_) {
        status = 'Hosting · discovery unavailable, use QR pairing';
      }
    } finally {
      busy = false;
      _notify();
    }
  }

  Future<void> setLaunchAtLogin(bool value) async {
    if (!supportsWindowsStartup) {
      return;
    }
    await clipboard.setLaunchAtLogin(value);
    launchAtLogin = await clipboard.getLaunchAtLogin();
    _notify();
  }

  Future<void> setAllowVpn(bool value) async {
    if (hosting || selectedHost != null || busy) {
      throw SessionException('Leave the current session to change VPN access.');
    }
    final available = await LanInterface.list(allowVpn: value);
    if (hosting || selectedHost != null || busy) {
      throw SessionException('Leave the current session to change VPN access.');
    }
    await preferences.setBool('allowVpn', value);
    allowVpn = value;
    interfaces = available;
    _notify();
  }

  Future<void> _advertiseHost(LocalHost localHost, String address) async {
    if (!isLocalAddress(address)) {
      return;
    }
    await discovery.advertise(identity.id, name, address, localHost.port);
  }

  Future<void> setSavedRoute(
    SavedHost saved, {
    String? address,
    int? port,
  }) async {
    final previous = (saved.address, saved.port, saved.staticRoute);
    if (address != null && port != null) {
      if (!isLocalAddress(address, allowVpn: allowVpn) ||
          port < 1 ||
          port > 65535) {
        throw const FormatException('Enter an allowed local address and port.');
      }
      saved.address = address;
      saved.port = port;
      saved.staticRoute = true;
    } else {
      saved.staticRoute = false;
    }
    try {
      await trust.save();
    } catch (_) {
      saved.address = previous.$1;
      saved.port = previous.$2;
      saved.staticRoute = previous.$3;
      rethrow;
    }
    if (saved.staticRoute || selectedHost?.id == saved.id) {
      await joinSaved(saved);
    }
    _notify();
  }

  Future<void> setResumeHosting(bool value) async {
    if (!supportsWindowsStartup) {
      return;
    }
    resumeHosting = value;
    await preferences.setBool('resumeHosting', value);
    if (value) {
      await _rememberHostedSession();
    } else {
      _restoreHostTimer?.cancel();
      await preferences.remove('hostSession');
      if (!hosting && selectedHost == null) {
        status = 'Ready to connect';
      }
    }
    _notify();
  }

  Future<void> _rememberHostedSession() async {
    final current = host;
    final adapter = _interfaceName;
    final address = current?.address;
    if (resumeHosting &&
        current != null &&
        adapter != null &&
        address != null) {
      await preferences.setStringList('hostSession', [
        adapter,
        address,
        current.port.toString(),
      ]);
    }
  }

  Future<void> _restoreHost() async {
    if (!resumeHosting || _restoringHost || _disposed || _quitting || hosting) {
      return;
    }
    final saved = preferences.getStringList('hostSession');
    if (saved == null || saved.length != 3) {
      return;
    }
    final port = int.tryParse(saved[2]);
    if (port == null || port < 1 || port > 65535) {
      return;
    }
    _restoringHost = true;
    try {
      if (!busy && selectedHost == null) {
        final adapter = _findHostAdapter(saved[0], saved[1]);
        if (adapter != null) {
          await _startHost(adapter, port, restoring: true);
        }
      }
    } catch (_) {
      // Keep the saved adapter and port when the network or listener is busy.
    } finally {
      _restoringHost = false;
    }
    if (!hosting &&
        !_disposed &&
        !_quitting &&
        resumeHosting &&
        preferences.containsKey('hostSession')) {
      status = 'Waiting to host on ${saved[0]}';
      _scheduleHostRestore();
      _notify();
    }
  }

  LanInterface? _findHostAdapter(String? name, String? address) {
    if (address == null) {
      return null;
    }
    final previous = InternetAddress.tryParse(address);
    if (previous == null) {
      return null;
    }
    final candidates = interfaces.where((adapter) => adapter.name == name);
    final sameRange = isLocalAddress(address);
    return candidates
            .where((adapter) => adapter.address == address)
            .firstOrNull ??
        candidates.where((adapter) {
          final current = InternetAddress.tryParse(adapter.address);
          return current?.type == previous.type &&
              isLocalAddress(adapter.address) == sameRange;
        }).firstOrNull;
  }

  void _scheduleHostRestore() {
    _restoreHostTimer?.cancel();
    _restoreHostTimer = Timer(const Duration(seconds: 5), networkChanged);
  }

  void newInvitation() {
    final localHost = host;
    if (localHost == null) return;
    invitation = localHost.invite();
    _notify();
  }

  void closeInvitation() {
    host?.cancelInvite();
    invitation = null;
    _notify();
  }

  Future<void> pair(String encoded) async {
    if (busy) return;
    await _networkAccess();
    final invite = Invitation.parse(encoded.trim(), allowVpn: allowVpn);
    if (invite.hostId == identity.id) {
      throw SessionException('Choose another device to join.');
    }
    busy = true;
    status = 'Connecting securely…';
    _notify();
    try {
      await leave();
      final saved = await SessionClient.pair(
        identity,
        name,
        invite,
        allowVpn: allowVpn,
        onPending: () {
          status = 'Waiting for approval on the host';
          _notify();
        },
      );
      await _savePairing(saved);
    } finally {
      busy = false;
      _notify();
    }
  }

  Future<void> pairWithCode(String code, String address, int port) async {
    if (busy) return;
    final normalized = normalizePairCode(code);
    await _networkAccess();
    busy = true;
    status = 'Verifying pairing code…';
    _notify();
    try {
      await leave();
      final saved = await SessionClient.pairWithCode(
        identity,
        name,
        address,
        port,
        normalized,
        allowVpn: allowVpn,
        onPending: () {
          status = 'Waiting for approval on the host';
          _notify();
        },
      );
      await _savePairing(saved);
    } finally {
      busy = false;
      _notify();
    }
  }

  Future<void> _savePairing(SavedHost saved) async {
    trust.hosts[saved.id] = saved;
    try {
      await trust.save();
    } catch (_) {
      trust.hosts.remove(saved.id);
      throw SessionException(
        'Could not securely save pairing. Create a fresh invitation and try again.',
      );
    }
    await joinSaved(saved);
  }

  Future<void> joinSaved(SavedHost saved) async {
    await _networkAccess();
    await leave();
    selectedHost = saved;
    _lastHostId = saved.id;
    await preferences.setString('lastHost', saved.id);
    await _connect();
  }

  Future<void> _networkAccess() async {
    await clipboard.ensureNetworkAccess();
    // Retry discovery after a previously denied LAN permission is granted.
    try {
      await discovery.start();
    } catch (_) {}
  }

  Future<void> _connect() async {
    final saved = selectedHost;
    if (saved == null || _connecting || !active || _disposed) return;
    _connecting = true;
    final generation = ++_connectionGeneration;
    _reconnect?.cancel();
    connected = false;
    status = _attempt == 0
        ? 'Connecting to ${saved.name}…'
        : 'Reconnecting to ${saved.name}…';
    _notify();
    // Discovery is unauthenticated: anyone can advertise this host's id. Try
    // an advertised route first, but adopt it only once the pin matches.
    final nearby = discovery.hosts[saved.id];
    final routes = <(String, int)>[
      if (!saved.staticRoute &&
          nearby != null &&
          (nearby.address != saved.address || nearby.port != saved.port))
        (nearby.address, nearby.port),
      (saved.address, saved.port),
    ];
    try {
      await _baseline();
      Object? failure;
      for (final (address, port) in routes) {
        _client?.stop();
        await _sessionSub?.cancel();
        if (generation != _connectionGeneration) return;
        final client = SessionClient(
          identity,
          saved,
          address: address,
          port: port,
          content: clipboard.supportsImages,
          allowVpn: allowVpn,
        );
        client.transfers.source = _imageSource;
        _client = client;
        _awaitingSnapshot = true;
        _sessionSub = client.events.stream.listen((message) {
          if (generation == _connectionGeneration) _message(message);
        });
        try {
          await client.connect();
        } catch (error) {
          client.stop();
          if (generation != _connectionGeneration) return;
          failure = error;
          // Credentials are refused by the real host; no other route helps.
          if (error is SessionException && error.code == 'unauthorized') {
            break;
          }
          continue;
        }
        if (generation != _connectionGeneration || !active) {
          client.stop();
          return;
        }
        saved.address = address;
        saved.port = port;
        connected = true;
        _attempt = 0;
        status = 'Connected to ${saved.name}';
        if (backgroundReceive) unawaited(_syncBackgroundService());
        unawaited(trust.save().catchError((Object _) {}));
        return;
      }
      if (failure is SessionException &&
          {'unauthorized', 'address'}.contains(failure.code)) {
        selectedHost = null;
        await preferences.remove('lastHost');
        status = 'Connection needs attention';
        showError(failure);
      } else if (failure is SessionException && failure.code == 'certificate') {
        // A reassigned address or a spoofer answers with another certificate.
        // Keep the pairing and retry; discovery may find the real host.
        status = 'Host identity did not match · retrying';
        showError(failure);
        _scheduleReconnect();
      } else {
        status = failure is SessionException && failure.code == 'full'
            ? 'Session is full · retrying automatically'
            : 'Host unavailable · retrying automatically';
        _scheduleReconnect();
      }
    } finally {
      if (generation == _connectionGeneration) _connecting = false;
      _notify();
    }
  }

  void _scheduleReconnect() {
    if (selectedHost == null || !active || _disposed) return;
    _reconnect?.cancel();
    const seconds = [1, 2, 4, 8, 15];
    final delay = seconds[_attempt.clamp(0, seconds.length - 1)];
    _attempt++;
    _reconnect = Timer(
      Duration(milliseconds: delay * 1000 + Random().nextInt(250)),
      () => unawaited(_connect()),
    );
  }

  Future<void> _baseline() async {
    _cancelClipboardCapture();
    final baseline = ++_baselineGeneration;
    final revision = _revision;
    final connection = _connectionGeneration;
    _baselineReading = false;
    if (!canAutomatic || !foreground) {
      // A background session never reads the clipboard; keep what we know.
      if (!_background) _protect(_ClipboardProtection.unknown);
      return;
    }
    _baselineReading = true;
    bool valid() =>
        !_disposed &&
        baseline == _baselineGeneration &&
        revision == _revision &&
        connection == _connectionGeneration &&
        foreground;
    try {
      final snapshot = await clipboard.read();
      if (!valid()) return;
      final previous = _observedRevision;
      // Our own background write moves the revision; that is not a local copy.
      final ownBackground = _wroteInBackground && snapshot.ownWrite;
      _wroteInBackground = false;
      if (previous != null && snapshot.revision != previous && !ownBackground) {
        _localDirty = true;
        _protect(
          snapshot.sensitive
              ? _ClipboardProtection.privateCopy
              : _ClipboardProtection.offlineCopy,
          revision: snapshot.revision,
        );
      } else if (_protection == _ClipboardProtection.away &&
          !_localDirty &&
          !hasConflict) {
        // Nothing changed while the app was away, so the clipboard is as we
        // left it and a fresh remote item may replace it.
        _protect(_ClipboardProtection.none, revision: snapshot.revision);
      } else if (!_localDirty &&
          !hasConflict &&
          _protection == _ClipboardProtection.unknown) {
        // Only a first, successfully classified text baseline (Windows or
        // Android, where the clipboard can be read) can be replaced by a later
        // live item. Never publish pre-existing content.
        final ordinaryText =
            previous == null &&
            snapshot.text?.isNotEmpty == true &&
            !snapshot.sensitive &&
            !snapshot.hasImage &&
            !snapshot.hasFiles;
        _protect(
          snapshot.sensitive
              ? _ClipboardProtection.privateCopy
              : ordinaryText
              ? _ClipboardProtection.startupText
              : snapshot.hasContent
              ? _ClipboardProtection.localCopy
              : _ClipboardProtection.none,
          revision: snapshot.revision,
        );
      }
      _observedRevision = snapshot.revision;
      _baselineRetries = 0;
    } catch (failure) {
      if (valid() &&
          (_protection == _ClipboardProtection.none ||
              _protection == _ClipboardProtection.startupText ||
              _protection == _ClipboardProtection.unknown)) {
        _protect(_ClipboardProtection.unknown);
      }
      // Android refuses clipboard reads until the window has focus, which can
      // be a moment after launch. Look again instead of waiting for a tap.
      if (valid() &&
          failure is PlatformException &&
          failure.code == 'focus' &&
          _baselineRetries < 20) {
        _baselineRetries++;
        _baselineRetry?.cancel();
        _baselineRetry = Timer(const Duration(milliseconds: 500), () {
          if (!_disposed && foreground) unawaited(_baseline());
        });
      }
    } finally {
      if (baseline == _baselineGeneration) _baselineReading = false;
    }
  }

  void _protect(_ClipboardProtection reason, {int? revision}) {
    _protection = reason;
    _protectionRevision = revision ?? _observedRevision;
  }

  void _message(Map<String, dynamic> message) {
    if (_disposed) return;
    try {
      switch (message['type']) {
        case 'hello':
          _checkVersion(message['appVersion']);
          hostUpdateNotice =
              message['features'] is! List ||
                  !(message['features'] as List).contains(contentFeature)
              ? '${selectedHost?.name ?? 'The host'} supports text only. Update Hopboard on that device to share images.'
              : null;
          final epoch = field(message, 'epoch');
          if (_epoch != null && epoch != _epoch) {
            _cancelPublication(
              'The host restarted. Send again to share current text.',
            );
          }
          _epoch = epoch;
        case 'state':
          final epoch = field(message, 'epoch');
          final sequence = message['seq'];
          if (sequence is! int || sequence < 0) {
            throw const FormatException('Invalid sequence.');
          }
          final nextPolicy = SyncPolicy.parse(message['syncPolicy']);
          final policyChanged = syncPolicy != nextPolicy;
          final initial = _awaitingSnapshot || policyChanged;
          if (policyChanged) {
            syncPolicy = nextPolicy;
            _candidate = null;
            _coalesce?.cancel();
            _revision++;
            if (!syncPolicy.canSend ||
                (_pending?.automatic == true && !syncPolicy.canAutoSend)) {
              _cancelPublication(null);
            }
          }
          _awaitingSnapshot = false;
          _epoch = epoch;
          _sequence = sequence;
          if (_displayEpoch == epoch &&
              sequence <= _displaySequence &&
              !initial) {
            if (sequence == _displaySequence &&
                message['availability'] == 'ready' &&
                message['item'] is Map &&
                (message['item'] as Map)['id'] == item?.id &&
                _imageReady?.isCompleted == false) {
              _imageReady!.complete();
            }
            break;
          }
          _cancelImageReceive();
          _abandonVirtual();
          _receivedPng = null;
          _receivedId = null;
          _displayEpoch = epoch;
          _displaySequence = sequence;
          _expire?.cancel();
          item = message['item'] == null
              ? null
              : ClipItem.fromJson(
                  Map<String, dynamic>.from(message['item'] as Map),
                );
          final current = item;
          if (current?.senderId != identity.id) {
            _outgoingId = null;
            _outgoingPng = null;
            _outgoingFiles = null;
          }
          _imageReady = Completer<void>();
          if (message['availability'] != 'uploading') _imageReady!.complete();
          if (current == null || current.expired) {
            item = null;
            itemStatus = 'No text shared yet';
          } else {
            itemStatus = 'Available in app';
            _expire = Timer(current.remaining, () {
              if (_virtualId == current.id) {
                // The host no longer has the bytes; do not leave files on
                // the clipboard that would fail to paste.
                _virtualId = null;
                unawaited(
                  clipboard
                      .clearVirtualFiles(current.id)
                      .catchError((Object _) => false),
                );
              }
              if (item?.id == current.id) {
                _cancelImageReceive();
                _outgoingPng = null;
                _outgoingId = null;
                _receivedPng = null;
                _receivedId = null;
                item = null;
                itemStatus = 'Shared text expired';
                _notify();
              }
            });
            if (current.senderId == identity.id) {
              if (_pending?.files != null) {
                _outgoingId = current.id;
                _outgoingFiles = _pending!.files;
              }
              if (_pending?.snapshot.png != null) {
                _outgoingId = current.id;
                _outgoingPng = _pending!.snapshot.png;
              }
              // An acknowledgement confirms publication; never write our echo back.
              final stillLocal =
                  current.id == _localPublicationItemId &&
                  _localPublicationRevision == _observedRevision &&
                  !_localDirty;
              itemStatus = stillLocal
                  ? 'Shared from this clipboard'
                  : 'Available in app';
              _receipt(current, stillLocal ? 'applied' : 'available');
            } else {
              _receipt(current, paused ? 'paused' : 'available');
              if (!initial &&
                  current.payload.isText &&
                  _autoAccepts(current) &&
                  !paused &&
                  foreground &&
                  !_baselineReading &&
                  !_captureUnresolved &&
                  !_localDirty &&
                  _pending == null &&
                  _candidate == null &&
                  _protection == _ClipboardProtection.startupText &&
                  _protectionRevision == _observedRevision) {
                _protect(_ClipboardProtection.none);
              }
              // Reopening the app replays the session's latest item. Skip one
              // this device already showed, so it cannot cover a newer copy.
              final staleReturn =
                  initial && _returnedFromAway && current.id == _lastSeenItemId;
              if (policyChanged) {
                itemStatus = _manualCopyReason(current);
              } else if (_background) {
                _queueBackgroundApply(current, initial);
              } else if (staleReturn) {
                itemStatus =
                    'Available in app. Waiting for the next shared copy.';
              } else if (_autoAccepts(current) &&
                  !paused &&
                  foreground &&
                  !_localDirty &&
                  !_resumeGuard &&
                  _pending == null &&
                  _candidate == null) {
                _queueApply(current);
              } else if (!initial && _replacesLocal(current)) {
                _yieldToRemote();
                _queueApply(current, replace: true);
              } else {
                if (_localDirty || _pending != null || _candidate != null) {
                  conflictPayload ??= _candidate ?? _pending?.snapshot;
                }
                itemStatus = _manualCopyReason(current);
                _receipt(current, paused ? 'paused' : 'needsAction');
                if (current.kind == 'files' && !paused) {
                  unawaited(
                    clipboard
                        .notify(
                          'Files available',
                          '${current.senderName} shared ${(current.payload.totalBytes / (1024 * 1024)).toStringAsFixed(1)} MiB. Open Hopboard to download.',
                        )
                        .catchError((Object _) {}),
                  );
                }
              }
            }
          }
          if (current != null && !current.expired) _lastSeenItemId = current.id;
          if (initial) _returnedFromAway = false;
          if (initial && _pending != null) unawaited(_retryPublication());
        case 'ack':
          if (_pending?.message['requestId'] == message['requestId']) {
            final publication = _pending!;
            _pending = null;
            _retry?.cancel();
            _sequence = max(_sequence, message['seq'] as int);
            if (_candidate == null &&
                !_captureUnresolved &&
                publication.revision == _observedRevision &&
                _protection == _ClipboardProtection.publication &&
                _protectionRevision == publication.revision) {
              _localDirty = false;
              _protect(_ClipboardProtection.none);
              conflictText = null;
              if (item != null && item!.senderId != identity.id) {
                itemStatus =
                    'Available in app. Waiting for the next shared copy.';
              }
            }
            if (publication.automatic) {
              _localPublicationItemId = message['itemId'] as String;
              _localPublicationRevision = publication.revision;
            }
            if (publication.files != null) {
              _outgoingId = message['itemId'] as String;
              _outgoingFiles = publication.files;
              unawaited(_uploadFiles(_outgoingId!, publication.files!));
            }
            if (publication.snapshot.png != null) {
              _outgoingId = message['itemId'] as String;
              _outgoingFiles = null;
              _outgoingPng = publication.snapshot.png;
              unawaited(_uploadImage(_outgoingId!, publication.snapshot.png!));
            }
            if (publication.automatic &&
                item?.id == message['itemId'] &&
                publication.revision == _observedRevision &&
                !_localDirty) {
              itemStatus = 'Shared from this clipboard';
              _receipt(item!, 'applied');
            }
            _coalesce?.cancel();
            _coalesce = Timer(
              const Duration(milliseconds: 250),
              () => unawaited(_drainCandidate()),
            );
          }
        case 'members':
          members = (message['devices'] as List)
              .map((d) => Map<String, dynamic>.from(d as Map))
              .toList();
          for (final member in members) {
            _checkVersion(member['appVersion']);
          }
        case 'error':
          final code = message['code'];
          final text = field(message, 'message', max: 512);
          if (code == 'unauthorized') {
            selectedHost = null;
            _client?.stop();
            connected = false;
            unawaited(preferences.remove('lastHost'));
          }
          if (message['requestId'] == _pending?.message['requestId'] &&
              _pending != null) {
            if (code == 'conflict' && _newestWinsActive) {
              // A newer copy from another device won; it is (or will be)
              // applied from the session state.
              _cancelPublication(null);
              _localDirty = false;
              _protect(_ClipboardProtection.none);
              break;
            }
            if (code == 'conflict') {
              conflictPayload = _candidate ?? _pending!.snapshot;
              _protect(_ClipboardProtection.conflict);
            }
            _cancelPublication(text);
          }
          error = text;
        case 'disconnected':
          _cancelImageReceive();
          connected = false;
          _candidate = null;
          status = 'Connection interrupted · reconnecting';
          _scheduleReconnect();
        case 'hostError':
          connected = false;
          status = 'Hosting interrupted';
          networkChanged();
      }
    } catch (_) {
      error = 'The other device sent an invalid message. Connection stopped.';
      _client?.stop();
      connected = false;
    }
    _notify();
  }

  Future<void> setAutomatic(bool value) async {
    _cancelClipboardCapture();
    _revision++;
    automatic = value && canAutomatic;
    if (item?.payload.isText == true &&
        (itemStatus == 'Ready to paste' ||
            itemStatus == 'Automatic sharing is off. Copy to use this item.')) {
      itemStatus = automatic
          ? 'Available in app. Waiting for the next shared copy.'
          : 'Automatic sharing is off. Copy to use this item.';
    }
    await preferences.setBool('automatic', automatic);
    if (automatic) {
      await _baseline();
    } else {
      _cancelPublication(null);
      _cancelImageReceive();
    }
    _notify();
  }

  Future<void> setBackgroundReceive(bool value) async {
    backgroundReceive = value && supportsBackgroundReceive;
    await preferences.setBool('backgroundReceive', backgroundReceive);
    _revision++;
    if (!backgroundReceive && !foreground) {
      // Switched off from the notification: fall back to foreground-only.
      _keptSessionInBackground = false;
      item = null;
      _client?.stop();
      connected = false;
      _reconnect?.cancel();
      _protect(_ClipboardProtection.localCopy);
    }
    await _syncBackgroundService();
    _notify();
  }

  /// The service exists only to keep Android from stopping the process while
  /// a joined phone waits for the next copy.
  Future<void> _syncBackgroundService() async {
    final wanted = backgroundReceive && !hosting && selectedHost != null;
    // Android only lets an app start this service while it is in front, so
    // call it again only when something changed.
    if (wanted == _serviceRunning &&
        (!wanted ||
            (_serviceHost == selectedHost?.name && _servicePaused == paused))) {
      return;
    }
    try {
      await clipboard.setBackgroundService(
        wanted,
        hostName: selectedHost?.name,
        paused: paused,
      );
      _serviceRunning = wanted;
      _serviceHost = selectedHost?.name;
      _servicePaused = paused;
    } catch (error) {
      backgroundReceive = false;
      await preferences.setBool('backgroundReceive', false);
      this.error = error is PlatformException && error.message != null
          ? error.message
          : 'Background receive could not start.';
    }
  }

  /// Text only. Judges the phone clipboard by its change stamp, so it never
  /// reads what the user copied. A newer local copy is kept and the item waits.
  void _queueBackgroundApply(ClipItem current, bool initial) {
    if (!current.payload.isText ||
        !automatic ||
        !syncPolicy.canAutoReceive ||
        paused) {
      return;
    }
    if (initial && current.id == _lastSeenItemId) return;
    final guard = _revision;
    final connection = _connectionGeneration;
    bool valid() =>
        !_disposed &&
        _background &&
        automatic &&
        !paused &&
        current.id == item?.id &&
        !current.expired &&
        guard == _revision &&
        connection == _connectionGeneration;
    _application = _application.then((_) async {
      if (!valid()) return;
      try {
        final stamp = await clipboard.clipboardStamp();
        if (!valid()) return;
        if (stamp != null &&
            _backgroundStamp != null &&
            stamp != _backgroundStamp) {
          itemStatus = 'A newer copy on this device was kept. Tap Copy to use this item.';
          _receipt(current, 'needsAction');
          unawaited(
            clipboard
                .notifyReceived(current.senderName, needsAction: true)
                .catchError((Object _) {}),
          );
          _notify();
          return;
        }
        final written = await clipboard.writeInBackground(current.text);
        _backgroundStamp = written.stamp;
        _observedRevision = written.revision;
        _wroteInBackground = true;
        if (!valid()) return;
        itemStatus = 'Ready to paste';
        _receipt(current, 'applied');
        unawaited(
          clipboard
              .notifyReceived(current.senderName)
              .catchError((Object _) {}),
        );
      } catch (_) {
        if (!valid()) return;
        itemStatus =
            'Could not copy in the background. Open Hopboard and tap Copy.';
        _receipt(current, 'needsAction');
        unawaited(
          clipboard
              .notifyReceived(current.senderName, needsAction: true)
              .catchError((Object _) {}),
        );
      }
      _notify();
    });
  }

  void _checkVersion(Object? version) {
    if (version is String &&
        (compareVersions(version, applicationVersion) ?? 0) > 0 &&
        (newerVersion == null ||
            (compareVersions(version, newerVersion!) ?? 0) > 0)) {
      newerVersion = version;
      updateDismissed = false;
    }
  }

  void dismissUpdate() {
    updateDismissed = true;
    hostUpdateNotice = null;
    _notify();
  }

  Future<PreparedUpdate?> prepareUpdate() async {
    if (updateBusy || !canInstallUpdate) return null;
    updateBusy = true;
    updateProgress = null;
    _notify();
    try {
      final update = await updates.prepare(
        progress: (value) {
          updateProgress = value;
          _notify();
        },
      );
      if (update == null) {
        error = 'This device already has the latest published version.';
      }
      return update;
    } finally {
      updateBusy = false;
      updateProgress = null;
      _notify();
    }
  }

  Future<void> installUpdate(PreparedUpdate update) async {
    await _leave(rememberSession: true);
    await updates.install(update);
  }

  Future<void> setAutomaticImages(bool value) async {
    automaticImages = value && clipboard.supportsImages;
    await preferences.setBool('automaticImages', automaticImages);
    _cancelImageReceive();
    _cancelPublication(null);
    _revision++;
    await _baseline();
    _notify();
  }

  bool _autoAccepts(ClipItem current) =>
      automatic &&
      syncPolicy.canAutoReceive &&
      (current.payload.isText ||
          automaticImages && current.payload.image != null ||
          automaticFiles &&
              current.kind == 'files' &&
              current.payload.totalBytes <= fileLimit &&
              // Virtual files reach the clipboard at once and stream on
              // paste; otherwise the whole item downloads first.
              (clipboard.supportsVirtualFiles ||
                  autoDownloadLimit > 0 &&
                      current.payload.totalBytes <= autoDownloadLimit));

  Future<void> setPaused(bool value, {Duration? duration}) async {
    _pauseTimer?.cancel();
    pauseUntil = null;
    if (value && duration != null) {
      pauseUntil = DateTime.now().add(duration);
      _pauseTimer = Timer(duration, () => unawaited(setPaused(false)));
    }
    paused = value;
    _historyGeneration++;
    if (backgroundReceive) unawaited(_syncBackgroundService());
    if (item?.payload.isText == true &&
        (itemStatus == 'Ready to paste' || itemStatus == 'Sharing paused')) {
      itemStatus = paused
          ? 'Sharing paused'
          : 'Available in app. Waiting for the next shared copy.';
    }
    _revision++;
    _cancelImageReceive();
    _cancelPublication(null);
    _notify();
    if (!paused) await _baseline();
    if (item != null) _receipt(item!, paused ? 'paused' : 'needsAction');
    _notify();
  }

  Future<void> setHistoryEnabled(bool value) async {
    if (!canKeepHistory) {
      return;
    }
    historyEnabled = value;
    if (!value) {
      clearHistory();
    } else {
      _historyGeneration++;
    }
    _notify();
    if (!await preferences.setBool('clipboardHistory', value)) {
      if (historyEnabled == value && value) {
        historyEnabled = false;
        clearHistory();
        _notify();
      }
      throw SessionException('Could not save the clipboard history setting.');
    }
  }

  void clearHistory() {
    _historyGeneration++;
    _history.clear();
  }

  Future<void> copyHistoryEntry(HistoryEntry entry) {
    final generation = _historyGeneration;
    final revision = ++_revision;
    _cancelPublication(null);
    _cancelImageReceive();
    bool valid() =>
        !_disposed &&
        !_quitting &&
        historyEnabled &&
        _historyGeneration == generation &&
        _revision == revision &&
        _history.contains(entry);
    final result = _application.then((_) async {
      final before = await _retryClipboard(clipboard.read, valid);
      final copied = await _retryClipboard(
        () => clipboard.write(entry.text, expectedRevision: before.revision),
        valid,
      );
      if (!copied) {
        throw SessionException('The clipboard changed. Try Copy again.');
      }
      _localDirty = true;
      _protect(_ClipboardProtection.localCopy);
      if (item != null) {
        itemStatus = 'Copied from local history';
        _receipt(item!, 'needsAction');
      }
      _notify();
    });
    _application = result.catchError((Object _) {});
    return result;
  }

  /// Newest-wins is a desktop policy; phones keep their existing protection.
  bool get _newestWinsActive => newestWins && automatic && !mobile;

  /// Whether a live item from another device should overwrite local state.
  bool _replacesLocal(ClipItem current) =>
      _newestWinsActive &&
      _autoAccepts(current) &&
      !paused &&
      foreground &&
      !_baselineReading &&
      _protection != _ClipboardProtection.invitation;

  void _yieldToRemote() {
    _cancelClipboardCapture();
    _candidate = null;
    _coalesce?.cancel();
    if (_pending != null) _cancelPublication(null);
    _localDirty = false;
    conflictPayload = null;
    _protect(_ClipboardProtection.none);
  }

  Future<void> setNewestWins(bool value) async {
    newestWins = value;
    await preferences.setBool('newestWins', value);
    _notify();
  }

  String _manualCopyReason(ClipItem current) {
    if (paused) return 'Sharing paused';
    if (syncPolicy == SyncPolicy.manual) {
      return 'Manual sharing. Copy to use this item.';
    }
    if (_baselineReading || _protection == _ClipboardProtection.unknown) {
      return 'Clipboard could not be checked. Copy to try again.';
    }
    if (_protection == _ClipboardProtection.publication && _pending != null) {
      return 'Waiting for your local copy to finish sending.';
    }
    if (_protection == _ClipboardProtection.offlineCopy) {
      return 'Local copy made while sharing was inactive. Copy to replace it.';
    }
    if (_localDirty || _resumeGuard || _pending != null || _candidate != null) {
      return 'Your local copy is protected. Copy to replace it.';
    }
    if (!automatic) return 'Automatic sharing is off. Copy to use this item.';
    if (current.kind == 'files') {
      if (!clipboard.supportsFiles) {
        return 'File clipboard is unavailable on this device.';
      }
      if (!automaticFiles) {
        return 'Automatic file sharing is off. Download to use files.';
      }
      if (current.payload.totalBytes > fileLimit) {
        return 'Files exceed your item size limit.';
      }
      if (clipboard.supportsVirtualFiles) return 'Copy to use these files.';
      return 'Above your automatic download limit. Download to use files.';
    }
    if (current.payload.image != null && !automaticImages) {
      return 'Automatic image sharing is off. Copy to use this image.';
    }
    return 'Copy to use this item.';
  }

  void _cancelClipboardCapture() {
    _captureGeneration++;
    _clipboardReadAgain = false;
    _captureUnresolved = false;
    _candidate = null;
    _coalesce?.cancel();
  }

  // Only contention is retryable. Each operation owns one bounded retry loop;
  // validity is checked after every await, including a successful native call.
  Future<T> _retryClipboard<T>(
    Future<T> Function() operation,
    bool Function() valid,
  ) async {
    final clock = Stopwatch()..start();
    const delays = [30, 60, 90, 200, 400, 500];
    var attempt = 0;
    while (true) {
      if (!valid()) throw _ClipboardOperationCancelled();
      try {
        final result = await operation();
        if (!valid()) throw _ClipboardOperationCancelled();
        return result;
      } on PlatformException catch (failure) {
        if (failure.code != 'busy' || clock.elapsedMilliseconds >= 5000) {
          rethrow;
        }
        final delay = min(
          delays[min(attempt++, delays.length - 1)],
          5000 - clock.elapsedMilliseconds,
        );
        await Future<void>.delayed(Duration(milliseconds: max(0, delay)));
      }
    }
  }

  Future<void> _clipboardChanged() async {
    if (_disposed ||
        _quitting ||
        _externalSending ||
        (!automatic && !historyEnabled) ||
        paused ||
        !foreground) {
      return;
    }
    if (automatic) {
      _captureUnresolved = true;
    }
    final capture = ++_captureGeneration;
    if (_clipboardReading) {
      _clipboardReadAgain = true;
      return;
    }
    _clipboardReading = true;
    final connection = _connectionGeneration;
    final historyGeneration = _historyGeneration;
    bool valid() =>
        !_disposed &&
        capture == _captureGeneration &&
        connection == _connectionGeneration &&
        (automatic || historyEnabled) &&
        !paused &&
        foreground;
    try {
      final snapshot = await _retryClipboard(() async {
        if (!automatic) {
          return clipboard.read();
        }
        if (automaticImages || automaticFiles) {
          return clipboard.readContent(
            includeImages: automaticImages,
            includeRich: true,
          );
        }
        return clipboard.read(includeRich: true);
      }, valid);
      _captureUnresolved = false;
      if (historyEnabled &&
          historyGeneration == _historyGeneration &&
          snapshot.revision != _historyRevision) {
        _historyRevision = snapshot.revision;
        final text = snapshot.text;
        if (!snapshot.ownWrite &&
            !snapshot.sensitive &&
            !snapshot.hasFiles &&
            !snapshot.hasImage &&
            text != null) {
          _history.record(text);
        }
      }
      if (!automatic) {
        return;
      }
      if (error == _captureBusyMessage) error = null;
      if (snapshot.revision == _observedRevision) return;
      _observedRevision = snapshot.revision;
      _clipboardNeedsReconcile = false;
      // Android can report extra changes after our own write, without our
      // marker (an emulator or keyboard re-sets the clip). Text identical to
      // the item just received is that echo, not a new copy to publish.
      final received = item;
      if (mobile &&
          received != null &&
          received.senderId != identity.id &&
          received.payload.isText &&
          !snapshot.hasImage &&
          !snapshot.hasFiles &&
          snapshot.text == received.text) {
        return;
      }
      if (snapshot.ownWrite) return;
      _candidate = null;
      _coalesce?.cancel();
      _revision++;
      _cancelImageReceive();
      _localDirty = true;
      _protect(
        snapshot.sensitive
            ? _ClipboardProtection.privateCopy
            : !connected || _awaitingSnapshot
            ? _ClipboardProtection.offlineCopy
            : _ClipboardProtection.localCopy,
        revision: snapshot.revision,
      );
      if (item != null) {
        itemStatus = 'Local clipboard changed';
        _receipt(item!, 'needsAction');
      }
      if (snapshot.sensitive) {
        // Honour the source app's opt-out; Paste & Send can still share it.
        _candidate = null;
        _coalesce?.cancel();
        return;
      }
      if (!connected || _awaitingSnapshot) return;
      if (snapshot.hasFiles && (!automaticFiles || snapshot.cut)) return;
      final text = snapshot.text;
      if (!snapshot.hasFiles &&
          snapshot.png == null &&
          (text == null || text.isEmpty)) {
        return;
      }
      if (!snapshot.hasFiles && text?.isNotEmpty == true) validText(text);
      _candidate = snapshot;
    } on _ClipboardOperationCancelled {
      // A newer event or lifecycle change owns the next capture.
    } on PlatformException catch (failure) {
      if (valid() && automatic) {
        error = failure.code == 'busy'
            ? _captureBusyMessage
            : 'This clipboard content could not be read. Use a supported item.';
      }
    } on FormatException {
      if (valid() && automatic) {
        error =
            'This clipboard item cannot be shared. Check its format and size.';
      }
    } catch (_) {
      if (valid() && automatic) {
        error =
            'This clipboard content could not be read. Use a supported item.';
      }
    } finally {
      _clipboardReading = false;
      if (_clipboardReadAgain) {
        _clipboardReadAgain = false;
        unawaited(_clipboardChanged());
      } else if (!_captureUnresolved && _candidate != null) {
        _coalesce?.cancel();
        _coalesce = Timer(
          const Duration(milliseconds: 100),
          () => unawaited(_drainCandidate()),
        );
      }
      _notify();
    }
  }

  Future<void> _drainCandidate() async {
    if (_externalSending ||
        _captureUnresolved ||
        _clipboardReading ||
        _pending != null ||
        _candidate == null ||
        !sharing ||
        !automatic ||
        !syncPolicy.canAutoSend ||
        _awaitingSnapshot) {
      return;
    }
    final candidate = _candidate!;
    _candidate = null;
    try {
      await _sendSnapshot(
        candidate,
        automaticSend: true,
        nativeRevision: candidate.revision,
      );
    } catch (failure) {
      showError(failure);
    }
  }

  Future<void> pasteAndSend() async {
    if (!sharing) throw SessionException('Connect and resume sharing first.');
    final snapshot = clipboard.supportsImages
        ? await clipboard.readContent()
        : await clipboard.read();
    if (snapshot.cut) {
      throw SessionException('Use Copy instead of Cut to share files.');
    }
    await _sendSnapshot(snapshot, nativeRevision: snapshot.revision);
  }

  /// A deliberate Android send. Shared text never reads or writes the clipboard;
  /// the notification supplies a snapshot read once by a focused native window.
  Future<void> sendExternalText(
    ClipboardSnapshot snapshot,
    bool sharedText,
  ) async {
    if (_externalSending || sending) {
      throw SessionException('Waiting for the previous transfer.');
    }
    final text = validText(snapshot.text);
    if (paused) throw SessionException('Resume sharing in Hopboard first.');
    if (!sharedText &&
        (snapshot.sensitive || snapshot.ownWrite || text == _lastWrittenText)) {
      throw SessionException(
        'Private or received text was not sent. Select text and use Share to send deliberately.',
      );
    }
    _externalSending = true;
    _cancelClipboardCapture();
    try {
      error = null;
      if (!connected && !_connecting) {
        final saved = selectedHost ?? trust.hosts[_lastHostId];
        if (saved == null) {
          throw SessionException('Open Hopboard and pair with your PC first.');
        }
        if (selectedHost == null) {
          await joinSaved(saved);
        } else {
          await _connect();
        }
      }
      final waiting = Stopwatch()..start();
      while (_connecting || _awaitingSnapshot) {
        if (_disposed || waiting.elapsed > const Duration(seconds: 10)) break;
        if (!_connecting && !connected) break;
        await Future<void>.delayed(const Duration(milliseconds: 40));
      }
      if (!sharing || _awaitingSnapshot || _disposed) {
        throw SessionException(
          'PC unavailable. Open Hopboard to reconnect and try again.',
        );
      }
      final previousId = item?.id;
      if (!sharedText) _observedRevision = snapshot.revision;
      await sendText(
        text,
        nativeRevision: sharedText ? null : snapshot.revision,
      );
      final delivery = Stopwatch()..start();
      while (sending &&
          !_disposed &&
          delivery.elapsed < const Duration(seconds: 11)) {
        await Future<void>.delayed(const Duration(milliseconds: 40));
      }
      if (_disposed ||
          sending ||
          item?.id == previousId ||
          item?.senderId != identity.id ||
          item?.text != text ||
          error != null) {
        throw SessionException(
          error ??
              'Delivery is unconfirmed. Open Hopboard before trying again.',
        );
      }
      if (!sharedText) {
        // Use the stamp captured with the send, never a later copy's stamp.
        // The next PC copy can replace acknowledged text but spares newer text.
        _backgroundStamp = snapshot.changeStamp;
      }
    } catch (failure) {
      showError(failure);
      rethrow;
    } finally {
      _externalSending = false;
      // A Share activity may be the only focused window. Keep its connection
      // only for this explicit operation when background receive is disabled.
      if (mobile && !foreground && !backgroundReceive) {
        _reconnect?.cancel();
        _client?.stop();
        connected = false;
        _notify();
      }
    }
  }

  Future<void> sendText(
    String text, {
    bool automaticSend = false,
    int? nativeRevision,
  }) async {
    validText(text);
    await _sendSnapshot(
      ClipboardSnapshot(text, nativeRevision ?? 0),
      automaticSend: automaticSend,
      nativeRevision: nativeRevision,
    );
  }

  Future<void> _sendSnapshot(
    ClipboardSnapshot snapshot, {
    bool automaticSend = false,
    int? nativeRevision,
  }) async {
    if (!syncPolicy.canSend || (automaticSend && !syncPolicy.canAutoSend)) {
      throw SessionException(
        'This device’s sharing mode blocks this send.',
        'policy',
      );
    }
    final generation = _connectionGeneration;
    final files = snapshot.hasFiles
        ? await FileContent.create(
            snapshot.filePaths,
            inspect: clipboard.inspectFile,
            limit: fileLimit,
          )
        : null;
    final content = snapshot.png == null
        ? null
        : await ImageContent.create(
            snapshot.png!,
            text: snapshot.text,
            html: snapshot.html,
            rtf: snapshot.rtf,
          );
    final payload =
        files?.payload ??
        content?.payload ??
        ClipPayload.fromJson({
          'text': validText(snapshot.text),
          ...richFields(snapshot.html, snapshot.rtf),
        });
    if (generation != _connectionGeneration ||
        automaticSend && nativeRevision != _observedRevision) {
      return;
    }
    if (!sharing || _epoch == null || _awaitingSnapshot) {
      throw SessionException(
        'Wait for a connection and resume sharing before sending.',
      );
    }
    if (_pending != null) {
      throw SessionException('Waiting for the previous transfer.');
    }
    final publication = _Publication(
      {
        'type': 'publish',
        'requestId': randomSecret(16),
        'epoch': _epoch,
        'baseSeq': _sequence,
        'automatic': automaticSend,
        ...payload.toJson(),
      },
      automaticSend,
      nativeRevision,
      snapshot,
      files,
    );
    _pending = publication;
    if (nativeRevision != null &&
        nativeRevision == _observedRevision &&
        !_captureUnresolved) {
      _protect(_ClipboardProtection.publication, revision: nativeRevision);
    }
    _notify();
    _retry?.cancel();
    _retry = Timer.periodic(
      const Duration(seconds: 1),
      (_) => unawaited(_retryPublication()),
    );
    await _retryPublication();
  }

  Future<void> _retryPublication() async {
    final publication = _pending;
    if (publication == null) return;
    if (publication.age.elapsed > const Duration(seconds: 10)) {
      conflictPayload ??= publication.snapshot;
      _protect(_ClipboardProtection.conflict);
      _cancelPublication(
        'Delivery is unconfirmed. You can deliberately send again.',
      );
      _notify();
      return;
    }
    if (!sharing || _awaitingSnapshot) return;
    // A newer local copy may follow the in-flight request; never retransmit its predecessor.
    if (publication.automatic && _candidate != null) return;
    if (publication.message['epoch'] != _epoch) {
      _cancelPublication(
        'The host restarted. Send again to share current text.',
      );
      return;
    }
    try {
      if (host != null) {
        _message(host!.publish(publication.message));
      } else {
        await _client!.send(publication.message);
      }
    } on SessionException catch (failure) {
      if (failure.code == 'conflict' && _newestWinsActive) {
        _cancelPublication(null);
        _localDirty = false;
        _protect(_ClipboardProtection.none);
        if (host != null) _message(host!.engine.snapshot());
      } else if ({'conflict', 'rate', 'request'}.contains(failure.code)) {
        conflictPayload = publication.snapshot;
        _protect(_ClipboardProtection.conflict);
        _cancelPublication(failure.message);
        if (host != null) _message(host!.engine.snapshot());
      }
    } catch (_) {
      /* Bounded retry timer owns transient delivery failures. */
    }
    _notify();
  }

  void _cancelPublication(String? reason) {
    _cancelClipboardCapture();
    _pending = null;
    _candidate = null;
    _retry?.cancel();
    _coalesce?.cancel();
    if (reason != null) error = reason;
  }

  void _receipt(ClipItem current, String status, {int? progress}) {
    final message = <String, dynamic>{
      'type': 'receipt',
      'itemId': current.id,
      'status': status,
      'progress': ?progress,
    };
    if (host != null) {
      host!.receipt(identity.id, message);
    } else if (connected || _client != null) {
      unawaited(_client?.send(message).catchError((Object _) {}));
    }
  }

  Future<Stream<List<int>>> _imageSource(
    String id,
    int entry,
    int offset,
  ) async {
    final files = _outgoingFiles;
    if (sharing && id == _outgoingId && files != null) {
      return files.open(entry, offset, inspect: clipboard.inspectFile);
    }
    final bytes = _outgoingPng;
    if (!sharing ||
        id != _outgoingId ||
        bytes == null ||
        entry != 0 ||
        offset > bytes.length) {
      throw SessionException(
        'The copied image is no longer available.',
        'expired',
      );
    }
    return Stream.value(Uint8List.sublistView(bytes, offset));
  }

  Future<void> _uploadImage(String id, Uint8List png) async {
    final generation = _downloadGeneration;
    try {
      final local = host;
      if (local != null) {
        if (local.engine.item?.id != id) return;
        local.transfers.blobs.put(id, 0, Uint8List.fromList(png));
        local.refreshContent();
      } else {
        final current = item;
        if (current?.id != id) return;
        await _client!.transfers.upload(current!);
      }
    } catch (_) {
      if (generation == _downloadGeneration && item?.id == id) {
        error = 'The image could not be uploaded. Copy it again to retry.';
        _notify();
      }
    }
  }

  void _cancelImageReceive() {
    unawaited(clipboard.cancelImageWrite().catchError((Object _) {}));
    _downloadGeneration++;
    _download = null;
    _fileDownload = null;
    imageProgress = null;
    if (_imageReady?.isCompleted == false) _imageReady!.complete();
    _client?.transfers.cancel();
    host?.transfers.forget(identity.id);
  }

  Future<void> setFileLimits({int? itemBytes, int? automaticBytes}) async {
    fileLimit = (itemBytes ?? fileLimit).clamp(
      16 * 1024 * 1024,
      defaultItemBytes,
    );
    autoDownloadLimit = (automaticBytes ?? autoDownloadLimit).clamp(
      0,
      defaultItemBytes,
    );
    await preferences.setInt('fileLimit', fileLimit);
    await preferences.setInt('autoDownloadLimit', autoDownloadLimit);
    _revision++;
    _cancelImageReceive();
    _notify();
  }

  Future<void> sendAsZip() async {
    if (!sharing || packagingFiles || _clearingFiles) return;
    final paths = await clipboard.pickFiles(folder: true);
    if (paths.isEmpty || !sharing) return;
    final generation = _connectionGeneration;
    final revision = _revision;
    void check() {
      if (!sharing ||
          generation != _connectionGeneration ||
          revision != _revision) {
        throw SessionException('ZIP preparation cancelled.');
      }
    }

    packagingFiles = true;
    _notify();
    try {
      final cache = await clipboard.receiveCache();
      final preparation = packageFiles(
        paths,
        cache,
        inspect: clipboard.inspectFile,
        check: check,
        reserveSpace: (bytes) => _checkFileSpace(cache, bytes),
        limit: fileLimit,
      );
      _zipPreparation = preparation;
      final file = await preparation;
      _outgoingZips[file.parent] = DateTime.now().add(fileLifetime);
      await sendFiles([file.path]);
    } finally {
      _zipPreparation = null;
      packagingFiles = false;
      _notify();
    }
  }

  Future<void> pickFiles({bool folder = false}) async {
    if (!sharing) throw SessionException('Connect and resume sharing first.');
    final paths = await clipboard.pickFiles(folder: folder);
    if (paths.isNotEmpty) await sendFiles(paths);
  }

  Future<void> sendFiles(List<String> paths) => _sendSnapshot(
    ClipboardSnapshot(null, 0, hasFiles: true, filePaths: paths),
  );

  Future<void> showReceivedFolder() async {
    if (filesReady) {
      await clipboard.showReceivedFolder(_receivedFiles!.directory.path);
    }
  }

  Future<void> setAutomaticFiles(bool value) async {
    automaticFiles = value && clipboard.supportsFiles;
    await preferences.setBool('automaticFiles', automaticFiles);
    _revision++;
    _cancelImageReceive();
    await _baseline();
    _notify();
  }

  Future<void> _uploadFiles(String id, FileContent files) async {
    if (!files.payload.cached) return;
    try {
      final local = host;
      if (local != null) {
        for (final entry in files.payload.streams.keys) {
          final builder = BytesBuilder(copy: false);
          await for (final bytes in files.open(
            entry,
            0,
            inspect: clipboard.inspectFile,
          )) {
            if (_outgoingId != id || !sharing) return;
            builder.add(bytes);
          }
          if (_outgoingId != id || local.engine.item?.id != id) return;
          local.transfers.blobs.put(id, entry, builder.takeBytes());
        }
        local.refreshContent();
      } else {
        final current = item;
        if (current?.id == id) await _client!.transfers.upload(current!);
      }
    } catch (_) {
      if (_outgoingId == id) {
        error = 'Files could not be uploaded. Copy them again to retry.';
        _notify();
      }
    }
  }

  Future<ReceivedFiles> _ensureFiles(ClipItem current) {
    if (filesReady && current.id == _receivedFilesId) {
      return Future.value(_receivedFiles!);
    }
    if (_fileDownload != null) return _fileDownload!;
    final generation = _downloadGeneration;
    void check() {
      if (generation != _downloadGeneration ||
          _clearingFiles ||
          item?.id != current.id ||
          current.expired ||
          !sharing) {
        throw SessionException('File transfer cancelled.', 'expired');
      }
    }

    final future = (() async {
      try {
        check();
        if (!clipboard.supportsFiles) {
          throw SessionException(
            'File clipboard is unavailable on this device.',
          );
        }
        if (current.payload.totalBytes > fileLimit) {
          throw SessionException('Files exceed your item size limit.');
        }
        imageProgress = 0;
        _receipt(current, 'downloading', progress: 0);
        final receiptClock = Stopwatch()..start();
        itemStatus = 'Downloading files';
        _notify();
        await (_imageReady?.future ?? Future<void>.value()).timeout(
          const Duration(seconds: 30),
        );
        check();
        final cache = await clipboard.receiveCache();
        await _checkFileSpace(cache, current.payload.totalBytes);
        check();
        final result = await ReceivedFiles.receive(
          cache,
          current.payload.files!,
          (entry, write) async {
            check();
            if (host != null) {
              await host!.transfers.fetchLocal(
                current,
                entry,
                (chunk) => write(chunk),
              );
            } else {
              await _client!.transfers.fetch(
                current,
                entry,
                (chunk) => write(chunk),
              );
            }
          },
          check: check,
          entryProgress: (position, path, bytes, done) =>
              _reportVirtual(current, position, path, bytes, done),
          markDownloaded: (path) async {
            await File('$path:Zone.Identifier')
                .writeAsString('[ZoneTransfer]\r\nZoneId=3\r\n', flush: true);
          },
          progress: (value) {
            if (imageProgress != value) {
              imageProgress = value;
              itemStatus = _virtualId == current.id
                  ? 'Ready to paste · downloading $value%'
                  : 'Downloading files $value%';
              if (value == 100 || receiptClock.elapsedMilliseconds >= 500) {
                _receipt(current, 'downloading', progress: value);
                receiptClock.reset();
              }
              _notify();
            }
          },
        );
        try {
          check();
        } catch (_) {
          await result.delete();
          rethrow;
        }
        _receivedFiles = result;
        _receivedFilesId = current.id;
        _fileCaches[result] = DateTime.now().add(
          current.remaining + const Duration(hours: 1),
        );
        return result;
      } catch (failure) {
        if (clipboard.supportsVirtualFiles) {
          // Pastes waiting on these bytes fail instead of hanging.
          unawaited(
            clipboard
                .virtualFileProgress(current.id, failed: true)
                .catchError((Object _) {}),
          );
        }
        if (generation == _downloadGeneration && item?.id == current.id) {
          itemStatus = failure is SessionException
              ? failure.message
              : 'Download failed - retry Download';
          _receipt(current, 'needsAction');
          _notify();
        }
        rethrow;
      } finally {
        if (generation == _downloadGeneration) {
          imageProgress = null;
          _fileDownload = null;
          _notify();
        }
      }
    })();
    _fileDownload = future;
    return future;
  }

  void cancelFileDownload() {
    _revision++;
    _cancelImageReceive();
    itemStatus = 'Download cancelled';
    if (item != null) _receipt(item!, 'needsAction');
    _notify();
  }

  Future<void> _sweepFileCaches() async {
    if (_clearingFiles) return;
    final snapshot = await clipboard.read();
    for (final entry in _outgoingZips.entries.toList()) {
      final paths = [
        ...?_outgoingFiles?.paths.values,
        ...?_pending?.files?.paths.values,
      ];
      if (DateTime.now().isAfter(entry.value) ||
          !packagingFiles &&
              !paths.any((p) => File(p).parent.path == entry.key.path)) {
        if (await entry.key.exists()) await entry.key.delete(recursive: true);
        _outgoingZips.remove(entry.key);
      }
    }
    for (final entry in _fileCaches.entries.toList()) {
      if (DateTime.now().isAfter(entry.value) ||
          (entry.key != _receivedFiles || _receivedFilesId != item?.id) &&
              _cacheRevisions[entry.key] != snapshot.revision) {
        await entry.key.delete();
        _fileCaches.remove(entry.key);
        _cacheRevisions.remove(entry.key);
        if (entry.key == _receivedFiles) {
          _receivedFiles = null;
          _receivedFilesId = null;
        }
      }
    }
  }

  Future<void> _checkFileSpace(Directory cache, int bytes) async {
    await _sweepFileCaches();
    await checkFileCacheSpace(
      cache,
      incomingBytes: bytes,
      cacheLimit: 2 * fileLimit,
      availableBytes: await clipboard.availableFileSpace(cache.path),
    );
  }

  Future<void> clearReceivedFiles() async {
    if (!clipboard.supportsFiles || _clearingFiles) return;
    _clearingFiles = true;
    try {
      _revision++;
      final pendingDownload = _fileDownload;
      _cancelImageReceive();
      try {
        await pendingDownload;
      } catch (_) {}
      try {
        await _zipPreparation;
      } catch (_) {}
      final cache = await clipboard.receiveCache();
      if (await cache.exists()) {
        await for (final entry in cache.list(followLinks: false)) {
          if (await FileSystemEntity.type(entry.path, followLinks: false) ==
              FileSystemEntityType.directory) {
            await Directory(entry.path).delete(recursive: true);
          } else {
            await entry.delete();
          }
        }
      }
      _fileCaches.clear();
      _cacheRevisions.clear();
      _outgoingZips.clear();
      _receivedFiles = null;
      _receivedFilesId = null;
      _notify();
    } finally {
      _clearingFiles = false;
    }
  }

  Future<Uint8List> _ensureImage(ClipItem current) {
    final existing = receivedImage;
    if (existing != null && current.id == item?.id) {
      return Future.value(existing);
    }
    if (!clipboard.supportsImages || current.payload.image == null) {
      return Future.error(
        SessionException(
          'This device cannot receive this content. Update Hopboard.',
        ),
      );
    }
    if (_download != null) return _download!;
    final generation = _downloadGeneration;
    final ready = _imageReady?.future ?? Future<void>.value();
    final future = (() async {
      void check() {
        if (generation != _downloadGeneration ||
            current.id != item?.id ||
            current.expired ||
            !sharing) {
          throw SessionException('Image transfer cancelled.', 'expired');
        }
      }

      try {
        itemStatus = 'Receiving image…';
        imageProgress = 0;
        _notify();
        await ready.timeout(const Duration(seconds: 30));
        check();
        final bytes = Uint8List(current.payload.image!.size);
        var offset = 0;
        Future<void> write(Uint8List chunk) async {
          check();
          bytes.setRange(offset, offset + chunk.length, chunk);
          offset += chunk.length;
          final progress = (offset * 100 / bytes.length).floor();
          if (progress != imageProgress) {
            imageProgress = progress;
            _notify();
          }
        }

        if (host != null) {
          await host!.transfers.fetchLocal(current, 0, write);
        } else {
          await _client!.transfers.fetch(current, 0, write);
        }
        await ImageContent.verify(current.payload, bytes);
        check();
        _receivedId = current.id;
        _receivedPng = bytes;
        return bytes;
      } finally {
        if (generation == _downloadGeneration) {
          imageProgress = null;
          _download = null;
          _notify();
        }
      }
    })();
    _download = future;
    return future;
  }

  /// Puts received files on the clipboard immediately as virtual files.
  /// Small items then download in the background and are upgraded to real
  /// files; larger ones download when an app starts pasting them.
  Future<void> _applyVirtual(
    ClipItem current,
    int expectedRevision,
    bool Function() valid,
  ) async {
    final bool success;
    try {
      success = await _retryClipboard(
        () => clipboard.writeVirtualFiles(
          current.id,
          current.payload.files!,
          expectedRevision: expectedRevision,
        ),
        valid,
      );
    } on PlatformException catch (failure) {
      if (failure.code == 'long' && valid()) {
        // Paths too long for virtual files: download first, then paste.
        try {
          final files = await _ensureFiles(current);
          if (!valid()) return;
          if (await clipboard.writeFiles(
            files.roots,
            expectedRevision: _observedRevision,
          )) {
            final snapshot = await _readApplied(current);
            _observedRevision = snapshot.revision;
            itemStatus = 'Ready to paste';
            _receipt(current, 'applied');
            _notify();
          }
        } catch (_) {}
        return;
      }
      rethrow;
    }
    if (!valid()) return;
    if (!success) {
      _protect(_ClipboardProtection.localCopy);
      unawaited(_clipboardChanged());
      itemStatus = 'Your local copy is protected. Copy to replace it.';
      _receipt(current, 'needsAction');
      _notify();
      return;
    }
    _clipboardNeedsReconcile = true;
    final snapshot = await _retryClipboard(clipboard.read, valid);
    if (!snapshot.ownWrite) {
      unawaited(_clipboardChanged());
      itemStatus = 'Local clipboard changed';
      _receipt(current, 'needsAction');
      _notify();
      return;
    }
    _observedRevision = snapshot.revision;
    _clipboardNeedsReconcile = false;
    _virtualId = current.id;
    _virtualReported.clear();
    _virtualReportedAt.clear();
    itemStatus = 'Ready to paste';
    _receipt(current, 'applied');
    _notify();
    unawaited(
      clipboard
          .notify(
            'Clipboard replaced',
            'Files from ${current.senderName} are ready to paste.',
          )
          .catchError((Object _) {}),
    );
    if (autoDownloadLimit > 0 &&
        current.payload.totalBytes <= autoDownloadLimit) {
      unawaited(_streamFiles(current));
    }
  }

  /// Downloads the current virtual item, feeding pastes as bytes arrive, then
  /// replaces the virtual files with the real ones for apps that need paths.
  Future<void> _streamFiles(ClipItem current) async {
    try {
      final files = await _ensureFiles(current);
      bool valid() =>
          !_disposed && _virtualId == current.id && item?.id == current.id;
      if (!valid()) return;
      final upgraded = await _retryClipboard(
        () => clipboard.writeFiles(
          files.roots,
          expectedRevision: _observedRevision,
          replaceVirtual: current.id,
        ),
        valid,
      );
      if (!upgraded || !valid()) return;
      _virtualId = null;
      final snapshot = await _retryClipboard(
        () => clipboard.readContent(includeImages: false),
        () => !_disposed && item?.id == current.id,
      );
      if (_matches(snapshot, current)) {
        _observedRevision = snapshot.revision;
        _cacheRevisions[files] = snapshot.revision;
      }
      if (item?.id == current.id) {
        itemStatus = 'Ready to paste';
        _receipt(current, 'applied');
        _notify();
      }
    } catch (_) {
      // _ensureFiles reports the failure to readers and in the status line.
    }
  }

  void _reportVirtual(
    ClipItem current,
    int position,
    String path,
    int bytes,
    bool done,
  ) {
    if (!clipboard.supportsVirtualFiles || _virtualId != current.id) return;
    final last = _virtualReported[position];
    final at = _virtualReportedAt[position];
    // Throttle to about one call per MiB, but report at least every second so
    // a slow transfer is never mistaken for a stall; always report starts and
    // ends.
    if (!done &&
        last != null &&
        bytes != 0 &&
        bytes - last < 1024 * 1024 &&
        at != null &&
        DateTime.now().difference(at) < const Duration(seconds: 1)) {
      return;
    }
    _virtualReported[position] = bytes;
    _virtualReportedAt[position] = DateTime.now();
    unawaited(
      clipboard
          .virtualFileProgress(
            current.id,
            entry: position,
            path: path,
            available: bytes,
            done: done,
          )
          .catchError((Object _) {}),
    );
  }

  /// A newer session item replaced the one whose virtual files may still be
  /// on the clipboard. Unless they finished downloading, make pastes fail
  /// fast instead of waiting for bytes that will no longer arrive.
  void _abandonVirtual() {
    final id = _virtualId;
    if (id == null) return;
    _virtualId = null;
    if (filesReady && _receivedFilesId == id) return;
    unawaited(
      clipboard.virtualFileProgress(id, failed: true).catchError((Object _) {}),
    );
  }

  Future<bool> _writeItem(
    ClipItem current,
    int? expectedRevision,
    bool Function() valid,
  ) async {
    if (current.payload.image != null) {
      final bytes = await _ensureImage(current);
      if (!valid()) throw _ClipboardOperationCancelled();
      return clipboard.writeImage(
        bytes,
        text: current.payload.text,
        html: current.payload.html,
        rtf: current.payload.rtf,
        expectedRevision: expectedRevision,
      );
    }
    if (current.kind == 'files') {
      final files = await _ensureFiles(current);
      if (!valid()) throw _ClipboardOperationCancelled();
      return clipboard.writeFiles(
        files.roots,
        expectedRevision: expectedRevision,
      );
    }
    if (!valid()) throw _ClipboardOperationCancelled();
    return clipboard.write(
      current.text,
      expectedRevision: expectedRevision,
      html: current.payload.html,
      rtf: current.payload.rtf,
    );
  }

  Future<ClipboardSnapshot> _readApplied(ClipItem current) async {
    final snapshot = current.kind == 'files'
        ? await clipboard.readContent(includeImages: false)
        : current.payload.image == null
        ? await clipboard.read()
        : await clipboard.readContent();
    if (current.kind == 'files' &&
        _matches(snapshot, current) &&
        _receivedFiles != null) {
      _cacheRevisions[_receivedFiles!] = snapshot.revision;
    }
    return snapshot;
  }

  // A phone can report its own write as an unmarked change (see
  // _clipboardChanged); identical text then still confirms the write.
  bool _isReceivedTextEcho(ClipboardSnapshot snapshot, ClipItem current) =>
      mobile &&
      current.payload.isText &&
      current.payload.image == null &&
      current.kind != 'files' &&
      !snapshot.hasImage &&
      !snapshot.hasFiles &&
      snapshot.text == current.text;

  bool _matches(ClipboardSnapshot snapshot, ClipItem current) =>
      (snapshot.ownWrite || _isReceivedTextEcho(snapshot, current)) &&
      (current.kind != 'files' ||
          listEquals(snapshot.filePaths, _receivedFiles?.roots)) &&
      (current.payload.text == null || snapshot.text == current.text) &&
      (current.payload.image == null ||
          listEquals(snapshot.png, receivedImage));

  Future<bool> _fallbackMixed(
    ClipItem current,
    int guard,
    int? expected,
  ) async {
    if (current.kind != 'mixed' ||
        guard != _revision ||
        !sharing ||
        current.id != item?.id ||
        current.expired) {
      return false;
    }
    try {
      final before = await clipboard.read();
      if (guard != _revision ||
          current.id != item?.id ||
          before.revision != expected &&
              !(before.ownWrite && before.text == current.text)) {
        return false;
      }
      if (!(before.ownWrite && before.text == current.text) &&
          !await clipboard.write(
            current.text,
            expectedRevision: before.revision,
          )) {
        return false;
      }
      final after = await clipboard.read();
      if (!after.ownWrite || after.text != current.text) return false;
      _observedRevision = after.revision;
      return true;
    } catch (_) {
      return false;
    }
  }

  void _queueApply(ClipItem current, {bool replace = false}) {
    final guard = _revision;
    final connection = _connectionGeneration;
    bool valid() =>
        !_disposed &&
        sharing &&
        _autoAccepts(current) &&
        current.id == item?.id &&
        !current.expired &&
        guard == _revision &&
        connection == _connectionGeneration &&
        (replace || !_localDirty && !_resumeGuard);
    _application = _application
        .then((_) async {
          if (!valid()) return;
          if (replace) {
            // Newest copy wins: adopt whatever is on the clipboard now as the
            // expected revision, so the compare-and-set write only loses to a
            // local copy made after this item arrived.
            final snapshot = await _retryClipboard(clipboard.read, valid);
            if (!valid()) return;
            _observedRevision = snapshot.revision;
            _clipboardNeedsReconcile = false;
          }
          // A previous write may have succeeded while confirmation stayed busy.
          // Only a known Hopboard write may advance the expected revision here.
          if (_clipboardNeedsReconcile) {
            final snapshot = await _retryClipboard(clipboard.read, valid);
            final echoOfLastWrite =
                mobile &&
                !snapshot.hasImage &&
                !snapshot.hasFiles &&
                snapshot.text != null &&
                snapshot.text == _lastWrittenText;
            if (!snapshot.ownWrite && !echoOfLastWrite) {
              unawaited(_clipboardChanged());
              itemStatus = 'Your local copy is protected. Copy to replace it.';
              _receipt(current, 'needsAction');
              _notify();
              return;
            }
            _observedRevision = snapshot.revision;
            _clipboardNeedsReconcile = false;
          }
          final expectedRevision = _observedRevision;
          if (expectedRevision == null) return;
          if (current.kind == 'files' &&
              clipboard.supportsVirtualFiles &&
              !(filesReady && _receivedFilesId == current.id)) {
            await _applyVirtual(current, expectedRevision, valid);
            return;
          }
          if (current.kind == 'files') {
            try {
              await _ensureFiles(current);
            } catch (_) {
              return;
            }
          }
          if (current.payload.image != null) {
            try {
              await _ensureImage(current);
            } catch (_) {
              if (valid()) {
                final fallback = await _fallbackMixed(
                  current,
                  guard,
                  expectedRevision,
                );
                if (!valid()) return;
                if (fallback) {
                  itemStatus = 'Text ready · image needs attention';
                } else {
                  itemStatus = 'Image needs attention · tap Copy image';
                }
                _receipt(current, 'needsAction');
                _notify();
              }
              return;
            }
          }
          var wrote = false;
          try {
            final success = await _retryClipboard(
              () => _writeItem(current, expectedRevision, valid),
              valid,
            );
            if (!success) {
              _protect(_ClipboardProtection.localCopy);
              unawaited(_clipboardChanged());
              itemStatus = 'Your local copy is protected. Copy to replace it.';
              _receipt(current, 'needsAction');
              _notify();
              return;
            }
            wrote = true;
            _lastWrittenText = current.payload.isText ? current.text : null;
            _clipboardNeedsReconcile = true;
            final snapshot = await _retryClipboard(
              () => _readApplied(current),
              valid,
            );
            if (!_matches(snapshot, current)) {
              unawaited(_clipboardChanged());
              itemStatus = 'Local clipboard changed';
              _receipt(current, 'needsAction');
              _notify();
              return;
            }
            _observedRevision = snapshot.revision;
            _clipboardNeedsReconcile = false;
            itemStatus = 'Ready to paste';
            _receipt(current, 'applied');
            _notify();
            // Say who replaced the clipboard, so an unexpected paste is
            // noticed before it goes anywhere. Never include the text.
            unawaited(
              clipboard
                  .notify(
                    'Clipboard replaced',
                    '${current.kind == 'files'
                        ? 'Files'
                        : current.payload.isText
                        ? 'Text'
                        : 'Image'} from ${current.senderName} is ready to paste.',
                  )
                  .catchError((Object _) {}),
            );
            return;
          } on _ClipboardOperationCancelled {
            return;
          } catch (_) {
            if (!valid()) return;
            if (wrote) {
              itemStatus = 'Clipboard confirmation failed. Copy to try again.';
              _receipt(current, 'needsAction');
              _notify();
              return;
            }
          }
          final fallback = await _fallbackMixed(
            current,
            guard,
            expectedRevision,
          );
          if (!valid()) return;
          itemStatus = fallback
              ? 'Text ready · image needs attention'
              : 'Clipboard write failed. Copy to try again.';
          _receipt(current, 'needsAction');
          _notify();
        })
        .catchError((Object failure) {
          if (failure is _ClipboardOperationCancelled || !valid()) return;
          itemStatus = 'Clipboard confirmation failed. Copy to try again.';
          _receipt(current, 'needsAction');
          _notify();
        });
  }

  Future<void> copyReceived() {
    final current = item;
    if (current == null || current.expired) {
      return Future.error(SessionException('There is no current shared item.'));
    }
    _revision++;
    unawaited(clipboard.cancelImageWrite().catchError((Object _) {}));
    final result = _application.then((_) => _copyReceived(current));
    _application = result.catchError((Object _) {});
    return result;
  }

  Future<void> _copyReceived(ClipItem current) async {
    if (current.id != item?.id || current.expired) {
      throw SessionException('The shared item changed. Try Copy again.');
    }
    if (paused || !foreground) {
      throw SessionException('Resume sharing before copying.');
    }
    if (!syncPolicy.canReceive) {
      throw SessionException('This device is set to send only.', 'policy');
    }
    _revision++;
    _cancelPublication(null);
    final guard = _revision;
    final connection = _connectionGeneration;
    bool valid() =>
        !_disposed &&
        sharing &&
        guard == _revision &&
        connection == _connectionGeneration &&
        current.id == item?.id &&
        !current.expired;
    final expected = canAutomatic
        ? (await _retryClipboard(clipboard.read, valid)).revision
        : null;
    if (current.kind == 'files') await _ensureFiles(current);
    if (current.payload.image != null) {
      try {
        await _ensureImage(current);
      } catch (_) {
        if (await _fallbackMixed(current, guard, expected) && valid()) {
          itemStatus = 'Text ready · image needs attention';
          _receipt(current, 'needsAction');
          _notify();
        }
        rethrow;
      }
    }
    final success = await _retryClipboard(
      () => _writeItem(current, expected, valid),
      valid,
    );
    if (!success) {
      if (await _fallbackMixed(current, guard, expected) && valid()) {
        itemStatus = 'Text ready · image needs attention';
        _receipt(current, 'needsAction');
        _notify();
      }
      throw SessionException('Could not update the clipboard. Try Copy again.');
    }
    _clipboardNeedsReconcile = true;
    if (canAutomatic) {
      final ClipboardSnapshot snapshot;
      try {
        snapshot = await _retryClipboard(() => _readApplied(current), valid);
      } on PlatformException {
        if (valid()) {
          itemStatus = 'Clipboard confirmation failed. Copy to try again.';
          _receipt(current, 'needsAction');
          _notify();
        }
        throw SessionException(
          'Clipboard confirmation failed. Copy to try again.',
        );
      }
      if (!_matches(snapshot, current)) {
        throw SessionException(
          'Your newer local copy was preserved. Try Copy again.',
        );
      }
      _observedRevision = snapshot.revision;
    }
    _clipboardNeedsReconcile = false;
    _localDirty = false;
    _protect(_ClipboardProtection.none);
    conflictText = null;
    itemStatus = 'Ready to paste';
    _receipt(current, 'applied');
    _notify();
  }

  Future<void> copyInvitation(String text) async {
    // Pairing material stays local and must survive incoming auto-sync writes.
    _revision++;
    _cancelImageReceive();
    _cancelPublication(null);
    _protect(_ClipboardProtection.invitation);
    _localDirty = true;
    if (!await clipboard.write(text)) {
      throw SessionException('Could not copy the invitation. Try again.');
    }
    if (canAutomatic) {
      _observedRevision = (await clipboard.read()).revision;
    }
    if (item != null) {
      itemStatus = 'Invitation copied locally';
      _receipt(item!, 'needsAction');
    }
    _notify();
  }

  Future<void> sendMine() async {
    final content = conflictPayload;
    if (content == null) return;
    _cancelPublication(null);
    conflictText = null;
    await _sendSnapshot(content, nativeRevision: content.revision);
  }

  Future<void> setKeepAwake(bool value) async {
    await clipboard.keepAwake(value && hosting);
    keepScreenAwake = value && hosting;
    _notify();
  }

  Future<void> setForeground(bool value) async {
    if (!mobile || foreground == value) return;
    foreground = value;
    _revision++;
    final cleanClipboard =
        _protection == _ClipboardProtection.none &&
        !_localDirty &&
        _pending == null &&
        _candidate == null &&
        !_baselineReading &&
        _observedRevision != null;
    if (!value && backgroundReceive && !hosting && selectedHost != null) {
      // Keep the session. The clipboard cannot be read from here on, so a
      // write later is judged by its change stamp, never by its contents.
      _keptSessionInBackground = true;
      _cancelPublication(null);
      _cancelClipboardCapture();
      _baselineGeneration++;
      _baselineReading = false;
      _protect(
        cleanClipboard
            ? _ClipboardProtection.away
            : _ClipboardProtection.localCopy,
      );
      pendingPair?.decide(false);
      invitation = null;
      _backgroundStamp = await clipboard.clipboardStamp();
      await clipboard.keepAwake(false);
      keepScreenAwake = false;
      if (!connected && !_connecting) _scheduleReconnect();
    } else if (!value) {
      _keptSessionInBackground = false;
      item = null;
      _expire?.cancel();
      _cancelPublication(null);
      _reconnect?.cancel();
      _protect(
        cleanClipboard
            ? _ClipboardProtection.away
            : _ClipboardProtection.localCopy,
      );
      pendingPair?.decide(false);
      invitation = null;
      _client?.stop();
      connected = false;
      if (hosting) {
        await leave();
        status = 'Phone hosting stopped while app was backgrounded';
      }
      await clipboard.keepAwake(false);
      keepScreenAwake = false;
      try {
        await discovery.stop();
      } catch (_) {}
    } else {
      try {
        await discovery.start();
      } catch (_) {}
      _returnedFromAway = _protection == _ClipboardProtection.away;
      if (_keptSessionInBackground && connected && _client != null) {
        // Still connected: only the clipboard needs checking again.
        _keptSessionInBackground = false;
        await _baseline();
      } else {
        _keptSessionInBackground = false;
        _connecting = false;
        await _connect();
      }
    }
    _notify();
  }

  void networkChanged() {
    if (_disposed || _quitting) {
      return;
    }
    _networkTimer?.cancel();
    _networkTimer = Timer(
      const Duration(milliseconds: 500),
      () => unawaited(_networkChanged()),
    );
  }

  Future<void> _networkChanged() async {
    if (!active || _rebindBusy || _disposed || _quitting) {
      return;
    }
    _rebindBusy = true;
    try {
      final before = {for (final i in interfaces) i.address};
      interfaces = await LanInterface.list(allowVpn: allowVpn);
      final unchanged =
          before.length == interfaces.length &&
          interfaces.every((i) => before.contains(i.address));
      if (hosting) {
        final old = host!;
        // Stay on the adapter the user chose. Falling back to whichever is
        // first can strand the host on a virtual or link-local adapter.
        final interface = _findHostAdapter(_interfaceName, old.address);
        if (interface == null) {
          connected = false;
          status = 'Waiting for $_interfaceName · restart hosting to switch';
        } else if (!connected || interface.address != old.address) {
          connected = false;
          await old.rebind(interface.address);
          if (host != old || _disposed || _quitting) {
            return;
          }
          invitation = null;
          _interfaceName = interface.name;
          connected = true;
          status = 'Hosting on ${interface.address}';
          try {
            await discovery.stopAdvertising();
            await _advertiseHost(old, interface.address);
          } catch (_) {}
          await _rememberHostedSession();
        }
      } else if (selectedHost != null && !(connected && unchanged)) {
        // VPN, Hyper-V, and Bluetooth adapters raise events too; a working
        // session on unchanged addresses is left alone. Heartbeats still
        // catch a connection that died silently.
        _client?.stop();
        _connectionGeneration++;
        _connecting = false;
        await _connect();
      } else if (selectedHost == null) {
        await _restoreHost();
      }
    } catch (_) {
      status = 'Waiting for a local network';
      if (hosting) {
        // A failed rebind leaves the host closed; retry without a new event.
        connected = false;
        _networkTimer?.cancel();
        _networkTimer = Timer(
          const Duration(seconds: 5),
          () => unawaited(_networkChanged()),
        );
      } else if (resumeHosting && preferences.containsKey('hostSession')) {
        _scheduleHostRestore();
      }
    } finally {
      _rebindBusy = false;
      _notify();
    }
  }

  Future<void> forgetHost(SavedHost saved) async {
    if (selectedHost?.id == saved.id) await leave();
    trust.hosts.remove(saved.id);
    await trust.save();
    _notify();
  }

  Future<void> leave() => _leave();

  Future<void> _leave({bool rememberSession = false}) async {
    _connectionGeneration++;
    _restoreHostTimer?.cancel();
    _cancelImageReceive();
    _receivedPng = null;
    _receivedId = null;
    _outgoingPng = null;
    _outgoingFiles = null;
    _outgoingId = null;
    _connecting = false;
    _reconnect?.cancel();
    _cancelPublication(null);
    _expire?.cancel();
    await _sessionSub?.cancel();
    _sessionSub = null;
    await _pairSub?.cancel();
    _pairSub = null;
    _client?.stop();
    _client = null;
    selectedHost = null;
    syncPolicy = SyncPolicy.bidirectional;
    final localHost = host;
    host = null;
    await localHost?.stop();
    try {
      await discovery.stopAdvertising();
    } catch (_) {}
    await clipboard.keepAwake(false);
    keepScreenAwake = false;
    connected = false;
    _keptSessionInBackground = false;
    if (_serviceRunning) {
      _serviceRunning = false;
      await clipboard.setBackgroundService(false).catchError((Object _) {});
    }
    invitation = null;
    pendingPair?.decide(false);
    pendingPair = null;
    members = [];
    item = null;
    itemStatus = 'No text shared yet';
    conflictText = null;
    _epoch = null;
    _displayEpoch = null;
    _displaySequence = -1;
    _sequence = 0;
    _attempt = 0;
    _awaitingSnapshot = true;
    status = 'Ready to connect';
    if (!rememberSession) {
      await preferences.remove('hostSession');
      await preferences.remove('lastHost');
    }
    _notify();
  }

  Future<void> quit() async {
    if (_quitting) {
      return;
    }
    _quitting = true;
    clearHistory();
    _pauseTimer?.cancel();
    await _leave(rememberSession: true);
    try {
      await discovery.stop();
    } catch (_) {}
    await clearReceivedFiles();
    await clipboard.quit();
  }

  @override
  void dispose() {
    _cancelClipboardCapture();
    _cancelImageReceive();
    _cacheSweep?.cancel();
    _restoreHostTimer?.cancel();
    _pauseTimer?.cancel();
    _disposed = true;
    clearHistory();
    _reconnect?.cancel();
    _coalesce?.cancel();
    _retry?.cancel();
    _baselineRetry?.cancel();
    _expire?.cancel();
    _networkTimer?.cancel();
    unawaited(_clipboardSub?.cancel());
    unawaited(_fileDropSub?.cancel());
    unawaited(_actionSub?.cancel());
    unawaited(_virtualSub?.cancel());
    unawaited(_sessionSub?.cancel());
    unawaited(_pairSub?.cancel());
    _client?.stop();
    if (host != null) unawaited(host!.stop());
    super.dispose();
  }
}
