import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class QrScannerService {
  QrScannerService._();

  static const MethodChannel _channel =
      MethodChannel('com.example.app/qr_scanner');

  static final ValueNotifier<String?> pendingPairingUri =
      ValueNotifier<String?>(null);

  static bool _initialized = false;

  static bool get supportsCameraScan => !kIsWeb && Platform.isAndroid;

  static Future<void> initDeepLinks() async {
    if (_initialized || kIsWeb || !Platform.isAndroid) return;
    _initialized = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onPairingUri') {
        final raw = call.arguments?.toString().trim() ?? '';
        if (raw.startsWith('kistas://pair')) {
          pendingPairingUri.value = raw;
        }
      }
    });
    try {
      final initial =
          await _channel.invokeMethod<String>('consumeInitialPairingUri');
      if (initial != null && initial.trim().startsWith('kistas://pair')) {
        pendingPairingUri.value = initial.trim();
      }
    } on MissingPluginException {
      // Non-Android or test host.
    } catch (e) {
      debugPrint('QrScannerService: Initial deep-link read failed: $e');
    }
  }

  static String? takePendingPairingUri() {
    final current = pendingPairingUri.value;
    if (current != null) {
      pendingPairingUri.value = null;
    }
    return current;
  }

  static Future<String?> scanQrCode() async {
    if (!supportsCameraScan) return null;
    try {
      final raw = await _channel.invokeMethod<String>('scanQrCode');
      final trimmed = raw?.trim() ?? '';
      return trimmed.isEmpty ? null : trimmed;
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      debugPrint('QrScannerService: Scan failed (${e.code}): ${e.message}');
      rethrow;
    }
  }
}
