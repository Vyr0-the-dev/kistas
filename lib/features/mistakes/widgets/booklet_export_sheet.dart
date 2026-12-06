import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/repositories/app_repository.dart';
import '../../../core/services/question_booklet_pdf_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/in_app_notice.dart';

enum BookletSourceFilter {
  starredOnly,
  unsolvedMistakes,
  allMistakes,
  combined,
}

extension BookletSourceFilterX on BookletSourceFilter {
  String get label {
    switch (this) {
      case BookletSourceFilter.starredOnly:
        return 'Yıldızlı Kasa';
      case BookletSourceFilter.unsolvedMistakes:
        return 'Bekleyen Hatalar';
      case BookletSourceFilter.allMistakes:
        return 'Tüm Hatalar';
      case BookletSourceFilter.combined:
        return 'Hata + Yıldızlı';
    }
  }

  String get defaultTitle {
    switch (this) {
      case BookletSourceFilter.starredOnly:
        return 'Yıldızlı Kasa Tekrar Kitapçığı';
      case BookletSourceFilter.unsolvedMistakes:
        return 'Hata Defteri Tekrar Testi';
      case BookletSourceFilter.allMistakes:
        return 'Hata Defteri Arşiv Kitapçığı';
      case BookletSourceFilter.combined:
        return 'Kıstas Karma Tekrar Kitapçığı';
    }
  }

  int get accentHex {
    switch (this) {
      case BookletSourceFilter.starredOnly:
        return 0xB45309;
      case BookletSourceFilter.unsolvedMistakes:
      case BookletSourceFilter.allMistakes:
        return 0x0F766E;
      case BookletSourceFilter.combined:
        return 0x1D4ED8;
    }
  }
}

Future<void> showQuestionBookletPdfSheet(
  BuildContext context, {
  required BookletSourceFilter initialSource,
  String? initialTopic,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _QuestionBookletPdfSheet(
      initialSource: initialSource,
      initialTopic: initialTopic,
    ),
  );
}

class _QuestionBookletPdfSheet extends StatefulWidget {
  const _QuestionBookletPdfSheet({
    required this.initialSource,
    this.initialTopic,
  });

  final BookletSourceFilter initialSource;
  final String? initialTopic;

  @override
  State<_QuestionBookletPdfSheet> createState() =>
      _QuestionBookletPdfSheetState();
}

class _QuestionBookletPdfSheetState extends State<_QuestionBookletPdfSheet> {
  late BookletSourceFilter _source;
  BookletLayout _layout = BookletLayout.grid2x2;
  BookletOrder _order = BookletOrder.bySubjectTopic;
  String? _selectedSubject;
  String? _selectedTopic;
  bool _includeAppendixKey = true;
  bool _userEditedTitle = false;
  bool _isGenerating = false;
  late final TextEditingController _titleController;

  @override
  void initState() {
    super.initState();
    _source = widget.initialSource;
    _selectedTopic = widget.initialTopic;
    _titleController = TextEditingController(text: _computeDefaultTitle());
  }

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  String _computeDefaultTitle() {
    if (_selectedTopic != null && _selectedTopic!.trim().isNotEmpty) {
      return '${_selectedTopic!.trim()} — Tekrar Kitapçığı';
    }
    if (_selectedSubject != null && _selectedSubject!.trim().isNotEmpty) {
      return '${_selectedSubject!.trim()} — ${_source.defaultTitle}';
    }
    return _source.defaultTitle;
  }

  void _syncTitleIfNotEdited() {
    if (!_userEditedTitle) {
      _titleController.text = _computeDefaultTitle();
    }
  }

  List<BookletQuestionItem> _collectBaseItems(AppRepository repository) {
    final entries = repository.questionEntries.value;
    final standalone = repository.starredQuestions.value;
    final starredKeys = repository.starredMistakeKeys.value;
    final items = <BookletQuestionItem>[];
    final seenPaths = <String>{};

    void addUnique(BookletQuestionItem item) {
      if (seenPaths.add(item.imagePath)) {
        items.add(item);
      }
    }

    if (_source == BookletSourceFilter.starredOnly ||
        _source == BookletSourceFilter.combined) {
      for (final q in standalone) {
        for (final path in q.imagePaths) {
          addUnique(
            BookletQuestionItem(
              subject: q.subject,
              topic: q.topic,
              bookName: q.bookName,
              note: q.note,
              tags: q.tags,
              imagePath: path,
              createdAt: q.createdAt,
              isStarred: true,
            ),
          );
        }
      }
      for (final e in entries) {
        for (final path in e.imagePaths) {
          if (starredKeys.contains(AppRepository.mistakePhotoKey(e.id, path))) {
            addUnique(
              BookletQuestionItem(
                subject: e.subject,
                topic: e.topic,
                bookName: e.bookName,
                note: e.note,
                tags: e.errorTags,
                imagePath: path,
                createdAt: e.createdAt,
                isStarred: true,
                isSolved: e.isSolved,
              ),
            );
          }
        }
      }
    }

    if (_source == BookletSourceFilter.unsolvedMistakes ||
        _source == BookletSourceFilter.allMistakes ||
        _source == BookletSourceFilter.combined) {
      for (final e in entries) {
        if (_source == BookletSourceFilter.unsolvedMistakes && e.isSolved) {
          continue;
        }
        for (final path in e.imagePaths) {
          final isStarred =
              starredKeys.contains(AppRepository.mistakePhotoKey(e.id, path));
          addUnique(
            BookletQuestionItem(
              subject: e.subject,
              topic: e.topic,
              bookName: e.bookName,
              note: e.note,
              tags: e.errorTags,
              imagePath: path,
              createdAt: e.createdAt,
              isStarred: isStarred,
              isSolved: e.isSolved,
            ),
          );
        }
      }
    }

    return items;
  }

