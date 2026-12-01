import 'package:flutter/material.dart';

/// LAIN's spectrum-glass visual system. Static gradients rather than
/// full-screen backdrop filters keep the player inexpensive to render.
class LainDesign {
  static const ink = Color(0xff100f1c);
  static const glass = Color(0x20c7c3ff);
  static const edge = Color(0x37dedaff);
  static const violet = Color(0xffc7baff);
  static const muted = Color(0xffc5bfd8);
  static const spectral = <Color>[
    Color(0xffb5a0ff), Color(0xff6faaff), Color(0xff61d8b8),
    Color(0xffe7d77f), Color(0xffff887e), Color(0xffc391f5),
    Color(0xffb5a0ff),
  ];

  static ThemeData theme() {
    final scheme = ColorScheme.fromSeed(
      seedColor: violet, brightness: Brightness.dark,
    ).copyWith(primary: violet, onPrimary: ink, surface: const Color(0xff201c32),
      onSurface: const Color(0xfff6f3ff), onSurfaceVariant: muted,
      secondary: const Color(0xffa4ded9), outline: const Color(0xff827b9c));
    final base = ThemeData(useMaterial3: true, colorScheme: scheme,
      scaffoldBackgroundColor: ink);
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(20));
    return base.copyWith(
      appBarTheme: const AppBarTheme(backgroundColor: ink, elevation: 0,
        surfaceTintColor: Colors.transparent, titleSpacing: 20,
        titleTextStyle: TextStyle(color: Color(0xfff6f3ff), fontSize: 22,
          fontWeight: FontWeight.w700, letterSpacing: 1.2)),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: const Color(0xff242138),
        indicatorColor: const Color(0xff493d75), elevation: 0,
        height: 72, labelTextStyle: WidgetStateProperty.all(
          const TextStyle(fontSize: 11, fontWeight: FontWeight.w500))),
      cardTheme: CardThemeData(color: glass, elevation: 0,
        margin: const EdgeInsets.symmetric(vertical: 5), shape: shape),
      listTileTheme: const ListTileThemeData(
        contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 3),
        iconColor: violet, shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(17)))),
      inputDecorationTheme: InputDecorationTheme(
        filled: true, fillColor: glass,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: violet))),
      filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(
        shape: shape, padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14))),
      outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(
        shape: shape, side: const BorderSide(color: edge))),
      sliderTheme: base.sliderTheme.copyWith(trackHeight: 3,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6)),
      dividerTheme: const DividerThemeData(color: edge, space: 24),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Color(0xff242138), showDragHandle: true),
      textTheme: base.textTheme.copyWith(
        headlineLarge: const TextStyle(fontSize: 34, fontWeight: FontWeight.w700,
          letterSpacing: -1.1),
        headlineMedium: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700,
          letterSpacing: -.6),
        titleLarge: const TextStyle(fontSize: 21, fontWeight: FontWeight.w600),
        titleMedium: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
    );
  }
}

class LainBackdrop extends StatelessWidget {
  final Widget child;
  final Color? accent;
  const LainBackdrop({super.key, required this.child, this.accent});
  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 320),
    curve: Curves.easeOutCubic,
    decoration: BoxDecoration(gradient: RadialGradient(
      center: const Alignment(-.85,-.95), radius: 1.5,
      colors: [accent == null ? const Color(0xff423360) :
        Color.lerp(LainDesign.ink, accent, .40)!,
        accent == null ? const Color(0xff222a49) :
        Color.lerp(LainDesign.ink, accent, .19)!, LainDesign.ink],
      stops: const [0,.45,1])),
    child: child,
  );
}

class GlassPanel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final bool spectrum;
  const GlassPanel({super.key, required this.child,
    this.padding = const EdgeInsets.all(16), this.spectrum = false});
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(borderRadius: BorderRadius.circular(24),
      border: Border.all(color: LainDesign.edge),
      gradient: const LinearGradient(begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0x35bab4ef), Color(0x127c8ac9)])),
    child: ClipRRect(borderRadius: BorderRadius.circular(23),
      child: Stack(children: [
        if (spectrum) const Positioned(top: -55, right: -65,
          child: IgnorePointer(child: Opacity(opacity: .32,
            child: SizedBox(width: 235, height: 235,
              child: CustomPaint(painter: SpectrumRings()))))),
        Padding(padding: padding, child: child),
      ])),
  );
}

/// Vector-only motif, inspired by iridescent records. No animation or image
/// fetch; does not need a ticker, and can never intercept playback controls.
class SpectrumRings extends CustomPainter {
  const SpectrumRings();
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);
    final paint = Paint()..style = PaintingStyle.stroke
      ..shader = const SweepGradient(colors: LainDesign.spectral).createShader(rect);
    paint.strokeWidth = radius * .10;
    canvas.drawCircle(center, radius * .92, paint);
    paint.strokeWidth = radius * .025;
    canvas.drawCircle(center, radius * .79, paint);
    canvas.drawCircle(center, radius * .69, paint);
    paint.strokeWidth = radius * .12;
    canvas.drawCircle(center, radius * .53, paint);
    paint.strokeWidth = radius * .016;
    canvas.drawCircle(center, radius * .37, paint);
  }
  @override
  bool shouldRepaint(covariant SpectrumRings oldDelegate) => false;
}

