import 'dart:collection';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/services/video_url_parser.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/desktop_page_frame.dart';
import '../../../core/widgets/in_app_notice.dart';

class InAppVideoPlayerScreen extends StatefulWidget {
  const InAppVideoPlayerScreen({
    super.key,
    required this.rawUrl,
    this.title,
    this.subtitle,
    this.note,
  });

  final String rawUrl;
  final String? title;
  final String? subtitle;
  final String? note;

  @override
  State<InAppVideoPlayerScreen> createState() => _InAppVideoPlayerScreenState();
}

class _InAppVideoPlayerScreenState extends State<InAppVideoPlayerScreen> {
  static const List<double> _speedOptions = [0.75, 1.0, 1.25, 1.5, 1.75, 2.0];

  ParsedVideoSource? _source;
  InAppWebViewController? _controller;
  double _loadProgress = 0.0;
  double _playbackSpeed = 1.0;
  String? _pageTitle;
  String? _errorMessage;
  bool _isFullscreen = false;
  bool _showSidePanel = true;

  bool get _isTestEnv =>
      !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  bool get _supportsEmbeddedWebView =>
      !_isTestEnv && !kIsWeb && (Platform.isAndroid || Platform.isWindows || Platform.isIOS);

  @override
  void initState() {
    super.initState();
    _source = VideoUrlParser.parse(widget.rawUrl);
    if (_source == null) {
      _errorMessage = 'Geçersiz video bağlantısı.';
    }
    _showSidePanel = (widget.note?.trim().isNotEmpty ?? false);
  }

