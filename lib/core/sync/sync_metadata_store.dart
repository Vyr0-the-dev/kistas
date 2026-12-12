import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../services/media_store_service.dart';

class SyncCollections {
  static const String questionEntries = 'questionEntries';
  static const String mockExams = 'mockExams';
  static const String userTopics = 'userTopics';
  static const String flashcards = 'flashcards';
  static const String examProfiles = 'examProfiles';
  static const String weeklySchedule = 'weeklySchedule';
  static const String starredQuestions = 'starredQuestions';
  static const String notifications = 'notifications';

  static const List<String> all = [
    questionEntries,
    mockExams,
    userTopics,
    flashcards,
    examProfiles,
    weeklySchedule,
    starredQuestions,
    notifications,
  ];
}

class RecordSyncMeta {
  const RecordSyncMeta({
    required this.updatedAtMs,
    this.deletedAtMs,
  });

  final int updatedAtMs;
  final int? deletedAtMs;

  bool get isDeleted => deletedAtMs != null && deletedAtMs! >= updatedAtMs;

  int get effectiveTimestampMs =>
      deletedAtMs != null && deletedAtMs! > updatedAtMs
          ? deletedAtMs!
          : updatedAtMs;

  Map<String, dynamic> toJson() {
    return {
      'u': updatedAtMs,
      if (deletedAtMs != null) 'd': deletedAtMs,
    };
  }

  factory RecordSyncMeta.fromJson(Map<String, dynamic> json) {
    final u = (json['u'] as num?)?.toInt() ??
        (json['updatedAtMs'] as num?)?.toInt() ??
        0;
    final d = (json['d'] as num?)?.toInt() ??
        (json['deletedAtMs'] as num?)?.toInt();
    return RecordSyncMeta(updatedAtMs: u, deletedAtMs: d);
  }
}

class PairedPeerInfo {
  const PairedPeerInfo({
    required this.deviceId,
    required this.deviceName,
    required this.sharedSecret,
    required this.lastHost,
    required this.lastPort,
    required this.pairedAtMs,
    this.lastSyncAtMs,
  });

  final String deviceId;
  final String deviceName;
  final String sharedSecret;
  final String lastHost;
  final int lastPort;
  final int pairedAtMs;
  final int? lastSyncAtMs;

  PairedPeerInfo copyWith({
    String? deviceId,
    String? deviceName,
    String? sharedSecret,
    String? lastHost,
    int? lastPort,
    int? pairedAtMs,
    int? lastSyncAtMs,
  }) {
    return PairedPeerInfo(
      deviceId: deviceId ?? this.deviceId,
      deviceName: deviceName ?? this.deviceName,
      sharedSecret: sharedSecret ?? this.sharedSecret,
      lastHost: lastHost ?? this.lastHost,
      lastPort: lastPort ?? this.lastPort,
      pairedAtMs: pairedAtMs ?? this.pairedAtMs,
      lastSyncAtMs: lastSyncAtMs ?? this.lastSyncAtMs,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'deviceId': deviceId,
      'deviceName': deviceName,
      'sharedSecret': sharedSecret,
      'lastHost': lastHost,
      'lastPort': lastPort,
      'pairedAtMs': pairedAtMs,
      'lastSyncAtMs': lastSyncAtMs,
    };
  }

  factory PairedPeerInfo.fromJson(Map<String, dynamic> json) {
    return PairedPeerInfo(
      deviceId: json['deviceId']?.toString() ?? '',
      deviceName: json['deviceName']?.toString() ?? 'Cihaz',
      sharedSecret: json['sharedSecret']?.toString() ?? '',
      lastHost: json['lastHost']?.toString() ?? '',
      lastPort: (json['lastPort'] as num?)?.toInt() ?? 45872,
      pairedAtMs: (json['pairedAtMs'] as num?)?.toInt() ?? 0,
      lastSyncAtMs: (json['lastSyncAtMs'] as num?)?.toInt(),
    );
  }
}

class LastSyncSummary {
  const LastSyncSummary({
    required this.timestampMs,
    required this.peerName,
    required this.pushedRecords,
    required this.pulledRecords,
    required this.uploadedMedia,
    required this.downloadedMedia,
  });

  final int timestampMs;
  final String peerName;
  final int pushedRecords;
  final int pulledRecords;
  final int uploadedMedia;
  final int downloadedMedia;

  Map<String, dynamic> toJson() {
    return {
      'timestampMs': timestampMs,
      'peerName': peerName,
      'pushedRecords': pushedRecords,
      'pulledRecords': pulledRecords,
      'uploadedMedia': uploadedMedia,
      'downloadedMedia': downloadedMedia,
    };
  }

