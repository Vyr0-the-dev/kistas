import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../services/media_store_service.dart';

class PhotoViewerItem {
  const PhotoViewerItem.file(
    String path, {
    this.caption,
    this.heroTag,
  })  : filePath = path,
        bytes = null;

  const PhotoViewerItem.memory(
    Uint8List imageBytes, {
    this.caption,
    this.heroTag,
  })  : filePath = null,
        bytes = imageBytes;

  final String? filePath;
  final Uint8List? bytes;
  final String? caption;
  final String? heroTag;
}

class FullScreenPhotoViewer extends StatefulWidget {
  const FullScreenPhotoViewer({
    super.key,
    required this.items,
    this.initialIndex = 0,
    this.title,
    this.actionsBuilder,
  });

  final List<PhotoViewerItem> items;
  final int initialIndex;
  final String? title;
  final List<Widget> Function(BuildContext context, int index)? actionsBuilder;

  static Future<void> open(
    BuildContext context, {
    required List<PhotoViewerItem> items,
    int initialIndex = 0,
    String? title,
    List<Widget> Function(BuildContext context, int index)? actionsBuilder,
  }) {
    if (items.isEmpty) return Future.value();
    final safeInitial = initialIndex.clamp(0, items.length - 1);
    return Navigator.of(context, rootNavigator: true).push(
      PageRouteBuilder<void>(
        opaque: true,
        barrierColor: Colors.black,
        transitionDuration: const Duration(milliseconds: 220),
        reverseTransitionDuration: const Duration(milliseconds: 180),
        pageBuilder: (_, _, _) => FullScreenPhotoViewer(
          items: items,
          initialIndex: safeInitial,
          title: title,
          actionsBuilder: actionsBuilder,
        ),
        transitionsBuilder: (_, animation, _, child) {
          return FadeTransition(opacity: animation, child: child);
        },
      ),
    );
  }

  static Future<void> openFiles(
    BuildContext context, {
    required List<String> paths,
    int initialIndex = 0,
    String? title,
    String? caption,
    String? heroTagPrefix,
    List<Widget> Function(BuildContext context, int index)? actionsBuilder,
  }) {
    final items = <PhotoViewerItem>[
      for (var i = 0; i < paths.length; i++)
        PhotoViewerItem.file(
          paths[i],
          caption: caption,
          heroTag: heroTagPrefix == null ? null : '${heroTagPrefix}_$i',
        ),
    ];
    return open(
      context,
      items: items,
      initialIndex: initialIndex,
      title: title,
      actionsBuilder: actionsBuilder,
    );
  }

  @override
  State<FullScreenPhotoViewer> createState() => _FullScreenPhotoViewerState();
}

