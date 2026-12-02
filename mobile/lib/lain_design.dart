import 'dart:ui' as ui;
import 'package:flutter/material.dart';

/// LAIN's spectrum-glass visual system. Static gradients rather than
/// full-screen backdrop filters keep the player inexpensive to render.
class LainDesign {
  static const ink = Color(0xff11132d);
  static const glass = Color(0x20c7c3ff);
  static const edge = Color(0x37dedaff);
  static const violet = Color(0xffe1dbff);
  static const muted = Color(0xffd0d5ed);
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
      appBarTheme: const AppBarTheme(backgroundColor: Color(0xff252950), elevation: 0,
        surfaceTintColor: Colors.transparent, titleSpacing: 20,
        titleTextStyle: TextStyle(color: Color(0xfff6f3ff), fontSize: 22,
          fontWeight: FontWeight.w700, letterSpacing: 1.2)),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.transparent,
        indicatorColor: const Color(0x55d1c5ff), elevation: 0,
        height: 60, labelTextStyle: WidgetStateProperty.all(
          const TextStyle(fontSize: 11, fontWeight: FontWeight.w500))),
      chipTheme: base.chipTheme.copyWith(
        shape: const StadiumBorder(),
        side: const BorderSide(color: Color(0x33e6e5ff)),
        backgroundColor: const Color(0x24c4c6ff),
        selectedColor: const Color(0x70b5a4f5),
        labelStyle: const TextStyle(color: Colors.white,fontSize:12),
        padding: const EdgeInsets.symmetric(horizontal:8,vertical:2)),
      cardTheme: CardThemeData(color: glass, elevation: 0,
        margin: const EdgeInsets.symmetric(vertical: 5), shape: shape),
      listTileTheme: const ListTileThemeData(
        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 0),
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
    decoration: BoxDecoration(gradient: LinearGradient(
      begin:Alignment.topLeft,end:Alignment.bottomRight,
      colors: [accent == null ? const Color(0xff777ab9) :
        Color.lerp(LainDesign.ink, accent, .58)!,
        accent == null ? const Color(0xff38579b) :
        Color.lerp(LainDesign.ink, accent, .38)!, const Color(0xff222044)],
      stops: const [0,.50,1])),
    child: Stack(fit:StackFit.passthrough,children:[
      const Positioned.fill(child:IgnorePointer(child:DecoratedBox(decoration:BoxDecoration(
        gradient:RadialGradient(center:Alignment(-.9,-1),radius:1.05,
          colors:[Color(0x65efb9f4),Color(0x00efb9f4)]))))),
      const Positioned.fill(child:IgnorePointer(child:DecoratedBox(decoration:BoxDecoration(
        gradient:RadialGradient(center:Alignment(1,.95),radius:.85,
          colors:[Color(0x507987eb),Color(0x007987eb)]))))),
      child,
    ]),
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


/// Compact frosted surface for navigation and the persistent player only.
/// The blur is bounded to this clipped region, never the whole screen.
class FrostedDock extends StatelessWidget {
  final Widget child;
  const FrostedDock({super.key, required this.child});
  @override Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(26),
    child: BackdropFilter(filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
      child: DecoratedBox(decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: const Color(0x50e4e6ff)),
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
          colors: [Color(0x70a7b3ed),Color(0x406d72a8)])),
        child: child,
      )));
}

