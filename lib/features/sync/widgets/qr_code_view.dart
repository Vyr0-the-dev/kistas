import 'package:flutter/material.dart';
import 'package:qr/qr.dart';

class KistasQrCode extends StatelessWidget {
  const KistasQrCode({
    super.key,
    required this.data,
    this.size = 188,
    this.padding = 14,
  });

  final String data;
  final double size;
  final double padding;

  @override
  Widget build(BuildContext context) {
    final qrCode = QrCode.fromData(
      data: data,
      errorCorrectLevel: QrErrorCorrectLevel.M,
    );
    final qrImage = QrImage(qrCode);

    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(padding),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE3DDD1), width: 1),
      ),
      child: CustomPaint(
        painter: _QrCodePainter(qrImage: qrImage),
      ),
    );
  }
}

class _QrCodePainter extends CustomPainter {
  const _QrCodePainter({required this.qrImage});

  final QrImage qrImage;

  @override
  void paint(Canvas canvas, Size size) {
    final count = qrImage.moduleCount;
    if (count <= 0) return;

    final moduleSize = size.width / count;
    final paint = Paint()
      ..color = const Color(0xFF1A1916)
      ..style = PaintingStyle.fill;

    for (var row = 0; row < count; row++) {
      for (var col = 0; col < count; col++) {
        if (!qrImage.isDark(row, col)) continue;
        final rect = Rect.fromLTWH(
          col * moduleSize,
          row * moduleSize,
          moduleSize + 0.35,
          moduleSize + 0.35,
        );
        canvas.drawRect(rect, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _QrCodePainter oldDelegate) =>
      oldDelegate.qrImage != qrImage;
}
