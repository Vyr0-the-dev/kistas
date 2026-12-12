import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/services/gemini_share_service.dart';
import '../../../core/services/media_store_service.dart';
import '../../../core/services/question_prompt_builder.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/subject_colors.dart';
import '../../../core/widgets/full_screen_photo_viewer.dart';
import '../../../core/widgets/in_app_notice.dart';

Future<void> showGeminiQuestionSolverSheet(
  BuildContext context, {
  required String imagePath,
  List<String>? allImagePaths,
  required String subject,
  required String topic,
  String bookName = '',
  String note = '',
}) {
  final resolvedAll = (allImagePaths == null || allImagePaths.isEmpty)
      ? [imagePath]
      : allImagePaths;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _GeminiQuestionSolverSheet(
      imagePath: imagePath,
      allImagePaths: resolvedAll,
      subject: subject,
      topic: topic,
      bookName: bookName,
      note: note,
    ),
  );
}

class _GeminiQuestionSolverSheet extends StatefulWidget {
  const _GeminiQuestionSolverSheet({
    required this.imagePath,
    required this.allImagePaths,
    required this.subject,
    required this.topic,
    required this.bookName,
    required this.note,
  });

  final String imagePath;
  final List<String> allImagePaths;
  final String subject;
  final String topic;
  final String bookName;
  final String note;

  @override
  State<_GeminiQuestionSolverSheet> createState() =>
      _GeminiQuestionSolverSheetState();
}

