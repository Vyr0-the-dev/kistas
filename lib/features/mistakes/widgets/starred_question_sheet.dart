import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/models/starred_question.dart';
import '../../../core/repositories/app_repository.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/full_screen_photo_viewer.dart';
import '../../../core/widgets/in_app_notice.dart';

const List<String> kStarredVaultTags = [
  'Sınavda Çıkar',
  'Kaliteli Soru',
  'Ek Çizim',
  'Pratik Yol',
  'Tuzak Soru',
];

Future<StarredQuestion?> showAddStarredQuestionSheet(
  BuildContext context, {
  String? initialImagePath,
  String? initialSubject,
  String? initialTopic,
  StarredQuestion? existing,
}) {
  return showModalBottomSheet<StarredQuestion>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _AddStarredQuestionSheet(
      initialImagePath: initialImagePath,
      initialSubject: initialSubject,
      initialTopic: initialTopic,
      existing: existing,
    ),
  );
}

class _AddStarredQuestionSheet extends StatefulWidget {
  const _AddStarredQuestionSheet({
    this.initialImagePath,
    this.initialSubject,
    this.initialTopic,
    this.existing,
  });

  final String? initialImagePath;
  final String? initialSubject;
  final String? initialTopic;
  final StarredQuestion? existing;

  @override
  State<_AddStarredQuestionSheet> createState() =>
      _AddStarredQuestionSheetState();
}

