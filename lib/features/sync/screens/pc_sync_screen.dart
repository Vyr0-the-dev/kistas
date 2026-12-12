import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/repositories/app_repository.dart';
import '../../../core/services/qr_scanner_service.dart';
import '../../../core/sync/lan_sync_service.dart';
import '../../../core/sync/sync_metadata_store.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/delete_helpers.dart';
import '../../../core/widgets/desktop_page_frame.dart';
import '../../../core/widgets/glass_panel.dart';
import '../../../core/widgets/in_app_notice.dart';
import '../widgets/qr_code_view.dart';

class PcSyncScreen extends StatefulWidget {
  const PcSyncScreen({
    super.key,
    this.initialPairingUri,
  });

  final String? initialPairingUri;

  @override
  State<PcSyncScreen> createState() => _PcSyncScreenState();
}

class _PcSyncScreenState extends State<PcSyncScreen> {
  final _deviceNameController = TextEditingController();
  final _hostController = TextEditingController();
  final _portController = TextEditingController(
    text: '${LanSyncService.defaultHttpPort}',
  );
  final _pinController = TextEditingController();

  bool _initialized = false;
  int _pairModeIndex = 0; // 0: QR & PIN Göster, 1: QR Tara / Bağlan
  bool _isScanning = false;
  bool _isPairing = false;
  List<DiscoveredPeer> _discoveredPeers = const [];
  Timer? _countdownTicker;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      final repo = AppRepositoryScope.of(context);
      final sync = AppRepositoryScope.syncOf(context);
      _deviceNameController.text = repo.syncMeta.deviceName;
      final peer = repo.syncMeta.pairedPeer;
      if (peer != null && peer.lastHost.isNotEmpty) {
        _hostController.text = peer.lastHost;
        _portController.text = '${peer.lastPort}';
      }
      if (!kIsWeb && Platform.isAndroid && peer == null) {
        _pairModeIndex = 1;
      }
      if (sync.status.value.localIps.isEmpty) {
        unawaited(sync.refreshLocalIps());
      }
      if (sync.isServerRunning &&
          sync.status.value.activePairing == null &&
          peer == null &&
          _pairModeIndex == 0) {
        sync.startPairingSession();
      }
      _countdownTicker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted && sync.status.value.activePairing != null) {
          setState(() {});
        }
      });

      final initialUri = widget.initialPairingUri?.trim();
      if (initialUri != null && initialUri.startsWith('kistas://pair')) {
        _pairModeIndex = 1;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            unawaited(_pairWithQrUri(sync, initialUri));
          }
        });
      }
    }
  }

  @override
  void dispose() {
    _countdownTicker?.cancel();
    _deviceNameController.dispose();
    _hostController.dispose();
    _portController.dispose();
    _pinController.dispose();
    super.dispose();
  }

  Future<void> _toggleServer(LanSyncService sync, bool enable) async {
    try {
      await sync.syncMeta.setServerEnabled(enable);
      if (enable) {
        await sync.startServer();
        if (sync.status.value.activePairing == null &&
            sync.syncMeta.pairedPeer == null) {
          sync.startPairingSession();
        }
        if (mounted) {
          InAppNotice.show(context, 'Yerel Wi-Fi senkron sunucusu açıldı.');
        }
      } else {
        await sync.stopServer();
        if (mounted) {
          InAppNotice.show(context, 'Yerel Wi-Fi senkron sunucusu kapatıldı.');
        }
      }
    } catch (e) {
      if (mounted) {
        InAppNotice.show(context, 'Sunucu durumu değiştirilemedi: $e');
      }
    }
  }

  Future<void> _startPairingSession(LanSyncService sync) async {
    try {
      if (!sync.isServerRunning) {
        await sync.syncMeta.setServerEnabled(true);
        await sync.startServer();
      }
      await sync.refreshLocalIps();
      sync.startPairingSession();
    } catch (e) {
      if (mounted) {
        InAppNotice.show(context, 'QR kod oluşturulamadı: $e');
      }
    }
  }

  Future<void> _scanQrWithCamera(LanSyncService sync) async {
    if (_isPairing) return;
    try {
      final raw = await QrScannerService.scanQrCode();
      if (!mounted || raw == null || raw.isEmpty) return;
      await _pairWithQrUri(sync, raw);
    } catch (e) {
      if (mounted) {
        InAppNotice.show(context, 'QR tarama başlatılamadı: $e');
      }
    }
  }

  Future<void> _pasteQrFromClipboard(LanSyncService sync) async {
    if (_isPairing) return;
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final raw = data?.text?.trim() ?? '';
    if (!mounted) return;
    if (!raw.startsWith('kistas://pair')) {
      InAppNotice.show(
        context,
        'Panoda geçerli bir Kıstas QR bağlantısı bulunamadı.',
      );
      return;
    }
    await _pairWithQrUri(sync, raw);
  }

  Future<void> _pairWithQrUri(LanSyncService sync, String rawUri) async {
    if (_isPairing) return;
    final payload = LanSyncService.parsePairingUri(rawUri);
    if (payload == null) {
      InAppNotice.show(context, 'Geçersiz Kıstas QR kodu.');
      return;
    }
    _hostController.text = payload.ips.first;
    _portController.text = '${payload.port}';
    _pinController.text = payload.pin;

    setState(() => _isPairing = true);
    try {
      final peer = await sync.pairFromUri(rawUri);
      _pinController.clear();
      if (!mounted) return;
      InAppNotice.show(context, '${peer.deviceName} ile QR eşleştirme tamamlandı.');
      try {
        final outcome = await sync.syncWithPeer(
          hostOverride: peer.lastHost,
          portOverride: peer.lastPort,
          allowDiscovery: false,
        );
        if (mounted) {
          InAppNotice.show(
            context,
            'İlk eşitleme tamamlandı (${outcome.pushedRecords + outcome.pulledRecords} kayıt, ${outcome.uploadedMedia + outcome.downloadedMedia} görsel).',
          );
        }
      } catch (e) {
        if (mounted) {
          InAppNotice.show(context, 'Eşleştirildi; ilk senkron bekleniyor: $e');
        }
      }
    } catch (e) {
      if (mounted) {
        InAppNotice.show(
          context,
          'QR eşleştirme başarısız: $e (İki cihazın aynı Wi-Fi ağında olduğundan emin ol.)',
        );
      }
    } finally {
      if (mounted) setState(() => _isPairing = false);
    }
  }

  Future<void> _scanPeers(LanSyncService sync) async {
    if (_isScanning) return;
    setState(() => _isScanning = true);
    try {
      final peers = await sync.discoverPeers(
        timeout: const Duration(milliseconds: 1400),
      );
      if (!mounted) return;
      setState(() => _discoveredPeers = peers);
      if (peers.isEmpty) {
        InAppNotice.show(
          context,
          'Aynı Wi-Fi ağında açık Kıstas bulunamadı. QR kod okutabilir veya IP girebilirsin.',
        );
      }
    } finally {
      if (mounted) setState(() => _isScanning = false);
    }
  }

  Future<void> _submitPairWithHost(LanSyncService sync) async {
    if (_isPairing) return;
    final host = _hostController.text.trim();
    final port =
        int.tryParse(_portController.text.trim()) ?? LanSyncService.defaultHttpPort;
    final pin = _pinController.text.trim();
    if (host.isEmpty || pin.length != 6) {
      InAppNotice.show(context, 'Geçerli IP adresi ve 6 haneli PIN girin.');
      return;
    }

    setState(() => _isPairing = true);
    try {
      final peer = await sync.pairWithHost(host: host, port: port, pin: pin);
      _pinController.clear();
      if (!mounted) return;
      InAppNotice.show(context, '${peer.deviceName} ile eşleştirildi.');
      try {
        final outcome = await sync.syncWithPeer(
          hostOverride: host,
          portOverride: port,
          allowDiscovery: false,
        );
        if (mounted) {
          InAppNotice.show(
            context,
            'İlk eşitleme tamamlandı (${outcome.pushedRecords + outcome.pulledRecords} kayıt, ${outcome.uploadedMedia + outcome.downloadedMedia} görsel).',
          );
        }
      } catch (e) {
        if (mounted) {
          InAppNotice.show(context, 'Eşleştirildi; ilk senkron bekleniyor: $e');
        }
      }
    } catch (e) {
      if (mounted) {
        InAppNotice.show(context, 'Eşleştirme başarısız: $e');
      }
    } finally {
      if (mounted) setState(() => _isPairing = false);
    }
  }

  Future<void> _syncNow(LanSyncService sync) async {
    final manualHost = _hostController.text.trim();
    final manualPort = int.tryParse(_portController.text.trim());
    try {
      final outcome = await sync.syncWithPeer(
        hostOverride: manualHost.isEmpty ? null : manualHost,
        portOverride: manualPort,
        allowDiscovery: manualHost.isEmpty,
      );
      if (mounted) {
        InAppNotice.show(
          context,
          '${outcome.peerName} ile eşitlendi (${outcome.pushedRecords} gönderildi, ${outcome.pulledRecords} alındı, ${outcome.uploadedMedia + outcome.downloadedMedia} görsel).',
        );
      }
    } catch (e) {
      if (mounted) {
        InAppNotice.show(context, 'Senkronizasyon hatası: $e');
      }
    }
  }

  Future<void> _confirmUnpair(LanSyncService sync, PairedPeerInfo peer) async {
    final confirmed = await confirmDeleteDialog(
      context,
      title: 'Eşleşmeyi Kaldır',
      message:
          '"${peer.deviceName}" cihazı ile paylaşılan yerel güvenlik anahtarı silinecek. Tekrar bağlanmak için yeni QR veya PIN gerekecek.',
      confirmLabel: 'Kaldır',
    );
    if (!confirmed) return;
    await sync.unpair();
    if (mounted) {
      InAppNotice.show(context, 'Cihaz eşleşmesi kaldırıldı.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final repo = AppRepositoryScope.of(context);
    final sync = AppRepositoryScope.syncOf(context);
    final isWide = MediaQuery.of(context).size.width >= 900;

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        title: Text(
          'PC ↔ Telefon Senkron',
          style: AppTypography.editorial(
            color: colors.textPrimary,
            fontSize: 22,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Ağ Adreslerini Yenile',
            onPressed: sync.refreshLocalIps,
            icon: const Icon(Icons.refresh_rounded),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ValueListenableBuilder<int>(
        valueListenable: repo.syncMeta.version,
        builder: (context, _, _) {
          return ValueListenableBuilder<LanSyncStatus>(
            valueListenable: sync.status,
            builder: (context, status, _) {
              final peer = repo.syncMeta.pairedPeer;
              final summary = repo.syncMeta.lastSyncSummary;

              return DesktopPageFrame(
                maxWidth: 1120,
                desktopHorizontalPadding: 32,
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(
                    isWide ? 0 : 16,
                    12,
                    isWide ? 0 : 16,
                    48,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Aynı ev Wi-Fi ağında sıfır bulut, sıfır kablo ve sıfır ADB ile doğrudan iki yönlü eşitleme.',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: colors.textSecondary,
                            ),
                      ),
                      const SizedBox(height: 18),
                      if (isWide)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: 54,
                              child: _buildPairingCard(
                                context,
                                sync,
                                status,
                                isPaired: peer != null,
                                isWide: true,
                              ),
                            ),
                            const SizedBox(width: 20),
                            Expanded(
                              flex: 46,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (peer != null) ...[
                                    _buildPairedCard(
                                      context,
                                      sync,
                                      status,
                                      peer,
                                      summary,
                                    ),
                                    const SizedBox(height: 16),
                                  ],
                                  _buildLocalDeviceCard(
                                    context,
                                    repo,
                                    sync,
                                    status,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        )
                      else ...[
                        if (peer != null) ...[
                          _buildPairedCard(
                            context,
                            sync,
                            status,
                            peer,
                            summary,
                          ),
                          const SizedBox(height: 16),
                        ],
                        _buildPairingCard(
                          context,
                          sync,
                          status,
                          isPaired: peer != null,
                          isWide: false,
                        ),
                        const SizedBox(height: 16),
                        _buildLocalDeviceCard(context, repo, sync, status),
                      ],
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildPairedCard(
    BuildContext context,
    LanSyncService sync,
    LanSyncStatus status,
    PairedPeerInfo peer,
    LastSyncSummary? summary,
  ) {
    final colors = AppColors.of(context);
    final lastSyncText = peer.lastSyncAtMs == null
        ? 'Henüz eşitlenmedi'
        : _formatRelativeTime(
            DateTime.fromMillisecondsSinceEpoch(peer.lastSyncAtMs!),
          );

    return GlassPanel(
      padding: const EdgeInsets.all(20),
      radius: BorderRadius.circular(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: colors.primarySoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.devices_rounded,
                  color: colors.primary,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      peer.deviceName,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${peer.lastHost}:${peer.lastPort}  ·  $lastSyncText',
                      style: AppTypography.mono(
                        color: colors.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: colors.primarySoft,
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Text(
                  'HMAC-SHA256',
                  style: AppTypography.mono(
                    color: colors.primary,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          if (summary != null) ...[
            const SizedBox(height: 14),
            Divider(color: colors.divider, height: 1),
            const SizedBox(height: 12),
            Wrap(
              spacing: 20,
              runSpacing: 8,
              children: [
                _MiniStat(
                  label: 'Gönderilen',
                  value: '${summary.pushedRecords} kayıt',
                ),
                _MiniStat(
                  label: 'Alınan',
                  value: '${summary.pulledRecords} kayıt',
                ),
                _MiniStat(
                  label: 'Görsel',
                  value:
                      '${summary.uploadedMedia + summary.downloadedMedia} dosya',
                ),
              ],
            ),
          ],
          if (status.lastError != null && status.lastError!.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: colors.dangerSoft,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                status.lastError!,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.danger,
                    ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _hostController,
                  decoration: const InputDecoration(
                    labelText: 'Hedef Wi-Fi IP (opsiyonel)',
                    hintText: 'Otomatik Wi-Fi keşfi için boş bırak',
                  ),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 92,
                child: TextField(
                  controller: _portController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Port'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              ElevatedButton.icon(
                onPressed: status.isSyncing ? null : () => _syncNow(sync),
                icon: status.isSyncing
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: colors.onPrimary,
                        ),
                      )
                    : const Icon(Icons.sync_rounded, size: 18),
                label: Text(
                  status.isSyncing
                      ? 'Senkronize Ediliyor...'
                      : 'Şimdi Senkronize Et',
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => _confirmUnpair(sync, peer),
                style: OutlinedButton.styleFrom(
                  foregroundColor: colors.danger,
                  side: BorderSide(color: colors.border),
                ),
                icon: const Icon(Icons.link_off_rounded, size: 17),
                label: const Text('Eşleşmeyi Kaldır'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Uygulama açılınca ev Wi-Fi\'ında otomatik eşitle'),
            subtitle: Text(
              'Eşleşmiş cihaz aynı ağda açıksa arka planda sessizce günceller.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            value: sync.syncMeta.autoSyncOnLaunch,
            onChanged: (v) => sync.syncMeta.setAutoSyncOnLaunch(v),
          ),
        ],
      ),
    );
  }

  Widget _buildLocalDeviceCard(
    BuildContext context,
    AppRepository repo,
    LanSyncService sync,
    LanSyncStatus status,
  ) {
    final colors = AppColors.of(context);
    final primaryIp =
        status.localIps.isNotEmpty ? status.localIps.first : '127.0.0.1';
    final addressText = '$primaryIp:${status.boundPort}';

    return GlassPanel(
      padding: const EdgeInsets.all(20),
      radius: BorderRadius.circular(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Bu Cihaz',
                  style: AppTypography.editorial(
                    color: colors.textPrimary,
                    fontSize: 20,
                  ),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: status.isServerRunning
                      ? colors.primarySoft
                      : colors.subtleFill,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: status.isServerRunning
                            ? colors.primary
                            : colors.textMuted,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      status.isServerRunning ? 'Sunucu Açık' : 'Sunucu Kapalı',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: status.isServerRunning
                                ? colors.primary
                                : colors.textSecondary,
                          ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _deviceNameController,
                  decoration: const InputDecoration(
                    labelText: 'Cihaz Adı',
                    hintText: 'Örn: Masaüstü PC veya Galaxy S20 FE',
                  ),
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton(
                onPressed: () async {
                  await repo.syncMeta.setDeviceName(_deviceNameController.text);
                  if (context.mounted) {
                    InAppNotice.show(context, 'Cihaz adı güncellendi.');
                  }
                },
                child: const Text('Kaydet'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Yerel Wi-Fi Senkron Sunucusu'),
            subtitle: Text(
              'Diğer cihazın QR okutup doğrudan bağlanabilmesi için açık tut.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            value: status.isServerRunning,
            onChanged: (v) => _toggleServer(sync, v),
          ),
          Divider(color: colors.divider, height: 18),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Yerel Wi-Fi Adresi',
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      addressText,
                      style: AppTypography.mono(
                        color: colors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: addressText));
                  if (context.mounted) {
                    InAppNotice.show(context, '$addressText panoya kopyalandı.');
                  }
                },
                icon: const Icon(Icons.copy_rounded, size: 15),
                label: const Text('Kopyala'),
              ),
            ],
          ),
          if (!kIsWeb && Platform.isWindows) ...[
            const SizedBox(height: 12),
            Text(
              'Not: İlk bağlantıda Windows Güvenlik Duvarı sorarsa "Özel ağlar (Ev Wi-Fi)" seçeneğine izin ver. Kablo veya ADB gerekmez.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colors.textMuted,
                  ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPairingCard(
    BuildContext context,
    LanSyncService sync,
    LanSyncStatus status, {
    required bool isPaired,
    required bool isWide,
  }) {
    final colors = AppColors.of(context);
    final activePin = status.activePairing;
    final primaryIp =
        status.localIps.isNotEmpty ? status.localIps.first : '127.0.0.1';
    final qrUri = (activePin != null && !activePin.isExpired)
        ? sync.buildPairingUri(session: activePin)
        : null;

    return GlassPanel(
      padding: const EdgeInsets.all(20),
      radius: BorderRadius.circular(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isPaired ? 'QR Kod ile Yeniden Eşleştir' : 'QR Kod & PIN ile Eşleştir',
            style: AppTypography.editorial(
              color: colors.textPrimary,
              fontSize: 21,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Kablo veya ADB gerekmez. Aynı ev Wi-Fi\'ında QR kodu okut; IP, port ve 256-bit anahtar otomatik eşleşir.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: colors.subtleFill,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: colors.border),
            ),
            child: Row(
              children: [
                _SegmentPill(
                  label: 'QR Göster (Bu Cihaz)',
                  selected: _pairModeIndex == 0,
                  onTap: () => setState(() => _pairModeIndex = 0),
                ),
                _SegmentPill(
                  label: 'QR Tara / Bağlan',
                  selected: _pairModeIndex == 1,
                  onTap: () => setState(() => _pairModeIndex = 1),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          if (_pairModeIndex == 0) ...[
            if (activePin != null && !activePin.isExpired && qrUri != null) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: colors.subtleFill,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: colors.border),
                ),
                child: isWide
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          KistasQrCode(data: qrUri, size: 184),
                          const SizedBox(width: 22),
                          Expanded(
                            child: _buildQrDetailsColumn(
                              context,
                              colors: colors,
                              pin: activePin.pin,
                              remaining: activePin.remaining,
                              address: '$primaryIp:${status.boundPort}',
                              qrUri: qrUri,
                              sync: sync,
                            ),
                          ),
                        ],
                      )
                    : Column(
                        children: [
                          KistasQrCode(data: qrUri, size: 196),
                          const SizedBox(height: 16),
                          _buildQrDetailsColumn(
                            context,
                            colors: colors,
                            pin: activePin.pin,
                            remaining: activePin.remaining,
                            address: '$primaryIp:${status.boundPort}',
                            qrUri: qrUri,
                            sync: sync,
                            centered: true,
                          ),
                        ],
                      ),
              ),
            ] else ...[
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  ElevatedButton.icon(
                    onPressed: () => _startPairingSession(sync),
                    icon: const Icon(Icons.qr_code_2_rounded, size: 19),
                    label: const Text('QR Kod & PIN Oluştur'),
                  ),
                ],
              ),
            ],
          ] else ...[
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                if (QrScannerService.supportsCameraScan)
                  ElevatedButton.icon(
                    onPressed:
                        _isPairing ? null : () => _scanQrWithCamera(sync),
                    icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
                    label: const Text('Kamera ile QR Tara'),
                  ),
                OutlinedButton.icon(
                  onPressed:
                      _isPairing ? null : () => _pasteQrFromClipboard(sync),
                  icon: const Icon(Icons.content_paste_rounded, size: 17),
                  label: const Text('QR Bağlantısı Yapıştır'),
                ),
                OutlinedButton.icon(
                  onPressed: _isScanning ? null : () => _scanPeers(sync),
                  icon: _isScanning
                      ? SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: colors.primary,
                          ),
                        )
                      : const Icon(Icons.wifi_find_rounded, size: 17),
                  label: Text(
                    _isScanning ? 'Ağ Taranıyor...' : 'Wi-Fi\'da Cihaz Ara',
                  ),
                ),
              ],
            ),
            if (_discoveredPeers.isNotEmpty) ...[
              const SizedBox(height: 14),
              for (final found in _discoveredPeers)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: InkWell(
                    onTap: () {
                      _hostController.text = found.host;
                      _portController.text = '${found.port}';
                      InAppNotice.show(
                        context,
                        '${found.deviceName} (${found.host}:${found.port}) seçildi.',
                      );
                    },
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: colors.subtleFill,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: colors.border),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.computer_rounded,
                            color: colors.primary,
                            size: 18,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              found.deviceName,
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                          ),
                          Text(
                            '${found.host}:${found.port}',
                            style: AppTypography.mono(
                              color: colors.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
            const SizedBox(height: 16),
            Divider(color: colors.divider, height: 1),
            const SizedBox(height: 14),
            Text(
              'Veya elle IP & PIN ile bağlan',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: colors.textSecondary,
                  ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: _hostController,
                    decoration: const InputDecoration(
                      labelText: 'Diğer Cihaz IP Adresi',
                      hintText: '192.168.1.42',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 92,
                  child: TextField(
                    controller: _portController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Port'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 260),
              child: TextField(
                controller: _pinController,
                keyboardType: TextInputType.number,
                maxLength: 6,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                style: AppTypography.mono(
                  color: colors.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 3,
                ),
                decoration: const InputDecoration(
                  labelText: '6 Haneli PIN Kodu',
                  hintText: '000000',
                  counterText: '',
                ),
              ),
            ),
            const SizedBox(height: 14),
            ElevatedButton.icon(
              onPressed: _isPairing ? null : () => _submitPairWithHost(sync),
              icon: _isPairing
                  ? SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colors.onPrimary,
                      ),
                    )
                  : const Icon(Icons.verified_user_outlined, size: 18),
              label: Text(
                _isPairing ? 'Eşleştiriliyor...' : 'Eşleştir ve Senkronize Et',
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildQrDetailsColumn(
    BuildContext context, {
    required AppColorsExtension colors,
    required String pin,
    required Duration remaining,
    required String address,
    required String qrUri,
    required LanSyncService sync,
    bool centered = false,
  }) {
    final align = centered ? CrossAxisAlignment.center : CrossAxisAlignment.start;
    return Column(
      crossAxisAlignment: align,
      children: [
        Text(
          'Telefonundan QR kodu okut',
          textAlign: centered ? TextAlign.center : TextAlign.start,
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 4),
        Text(
          'Kıstas içindeki "Kamera ile QR Tara" veya telefonunun kamerasıyla okuttuğunda otomatik bağlanır.',
          textAlign: centered ? TextAlign.center : TextAlign.start,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 14),
        Text(
          '${pin.substring(0, 3)} ${pin.substring(3)}',
          style: AppTypography.mono(
            color: colors.textPrimary,
            fontSize: 28,
            fontWeight: FontWeight.w700,
            letterSpacing: 3,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '$address  ·  ${_formatDuration(remaining)} geçerli',
          style: AppTypography.mono(
            color: colors.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w400,
          ),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: centered ? WrapAlignment.center : WrapAlignment.start,
          children: [
            OutlinedButton.icon(
              onPressed: () => _startPairingSession(sync),
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('Yeni QR'),
            ),
            OutlinedButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: qrUri));
                if (context.mounted) {
                  InAppNotice.show(context, 'QR eşleştirme bağlantısı kopyalandı.');
                }
              },
              icon: const Icon(Icons.link_rounded, size: 16),
              label: const Text('Bağlantıyı Kopyala'),
            ),
            TextButton(
              onPressed: sync.cancelPairingSession,
              child: const Text('İptal'),
            ),
          ],
        ),
      ],
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: colors.textMuted,
              ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: AppTypography.mono(
            color: colors.textPrimary,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

class _SegmentPill extends StatelessWidget {
  const _SegmentPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            color: selected ? colors.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            border: selected ? Border.all(color: colors.border) : null,
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: selected ? colors.textPrimary : colors.textSecondary,
                ),
          ),
        ),
      ),
    );
  }
}

String _formatDuration(Duration d) {
  final mins = d.inMinutes;
  final secs = d.inSeconds % 60;
  return '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
}

String _formatRelativeTime(DateTime time) {
  final diff = DateTime.now().difference(time);
  if (diff.inSeconds < 60) return 'Az önce eşitlendi';
  if (diff.inMinutes < 60) return '${diff.inMinutes} dk önce eşitlendi';
  if (diff.inHours < 24) return '${diff.inHours} sa önce eşitlendi';
  return '${time.day}.${time.month}.${time.year} '
      '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
}
