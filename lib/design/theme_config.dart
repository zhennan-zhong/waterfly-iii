import 'dart:convert';

import 'package:material_ui/material_ui.dart';

/// 圆角档位 —— 主题里只暴露三档，避免用户把界面调成不规则形状。
enum ThemeRadius {
  compact,
  standard,
  soft;

  double get card => switch (this) {
    ThemeRadius.compact => 12,
    ThemeRadius.standard => 16,
    ThemeRadius.soft => 22,
  };

  double get control => switch (this) {
    ThemeRadius.compact => 10,
    ThemeRadius.standard => 12,
    ThemeRadius.soft => 16,
  };

  double get chip => switch (this) {
    ThemeRadius.compact => 6,
    ThemeRadius.standard => 8,
    ThemeRadius.soft => 12,
  };

  double get sheet => switch (this) {
    ThemeRadius.compact => 16,
    ThemeRadius.standard => 20,
    ThemeRadius.soft => 26,
  };

  double get fab => switch (this) {
    ThemeRadius.compact => 14,
    ThemeRadius.standard => 18,
    ThemeRadius.soft => 24,
  };

  String get storageKey => name;

  static ThemeRadius fromKey(String? key) => ThemeRadius.values.firstWhere(
    (ThemeRadius r) => r.name == key,
    orElse: () => ThemeRadius.standard,
  );
}

/// 一套配色 —— 浅色或深色各一份。
///
/// 只有 13 个「真源色」需要配置，其余角色（描边、禁用文字、按下态、
/// 主色浅容器）全部由这 13 个推导，避免用户面对几十个字段。
@immutable
class ThemePalette {
  const ThemePalette({
    required this.primary,
    required this.page,
    required this.surface,
    required this.fill,
    required this.hairline,
    required this.ink,
    required this.inkSecondary,
    required this.inkTertiary,
    required this.moneyIn,
    required this.moneyOut,
    required this.transfer,
    required this.error,
    required this.warn,
  });

  final Color primary;
  final Color page;
  final Color surface;
  final Color fill;
  final Color hairline;
  final Color ink;
  final Color inkSecondary;
  final Color inkTertiary;

  /// 收入 / 转入（钱到账）
  final Color moneyIn;

  /// 支出 / 转出（钱离开）
  final Color moneyOut;

  /// 转账：中性色，避免与主色抢焦点
  final Color transfer;

  final Color error;
  final Color warn;

  /// 当前设计稿的浅色板 —— 默认主题，任何新装用户看到的都是这套。
  static const ThemePalette defaultLight = ThemePalette(
    primary: Color(0xFF2B4B7C),
    page: Color(0xFFF5F7FA),
    surface: Color(0xFFFFFFFF),
    fill: Color(0xFFEDF1F6),
    hairline: Color(0xFFE4E8EE),
    ink: Color(0xFF14181F),
    inkSecondary: Color(0xFF5A6472),
    inkTertiary: Color(0xFF6B7582),
    moneyIn: Color(0xFF1E7F55),
    moneyOut: Color(0xFFC0392B),
    transfer: Color(0xFF4A5A70),
    error: Color(0xFFB3261E),
    warn: Color(0xFFB45309),
  );

  /// 当前设计稿的深色板（四层明度刻意拉开：页 0.05 / 卡 0.10 / 填充 0.15 / 线 0.20）。
  static const ThemePalette defaultDark = ThemePalette(
    primary: Color(0xFF8AB0E8),
    page: Color(0xFF0D1015),
    surface: Color(0xFF191E26),
    fill: Color(0xFF242C3A),
    hairline: Color(0xFF2C3444),
    ink: Color(0xFFE6EAF0),
    inkSecondary: Color(0xFFA3ADBD),
    inkTertiary: Color(0xFFA3ADBD),
    moneyIn: Color(0xFF6BD39B),
    moneyOut: Color(0xFFFF8A8A),
    transfer: Color(0xFF9AA9BF),
    error: Color(0xFFF2B8B5),
    warn: Color(0xFFF0A55C),
  );

  // ── 派生色 ────────────────────────────────────────────

  /// 主色底上的文字：按亮度自动黑白，避免浅色主题下白字看不清。
  Color get onPrimary => primary.computeLuminance() > 0.55
      ? const Color(0xFF101418)
      : Colors.white;

  Color get primaryPressed => _shiftLightness(primary, -0.08);

  /// 主色浅容器：浅色下是把主色稀释成 10%，深色下不能"稀释"，
  /// 否则会变成一坨灰 —— 改成锁住色相、压低明度。
  Color get primaryContainer => page.computeLuminance() < 0.2
      ? HSVColor.fromColor(
          primary,
        ).withValue(0.22).withSaturation(0.55).toColor()
      : Color.lerp(primary, surface, 0.90)!;

