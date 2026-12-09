import 'package:material_ui/material_ui.dart';
import 'package:waterflyiii/design/theme_config.dart';

/// 设计令牌 —— 与「添加交易」重设计稿一一对应。
///
/// 原则：金额是唯一的视觉量级；选择类字段永远不用输入框外观；
/// 红色只表示「钱流出」，状态异常用 [error]，不阻断的提示用 [warn]。
class Tok {
  const Tok._();

  // ── 主色（墨蓝，压过饱和）──────────────────────────────
  static const Color primary = Color(0xFF2B4B7C);
  static const Color primaryPressed = Color(0xFF24406B);
  static const Color primaryContainer = Color(0xFFE8EFFA);
  static const Color onPrimaryContainer = Color(0xFF16305A);

  // ── 底色 ────────────────────────────────────────────
  static const Color page = Color(0xFFF5F7FA);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color fill = Color(0xFFEDF1F6);
  static const Color hairline = Color(0xFFE4E8EE);

  // ── 文字 ────────────────────────────────────────────
  static const Color ink = Color(0xFF14181F);
  static const Color inkSecondary = Color(0xFF5A6472);
  static const Color inkTertiary = Color(0xFF6B7582);
  static const Color inkDisabled = Color(0xFF8A94A3);

  // ── 语义（浅色）──────────────────────────────────────
  /// 支出 / 转出：钱离开了
  static const Color moneyOut = Color(0xFFC0392B);

  /// 收入 / 转入：钱到账了
  static const Color moneyIn = Color(0xFF1E7F55);

  /// 转账：中性石板灰蓝，刻意避开蓝色，避免与主操作抢焦点
  static const Color transfer = Color(0xFF4A5A70);

  /// 不阻断保存的提示（余额不足等）
  static const Color warn = Color(0xFFB45309);

  /// 状态异常（校验失败、差额不平、超字数）
  static const Color error = Color(0xFFB3261E);

  // ── 语义（深色，深底上必须提亮）────────────────────────
  static const Color moneyOutDark = Color(0xFFFF8A8A);
  static const Color moneyInDark = Color(0xFF6BD39B);
  static const Color transferDark = Color(0xFF9AA9BF);
  static const Color warnDark = Color(0xFFF0A55C);
  static const Color errorDark = Color(0xFFF2B8B5);

  // ── 深色底色 ─────────────────────────────────────────
  // 四层必须拉得开，否则深色下卡片、输入框、分隔线全糊成一块：
  // 页 0.04 / 卡 0.09 / 填充 0.15 / 线 0.20（近似明度）
  static const Color pageDark = Color(0xFF0D1015);
  static const Color surfaceDark = Color(0xFF191E26);
  static const Color fillDark = Color(0xFF242C3A);
  static const Color hairlineDark = Color(0xFF2C3444);
  static const Color inkDark = Color(0xFFE6EAF0);
  static const Color inkSecondaryDark = Color(0xFFA3ADBD);

  // ── 圆角 ────────────────────────────────────────────
  static const double rCard = 16;
  static const double rControl = 12;
  static const double rChip = 8;
  static const double rSheet = 20;

  // ── 尺寸 ────────────────────────────────────────────
  static const double rowHeight = 52;
  static const double rowHeightDouble = 64;
  static const double gutter = 16;
  static const double cardGap = 12;

  /// 全局输入框默认外观：浅填充 + 12 圆角 + 无描边，只在聚焦时出现主色描边。
  ///
  /// 写进 ThemeData 后，所有没有单独指定 decoration 的表单都会自动统一，
  /// 不用逐个页面去改。
  static InputDecorationTheme inputTheme({
    required bool dark,
    ThemePalette? palette,
    double? radius,
  }) {
    final ThemePalette p =
        palette ?? (dark ? ThemePalette.defaultDark : ThemePalette.defaultLight);
    final Color fillColor = p.fill;
    final Color primaryColor = p.primary;
    final Color errorColor = p.error;
    final double r = radius ?? Tok.rControl;

    OutlineInputBorder border(Color? color, [double width = 0]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(r),
          borderSide: (color == null)
              ? BorderSide.none
              : BorderSide(color: color, width: width),
        );

    return InputDecorationTheme(
      filled: true,
      fillColor: fillColor,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: 12,
        vertical: 14,
      ),
      border: border(null),
      enabledBorder: border(null),
      disabledBorder: border(null),
      focusedBorder: border(primaryColor, 1.5),
      errorBorder: border(errorColor, 1.5),
      focusedErrorBorder: border(errorColor, 1.5),
    );
  }
}

