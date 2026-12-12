enum VideoProvider {
  youtube,
  vimeo,
  web,
}

class ParsedVideoSource {
  const ParsedVideoSource({
    required this.originalUrl,
    required this.embedUrl,
    required this.provider,
    required this.displayHost,
    this.videoId,
    this.playlistId,
    this.startSeconds,
    this.headers = const {},
  });

  final String originalUrl;
  final String embedUrl;
  final VideoProvider provider;
  final String displayHost;
  final String? videoId;
  final String? playlistId;
  final int? startSeconds;
  final Map<String, String> headers;

  bool get isYouTube => provider == VideoProvider.youtube;
  bool get isVimeo => provider == VideoProvider.vimeo;
}

class VideoUrlParser {
  VideoUrlParser._();

  static final RegExp _youtubeIdRe = RegExp(r'^[A-Za-z0-9_-]{11}$');
  static final RegExp _vimeoIdRe = RegExp(r'^\d{5,15}$');
  static final RegExp _hmsRe = RegExp(r'^(?:(\d+)h)?(?:(\d+)m)?(?:(\d+)s?)?$');

  static const List<String> _blockedAdHostFragments = [
    'doubleclick.net',
    'googlesyndication.com',
    'googleadservices.com',
    'adservice.google.',
    'ads.youtube.com',
    'imasdk.googleapis.com',
    'pagead2.googlesyndication.com',
    'tpc.googlesyndication.com',
    'ad.doubleclick.net',
    'static.doubleclick.net',
    'pubads.g.doubleclick.net',
    'securepubads.g.doubleclick.net',
    'taboola.com',
    'outbrain.com',
    'adnxs.com',
    'popads.net',
    'propellerads.com',
    'exoclick.com',
    'mgid.com',
  ];

  static const List<String> _blockedAdPathFragments = [
    '/pagead/',
    '/api/stats/ads',
    '/get_midroll_info',
    '/youtubei/v1/player/ad_break',
    '/ptracking',
    '/pcs/activeview',
    '/generate_204?ad',
  ];

  static ParsedVideoSource? parse(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return null;

    final normalized =
        trimmed.startsWith('http://') || trimmed.startsWith('https://')
            ? trimmed
            : 'https://$trimmed';
    final uri = Uri.tryParse(normalized);
    if (uri == null || !uri.hasAuthority) return null;
    if (uri.scheme != 'http' && uri.scheme != 'https') return null;

    final host = uri.host.toLowerCase();
    final displayHost = host.startsWith('www.') ? host.substring(4) : host;

    if (_isYouTubeHost(host)) {
      final parsedYt = _parseYouTube(uri);
      if (parsedYt != null) {
        return parsedYt;
      }
    }

    if (host == 'vimeo.com' ||
        host.endsWith('.vimeo.com') ||
        host == 'player.vimeo.com') {
      final vimeoId = _extractVimeoId(uri);
      if (vimeoId != null) {
        final embed = Uri.https(
          'player.vimeo.com',
          '/video/$vimeoId',
          {
            'autoplay': '1',
            'dnt': '1',
            'title': '0',
            'byline': '0',
            'portrait': '0',
          },
        ).toString();
        return ParsedVideoSource(
          originalUrl: uri.toString(),
          embedUrl: embed,
          provider: VideoProvider.vimeo,
          displayHost: 'vimeo.com',
          videoId: vimeoId,
        );
      }
    }

    return ParsedVideoSource(
      originalUrl: uri.toString(),
      embedUrl: uri.toString(),
      provider: VideoProvider.web,
      displayHost: displayHost,
    );
  }

  static bool isBlockedAdUrl(Uri uri) {
    final host = uri.host.toLowerCase();
    for (final blocked in _blockedAdHostFragments) {
      if (host == blocked || host.endsWith('.$blocked') || host.contains(blocked)) {
        return true;
      }
    }
    final pathAndQuery =
        '${uri.path.toLowerCase()}${uri.hasQuery ? '?${uri.query.toLowerCase()}' : ''}';
    for (final fragment in _blockedAdPathFragments) {
      if (pathAndQuery.contains(fragment)) {
        return true;
      }
    }
    return false;
  }

  static int? parseStartSeconds(String? raw) {
    if (raw == null) return null;
    final clean = raw.trim().toLowerCase();
    if (clean.isEmpty) return null;
    final direct = int.tryParse(clean);
    if (direct != null && direct >= 0) return direct;
    final match = _hmsRe.firstMatch(clean);
    if (match == null) return null;
    final h = int.tryParse(match.group(1) ?? '') ?? 0;
    final m = int.tryParse(match.group(2) ?? '') ?? 0;
    final s = int.tryParse(match.group(3) ?? '') ?? 0;
    final total = h * 3600 + m * 60 + s;
    return total > 0 ? total : null;
  }

  static bool _isYouTubeHost(String host) {
    return host == 'youtu.be' ||
        host == 'youtube.com' ||
        host.endsWith('.youtube.com') ||
        host == 'youtube-nocookie.com' ||
        host.endsWith('.youtube-nocookie.com');
  }

