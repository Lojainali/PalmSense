import 'dart:io';
import 'package:flutter/material.dart';
import '../../data/models/scan_model.dart';

/// The scan's photo kept on this phone, or [fallback] when there is none
/// (older scans, or a photo that was removed).
class ScanThumbnail extends StatelessWidget {
  final ScanModel scan;
  final double size;
  final Widget fallback;

  const ScanThumbnail({
    super.key,
    required this.scan,
    required this.size,
    required this.fallback,
  });

  @override
  Widget build(BuildContext context) {
    final path = scan.imagePath;
    if (path == null || path.isEmpty) return fallback;
    // Decode at display size so a list of full photos stays light.
    final pixels = (size * MediaQuery.devicePixelRatioOf(context)).round();
    return ClipRRect(
      key: Key('scan-photo-${scan.id}'),
      borderRadius: BorderRadius.circular(10),
      child: Image.file(
        File(path),
        width: size,
        height: size,
        fit: BoxFit.cover,
        cacheWidth: pixels,
        errorBuilder: (_, __, ___) => fallback,
      ),
    );
  }
}
