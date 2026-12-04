import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Cross-fades a light/dark change. The new theme is applied in a single
/// frame, and a still image of the previous screen fades out above it.
///
/// Animating ThemeData instead rebuilds every screen on every frame; on the
/// phone each of those frames took ~80 ms, so the switch looked stepped.
/// Fading one image only changes its opacity, which stays smooth.
class ThemeSwitchFader extends StatefulWidget {
  final ThemeMode themeMode;
  final Duration duration;
  final Widget child;

  const ThemeSwitchFader({
    super.key,
    required this.themeMode,
    required this.child,
    this.duration = const Duration(milliseconds: 300),
  });

  @override
  State<ThemeSwitchFader> createState() => _ThemeSwitchFaderState();
}

class _ThemeSwitchFaderState extends State<ThemeSwitchFader>
    with SingleTickerProviderStateMixin {
  final _boundary = GlobalKey();
  late final AnimationController _fade =
      AnimationController(vsync: this, duration: widget.duration)
        ..addStatusListener((status) {
          if (status == AnimationStatus.dismissed) _clearSnapshot();
        });
  late final Animation<double> _opacity =
      CurvedAnimation(parent: _fade, curve: Curves.easeInOut);
  ui.Image? _snapshot;

  @override
  void didUpdateWidget(ThemeSwitchFader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.themeMode == widget.themeMode) return;
    // Taken before this frame paints, so it still shows the previous theme
    // (including any fade already in progress).
    final snapshot = _capture();
    if (snapshot == null) return;
    _snapshot?.dispose();
    _snapshot = snapshot;
    _fade.reverse(from: 1);
  }

  ui.Image? _capture() {
    try {
      final boundary = _boundary.currentContext?.findRenderObject();
      if (boundary is! RenderRepaintBoundary || !boundary.hasSize) return null;
      return boundary.toImageSync(
          pixelRatio: View.of(context).devicePixelRatio);
    } catch (_) {
      // Without a snapshot the theme still changes, just without the fade.
      return null;
    }
  }

  void _clearSnapshot() {
    final snapshot = _snapshot;
    if (snapshot == null || !mounted) return;
    // RawImage keeps its own clone, so this handle can be released now.
    setState(() => _snapshot = null);
    snapshot.dispose();
  }

  @override
  void dispose() {
    _fade.dispose();
    _snapshot?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = _snapshot;
    return RepaintBoundary(
      key: _boundary,
      child: Stack(
        textDirection: TextDirection.ltr,
        fit: StackFit.expand,
        children: [
          widget.child,
          if (snapshot != null)
            IgnorePointer(
              child: FadeTransition(
                key: const Key('theme-switch-fade'),
                opacity: _opacity,
                child: RawImage(image: snapshot, fit: BoxFit.fill),
              ),
            ),
        ],
      ),
    );
  }
}
