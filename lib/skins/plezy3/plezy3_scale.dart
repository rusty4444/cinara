import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../utils/platform_detector.dart';

/// The Plezy 3 skin is drawn on a 1920-wide design canvas (the size its
/// metrics, fonts and review screenshots use). Screens with a smaller logical
/// width (Samsung TVs report 1200x675 at 1.6x) scale it down so it looks the
/// same instead of 1.6x too big.
class Plezy3Scale extends StatelessWidget {
  const Plezy3Scale({super.key, required this.child});

  final Widget child;

  static const double designWidth = 1920;
  static const double designHeight = 1080;

  /// The factor between the design canvas and the screen, from whatever
  /// logical size the device reports, so every TV (720p/1080p/4K, any pixel
  /// ratio or aspect) shows the same layout: fit the tighter of width and
  /// height. TVs scale both ways (a 4K panel reporting 3840 logical px is
  /// enlarged); desktop windows are only ever shrunk, never blown up.
  static double factorOf(BuildContext context) {
    final size = MediaQuery.maybeSizeOf(context);
    if (size == null || size.width <= 0 || size.height <= 0) return 1;
    final fit = math.min(size.width / designWidth, size.height / designHeight);
    final maxScale = PlatformDetector.isTV() ? 4.0 : 1.0;
    return fit.clamp(0.25, maxScale);
  }

  @override
  Widget build(BuildContext context) {
    final scale = factorOf(context);
    if ((scale - 1).abs() < 0.001) return child;
    final media = MediaQuery.of(context);
    return _ScaledBox(
      scale: scale,
      child: MediaQuery(
        data: media.copyWith(
          size: media.size / scale,
          padding: media.padding / scale,
          viewPadding: media.viewPadding / scale,
        ),
        child: child,
      ),
    );
  }
}

/// Lays its child out with constraints divided by [scale], then sizes,
/// paints and hit-tests it multiplied by [scale]. Works for both bounded
/// (full screens) and self-sized (navigation rail) children.
class _ScaledBox extends SingleChildRenderObjectWidget {
  const _ScaledBox({required this.scale, super.child});

  final double scale;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderScaledBox(scale);

  @override
  void updateRenderObject(BuildContext context, _RenderScaledBox renderObject) => renderObject.scale = scale;
}

class _RenderScaledBox extends RenderProxyBox {
  _RenderScaledBox(this._scale);

  double _scale;
  double get scale => _scale;
  set scale(double value) {
    if (value == _scale) return;
    _scale = value;
    markNeedsLayout();
  }

  double _div(double v) => v.isFinite ? v / _scale : v;

  @override
  void performLayout() {
    final c = constraints;
    final inner = BoxConstraints(
      minWidth: _div(c.minWidth),
      maxWidth: _div(c.maxWidth),
      minHeight: _div(c.minHeight),
      maxHeight: _div(c.maxHeight),
    );
    if (child == null) {
      size = c.smallest;
      return;
    }
    child!.layout(inner, parentUsesSize: true);
    size = c.constrain(child!.size * _scale);
  }

  @override
  double computeMinIntrinsicWidth(double height) => (child?.getMinIntrinsicWidth(_div(height)) ?? 0) * _scale;
  @override
  double computeMaxIntrinsicWidth(double height) => (child?.getMaxIntrinsicWidth(_div(height)) ?? 0) * _scale;
  @override
  double computeMinIntrinsicHeight(double width) => (child?.getMinIntrinsicHeight(_div(width)) ?? 0) * _scale;
  @override
  double computeMaxIntrinsicHeight(double width) => (child?.getMaxIntrinsicHeight(_div(width)) ?? 0) * _scale;

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final c = constraints;
    final inner = BoxConstraints(
      minWidth: _div(c.minWidth),
      maxWidth: _div(c.maxWidth),
      minHeight: _div(c.minHeight),
      maxHeight: _div(c.maxHeight),
    );
    return c.constrain((child?.getDryLayout(inner) ?? Size.zero) * _scale);
  }

  Matrix4 get _transform => Matrix4.diagonal3Values(_scale, _scale, 1);

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null) return;
    layer = context.pushTransform(
      needsCompositing,
      offset,
      _transform,
      (context, offset) => context.paintChild(child!, offset),
      oldLayer: layer is TransformLayer ? layer as TransformLayer : null,
    );
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    if (child == null) return false;
    return result.addWithPaintTransform(
      transform: _transform,
      position: position,
      hitTest: (result, position) => child!.hitTest(result, position: position),
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) => transform.multiply(_transform);
}
