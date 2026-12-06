import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/repositories/app_repository.dart';
import '../../../core/services/gemini_client.dart';
import '../../../core/services/gemini_share_service.dart';
import '../../../core/services/question_prompt_builder.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/subject_colors.dart';
import '../../../core/widgets/ai_loading_dialog.dart';
import '../../../core/widgets/full_screen_photo_viewer.dart';
import '../../../core/widgets/glass_panel.dart';
import '../../../core/widgets/in_app_notice.dart';

Future<void> showGeminiQuestionSolverSheet(
  BuildContext context, {
  required String imagePath,
  required String subject,
  required String topic,
  String bookName = '',
  String note = '',
  GeminiClient? geminiClient,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) => _GeminiQuestionSolverSheet(
      imagePath: imagePath,
      subject: subject,
      topic: topic,
      bookName: bookName,
      note: note,
      geminiClient: geminiClient,
    ),
  );
}

class _GeminiQuestionSolverSheet extends StatefulWidget {
  const _GeminiQuestionSolverSheet({
    required this.imagePath,
    required this.subject,
    required this.topic,
    required this.bookName,
    required this.note,
    this.geminiClient,
  });

  final String imagePath;
  final String subject;
  final String topic;
  final String bookName;
  final String note;
  final GeminiClient? geminiClient;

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

  Future<void> _copyPrompt() async {
    await Clipboard.setData(ClipboardData(text: _effectivePrompt));
    if (!mounted) return;
    InAppNotice.show(context, 'Türkçe çözüm promptu panoya kopyalandı.');
  }

