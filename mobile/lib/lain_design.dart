import 'dart:ui' as ui;
import 'dart:math' as math;
import 'package:flutter/material.dart';

/// LAIN's spectrum-glass visual system. Static gradients rather than
/// full-screen backdrop filters keep the player inexpensive to render.
class LainDesign {
  static const ink = Color(0xff171944);
  static const glass = Color(0x20c7c3ff);
  static const edge = Color(0x37dedaff);
  static const violet = Color(0xfff0e9ff);
  static const muted = Color(0xffe0e3ff);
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
        activeTrackColor:const Color(0xffffd5ef),inactiveTrackColor:const Color(0x48f5eaff),
        thumbColor:const Color(0xffffb9e8),overlayColor:const Color(0x28fbd2ff),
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
      colors: [accent == null ? const Color(0xffb7a9e7) :
        Color.lerp(const Color(0xff9f91ce), accent, .28)!,
        accent == null ? const Color(0xff7282c5) :
        Color.lerp(const Color(0xff33385f), accent, .25)!, const Color(0xffbd9bd9)],
      stops: const [0,.55,1])),
    child: Stack(fit:StackFit.passthrough,children:[
      const Positioned.fill(child:IgnorePointer(child:DecoratedBox(decoration:BoxDecoration(
        gradient:RadialGradient(center:Alignment(.96,-.95),radius:.8,
          colors:[Color(0x8b789de0),Color(0x00789de0)]))))),
      const Positioned.fill(child:IgnorePointer(child:DecoratedBox(decoration:BoxDecoration(
        gradient:RadialGradient(center:Alignment(-.98,-.98),radius:1.05,
          colors:[Color(0x9ff4d9ff),Color(0x00f4d9ff)]))))),
      const Positioned.fill(child:IgnorePointer(child:DecoratedBox(decoration:BoxDecoration(
        gradient:RadialGradient(center:Alignment(-.88,.45),radius:.78,
          colors:[Color(0x50a7a5ed),Color(0x00a7a5ed)]))))),
      const Positioned.fill(child:IgnorePointer(child:DecoratedBox(decoration:BoxDecoration(
        gradient:RadialGradient(center:Alignment(1,.99),radius:1.02,
          colors:[Color(0xb8edc1e9),Color(0x00edc1e9)]))))),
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
    decoration: BoxDecoration(borderRadius: BorderRadius.circular(18),
      gradient: const LinearGradient(begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0x43f9f4ff), Color(0x18e9e4ff),Color(0x34d9c9f5)],
        stops:[0,.48,1])),
    foregroundDecoration:BoxDecoration(borderRadius:BorderRadius.circular(18),
      border:Border.all(color:const Color(0x35f4f2ff))),
    child: ClipRRect(borderRadius: BorderRadius.circular(18),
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
  Widget build(BuildContext context) => DecoratedBox(
    decoration:BoxDecoration(shape:BoxShape.circle,
      gradient:LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,
        colors:onPressed==null?const [Color(0x80e8e4ff),Color(0x80b6afe5)]:
          const [Color(0xfffaf7ff),Color(0xffd9d4fa)]),
      border:Border.all(color:const Color(0x9affffff)),
      boxShadow:const [BoxShadow(color:Color(0x607a79de),blurRadius:18,offset:Offset(0,7))]),
    child:IconButton(
      tooltip: playing ? 'Пауза' : 'Воспроизвести',onPressed: onPressed,
      style:IconButton.styleFrom(fixedSize:const Size(72,72),foregroundColor:const Color(0xff7160c8)),
      iconSize:34,icon:Icon(playing?Icons.pause_rounded:Icons.play_arrow_rounded),
    ),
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
      child: CustomPaint(foregroundPainter:const GlassRim(26),
        child:DecoratedBox(decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(26),
          gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
            colors: [Color(0x58fbf5ff),Color(0x24d4d2f3),Color(0x4be6c9e8)],
            stops:[0,.5,1])),
          child: child,
        ),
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
  final VoidCallback? onPlay;
  const CollectionTile({super.key,required this.title,required this.subtitle,
    required this.icon,required this.tint,required this.onTap,this.onPlay});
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
      trailing:onPlay==null?const Icon(Icons.chevron_right_rounded,size:20):
        GlassIconButton(icon:Icons.play_arrow_rounded,tooltip:'Слушать $title',onPressed:onPlay),
      onTap:onTap,
    )));
}


