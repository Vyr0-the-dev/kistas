import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/repositories/app_repository.dart';
import '../../../core/sync/lan_sync_service.dart';
import '../../../core/sync/sync_metadata_store.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/delete_helpers.dart';
import '../../../core/widgets/glass_panel.dart';
import '../../../core/widgets/in_app_notice.dart';

class PcSyncScreen extends StatefulWidget {
  const PcSyncScreen({super.key});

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
  int _pairModeIndex = 0; // 0: PIN Göster, 1: PIN Gir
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
      if (sync.status.value.localIps.isEmpty) {
        unawaited(sync.refreshLocalIps());
      }
      _countdownTicker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted && sync.status.value.activePairing != null) {
          setState(() {});
        }
      });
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
        if (mounted) {
          InAppNotice.show(context, 'Yerel senkron sunucusu başlatıldı.');
        }
      } else {
        await sync.stopServer();
        if (mounted) {
          InAppNotice.show(context, 'Yerel senkron sunucusu durduruldu.');
        }
      }
    } catch (e) {
      if (mounted) {
        InAppNotice.show(context, 'Sunucu durumu değiştirilemedi: $e');
      }
    }
  }

  Future<void> _startPairingPin(LanSyncService sync) async {
    try {
      if (!sync.isServerRunning) {
        await sync.syncMeta.setServerEnabled(true);
        await sync.startServer();
      }
      sync.startPairingSession();
    } catch (e) {
      if (mounted) {
        InAppNotice.show(context, 'PIN oluşturulamadı: $e');
      }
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
          'Aynı Wi-Fi ağında açık Kıstas bulunamadı. IP:Port elle girebilirsin.',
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
          '"${peer.deviceName}" cihazı ile paylaşılan yerel güvenlik anahtarı silinecek. Tekrar bağlanmak için yeni PIN gerekecek.',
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
            tooltip: 'IP Adreslerini Yenile',
            onPressed: sync.refreshLocalIps,
            icon: const Icon(Icons.refresh_rounded),
          ),
          const SizedBox(width: 6),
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

              return Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: isWide ? 960 : 680),
                  child: ListView(
                    padding: EdgeInsets.fromLTRB(
                      isWide ? 32 : 16,
                      12,
                      isWide ? 32 : 16,
                      48,
                    ),
                    children: [
                      Text(
                        'Aynı ev Wi-Fi ağında sıfır bulut ve sıfır hesapla iki yönlü yerel eşitleme.',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: colors.textSecondary,
                            ),
                      ),
                      const SizedBox(height: 18),
                      if (peer != null) ...[
                        _buildPairedCard(context, sync, status, peer, summary),
                        const SizedBox(height: 16),
                      ],
                      _buildLocalDeviceCard(context, repo, sync, status),
                      const SizedBox(height: 16),
                      _buildPairingCard(context, sync, status, isPaired: peer != null),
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
                  borderRadius: BorderRadius.circular(12),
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
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: colors.primarySoft,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'HMAC-SHA256',
                  style: AppTypography.mono(
                    color: colors.primary,
                    fontSize: 11,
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
                    labelText: 'Hedef IP (boş bırakılırsa Wi-Fi keşfi)',
                    hintText: '192.168.1.42 veya 127.0.0.1',
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 1,
                child: TextField(
                  controller: _portController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Port'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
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
              ),
              const SizedBox(width: 10),
              OutlinedButton.icon(
                onPressed: () => _confirmUnpair(sync, peer),
                style: OutlinedButton.styleFrom(
                  foregroundColor: colors.danger,
                  side: BorderSide(color: colors.border),
                ),
                icon: const Icon(Icons.link_off_rounded, size: 18),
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
          const SizedBox(height: 14),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Yerel Wi-Fi Senkron Sunucusu'),
            subtitle: Text(
              'Diğer cihazın bu cihaza bağlanıp eşitleme yapabilmesi için açık tut.',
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
                      'Yerel Ağ Adresi',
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
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: const Text('Kopyala'),
              ),
            ],
          ),
          if (!kIsWeb && Platform.isWindows) ...[
            const SizedBox(height: 12),
            Text(
              'İpucu: Windows Güvenlik Duvarı sorarsa "Özel ağlar" seçeneğine izin ver. Kablo ile USB eşitleme için: adb reverse tcp:${status.boundPort} tcp:${status.boundPort}',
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
  }) {
    final colors = AppColors.of(context);
    final activePin = status.activePairing;
    final primaryIp =
        status.localIps.isNotEmpty ? status.localIps.first : '127.0.0.1';

    return GlassPanel(
      padding: const EdgeInsets.all(20),
      radius: BorderRadius.circular(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isPaired ? 'Yeni Cihazla Yeniden Eşleştir' : '6 Haneli PIN ile Eşleştir',
            style: AppTypography.editorial(
              color: colors.textPrimary,
              fontSize: 20,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Bir cihazda tek seferlik PIN üret, diğer cihazdan aynı ağı tarayıp kodu gir.',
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
                  label: 'PIN Göster (Sunucu)',
                  selected: _pairModeIndex == 0,
                  onTap: () => setState(() => _pairModeIndex = 0),
                ),
                _SegmentPill(
                  label: 'PIN Gir (Bağlan)',
                  selected: _pairModeIndex == 1,
                  onTap: () => setState(() => _pairModeIndex = 1),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (_pairModeIndex == 0) ...[
            if (activePin != null && !activePin.isExpired) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
                decoration: BoxDecoration(
                  color: colors.subtleFill,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: colors.border),
                ),
                child: Column(
                  children: [
                    Text(
                      '${activePin.pin.substring(0, 3)} ${activePin.pin.substring(3)}',
                      style: AppTypography.mono(
                        color: colors.textPrimary,
                        fontSize: 32,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 4,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '$primaryIp:${status.boundPort}  ·  ${_formatDuration(activePin.remaining)} geçerli',
                      style: AppTypography.mono(
                        color: colors.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  OutlinedButton(
                    onPressed: sync.cancelPairingSession,
                    child: const Text('PIN İptal Et'),
                  ),
                  const SizedBox(width: 10),
                  ElevatedButton.icon(
                    onPressed: () => _startPairingPin(sync),
                    icon: const Icon(Icons.refresh_rounded, size: 17),
                    label: const Text('Yeni PIN Üret'),
                  ),
                ],
              ),
            ] else ...[
              ElevatedButton.icon(
                onPressed: () => _startPairingPin(sync),
                icon: const Icon(Icons.pin_outlined, size: 18),
                label: const Text('6 Haneli PIN Oluştur'),
              ),
            ],
          ] else ...[
            Row(
              children: [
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
                      : const Icon(Icons.wifi_find_rounded, size: 18),
                  label: Text(
                    _isScanning ? 'Ağ Taranıyor...' : 'Wi-Fi\'da Cihaz Ara',
                  ),
                ),
              ],
            ),
            if (_discoveredPeers.isNotEmpty) ...[
              const SizedBox(height: 12),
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
            const SizedBox(height: 12),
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
                Expanded(
                  flex: 1,
                  child: TextField(
                    controller: _portController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Port'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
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
                labelText: '6 Haneli Eşleştirme PIN Kodu',
                hintText: '000000',
                counterText: '',
              ),
            ),
            const SizedBox(height: 12),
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
              label: Text(_isPairing ? 'Eşleştiriliyor...' : 'Eşleştir ve Senkronize Et'),
            ),
          ],
        ],
      ),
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