/// 按主题取色。
///
/// 所有 `cXxx` 一律从挂到 ThemeData 上的 [AppThemeTokens] 读，读不到才回退
/// 到默认色板 —— 这样换主题时，全 App 一百多处调用点不用改一个字节。
extension TokColors on BuildContext {
  AppThemeTokens? get _tokens => Theme.of(this).extension<AppThemeTokens>();

  bool get isDark => Theme.of(this).brightness == Brightness.dark;

  ThemePalette get palette =>
      _tokens?.palette ??
      (isDark ? ThemePalette.defaultDark : ThemePalette.defaultLight);

  Color get cPage => palette.page;
  Color get cSurface => palette.surface;
  Color get cFill => palette.fill;
  Color get cHairline => palette.hairline;
  Color get cInk => palette.ink;
  Color get cInkSecondary => palette.inkSecondary;
  Color get cInkTertiary => palette.inkTertiary;
  Color get cInkDisabled => palette.inkDisabled;
  Color get cMoneyOut => palette.moneyOut;
  Color get cMoneyIn => palette.moneyIn;
  Color get cTransfer => palette.transfer;
  Color get cWarn => palette.warn;
  Color get cError => palette.error;
  Color get cPrimary => palette.primary;
  Color get cPrimaryContainer => palette.primaryContainer;

  // 圆角跟随主题档位
  double get rCard => _tokens?.rCard ?? Tok.rCard;
  double get rControl => _tokens?.rControl ?? Tok.rControl;
  double get rChip => _tokens?.rChip ?? Tok.rChip;
  double get rSheet => _tokens?.rSheet ?? Tok.rSheet;

  /// 金额：44/52，字重 600，等宽数字（防输入时宽度跳动）
  TextStyle amountStyle({Color? color}) => TextStyle(
    fontSize: 44,
    height: 52 / 44,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.5,
    color: color ?? cInk,
    fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
  );

  /// 货币符号：26/36
  TextStyle currencyStyle({Color? color}) => TextStyle(
    fontSize: 26,
    height: 36 / 26,
    fontWeight: FontWeight.w500,
    color: color ?? cInkTertiary,
    fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
  );

  TextStyle rowLabelStyle({Color? color}) => TextStyle(
    fontSize: 15,
    height: 22 / 15,
    fontWeight: FontWeight.w400,
    color: color ?? cInk,
  );

  TextStyle rowValueStyle({Color? color}) => TextStyle(
    fontSize: 15,
    height: 22 / 15,
    fontWeight: FontWeight.w500,
    color: color ?? cInk,
    fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
  );

  TextStyle captionStyle({Color? color}) => TextStyle(
    fontSize: 13,
    height: 18 / 13,
    color: color ?? cInkTertiary,
  );

  /// 全 App 统一的输入框外观：浅填充 + 12 圆角 + 无描边。
  ///
  /// 原实现是 `OutlineInputBorder()`（描边方框），整页堆满框会让人分不清
  /// 「可输入」和「可选择」。统一成填充底之后，只有聚焦时才出现 1.5dp 主色
  /// 描边，视觉噪声大幅下降。
  InputDecoration fieldDecoration({
    String? label,
    Widget? icon,
    String? hint,
    String? errorText,
    bool enabled = true,
    EdgeInsetsGeometry? contentPadding,
  }) {
    OutlineInputBorder border([Color? color, double width = 0]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(rControl),
          borderSide: (color == null)
              ? BorderSide.none
              : BorderSide(color: color, width: width),
        );

    return InputDecoration(
      labelText: label,
      hintText: hint,
      errorText: errorText,
      icon: icon,
      filled: true,
      fillColor: enabled ? cFill : cFill.withValues(alpha: 0.55),
      contentPadding:
          contentPadding ??
          const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      border: border(),
      enabledBorder: border(),
      disabledBorder: border(),
      focusedBorder: border(cPrimary, 1.5),
      errorBorder: border(cError, 1.5),
      focusedErrorBorder: border(cError, 1.5),
    );
  }
}