  Future<void> _sendToGeminiApp() async {
    if (_isSending) return;
    setState(() => _isSending = true);
    try {
      final file = File(widget.imagePath);
      if (!await file.exists()) {
        if (mounted) {
          InAppNotice.show(context, 'Soru fotoğrafı cihazda bulunamadı.');
        }
        return;
      }

      final result = await GeminiShareService.sendPhotoAndPromptToGemini(
        imagePath: widget.imagePath,
        prompt: _effectivePrompt,
        subject: '${widget.subject} • ${widget.topic}',
      );
      if (!mounted) return;
      if (result.launchedGeminiDirectly) {
        InAppNotice.show(
          context,
          'Gemini açıldı. Prompt panoya da kopyalandı (gerekirse yapıştır).',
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

  Future<void> _solveInApp() async {
    if (_isSending) return;
    final repository = AppRepositoryScope.of(context);
    final apiKey = repository.geminiApiKey.value.trim();
    if (apiKey.isEmpty) {
      InAppNotice.show(
        context,
        'Uygulama içi çözüm için Profil > AI Asistanı bölümünden Gemini API anahtarı ekle veya Gemini Uygulamasına Gönder.',
      );
      return;
    }

    final file = File(widget.imagePath);
    if (!await file.exists()) {
      if (mounted) {
        InAppNotice.show(context, 'Soru fotoğrafı cihazda bulunamadı.');
      }
      return;
    }
    if (!mounted) return;

    setState(() => _isSending = true);
    final rootNavigator = Navigator.of(context, rootNavigator: true);
    final loadingMessage = _style.requestsAnnotatedImages
        ? 'Gemini soruyu inceliyor ve görselli adım adım çözümü hazırlıyor...'
        : 'Gemini soruyu adım adım çözüyor...';

    AiLoadingDialog.show<void>(context, status: loadingMessage);
    var loadingClosed = false;
    void closeLoading() {
      if (!loadingClosed && rootNavigator.canPop()) {
        loadingClosed = true;
        rootNavigator.pop();
      }
    }

    try {
      final bytes = await file.readAsBytes();
      final mimeType = GeminiClient.detectMimeType(widget.imagePath, bytes);
      final client = widget.geminiClient ?? GeminiClient();
      final response = await client.solveQuestionWithImage(
        apiKey: apiKey,
        imageBytes: bytes,
        mimeType: mimeType,
        prompt: _effectivePrompt,
        preferredModel: repository.geminiModel.value,
        requestAnnotatedImages: _style.requestsAnnotatedImages,
      );
      await repository.incrementAiRequestCount();
      closeLoading();

      if (!mounted) return;
      final promptSnapshot = _effectivePrompt;
      final navigator = Navigator.of(context);
      navigator.pop();
      await navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => GeminiSolutionScreen(
            imagePath: widget.imagePath,
            subject: widget.subject,
            topic: widget.topic,
            bookName: widget.bookName,
            promptUsed: promptSnapshot,
            response: response,
          ),
        ),
      );
    } catch (e) {
      closeLoading();
      if (mounted) {
        InAppNotice.show(
          context,
          'Uygulama içi çözüm alınamadı ($e). Fotoğrafı doğrudan Gemini uygulamasına gönderebilirsin.',
        );
      }
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final subjectStyle = SubjectColors.of(widget.subject, isDark: colors.isDark);
    final repository = AppRepositoryScope.of(context);
    final hasApiKey = repository.geminiApiKey.value.trim().isNotEmpty;
    final domainText = QuestionPromptBuilder.domainLabel(_domain);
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
                      paths: [widget.imagePath],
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
                              File(widget.imagePath),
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
              const SizedBox(height: 14),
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
                onPressed: _isSending ? null : _sendToGeminiApp,
                icon: const Icon(Icons.auto_awesome_rounded),
                label: const Text('Gemini Uygulamasına Gönder'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: colors.primary,
                  foregroundColor: colors.onPrimary,
                  minimumSize: const Size.fromHeight(50),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _isSending ? null : _solveInApp,
                icon: Icon(
                  Icons.bolt_rounded,
                  color: hasApiKey ? colors.primary : colors.textMuted,
                ),
                label: Text(
                  hasApiKey
                      ? 'Uygulama İçinde Çöz (API • Görselli)'
                      : 'Uygulama İçinde Çöz (API Anahtarı Gerekli)',
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor:
                      hasApiKey ? colors.textPrimary : colors.textSecondary,
                  side: BorderSide(
                    color: hasApiKey ? colors.primary : colors.border,
                  ),
                  minimumSize: const Size.fromHeight(48),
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

class GeminiSolutionScreen extends StatelessWidget {
  const GeminiSolutionScreen({
    super.key,
    required this.imagePath,
    required this.subject,
    required this.topic,
    required this.bookName,
    required this.promptUsed,
    required this.response,
  });

  final String imagePath;
  final String subject;
  final String topic;
  final String bookName;
  final String promptUsed;
  final GeminiMultimodalResponse response;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final generatedImages = response.images;
    final generatedViewerItems = <PhotoViewerItem>[
      for (var i = 0; i < generatedImages.length; i++)
        PhotoViewerItem.memory(
          generatedImages[i],
          caption: 'Gemini Çözüm Görseli ${i + 1} • $topic',
          heroTag: 'gemini_step_img_$i',
        ),
    ];

    var imageIndexCounter = 0;

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Text('Gemini Soru Çözümü'),
        centerTitle: true,
        actions: [
          IconButton(
            tooltip: 'Çözümü Kopyala',
            icon: const Icon(Icons.copy_rounded),
            onPressed: () async {
              final text = response.combinedText;
              if (text.isEmpty) return;
              await Clipboard.setData(ClipboardData(text: text));
              if (context.mounted) {
                InAppNotice.show(context, 'Çözüm metni panoya kopyalandı.');
              }
            },
          ),
          IconButton(
            tooltip: 'Gemini Uygulamasına Gönder',
            icon: const Icon(Icons.open_in_new_rounded),
            onPressed: () async {
              await GeminiShareService.sendPhotoAndPromptToGemini(
                imagePath: imagePath,
                prompt: promptUsed,
                subject: '$subject • $topic',
              );
              if (context.mounted) {
                InAppNotice.show(
                  context,
                  'Fotoğraf ve prompt Gemini paylaşımına aktarıldı.',
                );
              }
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          GlassPanel(
            padding: const EdgeInsets.all(14),
            radius: BorderRadius.circular(20),
            child: Row(
              children: [
                GestureDetector(
                  onTap: () => FullScreenPhotoViewer.openFiles(
                    context,
                    paths: [imagePath],
                    title: topic.isEmpty ? subject : topic,
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: SizedBox(
                      width: 64,
                      height: 64,
                      child: Image.file(
                        File(imagePath),
                        fit: BoxFit.cover,
                        cacheWidth: 220,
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
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        topic.isEmpty ? subject : '$subject • $topic',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w800,
                          fontSize: 14.5,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          _BadgePill(
                            icon: response.usedImageOutput
                                ? Icons.draw_rounded
                                : Icons.auto_awesome,
                            label: response.usedImageOutput
                                ? '${generatedImages.length} Çözüm Görseli'
                                : response.modelUsed,
                            color: colors.primary,
                          ),
                          if (bookName.isNotEmpty)
                            _BadgePill(
                              icon: Icons.menu_book_outlined,
                              label: bookName,
                              color: colors.textSecondary,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (response.fallbackNote != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: colors.warning.withValues(alpha: colors.isDark ? 0.14 : 0.10),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: colors.warning.withValues(alpha: 0.35),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    response.fallbackNote!,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 12.5,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: () async {
                      await GeminiShareService.sendPhotoAndPromptToGemini(
                        imagePath: imagePath,
                        prompt: promptUsed,
                        subject: '$subject • $topic',
                      );
                    },
                    icon: const Icon(Icons.open_in_new_rounded, size: 16),
                    label: const Text('Gemini Uygulamasında Görselli Çöz'),
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          for (final part in response.parts)
            if (part.isImage)
              _SolutionImageCard(
                bytes: part.imageBytes!,
                stepNumber: ++imageIndexCounter,
                onTapFullScreen: () => FullScreenPhotoViewer.open(
                  context,
                  items: generatedViewerItems,
                  initialIndex: (imageIndexCounter - 1).clamp(
                    0,
                    generatedViewerItems.length - 1,
                  ),
                  title: 'Gemini Çözüm Görselleri',
                ),
                onShareImage: () => _shareGeneratedImage(
                  context,
                  part.imageBytes!,
                  part.mimeType ?? 'image/png',
                  imageIndexCounter,
                ),
              )
            else if (part.text != null && part.text!.trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: GlassPanel(
                  padding: const EdgeInsets.all(16),
                  radius: BorderRadius.circular(20),
                  child: MarkdownBody(
                    data: part.text!,
                    selectable: true,
                    styleSheet: MarkdownStyleSheet(
                      p: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 14.5,
                        height: 1.55,
                      ),
                      h1: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                      ),
                      h2: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                      h3: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                      ),
                      strong: TextStyle(
                        color: colors.primary,
                        fontWeight: FontWeight.w700,
                      ),
                      listBullet: TextStyle(color: colors.primary),
                      blockquote: TextStyle(color: colors.textSecondary),
                      blockquoteDecoration: BoxDecoration(
                        color: colors.subtleFill,
                        borderRadius: BorderRadius.circular(10),
                        border: Border(
                          left: BorderSide(color: colors.primary, width: 3.5),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
        ],
      ),
    );
  }

  Future<void> _shareGeneratedImage(
    BuildContext context,
    Uint8List bytes,
    String mimeType,
    int stepNumber,
  ) async {
    try {
      final dir = await getTemporaryDirectory();
      final ext = mimeType.contains('jpeg') ? 'jpg' : 'png';
      final file = File(
        '${dir.path}/gemini_solution_${DateTime.now().millisecondsSinceEpoch}_$stepNumber.$ext',
      );
      await file.writeAsBytes(bytes, flush: true);
      await Share.shareXFiles(
        [XFile(file.path)],
        text: '$subject • $topic — Gemini Çözüm Adımı $stepNumber',
      );
    } catch (e) {
      if (context.mounted) {
        InAppNotice.show(context, 'Görsel paylaşılamadı: $e');
      }
    }
  }
}

class _SolutionImageCard extends StatelessWidget {
  const _SolutionImageCard({
    required this.bytes,
    required this.stepNumber,
    required this.onTapFullScreen,
    required this.onShareImage,
  });

  final Uint8List bytes;
  final int stepNumber;
  final VoidCallback onTapFullScreen;
  final VoidCallback onShareImage;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: GlassPanel(
        padding: EdgeInsets.zero,
        radius: BorderRadius.circular(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 8, 8),
              child: Row(
                children: [
                  Icon(Icons.draw_rounded, size: 17, color: colors.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Çözüm Görseli $stepNumber',
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Görseli Paylaş',
                    visualDensity: VisualDensity.compact,
                    onPressed: onShareImage,
                    icon: Icon(
                      Icons.share_outlined,
                      size: 18,
                      color: colors.textSecondary,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Tam Ekran',
                    visualDensity: VisualDensity.compact,
                    onPressed: onTapFullScreen,
                    icon: Icon(
                      Icons.fullscreen_rounded,
                      size: 20,
                      color: colors.primary,
                    ),
                  ),
                ],
              ),
            ),
            GestureDetector(
              onTap: onTapFullScreen,
              child: ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(20),
                ),
                child: Stack(
                  children: [
                    Hero(
                      tag: 'gemini_step_img_${stepNumber - 1}',
                      child: Image.memory(
                        bytes,
                        fit: BoxFit.contain,
                        width: double.infinity,
                      ),
                    ),
                    Positioned(
                      right: 10,
                      bottom: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.68),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.fullscreen_rounded,
                              color: Colors.white,
                              size: 15,
                            ),
                            SizedBox(width: 4),
                            Text(
                              'Tam Ekran',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BadgePill extends StatelessWidget {
  const _BadgePill({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