  Color get onPrimaryContainer => page.computeLuminance() < 0.2
      ? Color.lerp(primary, Colors.white, 0.72)!
      : _shiftLightness(primary, -0.26);

  Color get outline => Color.lerp(hairline, ink, 0.16)!;

  Color get surfaceContainerHighest => Color.lerp(fill, ink, 0.06)!;

  Color get inkDisabled => Color.lerp(inkSecondary, page, 0.45)!;

  ThemePalette copyWith({
    Color? primary,
    Color? page,
    Color? surface,
    Color? fill,
    Color? hairline,
    Color? ink,
    Color? inkSecondary,
    Color? inkTertiary,
    Color? moneyIn,
    Color? moneyOut,
    Color? transfer,
    Color? error,
    Color? warn,
  }) {
    return ThemePalette(
      primary: primary ?? this.primary,
      page: page ?? this.page,
      surface: surface ?? this.surface,
      fill: fill ?? this.fill,
      hairline: hairline ?? this.hairline,
      ink: ink ?? this.ink,
      inkSecondary: inkSecondary ?? this.inkSecondary,
      inkTertiary: inkTertiary ?? this.inkTertiary,
      moneyIn: moneyIn ?? this.moneyIn,
      moneyOut: moneyOut ?? this.moneyOut,
      transfer: transfer ?? this.transfer,
      error: error ?? this.error,
      warn: warn ?? this.warn,
    );
  }

  /// 只换主色，其余中性色跟着主色轻微染色（2%~5%），
  /// 让「换个主色」看起来是整页一起变，而不是只有按钮变了。
  ThemePalette withPrimary(Color value) => copyWith(
    primary: value,
    page: Color.lerp(const Color(0xFFF5F7FA), value, 0.03),
    fill: Color.lerp(const Color(0xFFEDF1F6), value, 0.04),
    hairline: Color.lerp(const Color(0xFFE4E8EE), value, 0.05),
    inkSecondary: Color.lerp(const Color(0xFF5A6472), value, 0.10),
    inkTertiary: Color.lerp(const Color(0xFF6B7582), value, 0.10),
  );

  /// 由浅色板自动推导深色板。
  ///
  /// 深色的四层底色保持固定的中性阶梯（0.06/0.10/0.15/0.20 明度），
  /// 只让主色与语义色带一点色相 —— 自动推导最容易翻车的地方就是
  /// 把暗色做成一坨同明度的灰糊，所以阶梯这里不让用户自由发挥。
  ThemePalette deriveDark() {
    final Color darkPage = Color.lerp(const Color(0xFF0D1015), primary, 0.03)!;
    final Color darkSurface = Color.lerp(
      const Color(0xFF191E26),
      primary,
      0.04,
    )!;
    return ThemePalette(
      primary: _accentForDark(primary),
      page: darkPage,
      surface: darkSurface,
      fill: Color.lerp(const Color(0xFF242C3A), primary, 0.05)!,
      hairline: Color.lerp(const Color(0xFF2C3444), primary, 0.04)!,
      ink: const Color(0xFFE6EAF0),
      inkSecondary: const Color(0xFFA3ADBD),
      inkTertiary: const Color(0xFF8A94A3),
      moneyIn: _accentForDark(moneyIn),
      moneyOut: _accentForDark(moneyOut),
      transfer: _accentForDark(transfer),
      error: _accentForDark(error),
      warn: _accentForDark(warn),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'primary': encodeColor(primary),
    'page': encodeColor(page),
    'surface': encodeColor(surface),
    'fill': encodeColor(fill),
    'hairline': encodeColor(hairline),
    'ink': encodeColor(ink),
    'inkSecondary': encodeColor(inkSecondary),
    'inkTertiary': encodeColor(inkTertiary),
    'moneyIn': encodeColor(moneyIn),
    'moneyOut': encodeColor(moneyOut),
    'transfer': encodeColor(transfer),
    'error': encodeColor(error),
    'warn': encodeColor(warn),
  };

  static ThemePalette fromJson(Map<String, dynamic> json) {
    Color pick(String key, Color fallback) {
      final Object? raw = json[key];
      return raw is String ? decodeColor(raw) ?? fallback : fallback;
    }

    return ThemePalette(
      primary: pick('primary', defaultLight.primary),
      page: pick('page', defaultLight.page),
      surface: pick('surface', defaultLight.surface),
      fill: pick('fill', defaultLight.fill),
      hairline: pick('hairline', defaultLight.hairline),
      ink: pick('ink', defaultLight.ink),
      inkSecondary: pick('inkSecondary', defaultLight.inkSecondary),
      inkTertiary: pick('inkTertiary', defaultLight.inkTertiary),
      moneyIn: pick('moneyIn', defaultLight.moneyIn),
      moneyOut: pick('moneyOut', defaultLight.moneyOut),
      transfer: pick('transfer', defaultLight.transfer),
      error: pick('error', defaultLight.error),
      warn: pick('warn', defaultLight.warn),
    );
  }

  static ThemePalette lerp(ThemePalette a, ThemePalette b, double t) =>
      ThemePalette(
        primary: Color.lerp(a.primary, b.primary, t)!,
        page: Color.lerp(a.page, b.page, t)!,
        surface: Color.lerp(a.surface, b.surface, t)!,
        fill: Color.lerp(a.fill, b.fill, t)!,
        hairline: Color.lerp(a.hairline, b.hairline, t)!,
        ink: Color.lerp(a.ink, b.ink, t)!,
        inkSecondary: Color.lerp(a.inkSecondary, b.inkSecondary, t)!,
        inkTertiary: Color.lerp(a.inkTertiary, b.inkTertiary, t)!,
        moneyIn: Color.lerp(a.moneyIn, b.moneyIn, t)!,
        moneyOut: Color.lerp(a.moneyOut, b.moneyOut, t)!,
        transfer: Color.lerp(a.transfer, b.transfer, t)!,
        error: Color.lerp(a.error, b.error, t)!,
        warn: Color.lerp(a.warn, b.warn, t)!,
      );
}

Color _shiftLightness(Color c, double delta) {
  final HSVColor hsv = HSVColor.fromColor(c);
  return hsv.withValue((hsv.value + delta).clamp(0.0, 1.0)).toColor();
}

/// 深色模式下的强调色：提明度、略微降饱和，
/// 否则深底上原本够用的主色会「陷进去」。
Color _accentForDark(Color c) {
  final HSVColor hsv = HSVColor.fromColor(c);
  return hsv
      .withValue(hsv.value < 0.72 ? 0.82 : hsv.value)
      .withSaturation(hsv.saturation.clamp(0.0, 0.55))
      .toColor();
}

String encodeColor(Color c) {
  final int value = c.toARGB32();
  return "#${value.toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}";
}

Color? decodeColor(String? raw) {
  if (raw == null) {
    return null;
  }
  String hex = raw.trim().replaceFirst('#', '');
  if (hex.length == 6) {
    hex = 'FF$hex';
  }
  if (hex.length != 8) {
    return null;
  }
  final int? value = int.tryParse(hex, radix: 16);
  return value == null ? null : Color(value);
}

/// 一个完整主题：浅色板 + 深色板（为空则自动推导）+ 圆角档位。
@immutable
class AppThemeConfig {
  const AppThemeConfig({
    required this.id,
    required this.name,
    required this.light,
    this.dark,
    this.radius = ThemeRadius.standard,
    this.builtIn = false,
  });