/// Original LAIN visual: a luminous eclipse over water. Flutter paints
/// this banner directly; it is not a mockup or a fabricated album cover.
class WaveLandscape extends CustomPainter {
  const WaveLandscape();
  @override void paint(Canvas canvas, Size size) {
    final w=size.width,h=size.height, bounds=Offset.zero&size;
    canvas.drawRect(bounds,Paint()..shader=const LinearGradient(
      begin:Alignment.topCenter,end:Alignment.bottomCenter,
      colors:[Color(0xff22294e),Color(0xff805a9b),Color(0xffe5a0bc),Color(0xff364b85),Color(0xff111f45)],
      stops:[0,.28,.59,.63,1]).createShader(bounds));
    final center=Offset(w*.73,h*.39);
    final r=h*.285;
    final halo=Rect.fromCircle(center:center,radius:r*2.15);
    canvas.drawCircle(center,r*2.15,Paint()..shader=const RadialGradient(
      colors:[Color(0x78ffcbd9),Color(0x35f5a1dd),Color(0x00f5a1dd)],
      stops:[0,.52,1]).createShader(halo));
    final random=math.Random(1729);
    final star=Paint();
    for(var i=0;i<105;i++){
      final p=Offset(random.nextDouble()*w,random.nextDouble()*h*.55);
      star.color=Colors.white.withValues(alpha:.10+random.nextDouble()*.35);
      canvas.drawCircle(p,.25+random.nextDouble()*.65,star);
    }
    final disc=Rect.fromCircle(center:center,radius:r);
    canvas.drawCircle(center,r,Paint()..shader=const LinearGradient(
      begin:Alignment.topLeft,end:Alignment.bottomRight,
      colors:[Color(0xff33385e),Color(0xff69518b),Color(0xffb779aa)]).createShader(disc));
    canvas.drawCircle(center,r,Paint()..style=PaintingStyle.stroke..strokeWidth=4
      ..color=const Color(0xc9f6b6ed)..maskFilter=const MaskFilter.blur(BlurStyle.normal,7));
    canvas.drawCircle(center,r,Paint()..style=PaintingStyle.stroke..strokeWidth=1.5
      ..shader=const SweepGradient(colors:[Color(0xffd7b9ff),Color(0xfff6d4ff),Color(0xfffda9d1),Color(0xff8ab2ff),Color(0xffd7b9ff)]).createShader(disc));
    for(var layer=0;layer<2;layer++){
      final path=Path()..moveTo(0,h*.64);
      for(var i=0;i<=36;i++){
        final x=w*i/36;
        final y=h*(.59+layer*.045)-h*(.035+layer*.012)*(math.sin(i*.65+layer)+.6*math.sin(i*1.6));
        path.lineTo(x,y);
      }
      path.lineTo(w,h*.67);path.lineTo(0,h*.67);path.close();
      canvas.drawPath(path,Paint()..color=layer==0?const Color(0xff655783):const Color(0xff353b65));
    }
    final wave=Paint()..strokeWidth=.7;
    for(var i=0;i<64;i++){
      final t=i/64, y=h*(.65+.35*t);
      final x=center.dx+(random.nextDouble()-.5)*r*(.8+3*t);
      final width=r*(.08+random.nextDouble()*.65)*(1+t);
      wave.color=Color.lerp(const Color(0xffcfc4ff),const Color(0xffeeb1df),random.nextDouble())!
        .withValues(alpha:.09+.23*(1-t));
      canvas.drawLine(Offset(x-width/2,y),Offset(x+width/2,y),wave);
    }
    canvas.drawRect(bounds,Paint()..shader=const LinearGradient(
      colors:[Color(0xe9172049),Color(0x90182047),Color(0x00182047)],
      stops:[0,.42,.80]).createShader(bounds));
  }
  @override bool shouldRepaint(covariant WaveLandscape oldDelegate)=>false;
}

class AuroraNavigation extends StatelessWidget {
  final int selected;
  final ValueChanged<int> onSelect;
  const AuroraNavigation({super.key,required this.selected,required this.onSelect});
  static const labels=['Волна','Музыка','Плейлисты','Открытия'];
  static const icons=[Icons.home_rounded,Icons.search_rounded,Icons.library_music_outlined,Icons.explore_outlined];
  @override Widget build(BuildContext context)=>FrostedDock(child:Padding(
    padding:const EdgeInsets.symmetric(horizontal:6,vertical:7),
    child:Row(children:[
      for(var i=0;i<labels.length;i++) Expanded(child:Semantics(
        selected:selected==i,button:true,label:labels[i],
        child:InkWell(key:ValueKey('nav-$i'),borderRadius:BorderRadius.circular(20),
          onTap:()=>onSelect(i),child:Column(mainAxisSize:MainAxisSize.min,children:[
            AnimatedContainer(duration:MediaQuery.disableAnimationsOf(context)?Duration.zero:const Duration(milliseconds:180),
              width:44,height:32,decoration:BoxDecoration(
                borderRadius:BorderRadius.circular(16),
                gradient:selected==i?const LinearGradient(colors:[Color(0xffad98f1),Color(0xff7c75cc)]):null),
              child:Icon(icons[i],size:21,color:Colors.white)),
            const SizedBox(height:3),
            Text(labels[i],maxLines:1,overflow:TextOverflow.ellipsis,
              style:TextStyle(fontSize:11,fontWeight:selected==i?FontWeight.w600:FontWeight.w400,
                color:Colors.white)),
          ])))),
    ])));
}


class GlassRim extends CustomPainter {
  final double radius;
  const GlassRim(this.radius);
  @override void paint(Canvas canvas,Size size){
    if(size.width<2||size.height<2)return;
    final rect=(Offset.zero&size).deflate(.65);
    canvas.drawRRect(RRect.fromRectAndRadius(rect,Radius.circular(radius)),
      Paint()..style=PaintingStyle.stroke..strokeWidth=1.1
      ..shader=const LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,
        colors:[Color(0xc9ffffff),Color(0x18ffffff),Color(0x22ffffff),Color(0x86e7dfff)],
        stops:[0,.32,.72,1]).createShader(rect));
  }
  @override bool shouldRepaint(covariant GlassRim oldDelegate)=>oldDelegate.radius!=radius;
}

class GlassIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  const GlassIconButton({super.key,required this.icon,required this.tooltip,this.onPressed});
  @override Widget build(BuildContext context)=>Container(
    decoration:BoxDecoration(shape:BoxShape.circle,
      gradient:const LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,
        colors:[Color(0x48f8f5ff),Color(0x12f8f5ff)]),
      border:Border.all(color:const Color(0x2fffffff))),
    child:IconButton(tooltip:tooltip,onPressed:onPressed,icon:Icon(icon,size:22),
      style:IconButton.styleFrom(foregroundColor:Colors.white,minimumSize:const Size(44,44))));
}