class SpectrumCover extends StatelessWidget {
  final Widget Function(double size) artwork;
  const SpectrumCover({super.key, required this.artwork});
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, constraints) {
    final size = constraints.maxWidth.clamp(48.0, 420.0).toDouble();
    return Center(child: SizedBox.square(dimension: size,
      child: RepaintBoundary(child: Stack(alignment: Alignment.center, children: [
        const Positioned.fill(child: CustomPaint(painter: SpectrumRings())),
        ClipOval(child: artwork(size * .77)),
      ]))));
  });
}

/// Compact, reusable section hierarchy for all music screens.
class LainSection extends StatelessWidget {
  final String eyebrow, title;
  final String? subtitle;
  const LainSection({super.key, required this.eyebrow, required this.title, this.subtitle});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(eyebrow, style: const TextStyle(color: LainDesign.violet,
        letterSpacing: 2, fontSize: 11, fontWeight: FontWeight.w600)),
      const SizedBox(height: 5),
      Text(title, style: Theme.of(context).textTheme.headlineMedium),
      if (subtitle != null) ...[
        const SizedBox(height: 5),
        Text(subtitle!, style: const TextStyle(color: LainDesign.muted)),
      ],
    ]),
  );
}

class LainTransportButton extends StatelessWidget {
  final bool playing;
  final VoidCallback? onPressed;
  const LainTransportButton({super.key, required this.playing, required this.onPressed});
  @override
  Widget build(BuildContext context) => IconButton.filled(
    tooltip: playing ? 'Пауза' : 'Воспроизвести',
    onPressed: onPressed,
    style: IconButton.styleFrom(minimumSize: const Size(64,64),
      backgroundColor: LainDesign.violet, foregroundColor: LainDesign.ink),
    iconSize: 32, icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
  );
}


/// Only the designated artwork/header surface handles a gesture. A short
/// movement, a cancelled gesture, or a busy player cannot change tracks.
class LainSwipeSurface extends StatefulWidget {
  final Widget child;
  final VoidCallback? onLeft, onRight, onUp, onDown, onTap;
  const LainSwipeSurface({super.key, required this.child, this.onLeft,
    this.onRight, this.onUp, this.onDown, this.onTap});
  @override
  State<LainSwipeSurface> createState() => _LainSwipeSurfaceState();
}
class _LainSwipeSurfaceState extends State<LainSwipeSurface> {
  double _distance = 0;
  bool get _horizontal => widget.onLeft != null || widget.onRight != null;
  bool get _vertical => widget.onUp != null || widget.onDown != null;
  void _start(DragStartDetails details) { _distance = 0; }
  void _update(DragUpdateDetails details) { _distance += details.primaryDelta ?? 0; }
  void _finish(DragEndDetails details, VoidCallback? negative, VoidCallback? positive) {
    final distance = _distance;
    _distance = 0;
    if (distance <= -64) {
      negative?.call();
    } else if (distance >= 64) {
      positive?.call();
    }
  }
  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: widget.onTap,
    onHorizontalDragStart: _horizontal ? _start : null,
    onHorizontalDragUpdate: _horizontal ? _update : null,
    onHorizontalDragEnd: _horizontal ? (d) => _finish(d,widget.onLeft,widget.onRight) : null,
    onHorizontalDragCancel: _horizontal ? () => _distance = 0 : null,
    onVerticalDragStart: _vertical ? _start : null,
    onVerticalDragUpdate: _vertical ? _update : null,
    onVerticalDragEnd: _vertical ? (d) => _finish(d,widget.onUp,widget.onDown) : null,
    onVerticalDragCancel: _vertical ? () => _distance = 0 : null,
    child: widget.child,
  );
}

Route<void> lainPlayerRoute(BuildContext context, Widget page) {
  final reduced = MediaQuery.disableAnimationsOf(context);
  return PageRouteBuilder<void>(
    settings: const RouteSettings(name: '/now-playing'),
    transitionDuration: reduced ? Duration.zero : const Duration(milliseconds: 280),
    reverseTransitionDuration: reduced ? Duration.zero : const Duration(milliseconds: 220),
    pageBuilder: (_, animation, secondaryAnimation) => page,
    transitionsBuilder: (_, animation, secondaryAnimation, child) {
      if (reduced) return child;
      final eased = animation.drive(CurveTween(curve: Curves.easeOutCubic));
      return FadeTransition(opacity: eased, child: SlideTransition(
        position: eased.drive(Tween(begin: const Offset(0,.12), end: Offset.zero)),
        child: child,
      ));
    },
  );
}
