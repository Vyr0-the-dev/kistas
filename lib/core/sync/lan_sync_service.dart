import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../repositories/app_repository.dart';
import '../services/media_store_service.dart';
import 'sync_metadata_store.dart';

class PairingSession {
  const PairingSession({
    required this.pin,
    required this.expiresAt,
  });

  final String pin;
  final DateTime expiresAt;

  bool get isExpired => DateTime.now().isAfter(expiresAt);

  Duration get remaining {
    final diff = expiresAt.difference(DateTime.now());
    return diff.isNegative ? Duration.zero : diff;
  }
}

class PairingPayload {
  const PairingPayload({
    required this.ips,
    required this.port,
    required this.pin,
    this.deviceName = '',
  });

  final List<String> ips;
  final int port;
  final String pin;
  final String deviceName;
}

class DiscoveredPeer {
  const DiscoveredPeer({
    required this.deviceId,
    required this.deviceName,
    required this.host,
    required this.port,
  });

  final String deviceId;
  final String deviceName;
  final String host;
  final int port;
}

class LanSyncOutcome {
  const LanSyncOutcome({
    required this.peerName,
    required this.host,
    required this.port,
    required this.pushedRecords,
    required this.pulledRecords,
    required this.uploadedMedia,
    required this.downloadedMedia,
    required this.completedAt,
  });

  final String peerName;
  final String host;
  final int port;
  final int pushedRecords;
  final int pulledRecords;
  final int uploadedMedia;
  final int downloadedMedia;
  final DateTime completedAt;
}

class LanSyncStatus {
  const LanSyncStatus({
    this.isServerRunning = false,
    this.boundPort = LanSyncService.defaultHttpPort,
    this.localIps = const [],
    this.isSyncing = false,
    this.lastError,
    this.lastOutcome,
    this.activePairing,
  });

  final bool isServerRunning;
  final int boundPort;
  final List<String> localIps;
  final bool isSyncing;
  final String? lastError;
  final LanSyncOutcome? lastOutcome;
  final PairingSession? activePairing;

  LanSyncStatus copyWith({
    bool? isServerRunning,
    int? boundPort,
    List<String>? localIps,
    bool? isSyncing,
    String? lastError,
    bool clearError = false,
    LanSyncOutcome? lastOutcome,
    PairingSession? activePairing,
    bool clearPairing = false,
  }) {
    return LanSyncStatus(
      isServerRunning: isServerRunning ?? this.isServerRunning,
      boundPort: boundPort ?? this.boundPort,
      localIps: localIps ?? this.localIps,
      isSyncing: isSyncing ?? this.isSyncing,
      lastError: clearError ? null : (lastError ?? this.lastError),
      lastOutcome: lastOutcome ?? this.lastOutcome,
      activePairing:
          clearPairing ? null : (activePairing ?? this.activePairing),
    );
  }
}

class _PendingPairingChallenge {
  _PendingPairingChallenge({
    required this.challengeId,
    required this.clientDeviceId,
    required this.clientDeviceName,
    required this.clientPort,
    required this.createdAt,
  });

  final String challengeId;
  final String clientDeviceId;
  final String clientDeviceName;
  final int clientPort;
  final DateTime createdAt;
  int failedAttempts = 0;
}

class LanSyncException implements Exception {
  const LanSyncException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() =>
      statusCode == null ? message : 'HTTP $statusCode: $message';
}