  final String id;
  final String name;
  final ThemePalette light;

  /// 为空时由 [light] 自动推导 —— 自定义主题默认走自动，省掉一套手工配深色。
  final ThemePalette? dark;

  final ThemeRadius radius;
  final bool builtIn;

  ThemePalette get darkPalette => dark ?? light.deriveDark();

  bool get isDefault => id == defaultTheme.id;

  AppThemeConfig copyWith({
    String? id,
    String? name,
    ThemePalette? light,
    ThemePalette? dark,
    bool clearDark = false,
    ThemeRadius? radius,
    bool? builtIn,
  }) {
    return AppThemeConfig(
      id: id ?? this.id,
      name: name ?? this.name,
      light: light ?? this.light,
      dark: clearDark ? null : (dark ?? this.dark),
      radius: radius ?? this.radius,
      builtIn: builtIn ?? this.builtIn,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'light': light.toJson(),
    'dark': dark?.toJson(),
    'radius': radius.storageKey,
  };

  static AppThemeConfig fromJson(
    Map<String, dynamic> json, {
    bool builtIn = false,
  }) {
    final Object? lightJson = json['light'];
    return AppThemeConfig(
      id: (json['id'] ?? 'custom').toString(),
      name: (json['name'] ?? 'Custom').toString(),
      light: lightJson is Map<String, dynamic>
          ? ThemePalette.fromJson(lightJson)
          : ThemePalette.defaultLight,
      dark: json['dark'] is Map<String, dynamic>
          ? ThemePalette.fromJson(json['dark'] as Map<String, dynamic>)
          : null,
      radius: ThemeRadius.fromKey(json['radius'] as String?),
      builtIn: builtIn,
    );
  }

  String toJsonString() => jsonEncode(toJson());

  /// 墨蓝 —— 当前设计稿，也是「恢复默认」的目标。
  static const AppThemeConfig defaultTheme = AppThemeConfig(
    id: 'default',
    name: 'Waterfly',
    light: ThemePalette.defaultLight,
    dark: ThemePalette.defaultDark,
    radius: ThemeRadius.standard,
    builtIn: true,
  );

  /// 内置预设：只给主色 + 三个语义色，中性色由 [ThemePalette.withPrimary]
  /// 自动带出，保证每个预设都「看起来是同一套设计，只是换了家族色」。
  static final List<AppThemeConfig> presets = <AppThemeConfig>[
    defaultTheme,
    AppThemeConfig(
      id: 'graphite',
      name: 'Graphite',
      light: _seeded(
        const Color(0xFF3F4A5A),
        moneyIn: const Color(0xFF1F7A4C),
        moneyOut: const Color(0xFFC0392B),
        transfer: const Color(0xFF55637A),
      ),
      radius: ThemeRadius.standard,
      builtIn: true,
    ),
    AppThemeConfig(
      id: 'pine',
      name: 'Pine',
      light: _seeded(
        const Color(0xFF1F6B4F),
        moneyIn: const Color(0xFF17694A),
        moneyOut: const Color(0xFFB4432F),
        transfer: const Color(0xFF4A6B5E),
      ),
      radius: ThemeRadius.standard,
      builtIn: true,
    ),
    AppThemeConfig(
      id: 'indigo',
      name: 'Indigo',
      light: _seeded(
        const Color(0xFF3B4E8C),
        moneyIn: const Color(0xFF1E7F55),
        moneyOut: const Color(0xFFC0392B),
        transfer: const Color(0xFF5A6480),
      ),
      radius: ThemeRadius.standard,
      builtIn: true,
    ),
    AppThemeConfig(
      id: 'violet',
      name: 'Violet',
      light: _seeded(
        const Color(0xFF5B3E86),
        moneyIn: const Color(0xFF1E7F55),
        moneyOut: const Color(0xFFC0392B),
        transfer: const Color(0xFF6A5A80),
      ),
      radius: ThemeRadius.soft,
      builtIn: true,
    ),
    AppThemeConfig(
      id: 'clay',
      name: 'Clay',
      light: _seeded(
        const Color(0xFFA5623A),
        moneyIn: const Color(0xFF3F7A45),
        moneyOut: const Color(0xFFB03A2E),
        transfer: const Color(0xFF7A6250),
      ),
      radius: ThemeRadius.soft,
      builtIn: true,
    ),
    AppThemeConfig(
      id: 'wine',
      name: 'Wine',
      light: _seeded(
        const Color(0xFF8C3A4A),
        moneyIn: const Color(0xFF2F7A52),
        moneyOut: const Color(0xFFB23A34),
        transfer: const Color(0xFF7A5560),
      ),
      radius: ThemeRadius.standard,
      builtIn: true,
    ),
    AppThemeConfig(
      id: 'midnight',
      name: 'Midnight',
      light: _seeded(
        const Color(0xFF20344F),
        moneyIn: const Color(0xFF1E7F55),
        moneyOut: const Color(0xFFC0392B),
        transfer: const Color(0xFF41546E),
      ),
      radius: ThemeRadius.compact,
      builtIn: true,
    ),
  ];

  static ThemePalette _seeded(
    Color primary, {
    required Color moneyIn,
    required Color moneyOut,
    required Color transfer,
  }) {
    return ThemePalette.defaultLight
        .withPrimary(primary)
        .copyWith(moneyIn: moneyIn, moneyOut: moneyOut, transfer: transfer);
  }

  /// 按 id 找预设，找不到回默认。
  static AppThemeConfig presetById(String id) => presets.firstWhere(
    (AppThemeConfig p) => p.id == id,
    orElse: () => defaultTheme,
  );
}

/// 挂到 ThemeData 上的令牌。全局取色一律走 [Theme.of(context).extension]，
/// 缺失时回退到默认色板，保证老的自定义 Theme 不会因为取不到而炸。
class AppThemeTokens extends ThemeExtension<AppThemeTokens> {
  const AppThemeTokens({
    required this.palette,
    required this.radius,
    required this.isDark,
  });

  final ThemePalette palette;
  final ThemeRadius radius;
  final bool isDark;

  double get rCard => radius.card;
  double get rControl => radius.control;
  double get rChip => radius.chip;
  double get rSheet => radius.sheet;
  double get rFab => radius.fab;

  @override
  AppThemeTokens copyWith({
    ThemePalette? palette,
    ThemeRadius? radius,
    bool? isDark,
  }) {
    return AppThemeTokens(
      palette: palette ?? this.palette,
      radius: radius ?? this.radius,
      isDark: isDark ?? this.isDark,
    );
  }

  @override
  AppThemeTokens lerp(ThemeExtension<AppThemeTokens>? other, double t) {
    if (other is! AppThemeTokens) {
      return this;
    }
    return AppThemeTokens(
      palette: ThemePalette.lerp(palette, other.palette, t),
      radius: t < 0.5 ? radius : other.radius,
      isDark: t < 0.5 ? isDark : other.isDark,
    );
  }
}