class _FullScreenPhotoViewerState extends State<FullScreenPhotoViewer> {
  late final PageController _pageController;
  late final List<TransformationController> _controllers;
  late int _currentIndex;
  bool _showChrome = true;
  bool _isZoomed = false;
  TapDownDetails? _doubleTapDetails;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex.clamp(0, widget.items.length - 1);
    _pageController = PageController(initialPage: _currentIndex);
    _controllers = List.generate(
      widget.items.length,
      (_) => TransformationController(),
    );
  }

  @override
  void dispose() {
    _pageController.dispose();
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  void _syncZoomState(int index) {
    if (index != _currentIndex) return;
    final scale = _controllers[index].value.getMaxScaleOnAxis();
    final nextZoomed = scale > 1.05;
    if (nextZoomed != _isZoomed && mounted) {
      setState(() => _isZoomed = nextZoomed);
    }
  }

  void _resetZoom(int index) {
    _controllers[index].value = Matrix4.identity();
    if (_isZoomed && mounted) {
      setState(() => _isZoomed = false);
    }
  }

  void _handleDoubleTap(int index) {
    final controller = _controllers[index];
    final currentScale = controller.value.getMaxScaleOnAxis();
    if (currentScale > 1.1) {
      _resetZoom(index);
      return;
    }

    const targetScale = 2.6;
    final pos = _doubleTapDetails?.localPosition;
    if (pos == null) {
      controller.value = Matrix4.diagonal3Values(targetScale, targetScale, 1.0);
    } else {
      final dx = -pos.dx * (targetScale - 1);
      final dy = -pos.dy * (targetScale - 1);
      controller.value = Matrix4.translationValues(dx, dy, 0.0)
        ..multiply(Matrix4.diagonal3Values(targetScale, targetScale, 1.0));
    }
    if (mounted) {
      setState(() => _isZoomed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeItem = widget.items[_currentIndex];
    final hasMultiple = widget.items.length > 1;
    final caption = activeItem.caption?.trim() ?? '';

    return Scaffold(
      backgroundColor: Colors.black,
      body: SizedBox.expand(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: PageView.builder(
                controller: _pageController,
                physics: _isZoomed
                    ? const NeverScrollableScrollPhysics()
                    : const BouncingScrollPhysics(),
                itemCount: widget.items.length,
                onPageChanged: (index) {
                  if (_currentIndex < _controllers.length) {
                    _controllers[_currentIndex].value = Matrix4.identity();
                  }
                  setState(() {
                    _currentIndex = index;
                    _isZoomed = false;
                  });
                },
                itemBuilder: (context, index) {
                  final item = widget.items[index];
                  final imageWidget = _buildImage(item);
                  final content = item.heroTag != null
                      ? Hero(tag: item.heroTag!, child: imageWidget)
                      : imageWidget;

                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(() => _showChrome = !_showChrome),
                    onDoubleTapDown: (details) => _doubleTapDetails = details,
                    onDoubleTap: () => _handleDoubleTap(index),
                    child: InteractiveViewer(
                      transformationController: _controllers[index],
                      minScale: 1.0,
                      maxScale: 5.0,
                      onInteractionUpdate: (_) => _syncZoomState(index),
                      onInteractionEnd: (_) => _syncZoomState(index),
                      child: Center(child: content),
                    ),
                  );
                },
              ),
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: IgnorePointer(
                ignoring: !_showChrome,
                child: AnimatedOpacity(
                  opacity: _showChrome ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 180),
                  child: Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xCC000000), Colors.transparent],
                      ),
                    ),
                    child: SafeArea(
                      bottom: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(8, 6, 8, 18),
                        child: Row(
                          children: [
                            IconButton(
                              tooltip: 'Kapat',
                              onPressed: () => Navigator.of(context).pop(),
                              icon: const Icon(
                                Icons.close_rounded,
                                color: Colors.white,
                              ),
                            ),
                            Expanded(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (widget.title != null &&
                                      widget.title!.trim().isNotEmpty)
                                    Text(
                                      widget.title!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  if (hasMultiple)
                                    Text(
                                      '${_currentIndex + 1} / ${widget.items.length}',
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            if (_isZoomed)
                              IconButton(
                                tooltip: 'Yakınlaştırmayı Sıfırla',
                                onPressed: () => _resetZoom(_currentIndex),
                                icon: const Icon(
                                  Icons.zoom_out_map_rounded,
                                  color: Colors.white,
                                ),
                              ),
                            if (widget.actionsBuilder != null)
                              ...widget.actionsBuilder!(context, _currentIndex),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (caption.isNotEmpty || hasMultiple)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: IgnorePointer(
                  ignoring: !_showChrome,
                  child: AnimatedOpacity(
                    opacity: _showChrome ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 180),
                    child: Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                          colors: [Color(0xD9000000), Colors.transparent],
                        ),
                      ),
                      child: SafeArea(
                        top: false,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (caption.isNotEmpty)
                                Text(
                                  caption,
                                  textAlign: TextAlign.center,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13.5,
                                    height: 1.4,
                                  ),
                                ),
                              if (hasMultiple) ...[
                                if (caption.isNotEmpty)
                                  const SizedBox(height: 10),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: List.generate(
                                    widget.items.length,
                                    (i) => AnimatedContainer(
                                      duration: const Duration(milliseconds: 180),
                                      margin: const EdgeInsets.symmetric(
                                        horizontal: 3,
                                      ),
                                      width: i == _currentIndex ? 18 : 6,
                                      height: 6,
                                      decoration: BoxDecoration(
                                        color: i == _currentIndex
                                            ? Colors.white
                                            : Colors.white38,
                                        borderRadius: BorderRadius.circular(999),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildImage(PhotoViewerItem item) {
    if (item.bytes != null) {
      return Image.memory(
        item.bytes!,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => _brokenPlaceholder(),
      );
    }
    return Image.file(
      File(MediaStoreService.resolvePathSync(item.filePath ?? '')),
      fit: BoxFit.contain,
      errorBuilder: (_, _, _) => _brokenPlaceholder(),
    );
  }

  Widget _brokenPlaceholder() {
    return const Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.broken_image_outlined, color: Colors.white54, size: 52),
        SizedBox(height: 10),
        Text(
          'Görsel yüklenemedi',
          style: TextStyle(color: Colors.white70, fontSize: 14),
        ),
      ],
    );
  }
}