class LanSyncService {
  LanSyncService({
    required this.repository,
    this.discoveryPort = defaultDiscoveryPort,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  static const int defaultHttpPort = 45872;
  static const int defaultDiscoveryPort = 45871;
  static const int authWindowSeconds = 300;
  static const int pinTtlSeconds = 300;
  static const int maxPinAttempts = 5;
  static const String discoverRequestMagic = 'KISTAS_DISCOVER_V1';
  static const String discoverReplyMagic = 'KISTAS_DISCOVER_REPLY_V1';

  static const String headerTimestamp = 'x-kistas-timestamp';
  static const String headerAuth = 'x-kistas-auth';

  final AppRepository repository;
  final int discoveryPort;
  final DateTime Function() _clock;

  final ValueNotifier<LanSyncStatus> status = ValueNotifier<LanSyncStatus>(
    const LanSyncStatus(),
  );

  HttpServer? _server;
  RawDatagramSocket? _discoverySocket;
  PairingSession? _activePairing;
  final Map<String, _PendingPairingChallenge> _challenges = {};
  Timer? _pairingExpiryTimer;

  SyncMetadataStore get syncMeta => repository.syncMeta;
  MediaStoreService get mediaStore => repository.mediaStore;

  bool get isServerRunning => _server != null;
  int get boundPort => _server?.port ?? syncMeta.serverPort;

  static String computeSignature({
    required String secret,
    required String method,
    required String path,
    required String timestamp,
    required List<int> bodyBytes,
  }) {
    final bodyHash = sha256.convert(bodyBytes).toString();
    final canonical = '${method.toUpperCase()}\n$path\n$timestamp\n$bodyHash';
    final hmac = Hmac(sha256, utf8.encode(secret));
    return hmac.convert(utf8.encode(canonical)).toString();
  }

  static bool constantTimeEquals(String a, String b) {
    final aBytes = utf8.encode(a);
    final bBytes = utf8.encode(b);
    if (aBytes.length != bBytes.length) return false;
    var diff = 0;
    for (var i = 0; i < aBytes.length; i++) {
      diff |= aBytes[i] ^ bBytes[i];
    }
    return diff == 0;
  }

  static String generateSixDigitPin() {
    final rng = Random.secure();
    final code = rng.nextInt(1000000);
    return code.toString().padLeft(6, '0');
  }

  static Future<List<String>> listLocalIpv4Addresses() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLinkLocal: false,
      );
      final preferred = <String>[];
      final others = <String>[];
      for (final iface in interfaces) {
        final nameLower = iface.name.toLowerCase();
        if (nameLower.contains('vethernet') ||
            nameLower.contains('wsl') ||
            nameLower.contains('docker') ||
            nameLower.contains('virtualbox') ||
            nameLower.contains('vmware')) {
          continue;
        }
        for (final addr in iface.addresses) {
          final ip = addr.address;
          if (ip.startsWith('127.') || ip.startsWith('169.254.')) continue;
          if (ip.startsWith('192.168.') ||
              ip.startsWith('10.') ||
              _is172Private(ip)) {
            if (!preferred.contains(ip)) preferred.add(ip);
          } else {
            if (!others.contains(ip)) others.add(ip);
          }
        }
      }
      return [...preferred, ...others];
    } catch (e) {
      debugPrint('LanSyncService: Failed enumerating local IPs: $e');
      return const [];
    }
  }

  static bool _is172Private(String ip) {
    if (!ip.startsWith('172.')) return false;
    final parts = ip.split('.');
    if (parts.length != 4) return false;
    final second = int.tryParse(parts[1]) ?? -1;
    return second >= 16 && second <= 31;
  }

  Future<void> refreshLocalIps() async {
    final ips = await listLocalIpv4Addresses();
    status.value = status.value.copyWith(localIps: ips);
  }

  Future<void> startServer({
    InternetAddress? bindAddress,
    int? port,
    bool enableDiscovery = true,
  }) async {
    if (_server != null) return;
    final targetPort = port ?? syncMeta.serverPort;
    final address = bindAddress ?? InternetAddress.anyIPv4;

    final server = await HttpServer.bind(
      address,
      targetPort,
      shared: false,
    );
    _server = server;
    server.listen(
      _handleRequest,
      onError: (Object error, StackTrace _) {
        debugPrint('LanSyncService: HTTP server stream error: $error');
      },
    );

    if (enableDiscovery) {
      await _startDiscoveryResponder();
    }

    final ips = await listLocalIpv4Addresses();
    status.value = status.value.copyWith(
      isServerRunning: true,
      boundPort: server.port,
      localIps: ips,
      clearError: true,
    );
  }

  Future<void> stopServer() async {
    _pairingExpiryTimer?.cancel();
    _pairingExpiryTimer = null;
    _activePairing = null;
    _challenges.clear();

    final sock = _discoverySocket;
    _discoverySocket = null;
    sock?.close();

    final srv = _server;
    _server = null;
    if (srv != null) {
      await srv.close(force: true);
    }

    status.value = status.value.copyWith(
      isServerRunning: false,
      clearPairing: true,
    );
  }

  Future<void> dispose() async {
    await stopServer();
    status.dispose();
  }

  PairingSession startPairingSession({Duration? ttl}) {
    final pin = generateSixDigitPin();
    final expiresAt = _clock().add(ttl ?? const Duration(seconds: pinTtlSeconds));
    final session = PairingSession(pin: pin, expiresAt: expiresAt);
    _activePairing = session;
    _challenges.clear();
    _pairingExpiryTimer?.cancel();
    _pairingExpiryTimer = Timer(
      ttl ?? const Duration(seconds: pinTtlSeconds),
      () {
        if (_activePairing == session) {
          cancelPairingSession();
        }
      },
    );
    status.value = status.value.copyWith(activePairing: session);
    return session;
  }

  void cancelPairingSession() {
    _pairingExpiryTimer?.cancel();
    _pairingExpiryTimer = null;
    _activePairing = null;
    _challenges.clear();
    status.value = status.value.copyWith(clearPairing: true);
  }

  Future<void> unpair() async {
    cancelPairingSession();
    await syncMeta.setPairedPeer(null);
    status.value = status.value.copyWith(clearError: true);
  }

  String buildPairingUri({
    required PairingSession session,
    List<String>? ipsOverride,
  }) {
    final rawIps = (ipsOverride ?? status.value.localIps)
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
    final ips = rawIps.isEmpty ? const ['127.0.0.1'] : rawIps;
    return Uri(
      scheme: 'kistas',
      host: 'pair',
      queryParameters: {
        'v': '1',
        'ips': ips.join(','),
        'port': '$boundPort',
        'pin': session.pin,
        'name': syncMeta.deviceName,
      },
    ).toString();
  }

  static PairingPayload? parsePairingUri(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.scheme != 'kistas' || uri.host != 'pair') {
      return null;
    }
    final pin = (uri.queryParameters['pin'] ?? '').trim();
    if (!RegExp(r'^\d{6}$').hasMatch(pin)) return null;
    final port = int.tryParse((uri.queryParameters['port'] ?? '').trim()) ??
        defaultHttpPort;
    if (port < 1024 || port > 65535) return null;

    final ipsRaw = uri.queryParameters['ips'] ?? uri.queryParameters['ip'] ?? '';
    final ips = ipsRaw
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
    if (ips.isEmpty) return null;

    return PairingPayload(
      ips: ips,
      port: port,
      pin: pin,
      deviceName: (uri.queryParameters['name'] ?? '').trim(),
    );
  }

  Future<String?> _findReachableHost(
    List<String> candidates,
    int port, {
    Duration timeout = const Duration(milliseconds: 1600),
  }) async {
    if (candidates.length == 1) return candidates.first;
    final completer = Completer<String?>();
    var remaining = candidates.length;

    for (final ip in candidates) {
      Socket.connect(ip, port, timeout: timeout).then((socket) {
        socket.destroy();
        if (!completer.isCompleted) {
          completer.complete(ip);
        }
      }).catchError((Object _) {
        remaining -= 1;
        if (remaining == 0 && !completer.isCompleted) {
          completer.complete(null);
        }
      });
    }
    return completer.future;
  }

  Future<PairedPeerInfo> pairFromUri(
    String rawUri, {
    bool allowDiscoveryFallback = true,
  }) async {
    final payload = parsePairingUri(rawUri);
    if (payload == null) {
      throw const LanSyncException('Geçersiz Kıstas QR kodu.');
    }

    var targetHost = await _findReachableHost(payload.ips, payload.port);
    var targetPort = payload.port;

    if (targetHost == null && allowDiscoveryFallback) {
      final discovered = await discoverPeers(
        timeout: const Duration(milliseconds: 1200),
      );
      if (discovered.isNotEmpty) {
        final matched = discovered.firstWhere(
          (d) =>
              payload.deviceName.isNotEmpty &&
              d.deviceName.toLowerCase() == payload.deviceName.toLowerCase(),
          orElse: () => discovered.first,
        );
        targetHost = matched.host;
        targetPort = matched.port;
      }
    }

    targetHost ??= payload.ips.first;
    return pairWithHost(
      host: targetHost,
      port: targetPort,
      pin: payload.pin,
    );
  }

  // --- CLIENT FLOWS ---

  Future<PairedPeerInfo> pairWithHost({
    required String host,
    required int port,
    required String pin,
  }) async {
    final cleanHost = host.trim();
    final cleanPin = pin.trim().replaceAll(RegExp(r'\s+'), '');
    if (cleanHost.isEmpty) {
      throw const LanSyncException('Hedef IP adresi boş olamaz.');
    }
    if (!RegExp(r'^\d{6}$').hasMatch(cleanPin)) {
      throw const LanSyncException('PIN 6 haneli rakam olmalıdır.');
    }

    final reqBody = jsonEncode({
      'deviceId': syncMeta.deviceId,
      'deviceName': syncMeta.deviceName,
      'listenPort': boundPort,
    });
    final reqResp = await _sendHttp(
      host: cleanHost,
      port: port,
      method: 'POST',
      path: '/pair/request',
      bodyBytes: utf8.encode(reqBody),
    );
    if (reqResp.statusCode != HttpStatus.ok) {
      throw LanSyncException(
        _extractErrorMessage(reqResp.bodyBytes) ?? 'Eşleştirme başlatılamadı.',
        statusCode: reqResp.statusCode,
      );
    }
    final reqJson = jsonDecode(utf8.decode(reqResp.bodyBytes)) as Map<String, dynamic>;
    final challengeId = reqJson['challengeId']?.toString() ?? '';
    if (challengeId.isEmpty) {
      throw const LanSyncException('Sunucu eşleştirme oturumu başlatamadı.');
    }

    final confirmBody = jsonEncode({
      'challengeId': challengeId,
      'pin': cleanPin,
      'deviceId': syncMeta.deviceId,
      'deviceName': syncMeta.deviceName,
      'listenPort': boundPort,
    });
    final confirmResp = await _sendHttp(
      host: cleanHost,
      port: port,
      method: 'POST',
      path: '/pair/confirm',
      bodyBytes: utf8.encode(confirmBody),
    );
    if (confirmResp.statusCode != HttpStatus.ok) {
      throw LanSyncException(
        _extractErrorMessage(confirmResp.bodyBytes) ??
            'PIN doğrulanamadı veya süresi doldu.',
        statusCode: confirmResp.statusCode,
      );
    }
    final confirmJson =
        jsonDecode(utf8.decode(confirmResp.bodyBytes)) as Map<String, dynamic>;
    final sharedSecret = confirmJson['sharedSecret']?.toString() ?? '';
    final remoteDeviceId = confirmJson['deviceId']?.toString() ?? '';
    final remoteDeviceName = confirmJson['deviceName']?.toString() ?? 'Kıstas';
    if (sharedSecret.length < 32 || remoteDeviceId.isEmpty) {
      throw const LanSyncException('Sunucudan geçersiz eşleştirme yanıtı alındı.');
    }

    final peer = PairedPeerInfo(
      deviceId: remoteDeviceId,
      deviceName: remoteDeviceName,
      sharedSecret: sharedSecret,
      lastHost: cleanHost,
      lastPort: port,
      pairedAtMs: _clock().millisecondsSinceEpoch,
    );
    await syncMeta.setPairedPeer(peer);
    status.value = status.value.copyWith(clearError: true);
    return peer;
  }

  Future<Map<String, dynamic>> fetchRemoteManifest({
    required String host,
    required int port,
    String? secretOverride,
  }) async {
    final secret = secretOverride ?? syncMeta.pairedPeer?.sharedSecret ?? '';
    if (secret.isEmpty) {
      throw const LanSyncException('Eşleştirilmiş cihaz anahtarı yok.');
    }
    final resp = await _sendHttp(
      host: host,
      port: port,
      method: 'GET',
      path: '/sync/manifest',
      sharedSecret: secret,
    );
    if (resp.statusCode != HttpStatus.ok) {
      throw LanSyncException(
        _extractErrorMessage(resp.bodyBytes) ?? 'Manifest alınamadı.',
        statusCode: resp.statusCode,
      );
    }
    return Map<String, dynamic>.from(
      jsonDecode(utf8.decode(resp.bodyBytes)) as Map,
    );
  }

  Future<LanSyncOutcome> syncWithPeer({
    String? hostOverride,
    int? portOverride,
    bool allowDiscovery = true,
  }) async {
    final peer = syncMeta.pairedPeer;
    if (peer == null || peer.sharedSecret.isEmpty) {
      throw const LanSyncException('Önce bir cihazla PIN eşleştirmesi yapın.');
    }
    if (status.value.isSyncing) {
      throw const LanSyncException('Senkronizasyon zaten sürüyor.');
    }

    status.value = status.value.copyWith(isSyncing: true, clearError: true);
    try {
      var targetHost = hostOverride?.trim() ?? '';
      var targetPort = portOverride ?? peer.lastPort;

      if (targetHost.isEmpty && allowDiscovery) {
        final discovered = await discoverPeers(
          timeout: const Duration(milliseconds: 900),
        );
        for (final candidate in discovered) {
          if (candidate.deviceId == peer.deviceId) {
            targetHost = candidate.host;
            targetPort = candidate.port;
            break;
          }
        }
      }
      if (targetHost.isEmpty) {
        targetHost = peer.lastHost;
      }
      if (targetHost.isEmpty) {
        throw const LanSyncException(
          'Eşleştirilmiş cihaz ağda bulunamadı. IP:Port adresini girin.',
        );
      }

      final localSnapshot = repository.exportSyncSnapshot();
      final localMediaManifest = await mediaStore.listMediaManifest();
      final exchangePayload = jsonEncode({
        'snapshot': localSnapshot,
        'mediaManifest': localMediaManifest,
      });

      final exchangeResp = await _sendHttp(
        host: targetHost,
        port: targetPort,
        method: 'POST',
        path: '/sync/exchange',
        bodyBytes: utf8.encode(exchangePayload),
        sharedSecret: peer.sharedSecret,
      );

      if (exchangeResp.statusCode != HttpStatus.ok) {
        throw LanSyncException(
          _extractErrorMessage(exchangeResp.bodyBytes) ??
              'Veri değişimi başarısız oldu.',
          statusCode: exchangeResp.statusCode,
        );
      }

      final exchangeJson = jsonDecode(utf8.decode(exchangeResp.bodyBytes))
          as Map<String, dynamic>;
      final serverSnapshot = exchangeJson['snapshot'];
      if (serverSnapshot is! Map<String, dynamic>) {
        throw const LanSyncException('Sunucudan eksik senkronizasyon verisi geldi.');
      }

      final localMerge = await repository.mergeRemoteSnapshot(serverSnapshot);
      final pushedRecords =
          ((exchangeJson['appliedUpserts'] as num?)?.toInt() ?? 0) +
              ((exchangeJson['appliedDeletes'] as num?)?.toInt() ?? 0);

      final missingOnServer = (exchangeJson['missingOnServer'] is List)
          ? (exchangeJson['missingOnServer'] as List)
              .whereType<String>()
              .where(MediaStoreService.isValidMediaFileName)
              .toList()
          : const <String>[];

      final missingOnClient = (exchangeJson['missingOnClient'] is List)
          ? (exchangeJson['missingOnClient'] as List)
              .whereType<String>()
              .where(MediaStoreService.isValidMediaFileName)
              .toList()
          : const <String>[];

      var uploadedMedia = 0;
      for (final fileName in missingOnServer) {
        final bytes = await mediaStore.readMediaBytes(fileName);
        if (bytes == null || bytes.isEmpty) continue;
        final putResp = await _sendHttp(
          host: targetHost,
          port: targetPort,
          method: 'PUT',
          path: '/sync/media/$fileName',
          bodyBytes: bytes,
          contentType: 'application/octet-stream',
          sharedSecret: peer.sharedSecret,
        );
        if (putResp.statusCode == HttpStatus.ok) {
          uploadedMedia += 1;
        } else {
          throw LanSyncException(
            'Medya gönderilemedi ($fileName).',
            statusCode: putResp.statusCode,
          );
        }
      }

      var downloadedMedia = 0;
      for (final fileName in missingOnClient) {
        final getResp = await _sendHttp(
          host: targetHost,
          port: targetPort,
          method: 'GET',
          path: '/sync/media/$fileName',
          sharedSecret: peer.sharedSecret,
        );
        if (getResp.statusCode == HttpStatus.ok && getResp.bodyBytes.isNotEmpty) {
          await mediaStore.writeValidatedMedia(fileName, getResp.bodyBytes);
          downloadedMedia += 1;
        }
      }

      final completedAt = _clock();
      final resolvedPeerName =
          exchangeJson['deviceName']?.toString().trim().isNotEmpty == true
              ? exchangeJson['deviceName'].toString().trim()
              : peer.deviceName;

      await syncMeta.setPairedPeer(
        peer.copyWith(
          deviceName: resolvedPeerName,
          lastHost: targetHost,
          lastPort: targetPort,
          lastSyncAtMs: completedAt.millisecondsSinceEpoch,
        ),
      );
      await syncMeta.recordSyncSuccess(
        LastSyncSummary(
          timestampMs: completedAt.millisecondsSinceEpoch,
          peerName: resolvedPeerName,
          pushedRecords: pushedRecords,
          pulledRecords: localMerge.totalRemoteApplied,
          uploadedMedia: uploadedMedia,
          downloadedMedia: downloadedMedia,
        ),
      );

      final outcome = LanSyncOutcome(
        peerName: resolvedPeerName,
        host: targetHost,
        port: targetPort,
        pushedRecords: pushedRecords,
        pulledRecords: localMerge.totalRemoteApplied,
        uploadedMedia: uploadedMedia,
        downloadedMedia: downloadedMedia,
        completedAt: completedAt,
      );
      status.value = status.value.copyWith(
        isSyncing: false,
        lastOutcome: outcome,
        clearError: true,
      );
      return outcome;
    } catch (e) {
      status.value = status.value.copyWith(
        isSyncing: false,
        lastError: e.toString(),
      );
      rethrow;
    }
  }

  Future<LanSyncOutcome?> tryAutoSyncOnLaunch() async {
    if (!syncMeta.autoSyncOnLaunch) return null;
    if (syncMeta.pairedPeer == null) return null;
    try {
      return await syncWithPeer(allowDiscovery: true);
    } catch (e) {
      debugPrint('LanSyncService: Auto-sync skipped ($e)');
      return null;
    }
  }

  // --- UDP DISCOVERY ---

  Future<void> _startDiscoveryResponder() async {
    if (_discoverySocket != null) return;
    try {
      final socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        discoveryPort,
        reuseAddress: true,
      );
      socket.broadcastEnabled = true;
      _discoverySocket = socket;
      socket.listen(
        (event) {
          if (event != RawSocketEvent.read) return;
          final datagram = socket.receive();
          if (datagram == null) return;
          try {
            final decoded = jsonDecode(utf8.decode(datagram.data));
            if (decoded is! Map) return;
            if (decoded['magic'] != discoverRequestMagic) return;
            if (decoded['requesterDeviceId'] == syncMeta.deviceId) return;
            final reply = utf8.encode(
              jsonEncode({
                'magic': discoverReplyMagic,
                'deviceId': syncMeta.deviceId,
                'deviceName': syncMeta.deviceName,
                'httpPort': boundPort,
              }),
            );
            socket.send(reply, datagram.address, datagram.port);
          } catch (_) {
            // Ignore malformed broadcast datagrams from unrelated LAN devices.
          }
        },
        onError: (Object err) {
          debugPrint('LanSyncService: Discovery socket error: $err');
        },
      );
    } catch (e) {
      debugPrint('LanSyncService: UDP discovery bind failed ($e)');
    }
  }

  Future<List<DiscoveredPeer>> discoverPeers({
    Duration timeout = const Duration(milliseconds: 1200),
  }) async {
    final found = <String, DiscoveredPeer>{};
    RawDatagramSocket? clientSocket;
    try {
      clientSocket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      clientSocket.broadcastEnabled = true;
      final completer = Completer<void>();
      final timer = Timer(timeout, () {
        if (!completer.isCompleted) completer.complete();
      });

      clientSocket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final datagram = clientSocket?.receive();
        if (datagram == null) return;
        try {
          final decoded = jsonDecode(utf8.decode(datagram.data));
          if (decoded is! Map) return;
          if (decoded['magic'] != discoverReplyMagic) return;
          final remoteId = decoded['deviceId']?.toString() ?? '';
          if (remoteId.isEmpty || remoteId == syncMeta.deviceId) return;
          final remoteName = decoded['deviceName']?.toString() ?? 'Kıstas';
          final remotePort =
              (decoded['httpPort'] as num?)?.toInt() ?? defaultHttpPort;
          found[remoteId] = DiscoveredPeer(
            deviceId: remoteId,
            deviceName: remoteName,
            host: datagram.address.address,
            port: remotePort,
          );
        } catch (_) {
          // Ignore invalid packets.
        }
      });

      final probe = utf8.encode(
        jsonEncode({
          'magic': discoverRequestMagic,
          'requesterDeviceId': syncMeta.deviceId,
        }),
      );
      clientSocket.send(
        probe,
        InternetAddress('255.255.255.255'),
        discoveryPort,
      );

      final localIps = await listLocalIpv4Addresses();
      for (final ip in localIps) {
        final parts = ip.split('.');
        if (parts.length == 4) {
          final subnetBroadcast = '${parts[0]}.${parts[1]}.${parts[2]}.255';
          try {
            clientSocket.send(
              probe,
              InternetAddress(subnetBroadcast),
              discoveryPort,
            );
          } catch (_) {
            // Skip unsupported broadcast target.
          }
        }
      }

      await completer.future;
      timer.cancel();
    } catch (e) {
      debugPrint('LanSyncService: Peer discovery error: $e');
    } finally {
      clientSocket?.close();
    }
    return found.values.toList(growable: false);
  }

  // --- HTTP SERVER ROUTER ---

  Future<void> _handleRequest(HttpRequest request) async {
    try {
      final path = request.uri.path;
      final method = request.method.toUpperCase();

      if (method == 'POST' && path == '/pair/request') {
        await _handlePairRequest(request);
        return;
      }
      if (method == 'POST' && path == '/pair/confirm') {
        await _handlePairConfirm(request);
        return;
      }

      final bodyBytes = await _readBodyWithLimit(
        request,
        maxBytes: MediaStoreService.maxMediaBytes + 65536,
      );
      if (bodyBytes == null) {
        await _writeJson(
          request.response,
          HttpStatus.requestEntityTooLarge,
          {'error': 'İstek boyutu sınırı aşıldı.'},
        );
        return;
      }

      if (!_verifySignedRequest(request, method, path, bodyBytes)) {
        await _writeJson(
          request.response,
          HttpStatus.unauthorized,
          {'error': 'Geçersiz veya süresi dolmuş HMAC imzası.'},
        );
        return;
      }

      if (method == 'GET' && path == '/sync/manifest') {
        await _handleManifest(request);
        return;
      }
      if (method == 'POST' && path == '/sync/exchange') {
        await _handleExchange(request, bodyBytes);
        return;
      }
      if (path.startsWith('/sync/media/')) {
        final rawFileName = path.substring('/sync/media/'.length);
        if (!MediaStoreService.isValidMediaFileName(rawFileName)) {
          await _writeJson(
            request.response,
            HttpStatus.badRequest,
            {'error': 'Geçersiz medya dosya adı.'},
          );
          return;
        }
        if (method == 'GET') {
          await _handleGetMedia(request, rawFileName);
          return;
        }
        if (method == 'PUT') {
          await _handlePutMedia(request, rawFileName, bodyBytes);
          return;
        }
      }

      await _writeJson(
        request.response,
        HttpStatus.notFound,
        {'error': 'Bilinmeyen uç nokta.'},
      );
    } catch (e) {
      debugPrint('LanSyncService: Request error: $e');
      try {
        await _writeJson(
          request.response,
          HttpStatus.internalServerError,
          {'error': 'Sunucu hatası: $e'},
        );
      } catch (_) {
        // Response already closed.
      }
    }
  }

  bool _verifySignedRequest(
    HttpRequest request,
    String method,
    String path,
    Uint8List bodyBytes,
  ) {
    final peer = syncMeta.pairedPeer;
    if (peer == null || peer.sharedSecret.isEmpty) return false;
    final timestampRaw = request.headers.value(headerTimestamp)?.trim() ?? '';
    final signatureRaw = request.headers.value(headerAuth)?.trim() ?? '';
    if (timestampRaw.isEmpty || signatureRaw.isEmpty) return false;

    final timestampSec = int.tryParse(timestampRaw);
    if (timestampSec == null) return false;

    final nowSec = _clock().millisecondsSinceEpoch ~/ 1000;
    if ((nowSec - timestampSec).abs() > authWindowSeconds) {
      return false;
    }

    final expected = computeSignature(
      secret: peer.sharedSecret,
      method: method,
      path: path,
      timestamp: timestampRaw,
      bodyBytes: bodyBytes,
    );
    return constantTimeEquals(signatureRaw, expected);
  }

  Future<void> _handlePairRequest(HttpRequest request) async {
    final session = _activePairing;
    if (session == null || session.isExpired) {
      cancelPairingSession();
      await _writeJson(
        request.response,
        HttpStatus.forbidden,
        {'error': 'Bu cihazda aktif PIN eşleştirmesi yok.'},
      );
      return;
    }

    final bodyBytes = await _readBodyWithLimit(request, maxBytes: 16384);
    if (bodyBytes == null) {
      await _writeJson(
        request.response,
        HttpStatus.badRequest,
        {'error': 'Geçersiz istek.'},
      );
      return;
    }
    final decoded = jsonDecode(utf8.decode(bodyBytes));
    if (decoded is! Map<String, dynamic>) {
      await _writeJson(
        request.response,
        HttpStatus.badRequest,
        {'error': 'JSON gövdesi bekleniyor.'},
      );
      return;
    }

    final clientDeviceId = decoded['deviceId']?.toString().trim() ?? '';
    final clientDeviceName = decoded['deviceName']?.toString().trim() ?? 'Cihaz';
    final clientPort =
        (decoded['listenPort'] as num?)?.toInt() ?? defaultHttpPort;
    if (clientDeviceId.isEmpty) {
      await _writeJson(
        request.response,
        HttpStatus.badRequest,
        {'error': 'deviceId zorunludur.'},
      );
      return;
    }

    final challengeId = SyncMetadataStore.generateDeviceId();
    _challenges[challengeId] = _PendingPairingChallenge(
      challengeId: challengeId,
      clientDeviceId: clientDeviceId,
      clientDeviceName: clientDeviceName,
      clientPort: clientPort,
      createdAt: _clock(),
    );

    await _writeJson(request.response, HttpStatus.ok, {
      'challengeId': challengeId,
      'deviceId': syncMeta.deviceId,
      'deviceName': syncMeta.deviceName,
      'expiresAtMs': session.expiresAt.millisecondsSinceEpoch,
    });
  }

  Future<void> _handlePairConfirm(HttpRequest request) async {
    final session = _activePairing;
    if (session == null || session.isExpired) {
      cancelPairingSession();
      await _writeJson(
        request.response,
        HttpStatus.forbidden,
        {'error': 'PIN eşleştirme süresi doldu.'},
      );
      return;
    }

    final bodyBytes = await _readBodyWithLimit(request, maxBytes: 16384);
    if (bodyBytes == null) {
      await _writeJson(
        request.response,
        HttpStatus.badRequest,
        {'error': 'Geçersiz istek.'},
      );
      return;
    }
    final decoded = jsonDecode(utf8.decode(bodyBytes));
    if (decoded is! Map<String, dynamic>) {
      await _writeJson(
        request.response,
        HttpStatus.badRequest,
        {'error': 'JSON gövdesi bekleniyor.'},
      );
      return;
    }

    final challengeId = decoded['challengeId']?.toString() ?? '';
    final pin = decoded['pin']?.toString().trim() ?? '';
    final challenge = _challenges[challengeId];
    if (challenge == null) {
      await _writeJson(
        request.response,
        HttpStatus.unauthorized,
        {'error': 'Geçersiz eşleştirme oturumu.'},
      );
      return;
    }

    if (!constantTimeEquals(pin, session.pin)) {
      challenge.failedAttempts += 1;
      if (challenge.failedAttempts >= maxPinAttempts) {
        cancelPairingSession();
      }
      await _writeJson(
        request.response,
        HttpStatus.unauthorized,
        {'error': 'Hatalı PIN kodu.'},
      );
      return;
    }

    final sharedSecret = SyncMetadataStore.generateSharedSecret();
    final remoteIp = request.connectionInfo?.remoteAddress.address ?? '';
    final peer = PairedPeerInfo(
      deviceId: challenge.clientDeviceId,
      deviceName: challenge.clientDeviceName,
      sharedSecret: sharedSecret,
      lastHost: remoteIp,
      lastPort: challenge.clientPort,
      pairedAtMs: _clock().millisecondsSinceEpoch,
    );
    await syncMeta.setPairedPeer(peer);
    cancelPairingSession();

    await _writeJson(request.response, HttpStatus.ok, {
      'sharedSecret': sharedSecret,
      'deviceId': syncMeta.deviceId,
      'deviceName': syncMeta.deviceName,
      'serverPort': boundPort,
    });
  }

  Future<void> _handleManifest(HttpRequest request) async {
    final mediaManifest = await mediaStore.listMediaManifest();
    await _writeJson(request.response, HttpStatus.ok, {
      'deviceId': syncMeta.deviceId,
      'deviceName': syncMeta.deviceName,
      'serverPort': boundPort,
      'lastSyncAtMs': syncMeta.pairedPeer?.lastSyncAtMs,
      'counts': {
        'questionEntries': repository.questionEntries.value.length,
        'mockExams': repository.mockExams.value.length,
        'userTopics': repository.userTopics.value.length,
        'weeklySchedule': repository.weeklySchedule.value.length,
        'starredQuestions': repository.starredQuestions.value.length,
      },
      'mediaManifest': mediaManifest,
    });
  }

  Future<void> _handleExchange(
    HttpRequest request,
    Uint8List bodyBytes,
  ) async {
    final decoded = jsonDecode(utf8.decode(bodyBytes));
    if (decoded is! Map<String, dynamic>) {
      await _writeJson(
        request.response,
        HttpStatus.badRequest,
        {'error': 'JSON gövdesi bekleniyor.'},
      );
      return;
    }
    final remoteSnapshot = decoded['snapshot'];
    if (remoteSnapshot is! Map<String, dynamic>) {
      await _writeJson(
        request.response,
        HttpStatus.badRequest,
        {'error': 'snapshot alanı eksik.'},
      );
      return;
    }

    final clientMediaManifest = <String, int>{};
    if (decoded['mediaManifest'] is Map) {
      for (final entry in (decoded['mediaManifest'] as Map).entries) {
        final name = entry.key.toString();
        if (MediaStoreService.isValidMediaFileName(name) &&
            entry.value is num) {
          clientMediaManifest[name] = (entry.value as num).toInt();
        }
      }
    }

    final mergeResult = await repository.mergeRemoteSnapshot(remoteSnapshot);
    final updatedServerSnapshot = repository.exportSyncSnapshot();
    final serverMediaManifest = await mediaStore.listMediaManifest();
    final allReferenced = mergeResult.referencedMediaFiles;

    final missingOnServer = <String>[
      for (final name in {...clientMediaManifest.keys, ...allReferenced})
        if (clientMediaManifest.containsKey(name) &&
            !serverMediaManifest.containsKey(name))
          name,
    ]..sort();

    final missingOnClient = <String>[
      for (final name in serverMediaManifest.keys)
        if (!clientMediaManifest.containsKey(name)) name,
    ]..sort();

    final nowMs = _clock().millisecondsSinceEpoch;
    final currentPeer = syncMeta.pairedPeer;
    if (currentPeer != null) {
      final remoteIp = request.connectionInfo?.remoteAddress.address;
      await syncMeta.setPairedPeer(
        currentPeer.copyWith(
          lastHost: (remoteIp != null && remoteIp.isNotEmpty)
              ? remoteIp
              : currentPeer.lastHost,
          lastSyncAtMs: nowMs,
        ),
      );
      await syncMeta.recordSyncSuccess(
        LastSyncSummary(
          timestampMs: nowMs,
          peerName: currentPeer.deviceName,
          pushedRecords: 0,
          pulledRecords: mergeResult.totalRemoteApplied,
          uploadedMedia: missingOnClient.length,
          downloadedMedia: missingOnServer.length,
        ),
      );
    }

    await _writeJson(request.response, HttpStatus.ok, {
      'deviceId': syncMeta.deviceId,
      'deviceName': syncMeta.deviceName,
      'snapshot': updatedServerSnapshot,
      'mediaManifest': serverMediaManifest,
      'missingOnServer': missingOnServer,
      'missingOnClient': missingOnClient,
      'appliedUpserts': mergeResult.appliedRemoteUpserts,
      'appliedDeletes': mergeResult.appliedRemoteDeletes,
    });
  }

  Future<void> _handleGetMedia(HttpRequest request, String fileName) async {
    final bytes = await mediaStore.readMediaBytes(fileName);
    if (bytes == null) {
      await _writeJson(
        request.response,
        HttpStatus.notFound,
        {'error': 'Medya dosyası bulunamadı.'},
      );
      return;
    }
    request.response.statusCode = HttpStatus.ok;
    request.response.headers.contentType = ContentType.binary;
    request.response.contentLength = bytes.length;
    request.response.add(bytes);
    await request.response.close();
  }

  Future<void> _handlePutMedia(
    HttpRequest request,
    String fileName,
    Uint8List bodyBytes,
  ) async {
    if (bodyBytes.isEmpty) {
      await _writeJson(
        request.response,
        HttpStatus.badRequest,
        {'error': 'Boş medya gövdesi.'},
      );
      return;
    }
    if (bodyBytes.length > MediaStoreService.maxMediaBytes) {
      await _writeJson(
        request.response,
        HttpStatus.requestEntityTooLarge,
        {'error': 'Medya dosyası çok büyük.'},
      );
      return;
    }
    await mediaStore.writeValidatedMedia(fileName, bodyBytes);
    await _writeJson(request.response, HttpStatus.ok, {
      'stored': true,
      'fileName': fileName,
      'size': bodyBytes.length,
    });
  }

  // --- HTTP HELPERS ---

  Future<({int statusCode, Uint8List bodyBytes})> _sendHttp({
    required String host,
    required int port,
    required String method,
    required String path,
    List<int> bodyBytes = const [],
    String contentType = 'application/json; charset=utf-8',
    String? sharedSecret,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final uri = Uri(scheme: 'http', host: host, port: port, path: path);
      final req = await client.openUrl(method, uri).timeout(timeout);
      req.headers.set(HttpHeaders.contentTypeHeader, contentType);
      if (sharedSecret != null && sharedSecret.isNotEmpty) {
        final ts = (_clock().millisecondsSinceEpoch ~/ 1000).toString();
        final sig = computeSignature(
          secret: sharedSecret,
          method: method,
          path: path,
          timestamp: ts,
          bodyBytes: bodyBytes,
        );
        req.headers.set(headerTimestamp, ts);
        req.headers.set(headerAuth, sig);
      }
      if (bodyBytes.isNotEmpty) {
        req.contentLength = bodyBytes.length;
        req.add(bodyBytes);
      }
      final resp = await req.close().timeout(timeout);
      final builder = BytesBuilder(copy: false);
      await for (final chunk in resp) {
        builder.add(chunk);
      }
      return (statusCode: resp.statusCode, bodyBytes: builder.takeBytes());
    } finally {
      client.close(force: true);
    }
  }

  Future<Uint8List?> _readBodyWithLimit(
    HttpRequest request, {
    required int maxBytes,
  }) async {
    final builder = BytesBuilder(copy: false);
    var total = 0;
    await for (final chunk in request) {
      total += chunk.length;
      if (total > maxBytes) return null;
      builder.add(chunk);
    }
    return builder.takeBytes();
  }

  Future<void> _writeJson(
    HttpResponse response,
    int statusCode,
    Map<String, dynamic> body,
  ) async {
    final encoded = utf8.encode(jsonEncode(body));
    response.statusCode = statusCode;
    response.headers.contentType = ContentType.json;
    response.contentLength = encoded.length;
    response.add(encoded);
    await response.close();
  }

  String? _extractErrorMessage(Uint8List bodyBytes) {
    if (bodyBytes.isEmpty) return null;
    try {
      final decoded = jsonDecode(utf8.decode(bodyBytes));
      if (decoded is Map && decoded['error'] != null) {
        return decoded['error'].toString();
      }
    } catch (_) {
      // Ignore non-JSON error responses.
    }
    return null;
  }
}
