import 'package:material_ui/material_ui.dart';
import 'package:waterflyiii/generated/swagger_fireflyiii_api/firefly_iii.swagger.dart';

class TransactionColors extends ThemeExtension<TransactionColors> {
  final Color? positiveColor;
  final Color? negativeColor;
  final Color? transferColor;
  final Color? neutralColor;

  const TransactionColors({
    required this.positiveColor,
    required this.negativeColor,
    required this.transferColor,
    required this.neutralColor,
  });

  @override
  TransactionColors copyWith({
    Color? positiveColor,
    Color? negativeColor,
    Color? transferColor,
    Color? neutralColor,
  }) {
    return TransactionColors(
      negativeColor: negativeColor ?? this.negativeColor,
      positiveColor: positiveColor ?? this.positiveColor,
      transferColor: transferColor ?? this.transferColor,
      neutralColor: neutralColor ?? this.neutralColor,
    );
  }

  @override
  TransactionColors lerp(ThemeExtension<TransactionColors>? other, double t) {
    if (other is! TransactionColors) return this;
    return TransactionColors(
      positiveColor: Color.lerp(positiveColor, other.positiveColor, t),
      negativeColor: Color.lerp(negativeColor, other.negativeColor, t),
      transferColor: Color.lerp(transferColor, other.transferColor, t),
      neutralColor: Color.lerp(neutralColor, other.neutralColor, t),
    );
  }
}

extension ColorHelper on BuildContext {
  Color _txFallback() => Theme.of(this).colorScheme.onSurface;

  /// 主题扩展可能在某些自定义 Theme 下缺席（例如弹层自己建 Theme），
  /// 这里一律回退到 ColorScheme —— 颜色取不到不该让整行 build 失败。
  TransactionColors? get _txColors =>
      Theme.of(this).extension<TransactionColors>();

  Color transactionColor(TransactionTypeProperty type) {
    final TransactionColors? theme = _txColors;
    switch (type) {
      case TransactionTypeProperty.deposit:
        return theme?.positiveColor ?? _txFallback();
      case TransactionTypeProperty.withdrawal:
        return theme?.negativeColor ?? _txFallback();
      case TransactionTypeProperty.transfer:
        return theme?.transferColor ?? _txFallback();
      default:
        return theme?.neutralColor ?? _txFallback();
    }
  }

  Color balanceColor(num amount) {
    final TransactionColors? theme = _txColors;

    if (amount > 0) {
      return theme?.positiveColor ?? _txFallback();
    } else if (amount < 0) {
      return theme?.negativeColor ?? _txFallback();
    } else {
      return theme?.neutralColor ?? _txFallback();
    }
  }
}
