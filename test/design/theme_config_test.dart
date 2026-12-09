import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:waterflyiii/design/theme_config.dart';

void main() {
  group('ThemePalette', () {
    test('json round trip keeps every slot', () {
      final ThemePalette source = ThemePalette.defaultLight.copyWith(
        primary: const Color(0xFF123456),
        moneyIn: const Color(0xFF00AA55),
      );
      final ThemePalette restored = ThemePalette.fromJson(
        jsonDecode(jsonEncode(source.toJson())) as Map<String, dynamic>,
      );

      expect(encodeColor(restored.primary), encodeColor(source.primary));
      expect(encodeColor(restored.moneyIn), encodeColor(source.moneyIn));
      expect(encodeColor(restored.page), encodeColor(source.page));
      expect(encodeColor(restored.hairline), encodeColor(source.hairline));
    });

    test('derived dark keeps the four surface steps distinguishable', () {
      final ThemePalette dark = ThemePalette.defaultLight.deriveDark();

      expect(dark.page.computeLuminance(), lessThan(0.05));
      expect(
        dark.surface.computeLuminance(),
        greaterThan(dark.page.computeLuminance()),
      );
      expect(
        dark.fill.computeLuminance(),
        greaterThan(dark.surface.computeLuminance()),
      );
      expect(
        dark.hairline.computeLuminance(),
        greaterThan(dark.fill.computeLuminance()),
      );
      expect(dark.ink.computeLuminance(), greaterThan(0.7));
    });

    test('changing primary tints the neutral surfaces', () {
      final ThemePalette tinted = ThemePalette.defaultLight.withPrimary(
        const Color(0xFF882233),
      );

      expect(tinted.primary, const Color(0xFF882233));
      expect(
        encodeColor(tinted.page),
        isNot(encodeColor(ThemePalette.defaultLight.page)),
      );
    });

    test('onPrimary picks black text for a light primary', () {
      final ThemePalette light = ThemePalette.defaultLight.withPrimary(
        const Color(0xFFFFE082),
      );

      expect(light.onPrimary.computeLuminance(), lessThan(0.2));
    });
  });

  group('AppThemeConfig', () {
    test('default theme is the built-in design palette', () {
      expect(AppThemeConfig.defaultTheme.isDefault, isTrue);
      expect(
        encodeColor(AppThemeConfig.defaultTheme.light.primary),
        encodeColor(ThemePalette.defaultLight.primary),
      );
      expect(AppThemeConfig.defaultTheme.dark, isNotNull);
    });

    test('preset ids are unique', () {
      final Set<String> ids = AppThemeConfig.presets
          .map((AppThemeConfig p) => p.id)
          .toSet();
      expect(ids.length, AppThemeConfig.presets.length);
    });

    test('json round trip keeps name, radius and colors', () {
      final AppThemeConfig source = AppThemeConfig(
        id: 'custom_1',
        name: 'Mine',
        light: ThemePalette.defaultLight.withPrimary(const Color(0xFF335577)),
        radius: ThemeRadius.soft,
      );
      final AppThemeConfig restored = AppThemeConfig.fromJson(
        jsonDecode(source.toJsonString()) as Map<String, dynamic>,
      );

      expect(restored.id, 'custom_1');
      expect(restored.name, 'Mine');
      expect(restored.radius, ThemeRadius.soft);
      expect(
        encodeColor(restored.light.primary),
        encodeColor(source.light.primary),
      );
      // dark 未显式给出 -> 自动推导
      expect(restored.dark, isNull);
      expect(restored.darkPalette.page.computeLuminance(), lessThan(0.05));
    });

    test('broken hex falls back instead of throwing', () {
      expect(decodeColor('nope'), isNull);
      expect(decodeColor('#GGGGGG'), isNull);
      expect(encodeColor(decodeColor('#2B4B7C')!), '#2B4B7C');
    });
  });

  group('ThemeRadius', () {
    test('soft is the largest, compact the smallest', () {
      expect(ThemeRadius.soft.card, greaterThan(ThemeRadius.standard.card));
      expect(ThemeRadius.compact.card, lessThan(ThemeRadius.standard.card));
      expect(ThemeRadius.fromKey('nope'), ThemeRadius.standard);
    });
  });
}
