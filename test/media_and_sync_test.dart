import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kistas/core/data/database_service.dart';
import 'package:kistas/core/data/entities/flashcard_entity.dart';
import 'package:kistas/core/data/entities/mock_exam_entity.dart';
import 'package:kistas/core/data/entities/notification_entity.dart';
import 'package:kistas/core/data/entities/question_entity.dart';
import 'package:kistas/core/data/entities/topic_entity.dart';
import 'package:kistas/core/models/exam_profile.dart';
import 'package:kistas/core/models/mock_exam.dart';
import 'package:kistas/core/models/question_entry.dart';
import 'package:kistas/core/models/starred_question.dart';
import 'package:kistas/core/models/study_schedule_block.dart';
import 'package:kistas/core/models/topic_summary.dart';
import 'package:kistas/core/repositories/app_repository.dart';
import 'package:kistas/core/services/media_store_service.dart';
import 'package:kistas/core/services/video_url_parser.dart';
import 'package:kistas/core/sync/lan_sync_service.dart';
import 'package:kistas/core/sync/sync_metadata_store.dart';
import 'package:kistas/core/theme/app_theme.dart';
import 'package:kistas/features/sync/screens/pc_sync_screen.dart';
import 'package:kistas/features/sync/widgets/qr_code_view.dart';
import 'package:kistas/features/video/screens/in_app_video_player_screen.dart';

final Uint8List _kPngA = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

final Uint8List _kPngB = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

class _IsolatedInMemoryDb extends DatabaseService {
  final List<QuestionEntity> _questions = [];
  final List<MockExamEntity> _exams = [];
  final Map<String, TopicEntity> _topics = {};
  final Map<String, FlashcardEntity> _flashcards = {};
  final List<NotificationEntity> _notifications = [];

  @override
  Future<void> init() async {}

  @override
  Future<List<QuestionEntity>> getAllQuestions() async =>
      [..._questions]..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  @override
  Future<void> addQuestion(QuestionEntity entity) async {
    _questions.removeWhere((q) => q.originalId == entity.originalId);
    _questions.add(entity);
  }

  @override
  Future<void> deleteQuestion(String originalId) async {
    _questions.removeWhere((q) => q.originalId == originalId);
  }

  @override
  Future<void> markQuestionAsSolved(String originalId) async {
    for (final q in _questions) {
      if (q.originalId == originalId) q.isSolved = true;
    }
  }

  @override
  Future<List<MockExamEntity>> getAllMockExams() async =>
      [..._exams]..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  @override
  Future<void> addMockExam(MockExamEntity entity) async {
    _exams.removeWhere((e) => e.originalId == entity.originalId);
    _exams.add(entity);
  }

  @override
  Future<void> deleteMockExam(String originalId) async {
    _exams.removeWhere((e) => e.originalId == originalId);
  }

  @override
  Future<List<TopicEntity>> getAllTopics() async => _topics.values.toList();

  @override
  Future<void> saveTopic(TopicEntity entity) async {
    _topics[entity.originalId] = entity;
  }

  @override
  Future<void> saveTopics(List<TopicEntity> entities) async {
    for (final e in entities) {
      _topics[e.originalId] = e;
    }
  }

  @override
  Future<void> deleteTopic(String originalId) async {
    _topics.remove(originalId);
  }

  @override
  Future<void> deleteTopicsByIds(List<String> originalIds) async {
    for (final id in originalIds) {
      _topics.remove(id);
    }
  }

  @override
  Future<List<FlashcardEntity>> getAllFlashcards() async =>
      _flashcards.values.toList();

  @override
  Future<void> saveFlashcard(FlashcardEntity entity) async {
    _flashcards[entity.originalId] = entity;
  }

  @override
  Future<void> deleteFlashcard(String originalId) async {
    _flashcards.remove(originalId);
  }

  @override
  Future<void> clearFlashcardsForTopic(String topicTitle) async {
    _flashcards.removeWhere((_, v) => v.topicTitle == topicTitle);
  }

  @override
  Future<List<NotificationEntity>> getAllNotifications() async =>
      [..._notifications]..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  @override
  Future<void> addNotification(NotificationEntity entity) async {
    _notifications.removeWhere((n) => n.originalId == entity.originalId);
    _notifications.add(entity);
  }

