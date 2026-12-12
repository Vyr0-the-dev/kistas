import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/media_store_service.dart';
import '../sync/lan_sync_service.dart';
import '../sync/sync_metadata_store.dart';
import '../theme/app_colors.dart';
import '../data/database_service.dart';
import '../data/entities/flashcard_entity.dart';
import '../data/entities/mock_exam_entity.dart';
import '../data/entities/notification_entity.dart';
import '../data/entities/question_entity.dart';
import '../data/entities/topic_entity.dart';
import '../data/exam_presets.dart';
import '../models/app_notification.dart';
import '../models/exam_profile.dart';
import '../models/flashcard.dart';
import '../models/mock_exam.dart';
import '../models/question_entry.dart';
import '../models/starred_question.dart';
import '../models/study_schedule_block.dart';
import '../models/topic_summary.dart';

const _dailyGoalKey = 'daily_goal';
const _geminiApiKey = 'gemini_api_key';
const _geminiModel = 'gemini_model';
const _aiGoalCadenceKey = 'ai_goal_cadence';
const _aiNotificationsEnabledKey = 'ai_notifications_enabled';
const _aiGoalTargetsKey = 'ai_goal_targets';
const _aiGoalUpdatedAtKey = 'ai_goal_updated_at';
const _aiProgramLastKey = 'ai_program_last';
const _aiProgramUpdatedAtKey = 'ai_program_updated_at';
const _reminderEnabledKey = 'reminder_enabled';
const _reminderTimeKey = 'reminder_time';
const _reminderLastShownKey = 'reminder_last_shown';
const _weeklyPlanEnabledKey = 'weekly_plan_enabled';
const _weeklyPlanTimeKey = 'weekly_plan_time';
const _weeklyPlanWeekdayKey = 'weekly_plan_weekday';
const _themeKey = 'theme_key_v2';
const _examDateKey = 'exam_date';
const _examProfilesKey = 'exam_profiles_v1';
const _weeklyScheduleKey = 'weekly_schedule_v1';
const _flashcardProgressKey = 'flashcard_progress_v1';
const _mockExamMetaKey = 'mock_exam_meta_v1';
const _userNameKey = 'user_name_v1';
const _catalogInitializedKey = 'catalog_initialized_v2';
const _starredQuestionsKey = 'starred_questions_v1';
const _starredMistakeKeysKey = 'starred_mistake_keys_v1';

class AppRepository {
  static int _customTopicSeq = 0;
  static int _scheduleBlockSeq = 0;

  AppRepository._(this._prefs, this._db, this.mediaStore, this.syncMeta)
      : questionEntries = ValueNotifier<List<QuestionEntry>>([]),
        mockExams = ValueNotifier<List<MockExam>>([]),
        flashcards = ValueNotifier<Map<String, List<Flashcard>>>({}),
        userTopics = ValueNotifier<List<TopicSummary>>([]),
        customTopics = ValueNotifier<Map<String, TopicSummary>>({}),
        examProfiles = ValueNotifier<List<ExamProfile>>([]),
        weeklySchedule = ValueNotifier<List<StudyScheduleBlock>>([]),
        starredQuestions = ValueNotifier<List<StarredQuestion>>([]),
        starredMistakeKeys = ValueNotifier<Set<String>>({}),
        userName = ValueNotifier<String>(''),
        dailyGoal = ValueNotifier<int>(50),
        aiRequestCountToday = ValueNotifier<int>(0),
        geminiApiKey = ValueNotifier<String>(''),
        geminiModel = ValueNotifier<String>(''),
        themeKey = ValueNotifier<String>(AppColors.defaultThemeKey),
        examDate = ValueNotifier<DateTime>(DateTime.now().add(const Duration(days: 90))),
        aiGoalCadence = ValueNotifier<String>('daily'),
        aiNotificationsEnabled = ValueNotifier<bool>(false),
        aiGoalTargets = ValueNotifier<Map<String, int>>({}),
        aiGoalUpdatedAt = ValueNotifier<DateTime?>(null),
        aiProgramLast = ValueNotifier<String?>(null),
        aiProgramUpdatedAt = ValueNotifier<DateTime?>(null),
        notifications = ValueNotifier<List<AppNotification>>([]),
        reminderEnabled = ValueNotifier<bool>(false),
        reminderTime = ValueNotifier<String>('20:00'),
        reminderLastShown = ValueNotifier<DateTime?>(null),
        weeklyPlanEnabled = ValueNotifier<bool>(false),
        weeklyPlanTime = ValueNotifier<String>('09:00'),
        weeklyPlanWeekday = ValueNotifier<int>(DateTime.monday),
        focusRemaining = ValueNotifier<int>(25 * 60),
        focusRunning = ValueNotifier<bool>(false);

  final SharedPreferences _prefs;
  final DatabaseService _db;
  final MediaStoreService mediaStore;
  final SyncMetadataStore syncMeta;

  final ValueNotifier<List<QuestionEntry>> questionEntries;
  final ValueNotifier<List<MockExam>> mockExams;
  final ValueNotifier<Map<String, List<Flashcard>>> flashcards;
  final ValueNotifier<List<TopicSummary>> userTopics;
  final ValueNotifier<Map<String, TopicSummary>> customTopics;
  final ValueNotifier<List<ExamProfile>> examProfiles;
  final ValueNotifier<List<StudyScheduleBlock>> weeklySchedule;
  final ValueNotifier<List<StarredQuestion>> starredQuestions;
  final ValueNotifier<Set<String>> starredMistakeKeys;
  final ValueNotifier<String> userName;
  final ValueNotifier<int> dailyGoal;
  final ValueNotifier<int> aiRequestCountToday;
  final ValueNotifier<String> geminiApiKey;
  final ValueNotifier<String> geminiModel;
  final ValueNotifier<String> themeKey;
  final ValueNotifier<DateTime> examDate;
  final ValueNotifier<String> aiGoalCadence;
  final ValueNotifier<bool> aiNotificationsEnabled;
  final ValueNotifier<Map<String, int>> aiGoalTargets;
  final ValueNotifier<DateTime?> aiGoalUpdatedAt;
  final ValueNotifier<String?> aiProgramLast;
  final ValueNotifier<DateTime?> aiProgramUpdatedAt;
  final ValueNotifier<List<AppNotification>> notifications;
  final ValueNotifier<bool> reminderEnabled;
  final ValueNotifier<String> reminderTime;
  final ValueNotifier<DateTime?> reminderLastShown;
  final ValueNotifier<bool> weeklyPlanEnabled;
  final ValueNotifier<String> weeklyPlanTime;
  final ValueNotifier<int> weeklyPlanWeekday;
  final ValueNotifier<int> focusRemaining;
  final ValueNotifier<bool> focusRunning;

  Map<String, Map<String, dynamic>> _flashcardMeta = {};
  Map<String, Map<String, String>> _mockExamMeta = {};