  factory LastSyncSummary.fromJson(Map<String, dynamic> json) {
    return LastSyncSummary(
      timestampMs: (json['timestampMs'] as num?)?.toInt() ?? 0,
      peerName: json['peerName']?.toString() ?? '',
      pushedRecords: (json['pushedRecords'] as num?)?.toInt() ?? 0,
      pulledRecords: (json['pulledRecords'] as num?)?.toInt() ?? 0,
      uploadedMedia: (json['uploadedMedia'] as num?)?.toInt() ?? 0,
      downloadedMedia: (json['downloadedMedia'] as num?)?.toInt() ?? 0,
    );
  }
}

class SyncMetadataStore {
  SyncMetadataStore._(this._metaFile);

  static const String metaFileName = 'kistas_sync_meta.json';
  static const int defaultServerPort = 45872;

  final File? _metaFile;

  String _deviceId = '';
  String _deviceName = '';
  int _settingsUpdatedAtMs = 0;
  bool _autoSyncOnLaunch = true;
  bool _serverEnabled = true;
  int _serverPort = defaultServerPort;
  PairedPeerInfo? _pairedPeer;
  LastSyncSummary? _lastSyncSummary;
  final Map<String, Map<String, RecordSyncMeta>> _records = {
    for (final c in SyncCollections.all) c: <String, RecordSyncMeta>{},
  };

  final ValueNotifier<int> version = ValueNotifier<int>(0);
  Future<void> _writeLock = Future<void>.value();

  String get deviceId => _deviceId;
  String get deviceName => _deviceName;
  int get settingsUpdatedAtMs => _settingsUpdatedAtMs;
  bool get autoSyncOnLaunch => _autoSyncOnLaunch;
  bool get serverEnabled => _serverEnabled;
  int get serverPort => _serverPort;
  PairedPeerInfo? get pairedPeer => _pairedPeer;
  LastSyncSummary? get lastSyncSummary => _lastSyncSummary;

  static Future<SyncMetadataStore> init({
    Directory? rootDirectory,
    bool inMemoryOnly = false,
  }) async {
    if (inMemoryOnly ||
        (rootDirectory == null &&
            !kIsWeb &&
            Platform.environment.containsKey('FLUTTER_TEST'))) {
      final store = SyncMetadataStore._(null);
      store._deviceId = generateDeviceId();
      store._deviceName = defaultDeviceNameForPlatform();
      store._serverEnabled = false;
      return store;
    }

    Directory? resolvedRoot;
    if (rootDirectory != null) {
      resolvedRoot = rootDirectory;
    } else {
      try {
        resolvedRoot = await getApplicationDocumentsDirectory();
      } catch (_) {
        final store = SyncMetadataStore._(null);
        store._deviceId = generateDeviceId();
        store._deviceName = defaultDeviceNameForPlatform();
        store._serverEnabled = false;
        return store;
      }
    }
    if (!await resolvedRoot.exists()) {
      await resolvedRoot.create(recursive: true);
    }
    final store = SyncMetadataStore._(
      File(p.join(resolvedRoot.path, metaFileName)),
    );
    await store._load();
    return store;
  }

  static String normalizeStarredMistakeKey(String rawKey) {
    final trimmed = rawKey.trim();
    final sepIndex = trimmed.indexOf('::');
    if (sepIndex <= 0) return trimmed;
    final entryId = trimmed.substring(0, sepIndex).trim();
    final rawPath = trimmed.substring(sepIndex + 2).trim();
    if (entryId.isEmpty || rawPath.isEmpty) return trimmed;
    final fileName = MediaStoreService.mediaBaseName(rawPath);
    return '$entryId::$fileName';
  }

  static String canonicalMistakePhotoKey(String entryId, String imagePath) {
    final fileName = MediaStoreService.mediaBaseName(imagePath);
    return '${entryId.trim()}::$fileName';
  }