  @override
  void dispose() {
    if (_isFullscreen && !kIsWeb && Platform.isAndroid) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    }
    super.dispose();
  }

  Future<void> _setSpeed(double speed) async {
    setState(() => _playbackSpeed = speed);
    final ctrl = _controller;
    if (ctrl == null) return;
    try {
      await ctrl.evaluateJavascript(
        source:
            'document.querySelectorAll("video").forEach(function(v){ v.playbackRate = $speed; });',
      );
    } catch (e) {
      debugPrint('InAppVideoPlayer: playbackRate update failed: $e');
    }
  }

  Future<void> _seekBySeconds(int delta) async {
    final ctrl = _controller;
    if (ctrl == null) return;
    try {
      await ctrl.evaluateJavascript(
        source:
            'document.querySelectorAll("video").forEach(function(v){ if (isFinite(v.currentTime)) { v.currentTime = Math.max(0, v.currentTime + ($delta)); } });',
      );
    } catch (e) {
      debugPrint('InAppVideoPlayer: seek failed: $e');
    }
  }

  Future<void> _reload() async {
    setState(() {
      _errorMessage = null;
      _loadProgress = 0.05;
    });
    final ctrl = _controller;
    final source = _source;
    if (ctrl == null || source == null) return;
    try {
      await ctrl.loadUrl(
        urlRequest: URLRequest(
          url: WebUri(source.embedUrl),
          headers: source.headers.isEmpty ? null : source.headers,
        ),
      );
    } catch (e) {
      debugPrint('InAppVideoPlayer: reload failed: $e');
    }
  }

  Future<void> _copyLink() async {
    final url = _source?.originalUrl ?? widget.rawUrl.trim();
    await Clipboard.setData(ClipboardData(text: url));
    if (mounted) {
      InAppNotice.show(context, 'Video bağlantısı kopyalandı.');
    }
  }

  Future<void> _openExternally() async {
    final url = _source?.originalUrl ?? widget.rawUrl.trim();
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      InAppNotice.show(context, 'Tarayıcıda açılamadı.');
    }
  }

  String get _resolvedTitle {
    final explicit = widget.title?.trim();
    if (explicit != null && explicit.isNotEmpty) return explicit;
    final webTitle = _pageTitle?.trim();
    if (webTitle != null &&
        webTitle.isNotEmpty &&
        webTitle.toLowerCase() != 'youtube') {
      return webTitle;
    }
    return 'Ders Videosu';
  }

  Widget _buildWebViewSurface(AppColorsExtension colors) {
    final source = _source;
    if (source == null || _errorMessage != null) {
      return Container(
        color: const Color(0xFF11100E),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.videocam_off_outlined,
              size: 42,
              color: colors.textMuted,
            ),
            const SizedBox(height: 12),
            Text(
              _errorMessage ?? 'Video yüklenemedi.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Color(0xFFF3EFE6),
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: _reload,
                  icon: const Icon(Icons.refresh_rounded, size: 17),
                  label: const Text('Tekrar Dene'),
                ),
                ElevatedButton.icon(
                  onPressed: _openExternally,
                  icon: const Icon(Icons.open_in_new_rounded, size: 17),
                  label: const Text('Tarayıcıda Aç'),
                ),
              ],
            ),
          ],
        ),
      );
    }

    if (!_supportsEmbeddedWebView) {
      return Container(
        color: const Color(0xFF11100E),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: colors.primary.withValues(alpha: 0.2),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.play_arrow_rounded,
                size: 32,
                color: colors.primaryLight,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              _resolvedTitle,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Color(0xFFF3EFE6),
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              source.displayHost,
              style: AppTypography.mono(
                color: const Color(0xFFA9A296),
                fontSize: 12,
              ),
            ),
          ],
        ),
      );
    }

    return Stack(
      children: [
        InAppWebView(
          initialUrlRequest: URLRequest(
            url: WebUri(source.embedUrl),
            headers: source.headers.isEmpty ? null : source.headers,
          ),
          initialSettings: InAppWebViewSettings(
            javaScriptEnabled: true,
            mediaPlaybackRequiresUserGesture: false,
            allowsInlineMediaPlayback: true,
            iframeAllow: 'autoplay; fullscreen; encrypted-media; picture-in-picture',
            iframeAllowFullscreen: true,
            supportMultipleWindows: false,
            javaScriptCanOpenWindowsAutomatically: false,
            transparentBackground: false,
            useShouldOverrideUrlLoading: true,
            useShouldInterceptRequest: Platform.isAndroid,
            builtInZoomControls: false,
            displayZoomControls: false,
          ),
          initialUserScripts: UnmodifiableListView<UserScript>([
            UserScript(
              source: VideoUrlParser.adFreeUserScriptJs,
              injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
              forMainFrameOnly: false,
            ),
          ]),
          onWebViewCreated: (controller) {
            _controller = controller;
          },
          onProgressChanged: (_, progress) {
            if (!mounted) return;
            setState(() => _loadProgress = progress / 100.0);
          },
          onTitleChanged: (_, title) {
            if (!mounted || title == null) return;
            setState(() => _pageTitle = title);
          },
          onLoadStop: (controller, _) async {
            if (_playbackSpeed != 1.0) {
              await _setSpeed(_playbackSpeed);
            }
          },
          onReceivedError: (_, request, error) {
            if (!mounted) return;
            if (request.isForMainFrame == true) {
              setState(() {
                _errorMessage = 'Video yüklenemedi (${error.description}).';
              });
            }
          },
          shouldInterceptRequest: (_, request) async {
            final uri = Uri.tryParse(request.url.toString());
            if (uri != null && VideoUrlParser.isBlockedAdUrl(uri)) {
              return WebResourceResponse(
                contentType: 'text/plain',
                data: Uint8List(0),
                statusCode: 204,
                reasonPhrase: 'Blocked',
              );
            }
            return null;
          },
          shouldOverrideUrlLoading: (_, navigationAction) async {
            final uri = Uri.tryParse(navigationAction.request.url.toString());
            if (uri == null) return NavigationActionPolicy.CANCEL;
            if (VideoUrlParser.isBlockedAdUrl(uri)) {
              return NavigationActionPolicy.CANCEL;
            }
            // Keep navigation inside the study player; block outbound ad hops.
            if (navigationAction.isForMainFrame &&
                source.isYouTube &&
                uri.host.toLowerCase().contains('youtube') &&
                !uri.path.startsWith('/embed')) {
              return NavigationActionPolicy.CANCEL;
            }
            return NavigationActionPolicy.ALLOW;
          },
          onEnterFullscreen: (_) {
            if (!mounted) return;
            setState(() => _isFullscreen = true);
            if (Platform.isAndroid) {
              SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
              SystemChrome.setPreferredOrientations(const [
                DeviceOrientation.landscapeLeft,
                DeviceOrientation.landscapeRight,
              ]);
            }
          },
          onExitFullscreen: (_) {
            if (!mounted) return;
            setState(() => _isFullscreen = false);
            if (Platform.isAndroid) {
              SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
              SystemChrome.setPreferredOrientations(const [
                DeviceOrientation.portraitUp,
                DeviceOrientation.portraitDown,
                DeviceOrientation.landscapeLeft,
                DeviceOrientation.landscapeRight,
              ]);
            }
          },
        ),
        if (_loadProgress > 0 && _loadProgress < 0.99)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: LinearProgressIndicator(
              value: _loadProgress,
              minHeight: 2.5,
              backgroundColor: Colors.transparent,
              color: colors.primaryLight,
            ),
          ),
      ],
    );
  }

  Widget _buildSpeedStrip(AppColorsExtension colors) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final speed in _speedOptions)
          InkWell(
            onTap: () => _setSpeed(speed),
            borderRadius: BorderRadius.circular(8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: (_playbackSpeed - speed).abs() < 0.01
                    ? colors.primary
                    : colors.subtleFill,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: (_playbackSpeed - speed).abs() < 0.01
                      ? colors.primary
                      : colors.border,
                ),
              ),
              child: Text(
                '${speed == speed.truncateToDouble() ? speed.toInt() : speed}x',
                style: AppTypography.mono(
                  color: (_playbackSpeed - speed).abs() < 0.01
                      ? colors.onPrimary
                      : colors.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildAdFreeBadge(AppColorsExtension colors) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: colors.primarySoft,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: colors.primary.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.verified_user_outlined, size: 14, color: colors.primary),
          const SizedBox(width: 5),
          Text(
            'Reklamsız Odak',
            style: AppTypography.ui(
              color: colors.primary,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isDesktop = MediaQuery.of(context).size.width >= 900;
    final hasNote = widget.note?.trim().isNotEmpty ?? false;

    if (isDesktop) {
      return Scaffold(
        backgroundColor: colors.background,
        body: SafeArea(
          child: Column(
            children: [
              // Editorial Desktop Cinema Top Bar
              Container(
                height: 58,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: colors.surface,
                  border: Border(bottom: BorderSide(color: colors.border)),
                ),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'Geri',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(
                        Icons.arrow_back_rounded,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              _resolvedTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.editorial(
                                color: colors.textPrimary,
                                fontSize: 19,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          if (widget.subtitle?.trim().isNotEmpty ?? false) ...[
                            const SizedBox(width: 10),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: colors.subtleFill,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: colors.border),
                              ),
                              child: Text(
                                widget.subtitle!.trim(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: colors.textSecondary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(width: 10),
                          _buildAdFreeBadge(colors),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: '10 saniye geri',
                      onPressed: () => _seekBySeconds(-10),
                      icon: Icon(
                        Icons.replay_10_rounded,
                        color: colors.textSecondary,
                      ),
                    ),
                    IconButton(
                      tooltip: '10 saniye ileri',
                      onPressed: () => _seekBySeconds(10),
                      icon: Icon(
                        Icons.forward_10_rounded,
                        color: colors.textSecondary,
                      ),
                    ),
                    const SizedBox(width: 6),
                    PopupMenuButton<double>(
                      tooltip: 'Oynatma Hızı',
                      onSelected: _setSpeed,
                      itemBuilder: (_) => _speedOptions
                          .map(
                            (s) => PopupMenuItem<double>(
                              value: s,
                              child: Text(
                                '${s == s.truncateToDouble() ? s.toInt() : s}x Hız',
                                style: TextStyle(
                                  fontWeight: (_playbackSpeed - s).abs() < 0.01
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                ),
                              ),
                            ),
                          )
                          .toList(),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: colors.subtleFill,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: colors.border),
                        ),
                        child: Text(
                          '${_playbackSpeed == _playbackSpeed.truncateToDouble() ? _playbackSpeed.toInt() : _playbackSpeed}x',
                          style: AppTypography.mono(
                            color: colors.textPrimary,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    if (hasNote)
                      IconButton(
                        tooltip: _showSidePanel ? 'Notu Gizle' : 'Ders Notunu Göster',
                        onPressed: () =>
                            setState(() => _showSidePanel = !_showSidePanel),
                        icon: Icon(
                          _showSidePanel
                              ? Icons.view_sidebar_rounded
                              : Icons.view_sidebar_outlined,
                          color: _showSidePanel
                              ? colors.primary
                              : colors.textSecondary,
                        ),
                      ),
                    IconButton(
                      tooltip: 'Yenile',
                      onPressed: _reload,
                      icon: Icon(
                        Icons.refresh_rounded,
                        color: colors.textSecondary,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Bağlantıyı Kopyala',
                      onPressed: _copyLink,
                      icon: Icon(
                        Icons.link_rounded,
                        color: colors.textSecondary,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Tarayıcıda Aç',
                      onPressed: _openExternally,
                      icon: Icon(
                        Icons.open_in_new_rounded,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: DesktopPageFrame(
                  maxWidth: 1380,
                  desktopHorizontalPadding: 24,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(16),
                            child: Container(
                              decoration: BoxDecoration(
                                color: const Color(0xFF11100E),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(color: colors.border),
                              ),
                              child: _buildWebViewSurface(colors),
                            ),
                          ),
                        ),
                        if (hasNote && _showSidePanel) ...[
                          const SizedBox(width: 18),
                          SizedBox(
                            width: 300,
                            child: Container(
                              padding: const EdgeInsets.all(18),
                              decoration: BoxDecoration(
                                color: colors.surface,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(color: colors.border),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Ders Notu',
                                    style: AppTypography.editorial(
                                      color: colors.textPrimary,
                                      fontSize: 18,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Divider(color: colors.divider, height: 1),
                                  const SizedBox(height: 12),
                                  Expanded(
                                    child: SingleChildScrollView(
                                      child: Text(
                                        widget.note!.trim(),
                                        style: TextStyle(
                                          color: colors.textSecondary,
                                          fontSize: 13.5,
                                          height: 1.55,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    // Mobile Phone Portrait / Landscape Cinema Experience
    return Scaffold(
      backgroundColor: colors.background,
      body: Column(
        children: [
          if (!_isFullscreen)
            Container(
              color: const Color(0xFF11100E),
              child: SafeArea(
                bottom: false,
                child: SizedBox(
                  height: 48,
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(
                          Icons.arrow_back_rounded,
                          color: Color(0xFFF3EFE6),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          _resolvedTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFFF3EFE6),
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Yenile',
                        onPressed: _reload,
                        icon: const Icon(
                          Icons.refresh_rounded,
                          color: Color(0xFFA9A296),
                          size: 20,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Tarayıcıda Aç',
                        onPressed: _openExternally,
                        icon: const Icon(
                          Icons.open_in_new_rounded,
                          color: Color(0xFFA9A296),
                          size: 20,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (_isFullscreen)
            Expanded(child: _buildWebViewSurface(colors))
          else ...[
            AspectRatio(
              aspectRatio: 16 / 9,
              child: _buildWebViewSurface(colors),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _resolvedTitle,
                              style: AppTypography.editorial(
                                color: colors.textPrimary,
                                fontSize: 21,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            if (widget.subtitle?.trim().isNotEmpty ?? false) ...[
                              const SizedBox(height: 3),
                              Text(
                                widget.subtitle!.trim(),
                                style: TextStyle(
                                  color: colors.textSecondary,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      _buildAdFreeBadge(colors),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: colors.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'Oynatma Hızı',
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const Spacer(),
                            IconButton(
                              tooltip: '10 saniye geri',
                              visualDensity: VisualDensity.compact,
                              onPressed: () => _seekBySeconds(-10),
                              icon: Icon(
                                Icons.replay_10_rounded,
                                color: colors.textSecondary,
                                size: 20,
                              ),
                            ),
                            IconButton(
                              tooltip: '10 saniye ileri',
                              visualDensity: VisualDensity.compact,
                              onPressed: () => _seekBySeconds(10),
                              icon: Icon(
                                Icons.forward_10_rounded,
                                color: colors.textSecondary,
                                size: 20,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        _buildSpeedStrip(colors),
                        const SizedBox(height: 12),
                        Divider(color: colors.divider, height: 1),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              onPressed: _copyLink,
                              icon: const Icon(Icons.link_rounded, size: 16),
                              label: const Text('Bağlantıyı Kopyala'),
                            ),
                            OutlinedButton.icon(
                              onPressed: _openExternally,
                              icon: const Icon(
                                Icons.open_in_new_rounded,
                                size: 16,
                              ),
                              label: const Text('Tarayıcıda Aç'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (hasNote) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: colors.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: colors.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Ders Notu',
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            widget.note!.trim(),
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 13,
                              height: 1.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