  List<BookletQuestionItem> _filterItems(List<BookletQuestionItem> base) {
    return base.where((item) {
      if (_selectedSubject != null &&
          item.subject.trim() != _selectedSubject!.trim()) {
        return false;
      }
      if (_selectedTopic != null &&
          item.topic.trim() != _selectedTopic!.trim()) {
        return false;
      }
      return true;
    }).toList();
  }

  Future<void> _generateAndShare(
    AppRepository repository,
    List<BookletQuestionItem> filtered,
  ) async {
    if (_isGenerating || filtered.isEmpty) return;
    setState(() => _isGenerating = true);
    try {
      final title = _titleController.text.trim().isEmpty
          ? _source.defaultTitle
          : _titleController.text.trim();

      final saved = await QuestionBookletPdfService.generateAndSaveFile(
        items: filtered,
        options: BookletOptions(
          title: title,
          studentName: repository.userName.value.trim(),
          layout: _layout,
          order: _order,
          includeAppendixKey: _includeAppendixKey,
          accentColorHex: _source.accentHex,
        ),
      );

      final kb = (saved.result.bytes.length / 1024).round();
      final sizeLabel = kb >= 1024
          ? '${(kb / 1024).toStringAsFixed(1)} MB'
          : '$kb KB';

      await Share.shareXFiles(
        [XFile(saved.file.path, mimeType: 'application/pdf')],
        subject: title,
        text: '$title (${saved.result.questionCount} soru • ${saved.result.pageCount} sayfa)',
      );

      if (!mounted) return;
      final missingSuffix = saved.result.missingImageCount > 0
          ? ' • ${saved.result.missingImageCount} eksik görsel'
          : '';
      InAppNotice.show(
        context,
        'PDF kitapçık hazır (${saved.result.questionCount} soru • ${saved.result.pageCount} sayfa • $sizeLabel$missingSuffix).',
      );
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        InAppNotice.show(context, 'PDF kitapçık oluşturulamadı: $e');
      }
    } finally {
      if (mounted) setState(() => _isGenerating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final repository = AppRepositoryScope.of(context);
    final colors = AppColors.of(context);
    final baseItems = _collectBaseItems(repository);
    final subjects = baseItems
        .map((e) => e.subject.trim())
        .where((s) => s.isNotEmpty)
        .toSet()
        .toList()
      ..sort();

    if (_selectedSubject != null && !subjects.contains(_selectedSubject)) {
      _selectedSubject = null;
    }

    final filtered = _filterItems(baseItems);
    final questionPages = filtered.isEmpty
        ? 0
        : (filtered.length / _layout.perPage).ceil();
    final estimatedPages =
        filtered.isEmpty ? 0 : questionPages + (_includeAppendixKey ? 1 : 0);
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
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: colors.primary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.picture_as_pdf_outlined,
                      color: colors.primary,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'PDF Test Kitapçığı Oluştur',
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(
                                color: colors.textPrimary,
                                fontWeight: FontWeight.w800,
                              ),
                        ),
                        Text(
                          filtered.isEmpty
                              ? 'Seçilen filtrede soru bulunamadı'
                              : '${filtered.length} soru • ~$estimatedPages A4 sayfa',
                          style: TextStyle(
                            color: filtered.isEmpty
                                ? colors.danger
                                : colors.primary,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close_rounded, color: colors.textSecondary),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                'Soru Kaynağı',
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: BookletSourceFilter.values.map((src) {
                  final selected = _source == src;
                  return ChoiceChip(
                    selected: selected,
                    showCheckmark: false,
                    label: Text(src.label),
                    selectedColor: colors.primary,
                    backgroundColor: colors.subtleFill,
                    side: BorderSide(
                      color: selected ? colors.primary : colors.border,
                    ),
                    labelStyle: TextStyle(
                      color: selected ? colors.onPrimary : colors.textPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 12.5,
                    ),
                    onSelected: (_) {
                      setState(() {
                        _source = src;
                        _selectedTopic = null;
                        _syncTitleIfNotEdited();
                      });
                    },
                  );
                }).toList(),
              ),
              if (subjects.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  'Ders Filtresi',
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: const Text('Tüm Dersler'),
                          selected: _selectedSubject == null &&
                              _selectedTopic == null,
                          showCheckmark: false,
                          selectedColor: colors.primary.withValues(alpha: 0.16),
                          backgroundColor: colors.subtleFill,
                          side: BorderSide(
                            color: _selectedSubject == null &&
                                    _selectedTopic == null
                                ? colors.primary
                                : colors.border,
                          ),
                          labelStyle: TextStyle(
                            color: _selectedSubject == null &&
                                    _selectedTopic == null
                                ? colors.primary
                                : colors.textSecondary,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                          onSelected: (_) {
                            setState(() {
                              _selectedSubject = null;
                              _selectedTopic = null;
                              _syncTitleIfNotEdited();
                            });
                          },
                        ),
                      ),
                      if (_selectedTopic != null)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: InputChip(
                            label: Text('Konu: $_selectedTopic'),
                            selected: true,
                            showCheckmark: false,
                            selectedColor:
                                colors.warning.withValues(alpha: 0.18),
                            onDeleted: () {
                              setState(() {
                                _selectedTopic = null;
                                _syncTitleIfNotEdited();
                              });
                            },
                          ),
                        ),
                      ...subjects.map((subject) {
                        final active = _selectedSubject == subject;
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(subject),
                            selected: active,
                            showCheckmark: false,
                            selectedColor:
                                colors.primary.withValues(alpha: 0.16),
                            backgroundColor: colors.subtleFill,
                            side: BorderSide(
                              color: active ? colors.primary : colors.border,
                            ),
                            labelStyle: TextStyle(
                              color: active
                                  ? colors.primary
                                  : colors.textSecondary,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                            onSelected: (_) {
                              setState(() {
                                _selectedSubject = active ? null : subject;
                                _selectedTopic = null;
                                _syncTitleIfNotEdited();
                              });
                            },
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Text(
                'Sayfa Düzeni (A4)',
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: BookletLayout.values.map((layout) {
                  final selected = _layout == layout;
                  return ChoiceChip(
                    selected: selected,
                    showCheckmark: false,
                    label: Text(layout.label),
                    selectedColor: colors.primary,
                    backgroundColor: colors.subtleFill,
                    side: BorderSide(
                      color: selected ? colors.primary : colors.border,
                    ),
                    labelStyle: TextStyle(
                      color: selected ? colors.onPrimary : colors.textPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 12.5,
                    ),
                    onSelected: (_) => setState(() => _layout = layout),
                  );
                }).toList(),
              ),
              const SizedBox(height: 4),
              Text(
                _layout.subtitle,
                style: TextStyle(color: colors.textMuted, fontSize: 12),
              ),
              const SizedBox(height: 12),
              Text(
                'Soru Sıralaması',
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: BookletOrder.values.map((order) {
                  final selected = _order == order;
                  return ChoiceChip(
                    selected: selected,
                    showCheckmark: false,
                    label: Text(order.label),
                    selectedColor: colors.primary.withValues(alpha: 0.16),
                    backgroundColor: colors.subtleFill,
                    side: BorderSide(
                      color: selected ? colors.primary : colors.border,
                    ),
                    labelStyle: TextStyle(
                      color: selected ? colors.primary : colors.textPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 12.5,
                    ),
                    onSelected: (_) => setState(() => _order = order),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _titleController,
                onChanged: (_) => _userEditedTitle = true,
                style: TextStyle(color: colors.textPrimary, fontSize: 13.5),
                decoration: InputDecoration(
                  labelText: 'Kitapçık Başlığı',
                  filled: true,
                  fillColor: colors.subtleFill,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: colors.border),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(
                  color: colors.subtleFill,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: colors.border),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.fact_check_outlined,
                      size: 18,
                      color: colors.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Son sayfaya Dizin & Not Anahtarı ekle',
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            'Soruların altında ipucu göstermez; notları ve kontrol çizelgesini arkaya koyar.',
                            style: TextStyle(
                              color: colors.textMuted,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Switch.adaptive(
                      value: _includeAppendixKey,
                      onChanged: (v) =>
                          setState(() => _includeAppendixKey = v),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: (_isGenerating || filtered.isEmpty)
                    ? null
                    : () => _generateAndShare(repository, filtered),
                icon: _isGenerating
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.picture_as_pdf_rounded),
                label: Text(
                  _isGenerating
                      ? 'PDF Kitapçık Hazırlanıyor...'
                      : 'PDF Oluştur ve Paylaş / Yazdır',
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: colors.primary,
                  foregroundColor: colors.onPrimary,
                  minimumSize: const Size.fromHeight(52),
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