  static ParsedVideoSource? _parseYouTube(Uri uri) {
    final host = uri.host.toLowerCase();
    final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    String? videoId;
    final playlistId = uri.queryParameters['list']?.trim();

    if (host == 'youtu.be') {
      if (segs.isNotEmpty && _youtubeIdRe.hasMatch(segs.first)) {
        videoId = segs.first;
      }
    } else {
      final vParam = uri.queryParameters['v']?.trim();
      if (vParam != null && _youtubeIdRe.hasMatch(vParam)) {
        videoId = vParam;
      } else if (segs.length >= 2 &&
          (segs[0] == 'embed' ||
              segs[0] == 'shorts' ||
              segs[0] == 'live' ||
              segs[0] == 'v') &&
          _youtubeIdRe.hasMatch(segs[1])) {
        videoId = segs[1];
      }
    }

    final startSeconds = parseStartSeconds(
      uri.queryParameters['t'] ?? uri.queryParameters['start'],
    );

    if (videoId == null && (playlistId == null || playlistId.isEmpty)) {
      return null;
    }

    final query = <String, String>{
      'autoplay': '1',
      'rel': '0',
      'modestbranding': '1',
      'iv_load_policy': '3',
      'playsinline': '1',
      'fs': '1',
      'hl': 'tr',
      if (startSeconds != null && startSeconds > 0) 'start': '$startSeconds',
      if (playlistId != null && playlistId.isNotEmpty) 'list': playlistId,
    };

    final embedPath =
        videoId != null ? '/embed/$videoId' : '/embed/videoseries';
    final embedUrl =
        Uri.https('www.youtube-nocookie.com', embedPath, query).toString();

    return ParsedVideoSource(
      originalUrl: uri.toString(),
      embedUrl: embedUrl,
      provider: VideoProvider.youtube,
      displayHost: 'youtube.com',
      videoId: videoId,
      playlistId:
          (playlistId != null && playlistId.isNotEmpty) ? playlistId : null,
      startSeconds: startSeconds,
      headers: const {
        'Referer': 'https://www.youtube-nocookie.com/',
      },
    );
  }

  static String? _extractVimeoId(Uri uri) {
    final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    for (final seg in segs.reversed) {
      if (_vimeoIdRe.hasMatch(seg)) return seg;
    }
    return null;
  }

  /// Injected at document start inside the embedded WebView (Windows WebView2
  /// and Android WebView) to strip YouTube/web ad payloads, overlays, end-card
  /// clutter, and fast-skip any residual ad slot automatically.
  static const String adFreeUserScriptJs = r'''
(function() {
  if (window.__kistasAdGuardInstalled) return;
  window.__kistasAdGuardInstalled = true;

  var AD_KEYS = ['adPlacements', 'playerAds', 'adSlots', 'adBreakHeartbeatParams'];

  function stripAdsFromObject(obj) {
    if (!obj || typeof obj !== 'object') return obj;
    for (var i = 0; i < AD_KEYS.length; i++) {
      if (AD_KEYS[i] in obj) {
        try {
          obj[AD_KEYS[i]] = Array.isArray(obj[AD_KEYS[i]]) ? [] : undefined;
        } catch (_) {}
      }
    }
    return obj;
  }

  var origParse = JSON.parse;
  JSON.parse = function() {
    var result = origParse.apply(this, arguments);
    if (result && typeof result === 'object') {
      stripAdsFromObject(result);
      if (result.playerResponse) stripAdsFromObject(result.playerResponse);
    }
    return result;
  };

  var style = document.createElement('style');
  style.id = 'kistas-focus-css';
  style.textContent = [
    '.ytp-ad-module, .ytp-ad-overlay-container, .ytp-ad-image-overlay,',
    '.ytp-ad-text-overlay, .ytp-ad-player-overlay, .ytp-ad-progress-list,',
    '.ytp-pause-overlay, .ytp-ce-element, .ytp-endscreen-content,',
    '.ytp-show-cards-title, .ytp-watermark, .iv-branding,',
    '[class*="ad-container"], [id*="google_ads"], iframe[src*="doubleclick"],',
    'iframe[src*="googlesyndication"] {',
    '  display: none !important; opacity: 0 !important; pointer-events: none !important;',
    '}'
  ].join('\n');
  (document.head || document.documentElement).appendChild(style);

  function cleanActiveAd() {
    var skipBtn = document.querySelector(
      '.ytp-ad-skip-button, .ytp-ad-skip-button-modern, .ytp-skip-ad-button'
    );
    if (skipBtn) {
      try { skipBtn.click(); } catch (_) {}
    }
    var player = document.querySelector('.html5-video-player');
    if (player && (player.classList.contains('ad-showing') || player.classList.contains('ad-interrupting'))) {
      var video = player.querySelector('video');
      if (video) {
        try {
          video.muted = true;
          if (isFinite(video.duration) && video.duration > 0) {
            video.currentTime = video.duration;
          }
          video.playbackRate = 16;
        } catch (_) {}
      }
    }
  }

  var observer = new MutationObserver(cleanActiveAd);
  function startObserver() {
    if (document.body) {
      observer.observe(document.body, { childList: true, subtree: true, attributes: true, attributeFilter: ['class'] });
    }
    cleanActiveAd();
  }
  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', startObserver);
  } else {
    startObserver();
  }
  setInterval(cleanActiveAd, 400);
})();
''';
}