class _AddStarredQuestionSheetState extends State<_AddStarredQuestionSheet> {
  late final TextEditingController _subjectController;
  late final TextEditingController _topicController;
  late final TextEditingController _bookController;
  late final TextEditingController _noteController;
  late final List<String> _imagePaths;
  late final Set<String> _selectedTags;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _subjectController = TextEditingController(
      text: e?.subject ?? widget.initialSubject ?? '',
    );
    _topicController = TextEditingController(
      text: e?.topic ?? widget.initialTopic ?? '',
    );
    _bookController = TextEditingController(text: e?.bookName ?? '');
    _noteController = TextEditingController(text: e?.note ?? '');
    _imagePaths = List<String>.from(e?.imagePaths ?? const []);
    if (widget.initialImagePath != null &&
        widget.initialImagePath!.trim().isNotEmpty &&
        !_imagePaths.contains(widget.initialImagePath)) {
      _imagePaths.add(widget.initialImagePath!);
    }
    _selectedTags = Set<String>.from(e?.tags ?? const []);
  }

  @override
  void dispose() {
    _subjectController.dispose();
    _topicController.dispose();
    _bookController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto(ImageSource source) async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(source: source);
      if (picked == null) return;
      final dir = await getApplicationDocumentsDirectory();
      final name =
          'vault_${DateTime.now().millisecondsSinceEpoch}_${_imagePaths.length}.jpg';
      final saved = await File(picked.path).copy('${dir.path}/$name');
      if (!mounted) return;
      setState(() => _imagePaths.add(saved.path));
    } catch (e) {
      if (mounted) {
        InAppNotice.show(context, 'Fotoğraf eklenemedi: $e');
      }
    }
  }

  Future<void> _showPickSourceSheet() async {
    final colors = AppColors.of(context);
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.camera_alt_outlined, color: colors.textPrimary),
              title: Text(
                'Kameradan Çek',
                style: TextStyle(color: colors.textPrimary),
              ),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
            ListTile(
              leading:
                  Icon(Icons.photo_library_outlined, color: colors.textPrimary),
              title: Text(
                'Galeriden Seç',
                style: TextStyle(color: colors.textPrimary),
              ),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source != null) {
      await _pickPhoto(source);
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_imagePaths.isEmpty) {
      InAppNotice.show(context, 'En az bir soru fotoğrafı ekle.');
      return;
    }
    final subject = _subjectController.text.trim();
    final topic = _topicController.text.trim();
    if (subject.isEmpty && topic.isEmpty) {
      InAppNotice.show(context, 'Ders veya konu adını yaz.');
      return;
    }

    setState(() => _saving = true);
    try {
      final repository = AppRepositoryScope.of(context);
      final existing = widget.existing;
      final item = StarredQuestion(
        id: existing?.id ?? 'star-${DateTime.now().microsecondsSinceEpoch}',
        subject: subject.isEmpty ? 'Genel' : subject,
        topic: topic.isEmpty ? (subject.isEmpty ? 'Genel' : subject) : topic,
        bookName: _bookController.text.trim(),
        note: _noteController.text.trim(),
        tags: _selectedTags.toList(),
        imagePaths: List<String>.from(_imagePaths),
        createdAt: existing?.createdAt ?? DateTime.now(),
      );
      if (existing == null) {
        await repository.addStarredQuestion(item);
      } else {
        await repository.updateStarredQuestion(item);
      }
      if (!mounted) return;
      Navigator.of(context).pop(item);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final repository = AppRepositoryScope.of(context);
    final availableSubjects = repository.subjectsForTag(null);
    final selectedSubject = _subjectController.text.trim();
    final topicSuggestions = repository.userTopics.value
        .where((t) =>
            selectedSubject.isEmpty ||
            t.subject.toLowerCase() == selectedSubject.toLowerCase())
        .map((t) => t.title)
        .toSet()
        .take(12)
        .toList();
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(top: BorderSide(color: colors.border)),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 12, 20, 16 + bottomInset),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.border,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: colors.warning.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.star_rounded,
                      color: colors.warning,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      widget.existing == null
                          ? 'Yıldızlı Kasaya Soru Ekle'
                          : 'Yıldızlı Soruyu Düzenle',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close_rounded, color: colors.textSecondary),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: 108,
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  itemCount: _imagePaths.length + 1,
                  itemBuilder: (context, index) {
                    if (index == _imagePaths.length) {
                      return GestureDetector(
                        onTap: _showPickSourceSheet,
                        child: Container(
                          width: 96,
                          decoration: BoxDecoration(
                            color: colors.subtleFill,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: colors.border),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.add_a_photo_outlined,
                                color: colors.warning,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Foto Ekle',
                                style: TextStyle(
                                  color: colors.textSecondary,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }
                    final path = _imagePaths[index];
                    return Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: Stack(
                        children: [
                          GestureDetector(
                            onTap: () => FullScreenPhotoViewer.openFiles(
                              context,
                              paths: _imagePaths,
                              initialIndex: index,
                              title: 'Seçilen Fotoğraflar',
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(16),
                              child: SizedBox(
                                width: 96,
                                height: 108,
                                child: Image.file(
                                  File(path),
                                  fit: BoxFit.cover,
                                  cacheWidth: 260,
                                  errorBuilder: (_, _, _) => Container(
                                    color: colors.subtleFill,
                                    child: Icon(
                                      Icons.broken_image_outlined,
                                      color: colors.textMuted,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            top: 4,
                            right: 4,
                            child: GestureDetector(
                              onTap: () =>
                                  setState(() => _imagePaths.removeAt(index)),
                              child: Container(
                                padding: const EdgeInsets.all(4),
                                decoration: const BoxDecoration(
                                  color: Colors.black54,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.close_rounded,
                                  size: 14,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _subjectController,
                onChanged: (_) => setState(() {}),
                style: TextStyle(color: colors.textPrimary),
                decoration: InputDecoration(
                  labelText: 'Ders',
                  hintText: 'Örn. Geometri, Matematik, Fizik',
                  filled: true,
                  fillColor: colors.subtleFill,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: colors.border),
                  ),
                ),
              ),
              if (availableSubjects.isNotEmpty) ...[
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: availableSubjects.take(10).map((s) {
                      final active = _subjectController.text.trim() == s;
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ActionChip(
                          label: Text(s),
                          backgroundColor: active
                              ? colors.warning.withValues(alpha: 0.16)
                              : colors.subtleFill,
                          side: BorderSide(
                            color: active ? colors.warning : colors.border,
                          ),
                          labelStyle: TextStyle(
                            color: active ? colors.warning : colors.textSecondary,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                          onPressed: () {
                            setState(() => _subjectController.text = s);
                          },
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              TextField(
                controller: _topicController,
                style: TextStyle(color: colors.textPrimary),
                decoration: InputDecoration(
                  labelText: 'Konu',
                  hintText: 'Örn. Üçgende Benzerlik, Çemberde Açı',
                  filled: true,
                  fillColor: colors.subtleFill,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: colors.border),
                  ),
                ),
              ),
              if (topicSuggestions.isNotEmpty) ...[
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: topicSuggestions.map((t) {
                      final active = _topicController.text.trim() == t;
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ActionChip(
                          label: Text(t),
                          backgroundColor: active
                              ? colors.primary.withValues(alpha: 0.14)
                              : colors.subtleFill,
                          side: BorderSide(
                            color: active ? colors.primary : colors.border,
                          ),
                          labelStyle: TextStyle(
                            color: active ? colors.primary : colors.textSecondary,
                            fontSize: 12,
                          ),
                          onPressed: () {
                            setState(() => _topicController.text = t);
                          },
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              TextField(
                controller: _bookController,
                style: TextStyle(color: colors.textPrimary),
                decoration: InputDecoration(
                  labelText: 'Kaynak / Kitap (İsteğe Bağlı)',
                  hintText: 'Örn. 3D Geometri, Orijinal TYT',
                  filled: true,
                  fillColor: colors.subtleFill,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: colors.border),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Yıldızlama Sebebi',
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: kStarredVaultTags.map((tag) {
                  final active = _selectedTags.contains(tag);
                  return FilterChip(
                    selected: active,
                    label: Text(tag),
                    selectedColor: colors.warning.withValues(alpha: 0.18),
                    checkmarkColor: colors.warning,
                    backgroundColor: colors.subtleFill,
                    side: BorderSide(
                      color: active ? colors.warning : colors.border,
                    ),
                    labelStyle: TextStyle(
                      color: active ? colors.warning : colors.textPrimary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                    onSelected: (selected) {
                      setState(() {
                        if (selected) {
                          _selectedTags.add(tag);
                        } else {
                          _selectedTags.remove(tag);
                        }
                      });
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _noteController,
                maxLines: 3,
                minLines: 2,
                style: TextStyle(color: colors.textPrimary),
                decoration: InputDecoration(
                  labelText: 'Not (İsteğe Bağlı)',
                  hintText: 'Kilit fikir, ek çizim ipucu veya dikkat edilecek nokta...',
                  filled: true,
                  fillColor: colors.subtleFill,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: colors.border),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: _saving ? null : _save,
                icon: const Icon(Icons.star_rounded),
                label: Text(
                  widget.existing == null
                      ? 'Yıldızlı Kasaya Kaydet'
                      : 'Değişiklikleri Kaydet',
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: colors.warning,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(50),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