class _GeminiQuestionSolverSheetState
    extends State<_GeminiQuestionSolverSheet> {
  QuestionSolveStyle _style = QuestionSolveStyle.visualStepByStep;
  final TextEditingController _extraNoteController = TextEditingController();
  final TextEditingController _promptController = TextEditingController();
  bool _promptExpanded = false;
  bool _userEditedPrompt = false;
  bool _sendAllPhotos = false;
  bool _isSending = false;

  late final QuestionDomain _domain;

  @override
  void initState() {
    super.initState();
    _domain = QuestionPromptBuilder.detectDomain(
      subject: widget.subject,
      topic: widget.topic,
      note: widget.note,
    );
    _rebuildPrompt();
  }

  @override
  void dispose() {
    _extraNoteController.dispose();
    _promptController.dispose();
    super.dispose();
  }

  void _rebuildPrompt({bool force = false}) {
    if (_userEditedPrompt && !force) return;
    _promptController.text = QuestionPromptBuilder.buildPrompt(
      subject: widget.subject,
      topic: widget.topic,
      bookName: widget.bookName,
      note: widget.note,
      customInstruction: _extraNoteController.text.trim(),
      style: _style,
    );
    if (force) _userEditedPrompt = false;
  }

  String get _effectivePrompt => _promptController.text.trim();

  List<String> get _selectedPaths =>
      _sendAllPhotos && widget.allImagePaths.length > 1
          ? widget.allImagePaths
          : [widget.imagePath];

  Future<void> _copyPrompt() async {
    await Clipboard.setData(ClipboardData(text: _effectivePrompt));
    if (!mounted) return;
    InAppNotice.show(context, 'Türkçe çözüm promptu panoya kopyalandı.');
  }

  Future<void> _sendToGemini({bool forceSystemChooser = false}) async {
    if (_isSending) return;
    setState(() => _isSending = true);
    try {
      final existingPaths = <String>[];
      for (final path in _selectedPaths) {
        final resolved = MediaStoreService.resolvePathSync(path);
        if (await File(resolved).exists()) {
          existingPaths.add(resolved);
        }
      }
      if (existingPaths.isEmpty) {
        if (mounted) {
          InAppNotice.show(context, 'Soru fotoğrafı cihazda bulunamadı.');
        }
        return;
      }

      final result = await GeminiShareService.sendPhotosAndPromptToGemini(
        imagePaths: existingPaths,
        prompt: _effectivePrompt,
        subject: '${widget.subject} • ${widget.topic}',
        forceSystemShareSheet: forceSystemChooser,
      );
      if (!mounted) return;
      if (result.launchedGeminiDirectly) {
        InAppNotice.show(
          context,
          'Gemini açıldı. Prompt panoya da kopyalandı — kutu boşsa tek dokunuşla yapıştır.',
        );
      } else {
        InAppNotice.show(
          context,
          'Prompt panoya kopyalandı — paylaşım listesinden Gemini uygulamasını seç.',
        );
      }
    } catch (e) {
      if (mounted) {
        InAppNotice.show(context, 'Gemini paylaşımı başlatılamadı: $e');
      }
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final subjectStyle = SubjectColors.of(widget.subject, isDark: colors.isDark);
    final domainText = QuestionPromptBuilder.domainLabel(_domain);
    final hasMultiplePhotos = widget.allImagePaths.length > 1;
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
              const SizedBox(height: 14),
              Row(
                children: [
                  GestureDetector(
                    onTap: () => FullScreenPhotoViewer.openFiles(
                      context,
                      paths: widget.allImagePaths,
                      initialIndex: widget.allImagePaths
                          .indexOf(widget.imagePath)
                          .clamp(0, widget.allImagePaths.length - 1),
                      title: widget.topic.isEmpty ? widget.subject : widget.topic,
                    ),
                    child: Stack(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: SizedBox(
                            width: 60,
                            height: 60,
                            child: Image.file(
                              File(MediaStoreService.resolvePathSync(widget.imagePath)),
                              fit: BoxFit.cover,
                              cacheWidth: 200,
                              errorBuilder: (_, _, _) => Container(
                                color: colors.subtleFill,
                                child: Icon(
                                  Icons.image_outlined,
                                  color: colors.textMuted,
                                ),
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          right: 4,
                          bottom: 4,
                          child: Container(
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.65),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Icon(
                              Icons.fullscreen_rounded,
                              color: Colors.white,
                              size: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.auto_awesome,
                              size: 16,
                              color: colors.primary,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Gemini ile Soru Çöz',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(
                                    color: colors.textPrimary,
                                    fontWeight: FontWeight.w800,
                                  ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: subjectStyle.tint,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: subjectStyle.border),
                              ),
                              child: Text(
                                '$domainText Promptu',
                                style: TextStyle(
                                  color: subjectStyle.accent,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (widget.topic.isNotEmpty)
                              Text(
                                widget.topic,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: colors.textSecondary,
                                  fontSize: 12,
                                ),
                              ),
                          ],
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
              const SizedBox(height: 16),
              Text(
                'Çözüm Modu',
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: QuestionSolveStyle.values.map((style) {
                  final selected = _style == style;
                  final icon = switch (style) {
                    QuestionSolveStyle.visualStepByStep => Icons.draw_outlined,
                    QuestionSolveStyle.detailedText => Icons.menu_book_outlined,
                    QuestionSolveStyle.socraticHint => Icons.lightbulb_outline,
                  };
                  return ChoiceChip(
                    selected: selected,
                    showCheckmark: false,
                    avatar: Icon(
                      icon,
                      size: 16,
                      color: selected ? colors.onPrimary : colors.textSecondary,
                    ),
                    label: Text(style.label),
                    labelStyle: TextStyle(
                      color: selected ? colors.onPrimary : colors.textPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 12.5,
                    ),
                    selectedColor: colors.primary,
                    backgroundColor: colors.subtleFill,
                    side: BorderSide(
                      color: selected ? colors.primary : colors.border,
                    ),
                    onSelected: (_) {
                      setState(() {
                        _style = style;
                        _rebuildPrompt(force: true);
                      });
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 8),
              Text(
                _style.subtitle,
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 12.5,
                  height: 1.35,
                ),
              ),
              if (hasMultiplePhotos) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: colors.subtleFill,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: colors.border),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.photo_library_outlined,
                        size: 18,
                        color: colors.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Kayıttaki tüm fotoğrafları gönder (${widget.allImagePaths.length})',
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Switch.adaptive(
                        value: _sendAllPhotos,
                        onChanged: (v) => setState(() => _sendAllPhotos = v),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: _extraNoteController,
                onChanged: (_) => setState(() => _rebuildPrompt()),
                style: TextStyle(color: colors.textPrimary, fontSize: 13.5),
                decoration: InputDecoration(
                  hintText:
                      'Ek istek (ör. "Ek çizimi ayrı göster" veya "C şıkkı neden olmuyor?")',
                  hintStyle: TextStyle(color: colors.textMuted, fontSize: 13),
                  prefixIcon: Icon(
                    Icons.tune_rounded,
                    size: 18,
                    color: colors.textSecondary,
                  ),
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
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: colors.border),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Container(
                decoration: BoxDecoration(
                  color: colors.subtleFill,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: colors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () =>
                          setState(() => _promptExpanded = !_promptExpanded),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
                        child: Row(
                          children: [
                            Icon(
                              Icons.description_outlined,
                              size: 17,
                              color: colors.primary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Hazırlanan Türkçe Prompt',
                                style: TextStyle(
                                  color: colors.textPrimary,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Promptu Kopyala',
                              visualDensity: VisualDensity.compact,
                              onPressed: _copyPrompt,
                              icon: Icon(
                                Icons.copy_rounded,
                                size: 17,
                                color: colors.textSecondary,
                              ),
                            ),
                            Icon(
                              _promptExpanded
                                  ? Icons.keyboard_arrow_up_rounded
                                  : Icons.keyboard_arrow_down_rounded,
                              color: colors.textSecondary,
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_promptExpanded) ...[
                      Divider(height: 1, color: colors.border),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            TextField(
                              controller: _promptController,
                              maxLines: 8,
                              minLines: 5,
                              onChanged: (_) => _userEditedPrompt = true,
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontSize: 12.5,
                                height: 1.45,
                              ),
                              decoration: const InputDecoration(
                                border: InputBorder.none,
                                isDense: true,
                                contentPadding: EdgeInsets.zero,
                              ),
                            ),
                            if (_userEditedPrompt)
                              TextButton.icon(
                                onPressed: () =>
                                    setState(() => _rebuildPrompt(force: true)),
                                icon: const Icon(Icons.refresh_rounded, size: 15),
                                label: const Text('Varsayılan Promptu Yükle'),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: _isSending ? null : () => _sendToGemini(),
                icon: const Icon(Icons.auto_awesome_rounded),
                label: Text(
                  _sendAllPhotos && hasMultiplePhotos
                      ? 'Gemini Uygulamasına Gönder (${widget.allImagePaths.length} Foto)'
                      : 'Gemini Uygulamasına Gönder',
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
              const SizedBox(height: 8),
              Text(
                'Fotoğraf doğrudan Gemini uygulamasına aktarılır; Türkçe prompt hem metin olarak gönderilir hem de tek dokunuşla yapıştırabilmen için panoya kopyalanır.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: colors.textMuted,
                  fontSize: 11.5,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _copyPrompt,
                      icon: const Icon(Icons.copy_rounded, size: 17),
                      label: const Text('Promptu Kopyala'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: colors.textPrimary,
                        side: BorderSide(color: colors.border),
                        minimumSize: const Size.fromHeight(44),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isSending
                          ? null
                          : () => _sendToGemini(forceSystemChooser: true),
                      icon: const Icon(Icons.share_outlined, size: 17),
                      label: const Text('Diğer Uygulamalar'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: colors.textPrimary,
                        side: BorderSide(color: colors.border),
                        minimumSize: const Size.fromHeight(44),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
