import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:lain/track_artwork.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lain/lain_design.dart';

void main() {
  testWidgets('cover swipe invokes only the requested direction', (tester) async {
    var next=0, previous=0;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:Center(
      child:LainSwipeSurface(onLeft:()=>next++,onRight:()=>previous++,
        child:const SizedBox(width:280,height:200))))));
    final surface=find.byType(LainSwipeSurface);
    await tester.drag(surface,const Offset(-120,0));
    expect(next,1);
    expect(previous,0);
    await tester.drag(surface,const Offset(120,0));
    expect(previous,1);
    await tester.drag(surface,const Offset(-30,0));
    expect(next,1);
    expect(tester.takeException(),isNull);
  });

  testWidgets('mini player opens with an upward swipe', (tester) async {
    var opens=0;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:Center(
      child:LainSwipeSurface(onUp:()=>opens++,
        child:const SizedBox(width:280,height:120))))));
    await tester.drag(find.byType(LainSwipeSurface),const Offset(0,-100));
    expect(opens,1);
  });

  testWidgets('reduced motion disables the player route animation', (tester) async {
    late PageRouteBuilder<void> route;
    await tester.pumpWidget(MaterialApp(home:MediaQuery(
      data:const MediaQueryData(disableAnimations:true),
      child:Builder(builder:(context){
        route=lainPlayerRoute(context,const SizedBox()) as PageRouteBuilder<void>;
        return const SizedBox();
      }))));
    expect(route.transitionDuration,Duration.zero);
    expect(route.reverseTransitionDuration,Duration.zero);
  });

  test('cover tint ignores transparent and neutral pixels', () {
    final color = artworkAccent(Uint8List.fromList([
      255,0,0,0, 100,100,100,255, 20,100,220,255,
    ]));
    expect(color, const Color(0xff1464dc));
    expect(artworkAccent(Uint8List.fromList([80,80,80,255])), isNull);
  });

  testWidgets('transport button exposes pause and calls the existing callback', (tester) async {
    var taps = 0;
    await tester.pumpWidget(MaterialApp(theme:LainDesign.theme(),
      home:Scaffold(body:LainTransportButton(playing:true,onPressed:()=>taps++))));
    await tester.tap(find.byTooltip('Пауза'));
    expect(taps,1);
    expect(tester.takeException(),isNull);
  });

  test('spectrum theme is dark and uses a distinct primary color', () {
    final theme = LainDesign.theme();
    expect(theme.brightness, Brightness.dark);
    expect(theme.colorScheme.primary, LainDesign.violet);
  });

  testWidgets('spectrum panel fits a narrow phone and remains interactive', (tester) async {
    var taps = 0;
    await tester.pumpWidget(MaterialApp(theme: LainDesign.theme(),
      home: Scaffold(body: Center(child: SizedBox(width: 300, child: GlassPanel(
        spectrum: true, child: FilledButton(onPressed: () => taps++,
          child: const Text('Слушать'))))))));
    await tester.tap(find.text('Слушать'));
    expect(taps, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('spectrum cover bounds the existing artwork', (tester) async {
    double? artworkSize;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(
      child: SizedBox(width: 300, child: SpectrumCover(artwork: (size) {
        artworkSize = size;
        return SizedBox.square(dimension: size);
      }))))));
    expect(artworkSize, closeTo(231, .01));
    expect(tester.takeException(), isNull);
  });
}