  static String generateDeviceId() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20, 32)}';
  }

  static String generateSharedSecret() {
    final rng = Random.secure();
    final bytes = List<int>.generate(32, (_) => rng.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  static String defaultDeviceNameForPlatform() {
    try {
      final host = Platform.localHostname.trim();
      if (host.isNotEmpty && host.toLowerCase() != 'localhost') {
        return host;
      }
    } catch (_) {
      // Fallback below.
    }
    if (Platform.isWindows) return 'Kıstas PC';
    if (Platform.isAndroid) return 'Kıstas Telefon';
    if (Platform.isMacOS) return 'Kıstas Mac';
    if (Platform.isLinux) return 'Kıstas Linux';
    return 'Kıstas Cihazı';
  }

  Map<String, RecordSyncMeta> collectionMeta(String collection) {
    return Map<String, RecordSyncMeta>.unmodifiable(
      _records[collection] ?? const <String, RecordSyncMeta>{},
    );
  }

  RecordSyncMeta? metaFor(String collection, String id) {
    return _records[collection]?[id];
  }

  int _nextTimestamp(RecordSyncMeta? existing, {int? timestampMs}) {
    final candidate = timestampMs ?? DateTime.now().millisecondsSinceEpoch;
    if (existing == null) return candidate;
    final prev = existing.effectiveTimestampMs;
    return candidate <= prev ? prev + 1 : candidate;
  }

  Future<void> touch(
    String collection,
    String id, {
    int? timestampMs,
    bool persist = true,
  }) async {
    if (id.trim().isEmpty) return;
    final map = _records.putIfAbsent(collection, () => <String, RecordSyncMeta>{});
    final ts = _nextTimestamp(map[id], timestampMs: timestampMs);
    map[id] = RecordSyncMeta(updatedAtMs: ts);
    if (persist) await save();
  }

  Future<void> touchAll(
    String collection,
    Iterable<String> ids, {
    int? timestampMs,
    bool persist = true,
  }) async {
    final map = _records.putIfAbsent(collection, () => <String, RecordSyncMeta>{});
    var changed = false;
    for (final id in ids) {
      if (id.trim().isEmpty) continue;
      final ts = _nextTimestamp(map[id], timestampMs: timestampMs);
      map[id] = RecordSyncMeta(updatedAtMs: ts);
      changed = true;
    }
    if (changed && persist) await save();
  }

  Future<void> tombstone(
    String collection,
    String id, {
    int? timestampMs,
    bool persist = true,
  }) async {
    if (id.trim().isEmpty) return;
    final map = _records.putIfAbsent(collection, () => <String, RecordSyncMeta>{});
    final ts = _nextTimestamp(map[id], timestampMs: timestampMs);
    map[id] = RecordSyncMeta(updatedAtMs: ts, deletedAtMs: ts);
    if (persist) await save();
  }

  Future<void> tombstoneAll(
    String collection,
    Iterable<String> ids, {
    int? timestampMs,
    bool persist = true,
  }) async {
    final map = _records.putIfAbsent(collection, () => <String, RecordSyncMeta>{});
    var changed = false;
    for (final id in ids) {
      if (id.trim().isEmpty) continue;
      final ts = _nextTimestamp(map[id], timestampMs: timestampMs);
      map[id] = RecordSyncMeta(updatedAtMs: ts, deletedAtMs: ts);
      changed = true;
    }
    if (changed && persist) await save();
  }

  void setRecordMetaDirect(
    String collection,
    String id,
    RecordSyncMeta meta,
  ) {
    final map = _records.putIfAbsent(collection, () => <String, RecordSyncMeta>{});
    map[id] = meta;
  }

  Future<void> ensureKnownRecords(
    String collection,
    Iterable<String> ids, {
    int? fallbackTimestampMs,
    bool persist = true,
  }) async {
    final map = _records.putIfAbsent(collection, () => <String, RecordSyncMeta>{});
    final fallback = fallbackTimestampMs ?? 1;
    var changed = false;
    for (final id in ids) {
      if (id.trim().isEmpty) continue;
      if (!map.containsKey(id)) {
        map[id] = RecordSyncMeta(updatedAtMs: fallback);
        changed = true;
      }
    }
    if (changed && persist) await save();
  }

  Future<void> touchSettings({int? timestampMs, bool persist = true}) async {
    final candidate = timestampMs ?? DateTime.now().millisecondsSinceEpoch;
    _settingsUpdatedAtMs =
        candidate <= _settingsUpdatedAtMs ? _settingsUpdatedAtMs + 1 : candidate;
    if (persist) await save();
  }

  void setSettingsUpdatedAtDirect(int timestampMs) {
    if (timestampMs > _settingsUpdatedAtMs) {
      _settingsUpdatedAtMs = timestampMs;
    }
  }

  Future<void> setDeviceName(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    _deviceName = trimmed;
    await save();
  }

  Future<void> setAutoSyncOnLaunch(bool enabled) async {
    _autoSyncOnLaunch = enabled;
    await save();
  }

  Future<void> setServerEnabled(bool enabled) async {
    _serverEnabled = enabled;
    await save();
  }

  Future<void> setServerPort(int port) async {
    _serverPort = port.clamp(1024, 65535);
    await save();
  }

  Future<void> setPairedPeer(PairedPeerInfo? peer) async {
    _pairedPeer = peer;
    await save();
  }

  Future<void> recordSyncSuccess(LastSyncSummary summary) async {
    _lastSyncSummary = summary;
    if (_pairedPeer != null) {
      _pairedPeer = _pairedPeer!.copyWith(lastSyncAtMs: summary.timestampMs);
    }
    await save();
  }

  Map<String, dynamic> toSyncPayload() {
    return {
      'deviceId': _deviceId,
      'deviceName': _deviceName,
      'settingsUpdatedAtMs': _settingsUpdatedAtMs,
      'records': {
        for (final entry in _records.entries)
          entry.key: {
            for (final rec in entry.value.entries) rec.key: rec.value.toJson(),
          },
      },
    };
  }

  static Map<String, Map<String, RecordSyncMeta>> parseRecordsMeta(
    dynamic rawRecords,
  ) {
    final result = <String, Map<String, RecordSyncMeta>>{
      for (final c in SyncCollections.all) c: <String, RecordSyncMeta>{},
    };
    if (rawRecords is! Map) return result;
    for (final entry in rawRecords.entries) {
      final collection = entry.key.toString();
      final rawMap = entry.value;
      if (rawMap is! Map) continue;
      final parsed = <String, RecordSyncMeta>{};
      for (final rec in rawMap.entries) {
        if (rec.value is Map) {
          parsed[rec.key.toString()] = RecordSyncMeta.fromJson(
            Map<String, dynamic>.from(rec.value as Map),
          );
        }
      }
      result[collection] = parsed;
    }
    return result;
  }

  Future<void> save() {
    if (_metaFile == null) {
      version.value += 1;
      return Future<void>.value();
    }
    final next = _writeLock.then((_) => _writeSnapshotToDisk());
    _writeLock = next.catchError((Object _) {});
    return next;
  }

  Future<void> _writeSnapshotToDisk() async {
    final file = _metaFile;
    if (file == null) {
      version.value += 1;
      return;
    }
    final payload = {
      'schemaVersion': 1,
      'deviceId': _deviceId,
      'deviceName': _deviceName,
      'settingsUpdatedAtMs': _settingsUpdatedAtMs,
      'autoSyncOnLaunch': _autoSyncOnLaunch,
      'serverEnabled': _serverEnabled,
      'serverPort': _serverPort,
      'pairedPeer': _pairedPeer?.toJson(),
      'lastSyncSummary': _lastSyncSummary?.toJson(),
      'records': {
        for (final entry in _records.entries)
          entry.key: {
            for (final rec in entry.value.entries) rec.key: rec.value.toJson(),
          },
      },
    };
    final encoded = jsonEncode(payload);
    final parent = file.parent;
    if (!await parent.exists()) {
      await parent.create(recursive: true);
    }
    final tmp = File(
      '${file.path}.tmp.${DateTime.now().microsecondsSinceEpoch}',
    );
    try {
      await tmp.writeAsString(encoded, flush: true);
      if (await file.exists()) {
        await file.delete();
      }
      await tmp.rename(file.path);
    } on FileSystemException {
      if (await tmp.exists()) {
        try {
          await tmp.delete();
        } catch (_) {}
      }
      await file.writeAsString(encoded, flush: true);
    }
    version.value += 1;
  }

  Future<void> _load() async {
    final file = _metaFile;
    if (file == null) return;
    var needsSave = false;
    if (await file.exists()) {
      try {
        final raw = await file.readAsString();
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          _deviceId = decoded['deviceId']?.toString() ?? '';
          _deviceName = decoded['deviceName']?.toString() ?? '';
          _settingsUpdatedAtMs =
              (decoded['settingsUpdatedAtMs'] as num?)?.toInt() ?? 0;
          _autoSyncOnLaunch = decoded['autoSyncOnLaunch'] as bool? ?? true;
          _serverEnabled = decoded['serverEnabled'] as bool? ??
              (Platform.isWindows || Platform.isLinux || Platform.isMacOS);
          _serverPort =
              (decoded['serverPort'] as num?)?.toInt() ?? defaultServerPort;

          final rawPeer = decoded['pairedPeer'];
          if (rawPeer is Map) {
            final parsed = PairedPeerInfo.fromJson(
              Map<String, dynamic>.from(rawPeer),
            );
            if (parsed.deviceId.isNotEmpty && parsed.sharedSecret.isNotEmpty) {
              _pairedPeer = parsed;
            }
          }

          final rawSummary = decoded['lastSyncSummary'];
          if (rawSummary is Map) {
            _lastSyncSummary = LastSyncSummary.fromJson(
              Map<String, dynamic>.from(rawSummary),
            );
          }

          final parsedRecords = parseRecordsMeta(decoded['records']);
          for (final entry in parsedRecords.entries) {
            _records[entry.key] = entry.value;
          }
        }
      } catch (e) {
        debugPrint('SyncMetadataStore: Failed reading metadata file: $e');
        needsSave = true;
      }
    } else {
      _serverEnabled =
          Platform.isWindows || Platform.isLinux || Platform.isMacOS;
      needsSave = true;
    }

    if (_deviceId.isEmpty) {
      _deviceId = generateDeviceId();
      needsSave = true;
    }
    if (_deviceName.isEmpty) {
      _deviceName = defaultDeviceNameForPlatform();
      needsSave = true;
    }
    if (needsSave) {
      await save();
    }
  }
}