  static Future<AppRepository> init(
    DatabaseService db, {
    MediaStoreService? mediaStore,
    SyncMetadataStore? syncMeta,
    bool runLegacyMediaMigration = true,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final resolvedMedia = mediaStore ?? await MediaStoreService.init();
    final resolvedSyncMeta = syncMeta ??
        await SyncMetadataStore.init(
          rootDirectory: resolvedMedia.isEphemeralTestFallback
              ? null
              : resolvedMedia.rootDirectory,
          inMemoryOnly: resolvedMedia.isEphemeralTestFallback,
        );
    final repo = AppRepository._(prefs, db, resolvedMedia, resolvedSyncMeta);
    await repo._load();
    if (runLegacyMediaMigration) {
      await repo.migrateLegacyMediaPaths();
    }
    await repo._seedMissingSyncMetadata();
    return repo;
  }

  String resolveMediaPath(String ref) => mediaStore.resolvePath(ref);

  String toRelativeMediaRef(String path) => mediaStore.toRelativeRef(path);

  List<String> _normalizeImageRefs(List<String> paths) {
    return paths
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .map(mediaStore.toRelativeRef)
        .toList(growable: false);
  }

  static String _profileSyncId(String name) => name.trim().toLowerCase();

  Future<MediaMigrationResult> migrateLegacyMediaPaths() async {
    var migratedFiles = 0;
    var updatedQuestions = 0;
    var updatedStarred = 0;
    var updatedSchedule = 0;
    var normalizedKeyCount = 0;
    final pathRenameMap = <String, String>{};

    final nextQuestions = <QuestionEntry>[];
    var questionsChanged = false;
    for (final entry in questionEntries.value) {
      if (entry.imagePaths.isEmpty) {
        nextQuestions.add(entry);
        continue;
      }
      final res = await mediaStore.migratePathList(entry.imagePaths);
      if (res.changed) {
        for (var i = 0; i < entry.imagePaths.length && i < res.paths.length; i++) {
          pathRenameMap[entry.imagePaths[i]] = res.paths[i];
          pathRenameMap[MediaStoreService.mediaBaseName(entry.imagePaths[i])] =
              res.paths[i];
        }
        final updated = entry.copyWith(imagePaths: res.paths);
        await _db.addQuestion(_mapToQuestionEntity(updated));
        nextQuestions.add(updated);
        migratedFiles += res.migratedCount;
        updatedQuestions += 1;
        questionsChanged = true;
      } else {
        nextQuestions.add(entry);
      }
    }
    if (questionsChanged) {
      await _refreshQuestions();
    }

    final nextStarred = <StarredQuestion>[];
    var starredChanged = false;
    for (final item in starredQuestions.value) {
      final res = await mediaStore.migratePathList(item.imagePaths);
      if (res.changed) {
        nextStarred.add(item.copyWith(imagePaths: res.paths));
        migratedFiles += res.migratedCount;
        updatedStarred += 1;
        starredChanged = true;
      } else {
        nextStarred.add(item);
      }
    }
    if (starredChanged) {
      await _saveStarredQuestions(nextStarred, touchSync: false);
    }

    final nextSchedule = <StudyScheduleBlock>[];
    var scheduleChanged = false;
    for (final block in weeklySchedule.value) {
      if (block.imagePaths.isEmpty) {
        nextSchedule.add(block);
        continue;
      }
      final res = await mediaStore.migratePathList(block.imagePaths);
      if (res.changed) {
        nextSchedule.add(block.copyWith(imagePaths: res.paths));
        migratedFiles += res.migratedCount;
        updatedSchedule += 1;
        scheduleChanged = true;
      } else {
        nextSchedule.add(block);
      }
    }
    if (scheduleChanged) {
      await _saveWeeklySchedule(nextSchedule, touchSync: false);
    }

    final currentKeys = starredMistakeKeys.value;
    if (currentKeys.isNotEmpty) {
      final normalizedKeys = <String>{};
      for (final rawKey in currentKeys) {
        var working = rawKey;
        final sep = rawKey.indexOf('::');
        if (sep > 0) {
          final entryId = rawKey.substring(0, sep);
          final oldPath = rawKey.substring(sep + 2);
          final remapped = pathRenameMap[oldPath] ?? oldPath;
          working = SyncMetadataStore.canonicalMistakePhotoKey(entryId, remapped);
        } else {
          working = SyncMetadataStore.normalizeStarredMistakeKey(rawKey);
        }
        if (working != rawKey) normalizedKeyCount += 1;
        normalizedKeys.add(working);
      }
      if (normalizedKeyCount > 0 || normalizedKeys.length != currentKeys.length) {
        await _saveStarredMistakeKeys(normalizedKeys, touchSync: false);
      }
    }

    return MediaMigrationResult(
      migratedFiles: migratedFiles,
      updatedQuestionEntries: updatedQuestions,
      updatedStarredQuestions: updatedStarred,
      updatedScheduleBlocks: updatedSchedule,
      normalizedStarredKeys: normalizedKeyCount,
    );
  }

  Future<void> _seedMissingSyncMetadata() async {
    await syncMeta.ensureKnownRecords(
      SyncCollections.questionEntries,
      questionEntries.value.map((e) => e.id),
      persist: false,
    );
    await syncMeta.ensureKnownRecords(
      SyncCollections.mockExams,
      mockExams.value.map((e) => e.id),
      persist: false,
    );
    await syncMeta.ensureKnownRecords(
      SyncCollections.userTopics,
      userTopics.value.map((e) => e.id),
      persist: false,
    );
    await syncMeta.ensureKnownRecords(
      SyncCollections.flashcards,
      flashcards.value.values.expand((list) => list.map((c) => c.id)),
      persist: false,
    );
    await syncMeta.ensureKnownRecords(
      SyncCollections.examProfiles,
      examProfiles.value.map((e) => _profileSyncId(e.name)),
      persist: false,
    );
    await syncMeta.ensureKnownRecords(
      SyncCollections.weeklySchedule,
      weeklySchedule.value.map((e) => e.id),
      persist: false,
    );
    await syncMeta.ensureKnownRecords(
      SyncCollections.starredQuestions,
      starredQuestions.value.map((e) => e.id),
      persist: false,
    );
    await syncMeta.ensureKnownRecords(
      SyncCollections.notifications,
      notifications.value.map((e) => e.id),
      persist: false,
    );
    await syncMeta.save();
  }

  List<TopicSummary> get topics => userTopics.value;

  List<String> get availableTags {
    final set = <String>{};
    for (final t in userTopics.value) {
      if (t.tag.trim().isNotEmpty) set.add(t.tag.trim());
    }
    for (final p in examProfiles.value) {
      if (p.name.trim().isNotEmpty) set.add(p.name.trim());
    }
    final list = set.toList()..sort();
    return list;
  }

  List<String> subjectsForTag(String? tag) {
    final normalized = (tag == null || tag == 'Tümü' || tag.trim().isEmpty)
        ? null
        : tag.trim().toLowerCase();
    final subjects = <String>{};
    for (final t in userTopics.value) {
      if (normalized == null || t.tag.trim().toLowerCase() == normalized) {
        if (t.subject.trim().isNotEmpty) subjects.add(t.subject.trim());
      }
    }
    final list = subjects.toList()..sort();
    return list;
  }

  // --- TOPICS & CURRICULUM ---

  Future<void> addUserTopic(TopicSummary topic) async {
    await _prefs.setBool(_catalogInitializedKey, true);
    await _db.saveTopic(_mapToTopicEntity(topic));
    await syncMeta.touch(SyncCollections.userTopics, topic.id);
    await _ensureProfileExists(topic.tag);
    await _refreshTopics();
  }

  Future<void> addUserTopics(List<TopicSummary> newTopics) async {
    if (newTopics.isEmpty) return;
    await _prefs.setBool(_catalogInitializedKey, true);
    final entities = newTopics.map(_mapToTopicEntity).toList();
    await _db.saveTopics(entities);
    await syncMeta.touchAll(
      SyncCollections.userTopics,
      newTopics.map((e) => e.id),
    );
    final tags = newTopics.map((e) => e.tag).toSet();
    for (final tag in tags) {
      await _ensureProfileExists(tag);
    }
    await _refreshTopics();
  }

  Future<void> updateUserTopic(TopicSummary topic) async {
    await _db.saveTopic(_mapToTopicEntity(topic));
    await syncMeta.touch(SyncCollections.userTopics, topic.id);
    await _ensureProfileExists(topic.tag);
    await _refreshTopics();
  }

  Future<void> deleteUserTopic(String id) async {
    await _prefs.setBool(_catalogInitializedKey, true);
    await _db.deleteTopic(id);
    await syncMeta.tombstone(SyncCollections.userTopics, id);
    await _refreshTopics();
  }

  Future<void> deleteUserTopics(List<String> ids) async {
    if (ids.isEmpty) return;
    await _prefs.setBool(_catalogInitializedKey, true);
    await _db.deleteTopicsByIds(ids);
    await syncMeta.tombstoneAll(SyncCollections.userTopics, ids);
    await _refreshTopics();
  }

  Future<void> bulkUpdateUserTopics(List<TopicSummary> updatedList) async {
    if (updatedList.isEmpty) return;
    final entities = updatedList.map(_mapToTopicEntity).toList();
    await _db.saveTopics(entities);
    await syncMeta.touchAll(
      SyncCollections.userTopics,
      updatedList.map((e) => e.id),
    );
    await _refreshTopics();
  }

  Future<void> clearTopicNotes(String topicId) async {
    final index = userTopics.value.indexWhere((t) => t.id == topicId);
    if (index == -1) return;
    final cleared = userTopics.value[index].copyWith(
      summary: '',
      notes: const [],
      aiInsights: const [],
    );
    await updateUserTopic(cleared);
  }

  Future<int> importExamPreset(
    ExamPreset preset, {
    Set<String>? selectedSubjects,
  }) async {
    final incoming = preset.toTopicSummaries(selectedSubjects: selectedSubjects);
    final existingKeys = userTopics.value
        .map((t) => _topicIdentityKey(t.tag, t.subject, t.title))
        .toSet();
    final uniqueToAdd = <TopicSummary>[];
    for (final topic in incoming) {
      final key = _topicIdentityKey(topic.tag, topic.subject, topic.title);
      if (existingKeys.add(key)) {
        uniqueToAdd.add(topic);
      }
    }

    await _ensureProfileExists(
      preset.name,
      defaultWrongPenalty: preset.defaultWrongPenalty,
    );

    if (uniqueToAdd.isNotEmpty) {
      await addUserTopics(uniqueToAdd);
    } else {
      await _prefs.setBool(_catalogInitializedKey, true);
    }
    return uniqueToAdd.length;
  }

  /// Synchronizes an exam preset's loaded subjects with [selectedSubjects].
  /// Removes preset subjects that were unchecked, adds any missing topics for
  /// newly selected subjects, and removes the preset's exam profile if no
  /// topics remain under its tag. Past question and mock exam logs are kept.
  Future<({int added, int removed})> syncExamPresetSubjects(
    ExamPreset preset, {
    required Set<String> selectedSubjects,
  }) async {
    final normalizedTag = preset.name.trim().toLowerCase();
    final normalizedSelected =
        selectedSubjects.map((s) => s.trim().toLowerCase()).toSet();
    final normalizedPresetSubjects =
        preset.subjects.keys.map((s) => s.trim().toLowerCase()).toSet();

    final idsToRemove = userTopics.value
        .where((t) {
          if (t.tag.trim().toLowerCase() != normalizedTag) return false;
          final subjectKey = t.subject.trim().toLowerCase();
          return normalizedPresetSubjects.contains(subjectKey) &&
              !normalizedSelected.contains(subjectKey);
        })
        .map((t) => t.id)
        .toList();

    if (idsToRemove.isNotEmpty) {
      await deleteUserTopics(idsToRemove);
    }

    var addedCount = 0;
    if (selectedSubjects.isNotEmpty) {
      addedCount = await importExamPreset(
        preset,
        selectedSubjects: selectedSubjects,
      );
    } else {
      final hasRemainingTopics = userTopics.value.any(
        (t) => t.tag.trim().toLowerCase() == normalizedTag,
      );
      if (!hasRemainingTopics) {
        await deleteExamProfile(preset.name);
      }
    }

    return (added: addedCount, removed: idsToRemove.length);
  }

  /// Removes all subjects belonging to [preset] from the user's curriculum.
  Future<int> removeExamPreset(ExamPreset preset) async {
    final result = await syncExamPresetSubjects(
      preset,
      selectedSubjects: const <String>{},
    );
    return result.removed;
  }

  Future<int> addCourseTopics({
    required String subject,
    required List<String> topicTitles,
    String tag = 'Genel',
    int importance = 3,
  }) async {
    final cleanSubject = subject.trim();
    if (cleanSubject.isEmpty) return 0;
    final cleanTag = tag.trim().isEmpty ? 'Genel' : tag.trim();
    final cleanedTitles = topicTitles
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final effectiveTitles =
        cleanedTitles.isEmpty ? <String>['Genel Çalışma'] : cleanedTitles;

    final existingKeys = userTopics.value
        .map((t) => _topicIdentityKey(t.tag, t.subject, t.title))
        .toSet();
    final now = DateTime.now().microsecondsSinceEpoch;
    final toAdd = <TopicSummary>[];

    for (var i = 0; i < effectiveTitles.length; i++) {
      final title = effectiveTitles[i];
      final key = _topicIdentityKey(cleanTag, cleanSubject, title);
      if (existingKeys.add(key)) {
        toAdd.add(
          TopicSummary(
            id: 'custom-$now-${++_customTopicSeq}-$i',
            subject: cleanSubject,
            title: title,
            nextReview: '',
            importance: importance.clamp(1, 5),
            tag: cleanTag,
          ),
        );
      }
    }

    if (toAdd.isNotEmpty) {
      await addUserTopics(toAdd);
    }
    return toAdd.length;
  }

  Future<void> renameSubject({
    required String oldSubject,
    required String newSubject,
    String? tag,
  }) async {
    final trimmedNew = newSubject.trim();
    if (trimmedNew.isEmpty || trimmedNew == oldSubject) return;

    final updatedTopics = userTopics.value
        .where((t) =>
            t.subject == oldSubject && (tag == null || t.tag == tag))
        .map((t) => t.copyWith(subject: trimmedNew))
        .toList();
    if (updatedTopics.isNotEmpty) {
      await bulkUpdateUserTopics(updatedTopics);
    }

    final touchedScheduleIds = <String>[];
    final updatedSchedule = weeklySchedule.value.map((b) {
      final matchesTag = tag == null || b.tag == tag;
      if (b.subject == oldSubject && matchesTag) {
        touchedScheduleIds.add(b.id);
        return b.copyWith(subject: trimmedNew);
      }
      return b;
    }).toList();
    await _saveWeeklySchedule(updatedSchedule, touchedIds: touchedScheduleIds);
  }

  Future<int> deleteSubject(String subject, {String? tag}) async {
    final normalizedSubject = subject.trim().toLowerCase();
    final normalizedTag = tag?.trim().toLowerCase();
    final matchingTopics = userTopics.value
        .where(
          (t) =>
              t.subject.trim().toLowerCase() == normalizedSubject &&
              (normalizedTag == null ||
                  t.tag.trim().toLowerCase() == normalizedTag),
        )
        .toList();
    if (matchingTopics.isEmpty) return 0;

    final affectedTags = matchingTopics.map((t) => t.tag).toSet();
    await deleteUserTopics(matchingTopics.map((t) => t.id).toList());

    for (final affectedTag in affectedTags) {
      final normTag = affectedTag.trim().toLowerCase();
      final hasRemaining = userTopics.value.any(
        (t) => t.tag.trim().toLowerCase() == normTag,
      );
      if (!hasRemaining) {
        await deleteExamProfile(affectedTag);
      }
    }
    return matchingTopics.length;
  }

  Future<void> _refreshTopics() async {
    final entities = await _db.getAllTopics();
    if (entities.isNotEmpty && !(_prefs.getBool(_catalogInitializedKey) ?? false)) {
      await _prefs.setBool(_catalogInitializedKey, true);
    }
    userTopics.value = entities.map(_mapFromTopicEntity).toList();
    customTopics.value = {for (final t in userTopics.value) t.id: t};
  }

  String _topicIdentityKey(String tag, String subject, String title) {
    return '${tag.trim().toLowerCase()}|${subject.trim().toLowerCase()}|${title.trim().toLowerCase()}';
  }

  // --- EXAM PROFILES ---

  ExamProfile? profileForTag(String tag) {
    final target = tag.trim().toLowerCase();
    for (final profile in examProfiles.value) {
      if (profile.name.trim().toLowerCase() == target) {
        return profile;
      }
    }
    return null;
  }

  double wrongPenaltyForTag(String tag) {
    return profileForTag(tag)?.wrongPenalty ?? 0.25;
  }

  double calculateNet(int correct, int wrong, {String tag = 'Genel'}) {
    final penalty = wrongPenaltyForTag(tag);
    return correct - (wrong * penalty);
  }

  Future<void> _ensureProfileExists(
    String tag, {
    double defaultWrongPenalty = 0.25,
  }) async {
    final trimmed = tag.trim();
    if (trimmed.isEmpty) return;
    if (profileForTag(trimmed) != null) return;
    final updated = [
      ...examProfiles.value,
      ExamProfile(name: trimmed, wrongPenalty: defaultWrongPenalty),
    ];
    await _saveExamProfiles(updated);
    await syncMeta.touch(SyncCollections.examProfiles, _profileSyncId(trimmed));
  }

  Future<void> upsertExamProfile(ExamProfile profile) async {
    final trimmedName = profile.name.trim();
    if (trimmedName.isEmpty) return;
    final normalized = profile.copyWith(name: trimmedName);
    final list = [...examProfiles.value];
    final idx = list.indexWhere(
      (p) => p.name.trim().toLowerCase() == trimmedName.toLowerCase(),
    );
    if (idx >= 0) {
      list[idx] = normalized;
    } else {
      list.add(normalized);
    }
    await _saveExamProfiles(list);
    await syncMeta.touch(
      SyncCollections.examProfiles,
      _profileSyncId(trimmedName),
    );
  }

  Future<void> renameExamProfile(String oldName, String newName) async {
    final cleanNew = newName.trim();
    if (cleanNew.isEmpty || cleanNew == oldName) return;

    final topicsToUpdate = userTopics.value
        .where((t) => t.tag == oldName)
        .map((t) => t.copyWith(tag: cleanNew))
        .toList();
    if (topicsToUpdate.isNotEmpty) {
      await bulkUpdateUserTopics(topicsToUpdate);
    }

    final profiles = [...examProfiles.value];
    final oldIdx = profiles.indexWhere(
      (p) => p.name.trim().toLowerCase() == oldName.trim().toLowerCase(),
    );
    final newIdx = profiles.indexWhere(
      (p) => p.name.trim().toLowerCase() == cleanNew.toLowerCase(),
    );
    if (oldIdx >= 0) {
      final moved = profiles[oldIdx].copyWith(name: cleanNew);
      profiles.removeAt(oldIdx);
      if (newIdx == -1) {
        profiles.add(moved);
      }
      await _saveExamProfiles(profiles);
      await syncMeta.tombstone(
        SyncCollections.examProfiles,
        _profileSyncId(oldName),
        persist: false,
      );
      await syncMeta.touch(
        SyncCollections.examProfiles,
        _profileSyncId(cleanNew),
      );
    }

    final changedIds = <String>[];
    final updatedSchedule = weeklySchedule.value.map((b) {
      if (b.tag == oldName) {
        changedIds.add(b.id);
        return b.copyWith(tag: cleanNew);
      }
      return b;
    }).toList();
    await _saveWeeklySchedule(
      updatedSchedule,
      touchedIds: changedIds,
    );
  }

  Future<void> deleteExamProfile(String name) async {
    final updated = examProfiles.value
        .where((p) => p.name.trim().toLowerCase() != name.trim().toLowerCase())
        .toList();
    await _saveExamProfiles(updated);
    await syncMeta.tombstone(
      SyncCollections.examProfiles,
      _profileSyncId(name),
    );
  }

  Future<void> _saveExamProfiles(List<ExamProfile> profiles) async {
    examProfiles.value = profiles;
    await _prefs.setString(
      _examProfilesKey,
      jsonEncode(profiles.map((e) => e.toJson()).toList()),
    );
  }

  // --- WEEKLY STUDY SCHEDULE ---

  List<StudyScheduleBlock> scheduleForWeek(DateTime weekMonday) {
    final normalized = StudyScheduleBlock.mondayOf(weekMonday);
    return weeklySchedule.value
        .where((b) => b.occursInWeek(normalized))
        .toList();
  }

  List<StudyScheduleBlock> scheduleForDay(
    int weekday, {
    DateTime? weekMonday,
  }) {
    final resolvedMonday =
        StudyScheduleBlock.mondayOf(weekMonday ?? DateTime.now());
    final dayBlocks = weeklySchedule.value
        .where((b) => b.occursOnDay(resolvedMonday, weekday))
        .toList();
    dayBlocks.sort((a, b) {
      final orderCmp = a.sortOrder.compareTo(b.sortOrder);
      if (orderCmp != 0) return orderCmp;
      return a.startTime.compareTo(b.startTime);
    });
    return dayBlocks;
  }

  Future<void> addScheduleBlock(StudyScheduleBlock block) async {
    final anchorMonday = StudyScheduleBlock.parseWeekKey(block.startWeekKey) ??
        StudyScheduleBlock.mondayOf(DateTime.now());
    final dayCount =
        scheduleForDay(block.weekday, weekMonday: anchorMonday).length;
    final indexed = block.copyWith(
      sortOrder: dayCount,
      imagePaths: _normalizeImageRefs(block.imagePaths),
    );
    await _saveWeeklySchedule(
      [...weeklySchedule.value, indexed],
      touchedIds: [indexed.id],
    );
  }

  Future<int> copyScheduleBlockToDays(
    StudyScheduleBlock source, {
    required Iterable<int> targetWeekdays,
    required String targetWeekKey,
  }) async {
    final uniqueDays = targetWeekdays
        .map((d) => d.clamp(DateTime.monday, DateTime.sunday))
        .toSet()
        .toList()
      ..sort();
    if (uniqueDays.isEmpty) return 0;

    final anchorMonday = StudyScheduleBlock.parseWeekKey(targetWeekKey) ??
        StudyScheduleBlock.mondayOf(DateTime.now());
    final resolvedWeekKey = StudyScheduleBlock.weekKeyFor(anchorMonday);
    final copiedRecurrence = source.recurrence.isWeekScopedMultiDay
        ? ScheduleRecurrence.once
        : source.recurrence;

    final now = DateTime.now().microsecondsSinceEpoch;
    final nextList = [...weeklySchedule.value];
    final dayCounts = <int, int>{};
    final addedIds = <String>[];

    for (var i = 0; i < uniqueDays.length; i++) {
      final day = uniqueDays[i];
      final existingCount = dayCounts[day] ??
          scheduleForDay(day, weekMonday: anchorMonday).length;
      dayCounts[day] = existingCount + 1;
      final newId = 'blk-$now-${++_scheduleBlockSeq}-$i';
      addedIds.add(newId);

      nextList.add(
        source.copyWith(
          id: newId,
          weekday: day,
          sortOrder: existingCount,
          isCompleted: false,
          completedWeeks: const [],
          recurrence: copiedRecurrence,
          startWeekKey: resolvedWeekKey,
          imagePaths: _normalizeImageRefs(source.imagePaths),
        ),
      );
    }

    await _saveWeeklySchedule(nextList, touchedIds: addedIds);
    return uniqueDays.length;
  }

  Future<void> updateScheduleBlock(StudyScheduleBlock block) async {
    final normalized = block.copyWith(
      imagePaths: _normalizeImageRefs(block.imagePaths),
    );
    final list = weeklySchedule.value
        .map((b) => b.id == normalized.id ? normalized : b)
        .toList();
    await _saveWeeklySchedule(list, touchedIds: [normalized.id]);
  }

  Future<void> moveScheduleBlock(
    String blockId,
    int targetWeekday, {
    int? targetIndex,
  }) async {
    final existingIdx = weeklySchedule.value.indexWhere((b) => b.id == blockId);
    if (existingIdx == -1) return;
    final moving = weeklySchedule.value[existingIdx];
    final clampedDay = targetWeekday.clamp(DateTime.monday, DateTime.sunday);

    final others = weeklySchedule.value.where((b) => b.id != blockId).toList();
    final targetDayList = others.where((b) => b.weekday == clampedDay).toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    final insertAt = targetIndex == null
        ? targetDayList.length
        : targetIndex.clamp(0, targetDayList.length);
    targetDayList.insert(insertAt, moving.copyWith(weekday: clampedDay));

    final rebuiltTarget = <StudyScheduleBlock>[];
    for (var i = 0; i < targetDayList.length; i++) {
      rebuiltTarget.add(targetDayList[i].copyWith(sortOrder: i));
    }

    final remaining = <StudyScheduleBlock>[];
    for (final day in [1, 2, 3, 4, 5, 6, 7]) {
      if (day == clampedDay) {
        remaining.addAll(rebuiltTarget);
      } else {
        final list = others.where((b) => b.weekday == day).toList()
          ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
        for (var i = 0; i < list.length; i++) {
          remaining.add(list[i].copyWith(sortOrder: i));
        }
      }
    }
    await _saveWeeklySchedule(
      remaining,
      touchedIds: remaining.map((b) => b.id).toList(),
    );
  }

  Future<void> reorderScheduleDay(
    int weekday,
    int oldIndex,
    int newIndex, {
    DateTime? weekMonday,
  }) async {
    final dayBlocks = scheduleForDay(weekday, weekMonday: weekMonday);
    if (oldIndex < 0 || oldIndex >= dayBlocks.length) return;
    var adjustedNewIndex = newIndex;
    if (adjustedNewIndex > oldIndex) adjustedNewIndex -= 1;
    adjustedNewIndex = adjustedNewIndex.clamp(0, dayBlocks.length - 1);

    final item = dayBlocks.removeAt(oldIndex);
    dayBlocks.insert(adjustedNewIndex, item);

    final reindexedById = <String, StudyScheduleBlock>{};
    for (var i = 0; i < dayBlocks.length; i++) {
      reindexedById[dayBlocks[i].id] = dayBlocks[i].copyWith(sortOrder: i);
    }

    final updated = weeklySchedule.value
        .map((b) => reindexedById[b.id] ?? b)
        .toList();
    await _saveWeeklySchedule(updated, touchedIds: reindexedById.keys.toList());
  }

  Future<void> toggleScheduleBlockCompleted(
    String blockId, {
    String? weekKey,
    int? weekday,
  }) async {
    final resolvedKey =
        weekKey ?? StudyScheduleBlock.weekKeyFor(DateTime.now());
    final list = weeklySchedule.value.map((b) {
      if (b.id == blockId) {
        return b.toggleCompletedForWeek(resolvedKey, weekday: weekday);
      }
      return b;
    }).toList();
    await _saveWeeklySchedule(list, touchedIds: [blockId]);
  }

  Future<void> deleteScheduleBlock(String blockId) async {
    final list = weeklySchedule.value.where((b) => b.id != blockId).toList();
    await _saveWeeklySchedule(list, tombstonedIds: [blockId]);
  }

  Future<void> replaceWeeklySchedule(List<StudyScheduleBlock> blocks) async {
    final previousIds = weeklySchedule.value.map((b) => b.id).toSet();
    final normalized = <StudyScheduleBlock>[];
    for (var day = DateTime.monday; day <= DateTime.sunday; day++) {
      final dayItems = blocks.where((b) => b.weekday == day).toList();
      for (var i = 0; i < dayItems.length; i++) {
        normalized.add(
          dayItems[i].copyWith(
            sortOrder: i,
            imagePaths: _normalizeImageRefs(dayItems[i].imagePaths),
          ),
        );
      }
    }
    final nextIds = normalized.map((b) => b.id).toSet();
    final removedIds = previousIds.difference(nextIds).toList();
    await _saveWeeklySchedule(
      normalized,
      touchedIds: nextIds.toList(),
      tombstonedIds: removedIds,
    );
  }

  Future<void> resetWeeklyCompletion({String? weekKey}) async {
    final resolvedKey =
        weekKey ?? StudyScheduleBlock.weekKeyFor(DateTime.now());
    final dayPrefix = '$resolvedKey-d';
    final list = weeklySchedule.value.map((b) {
      final next = b.completedWeeks
          .where((k) => k != resolvedKey && !k.startsWith(dayPrefix))
          .toList();
      return b.copyWith(completedWeeks: next, isCompleted: false);
    }).toList();
    await _saveWeeklySchedule(
      list,
      touchedIds: list.map((b) => b.id).toList(),
    );
  }

  Future<void> _saveWeeklySchedule(
    List<StudyScheduleBlock> blocks, {
    List<String> touchedIds = const [],
    List<String> tombstonedIds = const [],
    bool touchSync = true,
  }) async {
    weeklySchedule.value = blocks;
    await _prefs.setString(
      _weeklyScheduleKey,
      jsonEncode(blocks.map((e) => e.toJson()).toList()),
    );
    if (touchSync) {
      if (tombstonedIds.isNotEmpty) {
        await syncMeta.tombstoneAll(
          SyncCollections.weeklySchedule,
          tombstonedIds,
          persist: touchedIds.isEmpty,
        );
      }
      if (touchedIds.isNotEmpty) {
        await syncMeta.touchAll(SyncCollections.weeklySchedule, touchedIds);
      }
    }
  }

  // --- QUESTIONS ---

  Future<void> addQuestionEntry(QuestionEntry entry) async {
    final normalized = entry.copyWith(
      imagePaths: _normalizeImageRefs(entry.imagePaths),
    );
    await _db.addQuestion(_mapToQuestionEntity(normalized));
    await syncMeta.touch(SyncCollections.questionEntries, normalized.id);
    await _refreshQuestions();
  }

  Future<void> deleteQuestionEntry(String id) async {
    await _db.deleteQuestion(id);
    await syncMeta.tombstone(SyncCollections.questionEntries, id);
    await _removeStarredMistakeKeysForEntry(id);
    await _refreshQuestions();
  }

  Future<void> _refreshQuestions() async {
    final entities = await _db.getAllQuestions();
    questionEntries.value = entities.map(_mapFromQuestionEntity).toList();
  }

  // --- YILDIZLI KASA (STARRED VAULT) ---

  static String mistakePhotoKey(String entryId, String imagePath) =>
      SyncMetadataStore.canonicalMistakePhotoKey(entryId, imagePath);

  bool isMistakePhotoStarred(String entryId, String imagePath) {
    final keys = starredMistakeKeys.value;
    final canonical = mistakePhotoKey(entryId, imagePath);
    if (keys.contains(canonical)) return true;
    final legacy = '$entryId::$imagePath';
    if (keys.contains(legacy)) return true;
    return keys.any(
      (k) => SyncMetadataStore.normalizeStarredMistakeKey(k) == canonical,
    );
  }

  Future<bool> toggleMistakePhotoStar(String entryId, String imagePath) async {
    final nextState = !isMistakePhotoStarred(entryId, imagePath);
    await setMistakePhotoStarred(entryId, imagePath, nextState);
    return nextState;
  }

  Future<void> setMistakePhotoStarred(
    String entryId,
    String imagePath,
    bool starred,
  ) async {
    final canonical = mistakePhotoKey(entryId, imagePath);
    final next = starredMistakeKeys.value
        .map(SyncMetadataStore.normalizeStarredMistakeKey)
        .toSet();
    if (starred) {
      next.add(canonical);
    } else {
      next.remove(canonical);
      next.remove('$entryId::$imagePath');
    }
    await _saveStarredMistakeKeys(next);
  }

  Future<void> _removeStarredMistakeKeysForEntry(String entryId) async {
    final prefix = '$entryId::';
    final current = starredMistakeKeys.value;
    if (!current.any((k) => k.startsWith(prefix))) return;
    final next = Set<String>.from(current)
      ..removeWhere((k) => k.startsWith(prefix));
    await _saveStarredMistakeKeys(next);
  }

  Future<void> addStarredQuestion(StarredQuestion item) async {
    final normalized = item.copyWith(
      imagePaths: _normalizeImageRefs(item.imagePaths),
    );
    final next = [
      normalized,
      ...starredQuestions.value.where((e) => e.id != normalized.id),
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    await _saveStarredQuestions(next, touchedId: normalized.id);
  }

  Future<void> updateStarredQuestion(StarredQuestion item) async {
    final normalized = item.copyWith(
      imagePaths: _normalizeImageRefs(item.imagePaths),
    );
    final next = starredQuestions.value
        .map((e) => e.id == normalized.id ? normalized : e)
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    await _saveStarredQuestions(next, touchedId: normalized.id);
  }

  Future<void> deleteStarredQuestion(String id) async {
    final next = starredQuestions.value.where((e) => e.id != id).toList();
    await _saveStarredQuestions(next, tombstonedId: id);
  }

  int get totalStarredPhotoCount {
    var count = 0;
    for (final q in starredQuestions.value) {
      count += q.imagePaths.length;
    }
    if (starredMistakeKeys.value.isNotEmpty) {
      for (final entry in questionEntries.value) {
        for (final path in entry.imagePaths) {
          if (isMistakePhotoStarred(entry.id, path)) {
            count += 1;
          }
        }
      }
    }
    return count;
  }

  Future<void> _saveStarredQuestions(
    List<StarredQuestion> items, {
    String? touchedId,
    String? tombstonedId,
    bool touchSync = true,
  }) async {
    starredQuestions.value = items;
    await _prefs.setString(
      _starredQuestionsKey,
      jsonEncode(items.map((e) => e.toJson()).toList()),
    );
    if (touchSync) {
      if (touchedId != null) {
        await syncMeta.touch(SyncCollections.starredQuestions, touchedId);
      } else if (tombstonedId != null) {
        await syncMeta.tombstone(SyncCollections.starredQuestions, tombstonedId);
      }
    }
  }

  Future<void> _saveStarredMistakeKeys(
    Set<String> keys, {
    bool touchSync = true,
  }) async {
    final normalized = keys
        .map(SyncMetadataStore.normalizeStarredMistakeKey)
        .where((k) => k.isNotEmpty)
        .toSet();
    starredMistakeKeys.value = normalized;
    await _prefs.setStringList(
      _starredMistakeKeysKey,
      normalized.toList()..sort(),
    );
    if (touchSync) {
      await syncMeta.touchSettings();
    }
  }

  // --- MOCK EXAMS ---

  Future<void> addMockExam(MockExam exam) async {
    _mockExamMeta[exam.id] = {
      'examScope': exam.examScope,
      'focusSubject': exam.focusSubject,
      'focusTopic': exam.focusTopic,
    };
    await _persistMockExamMeta();
    await _db.addMockExam(_mapToMockExamEntity(exam));
    await syncMeta.touch(SyncCollections.mockExams, exam.id);
    await _refreshMockExams();
  }

  Future<void> deleteMockExam(String id) async {
    _mockExamMeta.remove(id);
    await _persistMockExamMeta();
    await _db.deleteMockExam(id);
    await syncMeta.tombstone(SyncCollections.mockExams, id);
    await _refreshMockExams();
  }

  Future<void> _persistMockExamMeta() async {
    await _prefs.setString(_mockExamMetaKey, jsonEncode(_mockExamMeta));
  }

  Future<void> _refreshMockExams() async {
    final entities = await _db.getAllMockExams();
    mockExams.value = entities.map(_mapFromMockExamEntity).toList();
  }

  // --- FLASHCARDS ---

  Future<void> saveFlashcards(String topicTitle, List<Flashcard> cards) async {
    final previousIds =
        (flashcards.value[topicTitle] ?? const <Flashcard>[]).map((c) => c.id).toSet();
    final nextIds = cards.map((c) => c.id).toSet();
    final removedIds = previousIds.difference(nextIds).toList();

    await _db.clearFlashcardsForTopic(topicTitle);
    for (final card in cards) {
      final entity = _mapToFlashcardEntity(card, topicTitle);
      await _db.saveFlashcard(entity);
      _flashcardMeta[card.id] = {
        'box': card.box,
        'nextReview': card.nextReview.toIso8601String(),
        'isLearned': card.isLearned,
      };
    }
    for (final removedId in removedIds) {
      _flashcardMeta.remove(removedId);
    }
    await _persistFlashcardMeta();
    if (removedIds.isNotEmpty) {
      await syncMeta.tombstoneAll(
        SyncCollections.flashcards,
        removedIds,
        persist: cards.isEmpty,
      );
    }
    if (cards.isNotEmpty) {
      await syncMeta.touchAll(
        SyncCollections.flashcards,
        cards.map((c) => c.id),
      );
    }
    await _refreshFlashcards();
  }

  Future<void> clearFlashcards(String topicTitle) async {
    final existing = flashcards.value[topicTitle] ?? const [];
    final removedIds = existing.map((c) => c.id).toList();
    for (final c in existing) {
      _flashcardMeta.remove(c.id);
    }
    await _persistFlashcardMeta();
    await _db.clearFlashcardsForTopic(topicTitle);
    if (removedIds.isNotEmpty) {
      await syncMeta.tombstoneAll(SyncCollections.flashcards, removedIds);
    }
    await _refreshFlashcards();
  }

  Future<void> deleteFlashcard(String topicTitle, String cardId) async {
    _flashcardMeta.remove(cardId);
    await _persistFlashcardMeta();
    await _db.deleteFlashcard(cardId);
    await syncMeta.tombstone(SyncCollections.flashcards, cardId);
    await _refreshFlashcards();
  }

  Future<void> _persistFlashcardMeta() async {
    await _prefs.setString(_flashcardProgressKey, jsonEncode(_flashcardMeta));
  }

  Future<void> _refreshFlashcards() async {
    final entities = await _db.getAllFlashcards();
    final grouped = <String, List<Flashcard>>{};
    for (final e in entities) {
      grouped.putIfAbsent(e.topicTitle, () => []).add(_mapFromFlashcardEntity(e));
    }
    flashcards.value = grouped;
  }

  // --- BACKUP / RESTORE / SYNC / RESET ---

  Set<String> referencedMediaFileNames() {
    final names = <String>{};
    void collect(List<String> paths) {
      for (final raw in paths) {
        final name = MediaStoreService.extractMediaFileName(raw);
        if (name != null) names.add(name);
      }
    }

    for (final q in questionEntries.value) {
      collect(q.imagePaths);
    }
    for (final s in starredQuestions.value) {
      collect(s.imagePaths);
    }
    for (final b in weeklySchedule.value) {
      collect(b.imagePaths);
    }
    return names;
  }

  Map<String, dynamic> exportSyncSnapshot() {
    final normalizedQuestions = questionEntries.value
        .map((e) => e.copyWith(imagePaths: _normalizeImageRefs(e.imagePaths)))
        .toList(growable: false);
    final normalizedStarred = starredQuestions.value
        .map((e) => e.copyWith(imagePaths: _normalizeImageRefs(e.imagePaths)))
        .toList(growable: false);
    final normalizedSchedule = weeklySchedule.value
        .map((e) => e.copyWith(imagePaths: _normalizeImageRefs(e.imagePaths)))
        .toList(growable: false);
    final normalizedKeys = starredMistakeKeys.value
        .map(SyncMetadataStore.normalizeStarredMistakeKey)
        .toSet()
        .toList()
      ..sort();

    return {
      'schemaVersion': 3,
      'questionEntries': normalizedQuestions.map((e) => e.toJson()).toList(),
      'mockExams': mockExams.value.map((e) => e.toJson()).toList(),
      'flashcards': flashcards.value.map(
        (key, value) => MapEntry(key, value.map((e) => e.toJson()).toList()),
      ),
      'userTopics': userTopics.value.map((e) => e.toJson()).toList(),
      'examProfiles': examProfiles.value.map((e) => e.toJson()).toList(),
      'weeklySchedule': normalizedSchedule.map((e) => e.toJson()).toList(),
      'starredQuestions': normalizedStarred.map((e) => e.toJson()).toList(),
      'starredMistakeKeys': normalizedKeys,
      'userName': userName.value,
      'notifications': notifications.value.map((e) => e.toJson()).toList(),
      'aiGoalTargets': aiGoalTargets.value,
      'aiGoalUpdatedAt': aiGoalUpdatedAt.value?.toIso8601String(),
      'aiGoalCadence': aiGoalCadence.value,
      'aiNotificationsEnabled': aiNotificationsEnabled.value,
      'dailyGoal': dailyGoal.value,
      'examDate': examDate.value.toIso8601String(),
      'aiProgramLast': aiProgramLast.value,
      'aiProgramUpdatedAt': aiProgramUpdatedAt.value?.toIso8601String(),
      'reminderEnabled': reminderEnabled.value,
      'reminderTime': reminderTime.value,
      'reminderLastShown': reminderLastShown.value?.toIso8601String(),
      'weeklyPlanEnabled': weeklyPlanEnabled.value,
      'weeklyPlanTime': weeklyPlanTime.value,
      'weeklyPlanWeekday': weeklyPlanWeekday.value,
      'exportedAt': DateTime.now().toIso8601String(),
      'syncMeta': syncMeta.toSyncPayload(),
      'mediaFiles': referencedMediaFileNames().toList()..sort(),
    };
  }

  Future<SyncMergeResult> mergeRemoteSnapshot(
    Map<String, dynamic> remoteSnapshot, {
    Map<String, dynamic>? remoteMeta,
  }) async {
    final effectiveMeta = remoteMeta ??
        (remoteSnapshot['syncMeta'] is Map
            ? Map<String, dynamic>.from(remoteSnapshot['syncMeta'] as Map)
            : <String, dynamic>{});
    final remoteRecordsMeta = SyncMetadataStore.parseRecordsMeta(
      effectiveMeta['records'],
    );
    final remoteDeviceId = effectiveMeta['deviceId']?.toString() ?? '';
    final remoteSettingsUpdatedAt =
        (effectiveMeta['settingsUpdatedAtMs'] as num?)?.toInt() ?? 0;

    var appliedUpserts = 0;
    var appliedDeletes = 0;
    var localWins = 0;

    bool shouldAcceptRemote(
      RecordSyncMeta? local,
      RecordSyncMeta remote, {
      required bool hasLocalRecord,
      required bool hasRemoteRecord,
    }) {
      if (local == null) return true;
      final localTs = local.effectiveTimestampMs;
      final remoteTs = remote.effectiveTimestampMs;
      if (remoteTs > localTs) return true;
      if (remoteTs < localTs) return false;
      if (!hasLocalRecord && hasRemoteRecord && !remote.isDeleted) return true;
      if (remote.isDeleted != local.isDeleted) {
        return remote.isDeleted;
      }
      return remoteDeviceId.compareTo(syncMeta.deviceId) > 0;
    }

    RecordSyncMeta resolveRemoteMeta(
      String collection,
      String id, {
      int fallbackTs = 1,
    }) {
      return remoteRecordsMeta[collection]?[id] ??
          RecordSyncMeta(updatedAtMs: fallbackTs);
    }

    // 1. QuestionEntries
    final remoteQuestions = <String, QuestionEntry>{};
    if (remoteSnapshot['questionEntries'] is List) {
      for (final raw in (remoteSnapshot['questionEntries'] as List)
          .whereType<Map<String, dynamic>>()) {
        final item = QuestionEntry.fromJson(raw);
        remoteQuestions[item.id] = item.copyWith(
          imagePaths: _normalizeImageRefs(item.imagePaths),
        );
      }
    }
    final localQuestions = {for (final q in questionEntries.value) q.id: q};
    final questionIds = <String>{
      ...localQuestions.keys,
      ...remoteQuestions.keys,
      ...(remoteRecordsMeta[SyncCollections.questionEntries]?.keys ?? const []),
    };
    var questionsTouched = false;
    for (final id in questionIds) {
      final hasRemote = remoteQuestions.containsKey(id);
      final remoteMetaItem =
          remoteRecordsMeta[SyncCollections.questionEntries]?[id];
      if (!hasRemote && remoteMetaItem == null) continue;
      final rMeta = resolveRemoteMeta(
        SyncCollections.questionEntries,
        id,
        fallbackTs: remoteQuestions[id]?.createdAt.millisecondsSinceEpoch ?? 1,
      );
      final lMeta = syncMeta.metaFor(SyncCollections.questionEntries, id);
      if (shouldAcceptRemote(
        lMeta,
        rMeta,
        hasLocalRecord: localQuestions.containsKey(id),
        hasRemoteRecord: hasRemote,
      )) {
        if (rMeta.isDeleted || !hasRemote) {
          if (localQuestions.containsKey(id)) {
            await _db.deleteQuestion(id);
            appliedDeletes += 1;
            questionsTouched = true;
          }
          syncMeta.setRecordMetaDirect(
            SyncCollections.questionEntries,
            id,
            rMeta,
          );
        } else {
          await _db.addQuestion(_mapToQuestionEntity(remoteQuestions[id]!));
          syncMeta.setRecordMetaDirect(
            SyncCollections.questionEntries,
            id,
            rMeta,
          );
          appliedUpserts += 1;
          questionsTouched = true;
        }
      } else {
        localWins += 1;
      }
    }
    if (questionsTouched) {
      await _refreshQuestions();
    }

    // 2. MockExams
    final remoteExams = <String, MockExam>{};
    if (remoteSnapshot['mockExams'] is List) {
      for (final raw in (remoteSnapshot['mockExams'] as List)
          .whereType<Map<String, dynamic>>()) {
        final item = MockExam.fromJson(raw);
        remoteExams[item.id] = item;
      }
    }
    final localExams = {for (final e in mockExams.value) e.id: e};
    final examIds = <String>{
      ...localExams.keys,
      ...remoteExams.keys,
      ...(remoteRecordsMeta[SyncCollections.mockExams]?.keys ?? const []),
    };
    var examsTouched = false;
    for (final id in examIds) {
      final hasRemote = remoteExams.containsKey(id);
      final remoteMetaItem = remoteRecordsMeta[SyncCollections.mockExams]?[id];
      if (!hasRemote && remoteMetaItem == null) continue;
      final rMeta = resolveRemoteMeta(
        SyncCollections.mockExams,
        id,
        fallbackTs: remoteExams[id]?.createdAt.millisecondsSinceEpoch ?? 1,
      );
      final lMeta = syncMeta.metaFor(SyncCollections.mockExams, id);
      if (shouldAcceptRemote(
        lMeta,
        rMeta,
        hasLocalRecord: localExams.containsKey(id),
        hasRemoteRecord: hasRemote,
      )) {
        if (rMeta.isDeleted || !hasRemote) {
          if (localExams.containsKey(id)) {
            _mockExamMeta.remove(id);
            await _db.deleteMockExam(id);
            appliedDeletes += 1;
            examsTouched = true;
          }
          syncMeta.setRecordMetaDirect(SyncCollections.mockExams, id, rMeta);
        } else {
          final exam = remoteExams[id]!;
          _mockExamMeta[exam.id] = {
            'examScope': exam.examScope,
            'focusSubject': exam.focusSubject,
            'focusTopic': exam.focusTopic,
          };
          await _db.addMockExam(_mapToMockExamEntity(exam));
          syncMeta.setRecordMetaDirect(SyncCollections.mockExams, id, rMeta);
          appliedUpserts += 1;
          examsTouched = true;
        }
      } else {
        localWins += 1;
      }
    }
    if (examsTouched) {
      await _persistMockExamMeta();
      await _refreshMockExams();
    }

    // 3. UserTopics
    final remoteTopics = <String, TopicSummary>{};
    if (remoteSnapshot['userTopics'] is List) {
      for (final raw in (remoteSnapshot['userTopics'] as List)
          .whereType<Map<String, dynamic>>()) {
        final item = TopicSummary.fromJson(raw);
        remoteTopics[item.id] = item;
      }
    }
    final localTopics = {for (final t in userTopics.value) t.id: t};
    final topicIds = <String>{
      ...localTopics.keys,
      ...remoteTopics.keys,
      ...(remoteRecordsMeta[SyncCollections.userTopics]?.keys ?? const []),
    };
    final topicsToSave = <TopicEntity>[];
    final topicsToDelete = <String>[];
    for (final id in topicIds) {
      final hasRemote = remoteTopics.containsKey(id);
      final remoteMetaItem = remoteRecordsMeta[SyncCollections.userTopics]?[id];
      if (!hasRemote && remoteMetaItem == null) continue;
      final rMeta = resolveRemoteMeta(SyncCollections.userTopics, id);
      final lMeta = syncMeta.metaFor(SyncCollections.userTopics, id);
      if (shouldAcceptRemote(
        lMeta,
        rMeta,
        hasLocalRecord: localTopics.containsKey(id),
        hasRemoteRecord: hasRemote,
      )) {
        if (rMeta.isDeleted || !hasRemote) {
          if (localTopics.containsKey(id)) {
            topicsToDelete.add(id);
            appliedDeletes += 1;
          }
          syncMeta.setRecordMetaDirect(SyncCollections.userTopics, id, rMeta);
        } else {
          topicsToSave.add(_mapToTopicEntity(remoteTopics[id]!));
          syncMeta.setRecordMetaDirect(SyncCollections.userTopics, id, rMeta);
          appliedUpserts += 1;
        }
      } else {
        localWins += 1;
      }
    }
    if (topicsToDelete.isNotEmpty) {
      await _db.deleteTopicsByIds(topicsToDelete);
    }
    if (topicsToSave.isNotEmpty) {
      await _prefs.setBool(_catalogInitializedKey, true);
      await _db.saveTopics(topicsToSave);
    }
    if (topicsToDelete.isNotEmpty || topicsToSave.isNotEmpty) {
      await _refreshTopics();
    }

    // 4. Flashcards
    final remoteCards = <String, ({String topicTitle, Flashcard card})>{};
    if (remoteSnapshot['flashcards'] is Map) {
      for (final entry in (remoteSnapshot['flashcards'] as Map).entries) {
        final topicTitle = entry.key.toString();
        final list = entry.value;
        if (list is List) {
          for (final raw in list.whereType<Map<String, dynamic>>()) {
            final card = Flashcard.fromJson(raw);
            if (card.id.isNotEmpty) {
              remoteCards[card.id] = (topicTitle: topicTitle, card: card);
            }
          }
        }
      }
    }
    final localCards = <String, Flashcard>{};
    for (final list in flashcards.value.values) {
      for (final c in list) {
        localCards[c.id] = c;
      }
    }
    final cardIds = <String>{
      ...localCards.keys,
      ...remoteCards.keys,
      ...(remoteRecordsMeta[SyncCollections.flashcards]?.keys ?? const []),
    };
    var cardsTouched = false;
    for (final id in cardIds) {
      final hasRemote = remoteCards.containsKey(id);
      final remoteMetaItem = remoteRecordsMeta[SyncCollections.flashcards]?[id];
      if (!hasRemote && remoteMetaItem == null) continue;
      final rMeta = resolveRemoteMeta(SyncCollections.flashcards, id);
      final lMeta = syncMeta.metaFor(SyncCollections.flashcards, id);
      if (shouldAcceptRemote(
        lMeta,
        rMeta,
        hasLocalRecord: localCards.containsKey(id),
        hasRemoteRecord: hasRemote,
      )) {
        if (rMeta.isDeleted || !hasRemote) {
          if (localCards.containsKey(id)) {
            _flashcardMeta.remove(id);
            await _db.deleteFlashcard(id);
            appliedDeletes += 1;
            cardsTouched = true;
          }
          syncMeta.setRecordMetaDirect(SyncCollections.flashcards, id, rMeta);
        } else {
          final rec = remoteCards[id]!;
          final topicTitle = rec.card.topicTitle.isNotEmpty
              ? rec.card.topicTitle
              : rec.topicTitle;
          await _db.saveFlashcard(_mapToFlashcardEntity(rec.card, topicTitle));
          _flashcardMeta[rec.card.id] = {
            'box': rec.card.box,
            'nextReview': rec.card.nextReview.toIso8601String(),
            'isLearned': rec.card.isLearned,
          };
          syncMeta.setRecordMetaDirect(SyncCollections.flashcards, id, rMeta);
          appliedUpserts += 1;
          cardsTouched = true;
        }
      } else {
        localWins += 1;
      }
    }
    if (cardsTouched) {
      await _persistFlashcardMeta();
      await _refreshFlashcards();
    }

    // 5. ExamProfiles
    final remoteProfiles = <String, ExamProfile>{};
    if (remoteSnapshot['examProfiles'] is List) {
      for (final raw in (remoteSnapshot['examProfiles'] as List)
          .whereType<Map<String, dynamic>>()) {
        final item = ExamProfile.fromJson(raw);
        if (item.name.trim().isNotEmpty) {
          remoteProfiles[_profileSyncId(item.name)] = item;
        }
      }
    }
    final mergedProfiles = <String, ExamProfile>{
      for (final p in examProfiles.value) _profileSyncId(p.name): p,
    };
    final profileIds = <String>{
      ...mergedProfiles.keys,
      ...remoteProfiles.keys,
      ...(remoteRecordsMeta[SyncCollections.examProfiles]?.keys ?? const []),
    };
    var profilesTouched = false;
    for (final id in profileIds) {
      final hasRemote = remoteProfiles.containsKey(id);
      final remoteMetaItem =
          remoteRecordsMeta[SyncCollections.examProfiles]?[id];
      if (!hasRemote && remoteMetaItem == null) continue;
      final rMeta = resolveRemoteMeta(SyncCollections.examProfiles, id);
      final lMeta = syncMeta.metaFor(SyncCollections.examProfiles, id);
      if (shouldAcceptRemote(
        lMeta,
        rMeta,
        hasLocalRecord: mergedProfiles.containsKey(id),
        hasRemoteRecord: hasRemote,
      )) {
        if (rMeta.isDeleted || !hasRemote) {
          if (mergedProfiles.remove(id) != null) {
            appliedDeletes += 1;
            profilesTouched = true;
          }
          syncMeta.setRecordMetaDirect(SyncCollections.examProfiles, id, rMeta);
        } else {
          mergedProfiles[id] = remoteProfiles[id]!;
          syncMeta.setRecordMetaDirect(SyncCollections.examProfiles, id, rMeta);
          appliedUpserts += 1;
          profilesTouched = true;
        }
      } else {
        localWins += 1;
      }
    }
    if (profilesTouched) {
      await _saveExamProfiles(mergedProfiles.values.toList());
    }

    // 6. WeeklySchedule
    final remoteBlocks = <String, StudyScheduleBlock>{};
    if (remoteSnapshot['weeklySchedule'] is List) {
      for (final raw in (remoteSnapshot['weeklySchedule'] as List)
          .whereType<Map<String, dynamic>>()) {
        final item = StudyScheduleBlock.fromJson(raw);
        if (item.id.isNotEmpty) {
          remoteBlocks[item.id] = item.copyWith(
            imagePaths: _normalizeImageRefs(item.imagePaths),
          );
        }
      }
    }
    final mergedBlocks = <String, StudyScheduleBlock>{
      for (final b in weeklySchedule.value) b.id: b,
    };
    final blockIds = <String>{
      ...mergedBlocks.keys,
      ...remoteBlocks.keys,
      ...(remoteRecordsMeta[SyncCollections.weeklySchedule]?.keys ?? const []),
    };
    var scheduleTouched = false;
    for (final id in blockIds) {
      final hasRemote = remoteBlocks.containsKey(id);
      final remoteMetaItem =
          remoteRecordsMeta[SyncCollections.weeklySchedule]?[id];
      if (!hasRemote && remoteMetaItem == null) continue;
      final rMeta = resolveRemoteMeta(SyncCollections.weeklySchedule, id);
      final lMeta = syncMeta.metaFor(SyncCollections.weeklySchedule, id);
      if (shouldAcceptRemote(
        lMeta,
        rMeta,
        hasLocalRecord: mergedBlocks.containsKey(id),
        hasRemoteRecord: hasRemote,
      )) {
        if (rMeta.isDeleted || !hasRemote) {
          if (mergedBlocks.remove(id) != null) {
            appliedDeletes += 1;
            scheduleTouched = true;
          }
          syncMeta.setRecordMetaDirect(
            SyncCollections.weeklySchedule,
            id,
            rMeta,
          );
        } else {
          mergedBlocks[id] = remoteBlocks[id]!;
          syncMeta.setRecordMetaDirect(
            SyncCollections.weeklySchedule,
            id,
            rMeta,
          );
          appliedUpserts += 1;
          scheduleTouched = true;
        }
      } else {
        localWins += 1;
      }
    }
    if (scheduleTouched) {
      await _saveWeeklySchedule(
        mergedBlocks.values.toList(),
        touchSync: false,
      );
    }

    // 7. StarredQuestions
    final remoteStarred = <String, StarredQuestion>{};
    if (remoteSnapshot['starredQuestions'] is List) {
      for (final raw in (remoteSnapshot['starredQuestions'] as List)
          .whereType<Map<String, dynamic>>()) {
        final item = StarredQuestion.fromJson(raw);
        remoteStarred[item.id] = item.copyWith(
          imagePaths: _normalizeImageRefs(item.imagePaths),
        );
      }
    }
    final mergedStarred = <String, StarredQuestion>{
      for (final s in starredQuestions.value) s.id: s,
    };
    final starredIds = <String>{
      ...mergedStarred.keys,
      ...remoteStarred.keys,
      ...(remoteRecordsMeta[SyncCollections.starredQuestions]?.keys ?? const []),
    };
    var starredTouched = false;
    for (final id in starredIds) {
      final hasRemote = remoteStarred.containsKey(id);
      final remoteMetaItem =
          remoteRecordsMeta[SyncCollections.starredQuestions]?[id];
      if (!hasRemote && remoteMetaItem == null) continue;
      final rMeta = resolveRemoteMeta(
        SyncCollections.starredQuestions,
        id,
        fallbackTs: remoteStarred[id]?.createdAt.millisecondsSinceEpoch ?? 1,
      );
      final lMeta = syncMeta.metaFor(SyncCollections.starredQuestions, id);
      if (shouldAcceptRemote(
        lMeta,
        rMeta,
        hasLocalRecord: mergedStarred.containsKey(id),
        hasRemoteRecord: hasRemote,
      )) {
        if (rMeta.isDeleted || !hasRemote) {
          if (mergedStarred.remove(id) != null) {
            appliedDeletes += 1;
            starredTouched = true;
          }
          syncMeta.setRecordMetaDirect(
            SyncCollections.starredQuestions,
            id,
            rMeta,
          );
        } else {
          mergedStarred[id] = remoteStarred[id]!;
          syncMeta.setRecordMetaDirect(
            SyncCollections.starredQuestions,
            id,
            rMeta,
          );
          appliedUpserts += 1;
          starredTouched = true;
        }
      } else {
        localWins += 1;
      }
    }
    if (starredTouched) {
      final sorted = mergedStarred.values.toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      await _saveStarredQuestions(sorted, touchSync: false);
    }

    // 8. Notifications
    final remoteNotifs = <String, AppNotification>{};
    if (remoteSnapshot['notifications'] is List) {
      for (final raw in (remoteSnapshot['notifications'] as List)
          .whereType<Map<String, dynamic>>()) {
        final item = AppNotification.fromJson(raw);
        if (item.id.isNotEmpty) {
          remoteNotifs[item.id] = item;
        }
      }
    }
    final localNotifs = {for (final n in notifications.value) n.id: n};
    final notifIds = <String>{
      ...localNotifs.keys,
      ...remoteNotifs.keys,
      ...(remoteRecordsMeta[SyncCollections.notifications]?.keys ?? const []),
    };
    var notifsTouched = false;
    for (final id in notifIds) {
      final hasRemote = remoteNotifs.containsKey(id);
      final remoteMetaItem =
          remoteRecordsMeta[SyncCollections.notifications]?[id];
      if (!hasRemote && remoteMetaItem == null) continue;
      final rMeta = resolveRemoteMeta(
        SyncCollections.notifications,
        id,
        fallbackTs: remoteNotifs[id]?.createdAt.millisecondsSinceEpoch ?? 1,
      );
      final lMeta = syncMeta.metaFor(SyncCollections.notifications, id);
      if (shouldAcceptRemote(
        lMeta,
        rMeta,
        hasLocalRecord: localNotifs.containsKey(id),
        hasRemoteRecord: hasRemote,
      )) {
        if (rMeta.isDeleted || !hasRemote) {
          if (localNotifs.containsKey(id)) {
            await _db.deleteNotification(id);
            appliedDeletes += 1;
            notifsTouched = true;
          }
          syncMeta.setRecordMetaDirect(
            SyncCollections.notifications,
            id,
            rMeta,
          );
        } else {
          await _db.addNotification(_mapToNotificationEntity(remoteNotifs[id]!));
          syncMeta.setRecordMetaDirect(
            SyncCollections.notifications,
            id,
            rMeta,
          );
          appliedUpserts += 1;
          notifsTouched = true;
        }
      } else {
        localWins += 1;
      }
    }
    if (notifsTouched) {
      await _refreshNotifications();
    }

    // 9. Study Settings (non-theme, non-secret preferences)
    if (remoteSettingsUpdatedAt > syncMeta.settingsUpdatedAtMs) {
      final importedKeysRaw = remoteSnapshot['starredMistakeKeys'];
      if (importedKeysRaw is List) {
        final keys = importedKeysRaw
            .whereType<String>()
            .map(SyncMetadataStore.normalizeStarredMistakeKey)
            .where((k) => k.isNotEmpty)
            .toSet();
        await _saveStarredMistakeKeys(keys, touchSync: false);
      }

      if (remoteSnapshot['userName'] is String) {
        final trimmed = (remoteSnapshot['userName'] as String).trim();
        userName.value = trimmed;
        await _prefs.setString(_userNameKey, trimmed);
      }

      final remoteGoal = remoteSnapshot['dailyGoal'];
      if (remoteGoal is num) {
        final clamped = remoteGoal.round().clamp(10, 500);
        dailyGoal.value = clamped;
        await _prefs.setInt(_dailyGoalKey, clamped);
      }

      final remoteExamDate = remoteSnapshot['examDate'] as String?;
      if (remoteExamDate != null) {
        final parsed = DateTime.tryParse(remoteExamDate);
        if (parsed != null) {
          examDate.value = parsed;
          await _prefs.setString(_examDateKey, parsed.toIso8601String());
        }
      }

      final targetsRaw = remoteSnapshot['aiGoalTargets'];
      if (targetsRaw is Map) {
        final targets = <String, int>{};
        for (final entry in targetsRaw.entries) {
          final key = entry.key?.toString();
          final value = entry.value;
          if (key != null && value is num) targets[key] = value.round();
        }
        aiGoalTargets.value = targets;
        await _prefs.setString(_aiGoalTargetsKey, jsonEncode(targets));
      }

      if (remoteSnapshot['aiGoalCadence'] is String) {
        final c = remoteSnapshot['aiGoalCadence'] as String;
        aiGoalCadence.value = c;
        await _prefs.setString(_aiGoalCadenceKey, c);
      }
      if (remoteSnapshot['aiNotificationsEnabled'] is bool) {
        final v = remoteSnapshot['aiNotificationsEnabled'] as bool;
        aiNotificationsEnabled.value = v;
        await _prefs.setBool(_aiNotificationsEnabledKey, v);
      }
      if (remoteSnapshot['aiProgramLast'] is String) {
        final p = remoteSnapshot['aiProgramLast'] as String;
        aiProgramLast.value = p;
        await _prefs.setString(_aiProgramLastKey, p);
      }
      if (remoteSnapshot['reminderEnabled'] is bool) {
        final v = remoteSnapshot['reminderEnabled'] as bool;
        reminderEnabled.value = v;
        await _prefs.setBool(_reminderEnabledKey, v);
      }
      if (remoteSnapshot['reminderTime'] is String) {
        final v = remoteSnapshot['reminderTime'] as String;
        reminderTime.value = v;
        await _prefs.setString(_reminderTimeKey, v);
      }
      if (remoteSnapshot['weeklyPlanEnabled'] is bool) {
        final v = remoteSnapshot['weeklyPlanEnabled'] as bool;
        weeklyPlanEnabled.value = v;
        await _prefs.setBool(_weeklyPlanEnabledKey, v);
      }
      if (remoteSnapshot['weeklyPlanTime'] is String) {
        final v = remoteSnapshot['weeklyPlanTime'] as String;
        weeklyPlanTime.value = v;
        await _prefs.setString(_weeklyPlanTimeKey, v);
      }
      if (remoteSnapshot['weeklyPlanWeekday'] is num) {
        final v = (remoteSnapshot['weeklyPlanWeekday'] as num).toInt();
        weeklyPlanWeekday.value = v;
        await _prefs.setInt(_weeklyPlanWeekdayKey, v);
      }

      syncMeta.setSettingsUpdatedAtDirect(remoteSettingsUpdatedAt);
    }

    await syncMeta.save();

    return SyncMergeResult(
      appliedRemoteUpserts: appliedUpserts,
      appliedRemoteDeletes: appliedDeletes,
      localWinsCount: localWins,
      referencedMediaFiles: referencedMediaFileNames(),
    );
  }

  Future<Uint8List> exportKistasArchiveBytes() async {
    final archive = Archive();
    final jsonBytes = utf8.encode(jsonEncode(exportSyncSnapshot()));
    archive.addFile(ArchiveFile('backup.json', jsonBytes.length, jsonBytes));

    final referenced = referencedMediaFileNames();
    final manifest = await mediaStore.listMediaManifest();
    final filesToInclude = <String>{...referenced, ...manifest.keys};

    for (final fileName in filesToInclude) {
      if (!MediaStoreService.isValidMediaFileName(fileName)) continue;
      final bytes = await mediaStore.readMediaBytes(fileName);
      if (bytes == null || bytes.isEmpty) continue;
      archive.addFile(
        ArchiveFile(
          '${MediaStoreService.mediaFolderName}/$fileName',
          bytes.length,
          bytes,
        ),
      );
    }

    final encoded = ZipEncoder().encode(archive);
    if (encoded == null) {
      throw StateError('ZIP arşivi oluşturulamadı.');
    }
    return Uint8List.fromList(encoded);
  }

  Future<void> importKistasArchiveBytes(Uint8List bytes) async {
    if (bytes.length >= 4 &&
        bytes[0] == 0x50 &&
        bytes[1] == 0x4B &&
        bytes[2] == 0x03 &&
        bytes[3] == 0x04) {
      final archive = ZipDecoder().decodeBytes(bytes);
      String? backupJson;

      for (final file in archive) {
        if (!file.isFile) continue;
        final entryName = file.name.replaceAll(r'\', '/');
        if (entryName == 'backup.json') {
          final content = file.content as List<int>;
          backupJson = utf8.decode(content);
          continue;
        }
        if (entryName.startsWith(MediaStoreService.mediaRefPrefix)) {
          final fileName =
              entryName.substring(MediaStoreService.mediaRefPrefix.length);
          if (!MediaStoreService.isValidMediaFileName(fileName)) {
            throw FormatException(
              'Güvenlik nedeniyle geçersiz medya dosya adı reddedildi: $entryName',
            );
          }
          final content = Uint8List.fromList(file.content as List<int>);
          if (content.isNotEmpty) {
            await mediaStore.writeValidatedMedia(fileName, content);
          }
        }
      }

      if (backupJson == null) {
        throw const FormatException('Arşivde backup.json bulunamadı.');
      }
      await importData(backupJson);
      return;
    }

    final rawJson = utf8.decode(bytes);
    await importData(rawJson);
  }

  String exportData() {
    return jsonEncode(exportSyncSnapshot());
  }

  Future<void> importData(String raw) async {
    final data = jsonDecode(raw);
    if (data is! Map<String, dynamic>) {
      throw const FormatException('Geçersiz yedek formatı.');
    }

    final questionsRaw = data['questionEntries'];
    if (questionsRaw is List) {
      final questions = questionsRaw
          .whereType<Map<String, dynamic>>()
          .map(QuestionEntry.fromJson)
          .toList();
      for (final q in questions) {
        await _db.addQuestion(_mapToQuestionEntity(q));
      }
    }

    final examsRaw = data['mockExams'];
    if (examsRaw is List) {
      final exams = examsRaw
          .whereType<Map<String, dynamic>>()
          .map(MockExam.fromJson)
          .toList();
      for (final e in exams) {
        _mockExamMeta[e.id] = {
          'examScope': e.examScope,
          'focusSubject': e.focusSubject,
          'focusTopic': e.focusTopic,
        };
        await _db.addMockExam(_mapToMockExamEntity(e));
      }
      await _persistMockExamMeta();
    }

    final topicsRaw = data['userTopics'];
    if (topicsRaw is List) {
      final importedTopics = topicsRaw
          .whereType<Map<String, dynamic>>()
          .map(TopicSummary.fromJson)
          .toList();
      await addUserTopics(importedTopics);
    }

    final flashcardsRaw = data['flashcards'];
    if (flashcardsRaw is Map) {
      for (final entry in flashcardsRaw.entries) {
        final topicTitle = entry.key.toString();
        final rawList = entry.value;
        if (rawList is List) {
          final cards = rawList
              .whereType<Map<String, dynamic>>()
              .map(Flashcard.fromJson)
              .toList();
          if (cards.isNotEmpty) {
            await saveFlashcards(topicTitle, cards);
          }
        }
      }
    }

    final profilesRaw = data['examProfiles'];
    if (profilesRaw is List) {
      final importedProfiles = profilesRaw
          .whereType<Map<String, dynamic>>()
          .map(ExamProfile.fromJson)
          .toList();
      await _saveExamProfiles(importedProfiles);
    }

    final scheduleRaw = data['weeklySchedule'];
    if (scheduleRaw is List) {
      final importedBlocks = scheduleRaw
          .whereType<Map<String, dynamic>>()
          .map(StudyScheduleBlock.fromJson)
          .toList();
      await replaceWeeklySchedule(importedBlocks);
    }

    final starredRaw = data['starredQuestions'];
    if (starredRaw is List) {
      final importedStarred = starredRaw
          .whereType<Map<String, dynamic>>()
          .map(StarredQuestion.fromJson)
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      await _saveStarredQuestions(importedStarred);
    }

    final starredKeysRaw = data['starredMistakeKeys'];
    if (starredKeysRaw is List) {
      final importedKeys = starredKeysRaw
          .whereType<String>()
          .where((k) => k.trim().isNotEmpty)
          .toSet();
      await _saveStarredMistakeKeys(importedKeys);
    }

    final importedName = data['userName'];
    if (importedName is String) {
      await setUserName(importedName);
    }

    final notificationsRaw = data['notifications'];
    if (notificationsRaw is List) {
      final notifs = notificationsRaw
          .whereType<Map<String, dynamic>>()
          .map(AppNotification.fromJson)
          .toList();
      for (final n in notifs) {
        await _db.addNotification(_mapToNotificationEntity(n));
      }
    }

    final targetsRaw = data['aiGoalTargets'];
    final targets = <String, int>{};
    if (targetsRaw is Map) {
      for (final entry in targetsRaw.entries) {
        final key = entry.key?.toString();
        final value = entry.value;
        if (key == null) continue;
        if (value is int) {
          targets[key] = value;
        } else if (value is num) {
          targets[key] = value.round();
        } else if (value is String) {
          final parsed = int.tryParse(value);
          if (parsed != null) targets[key] = parsed;
        }
      }
    }
    await setAiGoalTargets(targets);

    final updatedRaw = data['aiGoalUpdatedAt'] as String?;
    await setAiGoalUpdatedAt(
      updatedRaw == null ? null : DateTime.tryParse(updatedRaw),
    );

    await setAiGoalCadence(
      data['aiGoalCadence'] as String? ?? aiGoalCadence.value,
    );
    await setAiNotificationsEnabled(
      data['aiNotificationsEnabled'] as bool? ?? aiNotificationsEnabled.value,
    );

    final importedProgram = data['aiProgramLast'] as String?;
    if (importedProgram != null) {
      await setAiProgram(importedProgram);
    }

    final examDateRaw = data['examDate'] as String?;
    if (examDateRaw != null) {
      final parsedDate = DateTime.tryParse(examDateRaw);
      if (parsedDate != null) {
        await setExamDate(parsedDate);
      }
    }

    await setReminderEnabled(
      data['reminderEnabled'] as bool? ?? reminderEnabled.value,
    );
    await setReminderTime(
      data['reminderTime'] as String? ?? reminderTime.value,
    );
    await setWeeklyPlanEnabled(
      data['weeklyPlanEnabled'] as bool? ?? weeklyPlanEnabled.value,
    );
    await setWeeklyPlanTime(
      data['weeklyPlanTime'] as String? ?? weeklyPlanTime.value,
    );
    await setWeeklyPlanWeekday(
      data['weeklyPlanWeekday'] as int? ?? weeklyPlanWeekday.value,
    );

    final importedDailyGoal = data['dailyGoal'];
    if (importedDailyGoal is num) {
      await setDailyGoal(importedDailyGoal.round());
    }

    await _load();
    await _seedMissingSyncMetadata();
  }

  Future<void> saveTopicUpdate(TopicSummary topic) async {
    await updateUserTopic(topic);
  }

  /// Preserved for compatibility — clears notes/summary without deleting the topic.
  Future<void> deleteTopicUpdate(String topicId) async {
    await clearTopicNotes(topicId);
  }

  Future<void> clearAll() async {
    await _db.clearAllData();
    _flashcardMeta.clear();
    _mockExamMeta.clear();
    await _prefs.remove(_flashcardProgressKey);
    await _prefs.remove(_mockExamMetaKey);
    await _prefs.remove(_weeklyScheduleKey);
    await _prefs.remove(_examProfilesKey);
    await _prefs.remove(_starredQuestionsKey);
    await _prefs.remove(_starredMistakeKeysKey);
    await _prefs.remove(_aiGoalTargetsKey);
    await _prefs.remove(_aiGoalUpdatedAtKey);
    await _prefs.remove(_aiProgramLastKey);
    await _prefs.remove(_aiProgramUpdatedAtKey);
    await _prefs.setBool(_catalogInitializedKey, true);

    questionEntries.value = [];
    mockExams.value = [];
    userTopics.value = [];
    customTopics.value = {};
    flashcards.value = {};
    notifications.value = [];
    examProfiles.value = [];
    weeklySchedule.value = [];
    starredQuestions.value = [];
    starredMistakeKeys.value = {};
    aiGoalTargets.value = {};
    aiGoalUpdatedAt.value = null;
    aiProgramLast.value = null;
    aiProgramUpdatedAt.value = null;
  }

  // --- SETTINGS / PREFS ---

  Future<void> setUserName(String value) async {
    final trimmed = value.trim();
    userName.value = trimmed;
    await _prefs.setString(_userNameKey, trimmed);
    await syncMeta.touchSettings();
  }

  Future<void> setDailyGoal(int value) async {
    final clamped = value.clamp(10, 500);
    dailyGoal.value = clamped;
    await _prefs.setInt(_dailyGoalKey, clamped);
    await syncMeta.touchSettings();
  }

  Future<void> incrementAiRequestCount() async {
    final current = aiRequestCountToday.value;
    aiRequestCountToday.value = current + 1;
    await _prefs.setInt('ai_request_count_today', current + 1);
    await _prefs.setString(
      'ai_request_last_date',
      DateTime.now().toIso8601String(),
    );
  }

  Future<void> setGeminiApiKey(String value) async {
    final trimmed = value.trim();
    geminiApiKey.value = trimmed;
    await _prefs.setString(_geminiApiKey, trimmed);
  }

  Future<void> setGeminiModel(String value) async {
    geminiModel.value = value;
    await _prefs.setString(_geminiModel, value);
  }

  Future<void> setTheme(String key) async {
    final resolved = AppColors.resolveKey(key);
    themeKey.value = resolved;
    await _prefs.setString(_themeKey, resolved);
  }

  Future<void> toggleLightDarkTheme() async {
    await setTheme(AppColors.toggleLightDarkKey(themeKey.value));
  }

  Future<void> setExamDate(DateTime date) async {
    examDate.value = date;
    await _prefs.setString(_examDateKey, date.toIso8601String());
    await syncMeta.touchSettings();
  }

  Future<void> setAiGoalCadence(String cadence) async {
    aiGoalCadence.value = cadence;
    await _prefs.setString(_aiGoalCadenceKey, cadence);
    await syncMeta.touchSettings();
  }

  Future<void> setAiNotificationsEnabled(bool value) async {
    aiNotificationsEnabled.value = value;
    await _prefs.setBool(_aiNotificationsEnabledKey, value);
    await syncMeta.touchSettings();
  }

  Future<void> setAiGoalTargets(Map<String, int> value) async {
    aiGoalTargets.value = value;
    await _prefs.setString(_aiGoalTargetsKey, jsonEncode(value));
    await syncMeta.touchSettings();
  }

  Future<void> setAiGoalUpdatedAt(DateTime? value) async {
    aiGoalUpdatedAt.value = value;
    if (value == null) {
      await _prefs.remove(_aiGoalUpdatedAtKey);
      await syncMeta.touchSettings();
      return;
    }
    await _prefs.setString(_aiGoalUpdatedAtKey, value.toIso8601String());
    await syncMeta.touchSettings();
  }

  // --- NOTIFICATIONS ---

  Future<void> addNotification(AppNotification notification) async {
    await _db.addNotification(_mapToNotificationEntity(notification));
    await syncMeta.touch(SyncCollections.notifications, notification.id);
    await _refreshNotifications();
  }

  Future<void> markNotificationRead(String id) async {
    await _db.markNotificationRead(id);
    await syncMeta.touch(SyncCollections.notifications, id);
    await _refreshNotifications();
  }

  Future<void> markAllNotificationsRead() async {
    final ids = notifications.value.map((n) => n.id).toList();
    await _db.markAllNotificationsRead();
    if (ids.isNotEmpty) {
      await syncMeta.touchAll(SyncCollections.notifications, ids);
    }
    await _refreshNotifications();
  }

  Future<void> clearNotifications() async {
    final ids = notifications.value.map((n) => n.id).toList();
    await _db.clearNotifications();
    if (ids.isNotEmpty) {
      await syncMeta.tombstoneAll(SyncCollections.notifications, ids);
    }
    await _refreshNotifications();
  }

  Future<void> _refreshNotifications() async {
    final entities = await _db.getAllNotifications();
    notifications.value = entities.map(_mapFromNotificationEntity).toList();
  }

  Future<void> setAiProgram(String? value) async {
    aiProgramLast.value = value;
    aiProgramUpdatedAt.value = value == null ? null : DateTime.now();
    if (value == null) {
      await _prefs.remove(_aiProgramLastKey);
      await _prefs.remove(_aiProgramUpdatedAtKey);
      await syncMeta.touchSettings();
      return;
    }
    await _prefs.setString(_aiProgramLastKey, value);
    await _prefs.setString(
      _aiProgramUpdatedAtKey,
      aiProgramUpdatedAt.value!.toIso8601String(),
    );
    await syncMeta.touchSettings();
  }

  Future<void> setReminderEnabled(bool value) async {
    reminderEnabled.value = value;
    await _prefs.setBool(_reminderEnabledKey, value);
    await syncMeta.touchSettings();
  }

  Future<void> setReminderTime(String value) async {
    reminderTime.value = value;
    await _prefs.setString(_reminderTimeKey, value);
    await syncMeta.touchSettings();
  }

  Future<void> setReminderLastShown(DateTime? value) async {
    reminderLastShown.value = value;
    if (value == null) {
      await _prefs.remove(_reminderLastShownKey);
      return;
    }
    await _prefs.setString(_reminderLastShownKey, value.toIso8601String());
  }

  Future<void> setWeeklyPlanEnabled(bool value) async {
    weeklyPlanEnabled.value = value;
    await _prefs.setBool(_weeklyPlanEnabledKey, value);
    await syncMeta.touchSettings();
  }

  Future<void> setWeeklyPlanTime(String value) async {
    weeklyPlanTime.value = value;
    await _prefs.setString(_weeklyPlanTimeKey, value);
    await syncMeta.touchSettings();
  }

  Future<void> setWeeklyPlanWeekday(int value) async {
    weeklyPlanWeekday.value = value;
    await _prefs.setInt(_weeklyPlanWeekdayKey, value);
    await syncMeta.touchSettings();
  }

  // --- LOAD ---

  Future<void> _load() async {
    _flashcardMeta = _decodeFlashcardMeta(
      _prefs.getString(_flashcardProgressKey),
    );
    _mockExamMeta = _decodeMockExamMeta(
      _prefs.getString(_mockExamMetaKey),
    );
    await _refreshQuestions();
    await _refreshMockExams();
    await _refreshTopics();
    await _refreshFlashcards();
    await _refreshNotifications();

    examProfiles.value = _decodeExamProfiles(
      _prefs.getString(_examProfilesKey),
    );
    weeklySchedule.value = _decodeWeeklySchedule(
      _prefs.getString(_weeklyScheduleKey),
    );
    starredQuestions.value = _decodeStarredQuestions(
      _prefs.getString(_starredQuestionsKey),
    );
    starredMistakeKeys.value =
        (_prefs.getStringList(_starredMistakeKeysKey) ?? const []).toSet();
    userName.value = _prefs.getString(_userNameKey) ?? '';

    geminiApiKey.value = _prefs.getString(_geminiApiKey) ?? '';
    geminiModel.value = _prefs.getString(_geminiModel) ?? '';
    themeKey.value = AppColors.resolveKey(
      _prefs.getString(_themeKey) ?? AppColors.defaultThemeKey,
    );
    final examDateRaw = _prefs.getString(_examDateKey);
    if (examDateRaw != null) {
      final parsed = DateTime.tryParse(examDateRaw);
      if (parsed != null) examDate.value = parsed;
    }

    final lastAiDateRaw = _prefs.getString('ai_request_last_date');
    final now = DateTime.now();
    if (lastAiDateRaw != null) {
      final lastDate = DateTime.tryParse(lastAiDateRaw);
      if (lastDate != null &&
          lastDate.year == now.year &&
          lastDate.month == now.month &&
          lastDate.day == now.day) {
        aiRequestCountToday.value = _prefs.getInt('ai_request_count_today') ?? 0;
      } else {
        aiRequestCountToday.value = 0;
        await _prefs.setInt('ai_request_count_today', 0);
      }
    }

    dailyGoal.value = _prefs.getInt(_dailyGoalKey) ?? 50;
    aiGoalCadence.value = _prefs.getString(_aiGoalCadenceKey) ?? 'daily';
    aiNotificationsEnabled.value =
        _prefs.getBool(_aiNotificationsEnabledKey) ?? false;
    aiGoalTargets.value = _decodeAiGoalTargets(
      _prefs.getString(_aiGoalTargetsKey),
    );
    final updatedAtRaw = _prefs.getString(_aiGoalUpdatedAtKey);
    aiGoalUpdatedAt.value =
        updatedAtRaw == null ? null : DateTime.tryParse(updatedAtRaw);
    aiProgramLast.value = _prefs.getString(_aiProgramLastKey);
    final programUpdatedRaw = _prefs.getString(_aiProgramUpdatedAtKey);
    aiProgramUpdatedAt.value = programUpdatedRaw == null
        ? null
        : DateTime.tryParse(programUpdatedRaw);
    reminderEnabled.value = _prefs.getBool(_reminderEnabledKey) ?? false;
    reminderTime.value = _prefs.getString(_reminderTimeKey) ?? '20:00';
    final reminderLastRaw = _prefs.getString(_reminderLastShownKey);
    reminderLastShown.value =
        reminderLastRaw == null ? null : DateTime.tryParse(reminderLastRaw);
    weeklyPlanEnabled.value = _prefs.getBool(_weeklyPlanEnabledKey) ?? false;
    weeklyPlanTime.value = _prefs.getString(_weeklyPlanTimeKey) ?? '09:00';
    weeklyPlanWeekday.value =
        _prefs.getInt(_weeklyPlanWeekdayKey) ?? DateTime.monday;
  }

  // --- DECODERS ---

  Map<String, int> _decodeAiGoalTargets(String? raw) {
    if (raw == null || raw.isEmpty) return {};
    try {
      final data = jsonDecode(raw);
      if (data is! Map) return {};
      final result = <String, int>{};
      for (final entry in data.entries) {
        final key = entry.key?.toString();
        final value = entry.value;
        if (key != null && value is num) result[key] = value.round();
      }
      return result;
    } catch (e) {
      debugPrint('AppRepository: Failed to decode AI goal targets: $e');
      return {};
    }
  }

  List<ExamProfile> _decodeExamProfiles(String? raw) {
    if (raw == null || raw.isEmpty) return [];
    try {
      final data = jsonDecode(raw);
      if (data is! List) return [];
      return data
          .whereType<Map<String, dynamic>>()
          .map(ExamProfile.fromJson)
          .toList();
    } catch (e) {
      debugPrint('AppRepository: Failed to decode exam profiles: $e');
      return [];
    }
  }

  List<StudyScheduleBlock> _decodeWeeklySchedule(String? raw) {
    if (raw == null || raw.isEmpty) return [];
    try {
      final data = jsonDecode(raw);
      if (data is! List) return [];
      return data
          .whereType<Map<String, dynamic>>()
          .map(StudyScheduleBlock.fromJson)
          .toList();
    } catch (e) {
      debugPrint('AppRepository: Failed to decode weekly schedule: $e');
      return [];
    }
  }

  List<StarredQuestion> _decodeStarredQuestions(String? raw) {
    if (raw == null || raw.isEmpty) return [];
    try {
      final data = jsonDecode(raw);
      if (data is! List) return [];
      return data
          .whereType<Map<String, dynamic>>()
          .map(StarredQuestion.fromJson)
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    } catch (e) {
      debugPrint('AppRepository: Failed to decode starred questions: $e');
      return [];
    }
  }

  Map<String, Map<String, dynamic>> _decodeFlashcardMeta(String? raw) {
    if (raw == null || raw.isEmpty) return {};
    try {
      final data = jsonDecode(raw);
      if (data is! Map) return {};
      final result = <String, Map<String, dynamic>>{};
      for (final entry in data.entries) {
        if (entry.value is Map) {
          result[entry.key.toString()] =
              Map<String, dynamic>.from(entry.value as Map);
        }
      }
      return result;
    } catch (e) {
      debugPrint('AppRepository: Failed to decode flashcard meta: $e');
      return {};
    }
  }

  // --- MAPPERS ---

  QuestionEntity _mapToQuestionEntity(QuestionEntry m) {
    return QuestionEntity()
      ..originalId = m.id
      ..bookName = m.bookName
      ..subject = m.subject
      ..topic = m.topic
      ..correct = m.correct
      ..wrong = m.wrong
      ..blank = m.blank
      ..minutes = m.minutes
      ..note = m.note
      ..createdAt = m.createdAt
      ..errorTags = m.errorTags
      ..examType = m.examType
      ..imagePaths = m.imagePaths
      ..isSolved = m.isSolved;
  }

  QuestionEntry _mapFromQuestionEntity(QuestionEntity e) {
    return QuestionEntry(
      id: e.originalId,
      bookName: e.bookName,
      subject: e.subject,
      topic: e.topic,
      correct: e.correct,
      wrong: e.wrong,
      blank: e.blank,
      minutes: e.minutes,
      note: e.note,
      createdAt: e.createdAt,
      errorTags: e.errorTags,
      examType: e.examType,
      imagePaths: e.imagePaths,
      isSolved: e.isSolved,
    );
  }

  Future<void> markQuestionAsSolved(String id) async {
    await _db.markQuestionAsSolved(id);
    await syncMeta.touch(SyncCollections.questionEntries, id);
    await _refreshQuestions();
  }

  MockExamEntity _mapToMockExamEntity(MockExam m) {
    return MockExamEntity()
      ..originalId = m.id
      ..title = m.title
      ..dateLabel = m.dateLabel
      ..correct = m.correct
      ..wrong = m.wrong
      ..blank = m.blank
      ..totalNet = m.totalNet
      ..minutes = m.minutes
      ..note = m.note
      ..createdAt = m.createdAt
      ..examType = m.examType
      ..subjectNetsJson = jsonEncode(m.subjectNets)
      ..subjectMinutesJson = jsonEncode(m.subjectMinutes);
  }

  MockExam _mapFromMockExamEntity(MockExamEntity e) {
    final nets = <String, double>{};
    if (e.subjectNetsJson.isNotEmpty) {
      final decoded = jsonDecode(e.subjectNetsJson);
      if (decoded is Map) {
        decoded.forEach((k, v) {
          if (v is num) nets[k.toString()] = v.toDouble();
        });
      }
    }
    final mins = <String, int>{};
    if (e.subjectMinutesJson.isNotEmpty) {
      final decoded = jsonDecode(e.subjectMinutesJson);
      if (decoded is Map) {
        decoded.forEach((k, v) {
          if (v is num) mins[k.toString()] = v.round();
        });
      }
    }
    final meta = _mockExamMeta[e.originalId];
    return MockExam(
      id: e.originalId,
      title: e.title,
      dateLabel: e.dateLabel,
      correct: e.correct,
      wrong: e.wrong,
      blank: e.blank,
      totalNet: e.totalNet,
      minutes: e.minutes,
      note: e.note,
      createdAt: e.createdAt,
      examType: e.examType,
      subjectNets: nets,
      subjectMinutes: mins,
      examScope: meta?['examScope'] ?? 'Genel Deneme',
      focusSubject: meta?['focusSubject'] ?? '',
      focusTopic: meta?['focusTopic'] ?? '',
    );
  }

  Map<String, Map<String, String>> _decodeMockExamMeta(String? raw) {
    if (raw == null || raw.isEmpty) return {};
    try {
      final data = jsonDecode(raw);
      if (data is! Map) return {};
      final result = <String, Map<String, String>>{};
      for (final entry in data.entries) {
        if (entry.value is Map) {
          final inner = <String, String>{};
          (entry.value as Map).forEach((k, v) {
            if (v != null) inner[k.toString()] = v.toString();
          });
          result[entry.key.toString()] = inner;
        }
      }
      return result;
    } catch (e) {
      debugPrint('AppRepository: Failed to decode mock exam meta: $e');
      return {};
    }
  }

  TopicEntity _mapToTopicEntity(TopicSummary m) {
    return TopicEntity()
      ..originalId = m.id
      ..subject = m.subject
      ..title = m.title
      ..nextReview = m.nextReview
      ..summary = m.summary
      ..notes = m.notes
      ..importance = m.importance
      ..tag = m.tag
      ..aiInsights = m.aiInsights
          .map(
            (i) => TopicInsightEntity()
              ..originalId = i.id
              ..summary = i.summary
              ..notes = i.notes
              ..createdAt = i.createdAt,
          )
          .toList();
  }

  TopicSummary _mapFromTopicEntity(TopicEntity e) {
    return TopicSummary(
      id: e.originalId,
      subject: e.subject,
      title: e.title,
      nextReview: e.nextReview,
      summary: e.summary,
      notes: e.notes,
      importance: e.importance,
      tag: e.tag,
      aiInsights: e.aiInsights
          .map(
            (i) => TopicInsight(
              id: i.originalId,
              summary: i.summary,
              notes: i.notes,
              createdAt: i.createdAt,
            ),
          )
          .toList(),
    );
  }

  FlashcardEntity _mapToFlashcardEntity(Flashcard m, String topic) {
    return FlashcardEntity()
      ..originalId = m.id
      ..topicTitle = topic
      ..question = m.question
      ..answer = m.answer
      ..hint = m.hint;
  }

  Flashcard _mapFromFlashcardEntity(FlashcardEntity e) {
    final meta = _flashcardMeta[e.originalId];
    return Flashcard(
      id: e.originalId,
      question: e.question,
      answer: e.answer,
      hint: e.hint,
      box: (meta?['box'] as num?)?.toInt() ?? 1,
      nextReview: meta?['nextReview'] is String
          ? (DateTime.tryParse(meta!['nextReview'] as String) ?? DateTime.now())
          : DateTime.now(),
      isLearned: meta?['isLearned'] as bool? ?? false,
      topicTitle: e.topicTitle,
    );
  }

  NotificationEntity _mapToNotificationEntity(AppNotification m) {
    return NotificationEntity()
      ..originalId = m.id
      ..title = m.title
      ..body = m.body
      ..createdAt = m.createdAt
      ..unread = m.unread;
  }

  AppNotification _mapFromNotificationEntity(NotificationEntity e) {
    return AppNotification(
      id: e.originalId,
      title: e.title,
      body: e.body,
      createdAt: e.createdAt,
      unread: e.unread,
    );
  }

  // --- QUERIES & ANALYTICS ---

  List<QuestionEntry> entriesForTopic(String topic, {String? subject}) {
    return questionEntries.value.where((entry) {
      if (entry.topic != topic) return false;
      if (subject != null && subject.isNotEmpty) {
        return entry.subject == subject;
      }
      return true;
    }).toList();
  }

  List<QuestionEntry> entriesForSubject(String subject) {
    return questionEntries.value
        .where((entry) => entry.subject == subject)
        .toList();
  }

  List<TopicProgress> buildTopicProgress({String? tag, String? subject}) {
    final entries = questionEntries.value;
    final filteredTopics = topics.where((topic) {
      if (tag != null && tag != 'Tümü' && topic.tag != tag) return false;
      if (subject != null && subject != 'Tümü' && topic.subject != subject) {
        return false;
      }
      return true;
    });

    return filteredTopics.map((topic) {
      final topicEntries = entries
          .where((entry) =>
              entry.subject == topic.subject && entry.topic == topic.title)
          .toList();
      return TopicProgress.fromEntries(topic, topicEntries);
    }).toList();
  }

  List<TopicProgress> weakestTopics({
    int limit = 3,
    String? tag,
    String? subject,
  }) {
    final progress = buildTopicProgress(tag: tag, subject: subject)
        .where((item) => item.totalQuestions > 0)
        .toList();
    progress.sort((a, b) {
      final aPriority = (1 - a.accuracy) * a.topic.importance;
      final bPriority = (1 - b.accuracy) * b.topic.importance;
      return bPriority.compareTo(aPriority);
    });
    if (progress.length <= limit) return progress;
    return progress.sublist(0, limit);
  }

  int calculateCurrentStreak() {
    final activityDates = <DateTime>{};
    for (final entry in questionEntries.value) {
      activityDates.add(
        DateTime(entry.createdAt.year, entry.createdAt.month, entry.createdAt.day),
      );
    }
    for (final exam in mockExams.value) {
      activityDates.add(
        DateTime(exam.createdAt.year, exam.createdAt.month, exam.createdAt.day),
      );
    }
    if (activityDates.isEmpty) return 0;

    final now = DateTime.now();
    var cursor = DateTime(now.year, now.month, now.day);
    if (!activityDates.contains(cursor)) {
      final yesterday = cursor.subtract(const Duration(days: 1));
      if (!activityDates.contains(yesterday)) return 0;
      cursor = yesterday;
    }

    var streak = 0;
    while (activityDates.contains(cursor)) {
      streak++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return streak;
  }

  String buildWeeklyScheduleSummary() {
    final blocks = weeklySchedule.value;
    if (blocks.isEmpty) {
      final program = aiProgramLast.value;
      if (program != null && program.trim().isNotEmpty) {
        final firstLine = program.trim().split('\n').first;
        return firstLine.length > 120
            ? '${firstLine.substring(0, 120)}…'
            : firstLine;
      }
      return 'Bu hafta için çalışma programını planla.';
    }
    final todayBlocks = scheduleForDay(DateTime.now().weekday);
    if (todayBlocks.isNotEmpty) {
      final subjects = todayBlocks.map((b) => b.subject).toSet().join(', ');
      return 'Bugünkü programında ${todayBlocks.length} blok var: $subjects';
    }
    return 'Haftalık programında ${blocks.length} çalışma bloğu planlı.';
  }
}

class SyncMergeResult {
  const SyncMergeResult({
    required this.appliedRemoteUpserts,
    required this.appliedRemoteDeletes,
    required this.localWinsCount,
    required this.referencedMediaFiles,
  });

  final int appliedRemoteUpserts;
  final int appliedRemoteDeletes;
  final int localWinsCount;
  final Set<String> referencedMediaFiles;

  int get totalRemoteApplied => appliedRemoteUpserts + appliedRemoteDeletes;
}

class TopicProgress {
  TopicProgress({
    required this.topic,
    required this.correct,
    required this.wrong,
    required this.blank,
    required this.minutes,
    required this.lastStudied,
  });

  final TopicSummary topic;
  final int correct;
  final int wrong;
  final int blank;
  final int minutes;
  final DateTime? lastStudied;

  int get totalQuestions => correct + wrong + blank;
  double get accuracy => totalQuestions == 0 ? 0 : correct / totalQuestions;
  double get progressRatio => totalQuestions == 0
      ? 0
      : (totalQuestions / 200).clamp(0.0, 1.0);
  int get progressPercent => (progressRatio * 100).round();

  static TopicProgress fromEntries(
    TopicSummary topic,
    List<QuestionEntry> entries,
  ) {
    var correct = 0;
    var wrong = 0;
    var blank = 0;
    var minutes = 0;
    DateTime? lastStudied;

    for (final entry in entries) {
      correct += entry.effectiveCorrect;
      wrong += entry.effectiveWrong;
      blank += entry.blank;
      minutes += entry.minutes;
      if (lastStudied == null || entry.createdAt.isAfter(lastStudied)) {
        lastStudied = entry.createdAt;
      }
    }

    return TopicProgress(
      topic: topic,
      correct: correct,
      wrong: wrong,
      blank: blank,
      minutes: minutes,
      lastStudied: lastStudied,
    );
  }
}

class AppRepositoryScope extends InheritedWidget {
  AppRepositoryScope({
    super.key,
    required this.repository,
    LanSyncService? lanSync,
    required super.child,
  }) : lanSync = lanSync ?? LanSyncService(repository: repository);

  final AppRepository repository;
  final LanSyncService lanSync;

  static AppRepository of(BuildContext context) {
    final scope =
        context.dependOnInheritedWidgetOfExactType<AppRepositoryScope>();
    if (scope == null) {
      throw StateError('AppRepositoryScope bulunamadı.');
    }
    return scope.repository;
  }

  static LanSyncService syncOf(BuildContext context) {
    final scope =
        context.dependOnInheritedWidgetOfExactType<AppRepositoryScope>();
    if (scope == null) {
      throw StateError('AppRepositoryScope bulunamadı.');
    }
    return scope.lanSync;
  }

  @override
  bool updateShouldNotify(AppRepositoryScope oldWidget) {
    return oldWidget.repository != repository || oldWidget.lanSync != lanSync;
  }
}
