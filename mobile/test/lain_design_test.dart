import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lain/lain_design.dart';

void main() {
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