/// Graphic identity for the Wave cover, painted at native resolution.
/// Not a stock cover or a replacement for existing album artwork.
class AuroraDisc extends StatelessWidget {
  final int variant;
  const AuroraDisc({super.key,this.variant=0});
  @override Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(painter: _AuroraDiscPainter(variant)));
}
class _AuroraDiscPainter extends CustomPainter {
  final int variant;
  const _AuroraDiscPainter(this.variant);
  @override void paint(Canvas canvas, Size size) {
    final c=size.center(Offset.zero), r=size.shortestSide*.46;
    final rect=Rect.fromCircle(center:c,radius:r);
    final palettes=<List<Color>>[
      const [Color(0xff7264ee),Color(0xfff0a2dd),Color(0xfff9d1a4),Color(0xff8de2ef),Color(0xff2e3984),Color(0xff7264ee)],
      const [Color(0xff4b8aff),Color(0xff9af5d5),Color(0xffe2e8a4),Color(0xff4653a9),Color(0xffdd94f0),Color(0xff4b8aff)],
      const [Color(0xfffd97ba),Color(0xfff6d4a0),Color(0xff7655ce),Color(0xff354b9f),Color(0xfffd97ba)],
    ];
    final colors=palettes[variant.abs()%palettes.length];
    canvas.drawCircle(c,r,Paint()..shader=SweepGradient(colors:colors,
      transform:GradientRotation(variant*.75)).createShader(rect));
    canvas.drawCircle(c,r,Paint()..shader=RadialGradient(colors:[
      const Color(0xff22244c),Colors.transparent,const Color(0x44060930)
    ],stops:const [0,.48,1]).createShader(rect));
    final line=Paint()..style=PaintingStyle.stroke..strokeWidth=.7..color=const Color(0x65ffffff);
    for(final f in const [.98,.90,.82,.62,.48]) {
      canvas.drawCircle(c,r*f,line);
    }
    canvas.drawCircle(c,r*.27,Paint()..color=const Color(0xff25274f));
    canvas.drawCircle(c,r*.27,line);
    canvas.drawCircle(c,r*.055,Paint()..color=const Color(0xffe1dbff));
  }
  @override bool shouldRepaint(covariant _AuroraDiscPainter oldDelegate)=>oldDelegate.variant!=variant;
}

class MusicShortcut extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color tint;
  final VoidCallback onTap;
  const MusicShortcut({super.key,required this.icon,required this.label,required this.tint,required this.onTap});
  @override Widget build(BuildContext context)=>Expanded(child:InkWell(
    borderRadius:BorderRadius.circular(16),onTap:onTap,
    child:Column(mainAxisSize:MainAxisSize.min,children:[
      Container(width:52,height:52,decoration:BoxDecoration(shape:BoxShape.circle,
        gradient:LinearGradient(colors:[tint.withValues(alpha:.58),tint.withValues(alpha:.15)]),
        border:Border.all(color:tint.withValues(alpha:.65))),
        child:Icon(icon,color:Colors.white,size:24)),
      const SizedBox(height:7),
      Text(label,textAlign:TextAlign.center,maxLines:2,overflow:TextOverflow.ellipsis,
        style:const TextStyle(fontSize:11,fontWeight:FontWeight.w500)),
    ])));
}


/// An editorial tile for a playlist. These are collection symbols, not
/// fabricated album art, and each collection gets its own palette.
class CollectionTile extends StatelessWidget {
  final String title, subtitle;
  final IconData icon;
  final Color tint;
  final VoidCallback onTap;
  const CollectionTile({super.key,required this.title,required this.subtitle,
    required this.icon,required this.tint,required this.onTap});
  @override Widget build(BuildContext context)=>Padding(
    padding:const EdgeInsets.only(bottom:8),
    child:GlassPanel(padding:EdgeInsets.zero,child:ListTile(
      contentPadding:const EdgeInsets.symmetric(horizontal:10,vertical:3),
      leading:Container(width:48,height:48,decoration:BoxDecoration(
        borderRadius:BorderRadius.circular(13),
        gradient:LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,
          colors:[tint,tint.withValues(alpha:.28)])),
        child:Icon(icon,color:Colors.white,size:24)),
      title:Text(title,maxLines:1,overflow:TextOverflow.ellipsis,
        style:const TextStyle(fontWeight:FontWeight.w600)),
      subtitle:Text(subtitle,maxLines:1,overflow:TextOverflow.ellipsis),
      trailing:const Icon(Icons.chevron_right_rounded,size:20),
      onTap:onTap,
    )));
}