  @override
  Future<void> markNotificationRead(String originalId) async {
    for (final n in _notifications) {
      if (n.originalId == originalId) n.unread = false;
    }
  }

  @override
  Future<void> markAllNotificationsRead() async {
    for (final n in _notifications) {
      n.unread = false;
    }
  }

  @override
  Future<void> clearNotifications() async {
    _notifications.clear();
  }

  @override
  Future<void> deleteNotification(String originalId) async {
    _notifications.removeWhere((n) => n.originalId == originalId);
  }

  @override
  Future<void> clearAllData() async {
    _questions.clear();
    _exams.clear();
    _topics.clear();
    _flashcards.clear();
    _notifications.clear();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MediaStoreService', () {
    late Directory tempRoot;
    late MediaStoreService mediaStore;

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('kistas_media_test_');
      mediaStore = await MediaStoreService.init(rootDirectory: tempRoot);
    });

    tearDown(() async {
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    test('stores content-addressed SHA-256 files, deduplicates, and resolves paths', () async {
      final ref1 = await mediaStore.storeBytes(_kPngA, extension: 'png');
      final ref2 = await mediaStore.storeBytes(_kPngA, extension: 'png');
      expect(ref1, equals(ref2));
      expect(ref1, startsWith('kistas_media/'));
      expect(
        MediaStoreService.isValidMediaFileName(
          ref1.substring('kistas_media/'.length),
        ),
        isTrue,
      );

      final resolved = mediaStore.resolvePath(ref1);
      expect(await File(resolved).exists(), isTrue);
      expect(mediaStore.toRelativeRef(resolved), equals(ref1));

      final manifest = await mediaStore.listMediaManifest();
      expect(manifest.length, 1);
      expect(manifest.values.first, _kPngA.length);
    });

    test('rejects path traversal and unsafe filenames strictly', () async {
      const badNames = [
        '../secret.png',
        r'..\secret.png',
        'sub/0123456789abcdef.png',
        '0123456789abcdef.exe',
        'short.png',
        'ABCDEF0123456789.jpg',
        '0123456789abcdef.png\x00.jpg',
        '',
      ];
      for (final bad in badNames) {
        expect(
          MediaStoreService.isValidMediaFileName(bad),
          isFalse,
          reason: 'Should reject: $bad',
        );
        expect(
          () => mediaStore.resolveValidatedMediaFile(bad),
          throwsArgumentError,
          reason: 'resolveValidatedMediaFile should throw for: $bad',
        );
        expect(
          () => mediaStore.resolvePath('kistas_media/$bad'),
          throwsArgumentError,
          reason: 'resolvePath should throw for traversal ref: $bad',
        );
      }
    });

    test('migrates legacy absolute paths and normalizes starredMistakeKeys', () async {
      SharedPreferences.setMockInitialValues({});
      final legacyFile = File('${tempRoot.path}/legacy_question_1.png');
      await legacyFile.writeAsBytes(_kPngA, flush: true);

      final db = _IsolatedInMemoryDb();
      final syncMeta = await SyncMetadataStore.init(rootDirectory: tempRoot);
      final repo = await AppRepository.init(
        db,
        mediaStore: mediaStore,
        syncMeta: syncMeta,
        runLegacyMediaMigration: false,
      );

      await repo.addQuestionEntry(
        QuestionEntry(
          id: 'q-legacy',
          bookName: 'Eski Kitap',
          subject: 'Geometri',
          topic: 'Üçgenler',
          correct: 5,
          wrong: 1,
          blank: 0,
          minutes: 10,
          note: '',
          createdAt: DateTime(2026, 12, 1),
          imagePaths: [legacyFile.path],
        ),
      );
      await repo.setMistakePhotoStarred('q-legacy', legacyFile.path, true);
      await repo.addStarredQuestion(
        StarredQuestion(
          id: 's-legacy',
          subject: 'Matematik',
          topic: 'Parabol',
          imagePaths: [legacyFile.path],
          createdAt: DateTime(2026, 12, 1),
        ),
      );

      final report = await repo.migrateLegacyMediaPaths();
      expect(report.hasChanges, isTrue);
      expect(report.updatedQuestionEntries, 1);
      expect(report.updatedStarredQuestions, 1);

      final migratedRef = repo.questionEntries.value.first.imagePaths.first;
      expect(migratedRef, startsWith('kistas_media/'));
      expect(await File(repo.resolveMediaPath(migratedRef)).exists(), isTrue);
      expect(repo.isMistakePhotoStarred('q-legacy', migratedRef), isTrue);
      expect(repo.totalStarredPhotoCount, 2);
    });
  });

  group('SyncMetadataStore, LWW Merge & .kistas Archive', () {
    late Directory dirA;
    late Directory dirB;

    setUp(() async {
      dirA = await Directory.systemTemp.createTemp('kistas_merge_a_');
      dirB = await Directory.systemTemp.createTemp('kistas_merge_b_');
    });

    tearDown(() async {
      if (await dirA.exists()) await dirA.delete(recursive: true);
      if (await dirB.exists()) await dirB.delete(recursive: true);
    });

    test('resolves LWW conflicts and propagates deletion tombstones accurately', () async {
      SharedPreferences.setMockInitialValues({});
      final mediaA = await MediaStoreService.init(rootDirectory: dirA);
      final metaA = await SyncMetadataStore.init(rootDirectory: dirA);
      final repoA = await AppRepository.init(
        _IsolatedInMemoryDb(),
        mediaStore: mediaA,
        syncMeta: metaA,
      );

      final mediaB = await MediaStoreService.init(rootDirectory: dirB);
      final metaB = await SyncMetadataStore.init(rootDirectory: dirB);
      final repoB = await AppRepository.init(
        _IsolatedInMemoryDb(),
        mediaStore: mediaB,
        syncMeta: metaB,
      );

      // Shared initial topic created at t=1000
      const baseTopic = TopicSummary(
        id: 'topic-1',
        subject: 'Matematik',
        title: 'Türev',
        nextReview: '',
        summary: 'İlk özet',
      );
      await repoA.addUserTopic(baseTopic);
      await metaA.touch(SyncCollections.userTopics, 'topic-1', timestampMs: 1000);
      await repoB.addUserTopic(baseTopic);
      await metaB.touch(SyncCollections.userTopics, 'topic-1', timestampMs: 1000);

      // Shared question deleted on A at t=2500, still alive on B at t=1500
      final qDel = QuestionEntry(
        id: 'q-tombstone',
        bookName: 'Silinecek',
        subject: 'Fizik',
        topic: 'Optik',
        correct: 4,
        wrong: 1,
        blank: 0,
        minutes: 8,
        note: '',
        createdAt: DateTime(2026, 12, 10),
      );
      await repoA.addQuestionEntry(qDel);
      await metaA.touch(SyncCollections.questionEntries, 'q-tombstone', timestampMs: 1500);
      await repoB.addQuestionEntry(qDel);
      await metaB.touch(SyncCollections.questionEntries, 'q-tombstone', timestampMs: 1500);

      // A updates topic-1 at t=2000; B updates topic-1 at t=3000 (B should win)
      await repoA.updateUserTopic(baseTopic.copyWith(summary: 'A özeti'));
      await metaA.touch(SyncCollections.userTopics, 'topic-1', timestampMs: 2000);
      await repoB.updateUserTopic(baseTopic.copyWith(summary: 'B yeni özeti'));
      await metaB.touch(SyncCollections.userTopics, 'topic-1', timestampMs: 3000);

      // A deletes q-tombstone at t=2500
      await repoA.deleteQuestionEntry('q-tombstone');
      await metaA.tombstone(
        SyncCollections.questionEntries,
        'q-tombstone',
        timestampMs: 2500,
      );

      // Merge A -> B and B -> A
      final snapA = repoA.exportSyncSnapshot();
      final snapB = repoB.exportSyncSnapshot();

      await repoB.mergeRemoteSnapshot(snapA);
      await repoA.mergeRemoteSnapshot(snapB);

      // B's newer summary wins on both sides
      expect(repoA.userTopics.value.first.summary, 'B yeni özeti');
      expect(repoB.userTopics.value.first.summary, 'B yeni özeti');
      // A's deletion tombstone deletes q-tombstone on B too
      expect(repoA.questionEntries.value, isEmpty);
      expect(repoB.questionEntries.value, isEmpty);
    });

    test('exports and restores full .kistas ZIP archive with media and rejects zip-slip', () async {
      SharedPreferences.setMockInitialValues({});
      final mediaA = await MediaStoreService.init(rootDirectory: dirA);
      final metaA = await SyncMetadataStore.init(rootDirectory: dirA);
      final repoA = await AppRepository.init(
        _IsolatedInMemoryDb(),
        mediaStore: mediaA,
        syncMeta: metaA,
      );

      final imgRef = await mediaA.storeBytes(_kPngA, extension: 'png');
      await repoA.addStarredQuestion(
        StarredQuestion(
          id: 'star-zip-1',
          subject: 'Geometri',
          topic: 'Çemberde Uzunluk',
          imagePaths: [imgRef],
          createdAt: DateTime(2026, 12, 11),
        ),
      );
      await repoA.upsertExamProfile(
        const ExamProfile(name: 'KPSS Lisans', wrongPenalty: 0.25),
      );

      final zipBytes = await repoA.exportKistasArchiveBytes();
      expect(zipBytes.sublist(0, 4), [0x50, 0x4B, 0x03, 0x04]);

      // Restore into clean Device B
      SharedPreferences.setMockInitialValues({});
      final mediaB = await MediaStoreService.init(rootDirectory: dirB);
      final metaB = await SyncMetadataStore.init(rootDirectory: dirB);
      final repoB = await AppRepository.init(
        _IsolatedInMemoryDb(),
        mediaStore: mediaB,
        syncMeta: metaB,
      );

      await repoB.importKistasArchiveBytes(zipBytes);
      expect(repoB.starredQuestions.value.length, 1);
      final restoredRef = repoB.starredQuestions.value.first.imagePaths.first;
      expect(restoredRef, equals(imgRef));
      final restoredFile = File(repoB.resolveMediaPath(restoredRef));
      expect(await restoredFile.exists(), isTrue);
      expect(await restoredFile.readAsBytes(), equals(_kPngA));

      // Verify zip-slip archive is rejected
      final evilArchive = Archive()
        ..addFile(ArchiveFile('backup.json', 2, utf8.encode('{}')))
        ..addFile(ArchiveFile('kistas_media/../evil.png', _kPngA.length, _kPngA));
      final evilBytes = Uint8List.fromList(ZipEncoder().encode(evilArchive)!);
      await expectLater(
        () => repoB.importKistasArchiveBytes(evilBytes),
        throwsFormatException,
      );
    });
  });

  group('LanSyncService Loopback End-to-End', () {
    late Directory dirHost;
    late Directory dirClient;
    late LanSyncService hostSync;
    late LanSyncService clientSync;
    late AppRepository hostRepo;
    late AppRepository clientRepo;
    HttpOverrides? previousHttpOverrides;

    setUp(() async {
      previousHttpOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      dirHost = await Directory.systemTemp.createTemp('kistas_lan_host_');
      dirClient = await Directory.systemTemp.createTemp('kistas_lan_client_');

      SharedPreferences.setMockInitialValues({});
      final mediaHost = await MediaStoreService.init(rootDirectory: dirHost);
      final metaHost = await SyncMetadataStore.init(rootDirectory: dirHost);
      await metaHost.setDeviceName('Ev PC');
      hostRepo = await AppRepository.init(
        _IsolatedInMemoryDb(),
        mediaStore: mediaHost,
        syncMeta: metaHost,
      );

      final mediaClient = await MediaStoreService.init(rootDirectory: dirClient);
      final metaClient = await SyncMetadataStore.init(rootDirectory: dirClient);
      await metaClient.setDeviceName('Galaxy S20 FE');
      clientRepo = await AppRepository.init(
        _IsolatedInMemoryDb(),
        mediaStore: mediaClient,
        syncMeta: metaClient,
      );

      hostSync = LanSyncService(repository: hostRepo);
      clientSync = LanSyncService(repository: clientRepo);
    });

    tearDown(() async {
      await hostSync.dispose();
      await clientSync.dispose();
      HttpOverrides.global = previousHttpOverrides;
      if (await dirHost.exists()) await dirHost.delete(recursive: true);
      if (await dirClient.exists()) await dirClient.delete(recursive: true);
    });

    test('completes 6-digit PIN pairing, rejects bad HMAC/timestamp, and syncs deltas + media', () async {
      await hostSync.startServer(
        bindAddress: InternetAddress.loopbackIPv4,
        port: 0,
        enableDiscovery: false,
      );
      final port = hostSync.boundPort;
      expect(port, greaterThan(0));

      // 1. Unauthorized manifest request before pairing -> 401
      await expectLater(
        () => clientSync.fetchRemoteManifest(
          host: '127.0.0.1',
          port: port,
          secretOverride: 'wrong-secret',
        ),
        throwsA(
          isA<LanSyncException>().having((e) => e.statusCode, 'statusCode', 401),
        ),
      );

      // 2. Start PIN session on host; wrong PIN must fail with 401
      final session = hostSync.startPairingSession();
      final wrongPin = session.pin == '000000' ? '111111' : '000000';
      await expectLater(
        () => clientSync.pairWithHost(
          host: '127.0.0.1',
          port: port,
          pin: wrongPin,
        ),
        throwsA(
          isA<LanSyncException>().having((e) => e.statusCode, 'statusCode', 401),
        ),
      );

      // 3. Correct PIN succeeds and stores identical 256-bit sharedSecret on both devices
      final paired = await clientSync.pairWithHost(
        host: '127.0.0.1',
        port: port,
        pin: session.pin,
      );
      expect(paired.deviceName, 'Ev PC');
      expect(paired.sharedSecret.length, 64);
      expect(
        hostRepo.syncMeta.pairedPeer?.sharedSecret,
        equals(paired.sharedSecret),
      );

      // 4. Reject expired timestamp even with valid secret -> 401
      final rawClient = HttpClient();
      try {
        final req = await rawClient.getUrl(
          Uri.parse('http://127.0.0.1:$port/sync/manifest'),
        );
        final staleTs =
            ((DateTime.now().millisecondsSinceEpoch ~/ 1000) - 900).toString();
        final staleSig = LanSyncService.computeSignature(
          secret: paired.sharedSecret,
          method: 'GET',
          path: '/sync/manifest',
          timestamp: staleTs,
          bodyBytes: const [],
        );
        req.headers.set(LanSyncService.headerTimestamp, staleTs);
        req.headers.set(LanSyncService.headerAuth, staleSig);
        final resp = await req.close();
        expect(resp.statusCode, HttpStatus.unauthorized);
        await resp.drain<void>();
      } finally {
        rawClient.close(force: true);
      }

      // 5. Valid signed manifest returns 200
      final manifest = await clientSync.fetchRemoteManifest(
        host: '127.0.0.1',
        port: port,
      );
      expect(manifest['deviceName'], 'Ev PC');

      // 6. Seed distinct records + media on Host and Client + deletion tombstone
      final hostImgRef = await hostRepo.mediaStore.storeBytes(
        _kPngA,
        extension: 'png',
      );
      final clientImgRef = await clientRepo.mediaStore.storeBytes(
        _kPngB,
        extension: 'png',
      );

      await hostRepo.addQuestionEntry(
        QuestionEntry(
          id: 'q-from-pc',
          bookName: 'PC Deneme',
          subject: 'Geometri',
          topic: 'Üçgende Açıortay',
          correct: 10,
          wrong: 2,
          blank: 0,
          minutes: 18,
          note: 'Ctrl+V eklendi',
          createdAt: DateTime(2026, 12, 12, 10, 0),
          imagePaths: [hostImgRef],
        ),
      );
      await hostRepo.addMockExam(
        MockExam(
          id: 'exam-pc-1',
          title: 'KPSS Deneme 7',
          dateLabel: '12 Aralık',
          correct: 92,
          wrong: 23,
          blank: 5,
          totalNet: 86.25,
          minutes: 130,
          note: '',
          createdAt: DateTime(2026, 12, 12, 9, 0),
          examType: 'KPSS Lisans',
        ),
      );

      await clientRepo.addStarredQuestion(
        StarredQuestion(
          id: 'star-from-phone',
          subject: 'Matematik',
          topic: 'Parabol Tepe Noktası',
          imagePaths: [clientImgRef],
          createdAt: DateTime(2026, 12, 12, 11, 0),
        ),
      );
      await clientRepo.addScheduleBlock(
        const StudyScheduleBlock(
          id: 'blk-phone-1',
          weekday: DateTime.saturday,
          subject: 'Tarih',
          topic: 'Kurtuluş Savaşı',
          startTime: '14:30',
        ),
      );

      // 7. Run full two-way sync
      final outcome = await clientSync.syncWithPeer(
        hostOverride: '127.0.0.1',
        portOverride: port,
        allowDiscovery: false,
      );
      expect(outcome.uploadedMedia, 1);
      expect(outcome.downloadedMedia, 1);

      // Verify both devices converged with records AND binary photos
      expect(
        clientRepo.questionEntries.value.any((q) => q.id == 'q-from-pc'),
        isTrue,
      );
      expect(
        clientRepo.mockExams.value.any((e) => e.id == 'exam-pc-1'),
        isTrue,
      );
      expect(
        hostRepo.starredQuestions.value.any((s) => s.id == 'star-from-phone'),
        isTrue,
      );
      expect(
        hostRepo.weeklySchedule.value.any((b) => b.id == 'blk-phone-1'),
        isTrue,
      );

      final hostPhotoOnClient = File(clientRepo.resolveMediaPath(hostImgRef));
      final clientPhotoOnHost = File(hostRepo.resolveMediaPath(clientImgRef));
      expect(await hostPhotoOnClient.exists(), isTrue);
      expect(await hostPhotoOnClient.readAsBytes(), equals(_kPngA));
      expect(await clientPhotoOnHost.exists(), isTrue);
      expect(await clientPhotoOnHost.readAsBytes(), equals(_kPngB));

      // 8. Delete block on Host -> sync -> block disappears on Client
      await hostRepo.deleteScheduleBlock('blk-phone-1');
      await clientSync.syncWithPeer(
        hostOverride: '127.0.0.1',
        portOverride: port,
        allowDiscovery: false,
      );
      expect(
        clientRepo.weeklySchedule.value.any((b) => b.id == 'blk-phone-1'),
        isFalse,
      );
    });

    test('builds, parses, and pairs via kistas://pair QR URI with multi-IP failover', () async {
      await hostSync.startServer(
        bindAddress: InternetAddress.loopbackIPv4,
        port: 0,
        enableDiscovery: false,
      );
      final port = hostSync.boundPort;
      final session = hostSync.startPairingSession();

      // Build QR URI with an unreachable decoy LAN IP first + reachable loopback second
      final qrUri = hostSync.buildPairingUri(
        session: session,
        ipsOverride: const ['192.0.2.99', '127.0.0.1'],
      );
      expect(qrUri, startsWith('kistas://pair?'));

      final parsed = LanSyncService.parsePairingUri(qrUri);
      expect(parsed, isNotNull);
      expect(parsed!.ips, ['192.0.2.99', '127.0.0.1']);
      expect(parsed.port, port);
      expect(parsed.pin, session.pin);
      expect(parsed.deviceName, 'Ev PC');

      // Malformed URIs must be rejected cleanly
      expect(LanSyncService.parsePairingUri('https://example.com'), isNull);
      expect(
        LanSyncService.parsePairingUri('kistas://pair?ips=127.0.0.1&port=45872&pin=123'),
        isNull,
      );
      expect(
        LanSyncService.parsePairingUri('kistas://pair?port=45872&pin=123456'),
        isNull,
      );

      // Pair directly from QR URI (parallel probe resolves 127.0.0.1 despite decoy IP)
      final paired = await clientSync.pairFromUri(
        qrUri,
        allowDiscoveryFallback: false,
      );
      expect(paired.deviceName, 'Ev PC');
      expect(paired.lastHost, '127.0.0.1');
      expect(paired.lastPort, port);
      expect(
        hostRepo.syncMeta.pairedPeer?.sharedSecret,
        equals(paired.sharedSecret),
      );
    });

    testWidgets('PcSyncScreen renders QR pairing UI cleanly in light and dark Atölye Kâğıdı themes', (tester) async {
      hostSync.startPairingSession();
      await tester.pumpWidget(
        AppRepositoryScope(
          repository: hostRepo,
          lanSync: hostSync,
          child: ValueListenableBuilder<String>(
            valueListenable: hostRepo.themeKey,
            builder: (_, key, _) => MaterialApp(
              theme: buildAppTheme(key),
              home: const PcSyncScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('PC ↔ Telefon Senkron'), findsOneWidget);
      expect(find.text('QR Kod & PIN ile Eşleştir'), findsOneWidget);
      expect(find.text('Bu Cihaz'), findsOneWidget);
      expect(find.byType(KistasQrCode), findsOneWidget);

      await hostRepo.setTheme('night');
      await tester.pumpAndSettle();
      expect(find.text('PC ↔ Telefon Senkron'), findsOneWidget);
      expect(find.byType(KistasQrCode), findsOneWidget);

      hostSync.cancelPairingSession();
      await tester.pump();
    });
  });

  group('Ad-Free In-App Video Player', () {
    test('parses YouTube watch/shorts/youtu.be/playlist/timestamp, Vimeo, and blocks ad URLs', () {
      final yt = VideoUrlParser.parse(
        'https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=1m35s&list=PL123',
      );
      expect(yt, isNotNull);
      expect(yt!.isYouTube, isTrue);
      expect(yt.videoId, 'dQw4w9WgXcQ');
      expect(yt.startSeconds, 95);
      expect(yt.playlistId, 'PL123');
      expect(yt.embedUrl, contains('youtube-nocookie.com/embed/dQw4w9WgXcQ'));
      expect(yt.embedUrl, contains('start=95'));
      expect(yt.embedUrl, contains('list=PL123'));
      expect(yt.headers['Referer'], 'https://www.youtube-nocookie.com/');

      final shortYt = VideoUrlParser.parse('https://youtu.be/jfKfPfyJRdk?t=42');
      expect(shortYt, isNotNull);
      expect(shortYt!.videoId, 'jfKfPfyJRdk');
      expect(shortYt.startSeconds, 42);

      final ytShorts =
          VideoUrlParser.parse('https://www.youtube.com/shorts/jfKfPfyJRdk');
      expect(ytShorts, isNotNull);
      expect(ytShorts!.videoId, 'jfKfPfyJRdk');

      final vimeo = VideoUrlParser.parse('https://vimeo.com/123456789');
      expect(vimeo, isNotNull);
      expect(vimeo!.isVimeo, isTrue);
      expect(vimeo.embedUrl, contains('player.vimeo.com/video/123456789'));

      // Unsafe schemes rejected
      expect(VideoUrlParser.parse('javascript:alert(1)'), isNull);
      expect(VideoUrlParser.parse(''), isNull);

      // Ad URL blocking
      expect(
        VideoUrlParser.isBlockedAdUrl(
          Uri.parse('https://googleads.g.doubleclick.net/pagead/id'),
        ),
        isTrue,
      );
      expect(
        VideoUrlParser.isBlockedAdUrl(
          Uri.parse('https://www.youtube.com/youtubei/v1/player/ad_break'),
        ),
        isTrue,
      );
      expect(
        VideoUrlParser.isBlockedAdUrl(
          Uri.parse('https://www.youtube-nocookie.com/embed/jfKfPfyJRdk'),
        ),
        isFalse,
      );
    });

    testWidgets('InAppVideoPlayerScreen renders cleanly on Desktop and Mobile', (tester) async {
      addTearDown(tester.view.reset);
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1280, 800);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme('paper'),
          home: const InAppVideoPlayerScreen(
            rawUrl: 'https://www.youtube.com/watch?v=jfKfPfyJRdk',
            title: 'Türev Konu Anlatımı',
            subtitle: 'Matematik',
            note: '12:30 ekstremum noktaları tekrar et.',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Türev Konu Anlatımı'), findsWidgets);
      expect(find.text('Reklamsız Odak'), findsOneWidget);
      expect(find.text('Ders Notu'), findsOneWidget);

      tester.view.physicalSize = const Size(412, 915);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme('night'),
          home: const InAppVideoPlayerScreen(
            rawUrl: 'https://www.youtube.com/watch?v=jfKfPfyJRdk',
            title: 'Türev Konu Anlatımı',
            subtitle: 'Matematik',
            note: '12:30 ekstremum noktaları tekrar et.',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Reklamsız Odak'), findsOneWidget);
      expect(find.text('Oynatma Hızı'), findsOneWidget);
      expect(find.text('Ders Notu'), findsOneWidget);
    });
  });
}
