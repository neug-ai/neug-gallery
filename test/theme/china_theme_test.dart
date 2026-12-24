import 'package:aves/theme/themes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('China themes use neutral slate surfaces and legible accents', () {
    final light = Themes.lightTheme(Colors.indigoAccent, false, china: true).colorScheme;
    final dark = Themes.darkTheme(Colors.indigoAccent, false, china: true).colorScheme;

    expect(light.primary, const Color(0xFF506A7C));
    expect(light.surface, const Color(0xFFF4F6F8));
    expect(light.surfaceContainerLow, const Color(0xFFF9FAFB));
    expect(dark.primary, const Color(0xFFC0D1DF));
    expect(dark.surface, const Color(0xFF15191F));

    for (final scheme in [light, dark]) {
      expect(_contrast(scheme.primary, scheme.onPrimary), greaterThan(4.5));
      expect(_contrast(scheme.surface, scheme.onSurface), greaterThan(7));
      expect(_contrast(scheme.secondaryContainer, scheme.onSecondaryContainer), greaterThan(4.5));
    }
  });

  test('other flavors keep their existing accent', () {
    final theme = Themes.lightTheme(Colors.indigoAccent, false);
    expect(theme.colorScheme.primary, Colors.indigoAccent);
  });
}

double _contrast(Color a, Color b) {
  final brighter = a.computeLuminance() > b.computeLuminance() ? a : b;
  final darker = identical(brighter, a) ? b : a;
  return (brighter.computeLuminance() + .05) / (darker.computeLuminance() + .05);
}
