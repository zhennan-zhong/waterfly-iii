import 'package:community_charts_flutter/community_charts_flutter.dart'
    as charts;
import 'package:chopper/chopper.dart' show Response;
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:waterflyiii/auth.dart';
import 'package:waterflyiii/extensions.dart';
import 'package:waterflyiii/generated/l10n/app_localizations.dart';
import 'package:waterflyiii/generated/swagger_fireflyiii_api/firefly_iii.swagger.dart';
import 'package:waterflyiii/theme.dart';
import 'package:waterflyiii/timezonehandler.dart';

/// 近 12 月支出柱状图，按分类或账户聚合。
///
/// 数据源是 Firefly III 的 insight 接口：分类详情走
/// `v1InsightExpenseCategoryGet`，账户详情走 `v1InsightExpenseAssetGet`。
/// 逐月请求 12 次得到 12 个数据点，柱高即当月支出。
///
/// 超支月份（相对 12 个月均值偏高）用语义红色突出，其余用主色；
/// 这样一眼能看出哪个月「花冒了」。
class MonthlyExpenseChart extends StatelessWidget {
  const MonthlyExpenseChart({super.key, this.category, this.account})
    : assert(category != null || account != null);

  final CategoryRead? category;
  final AccountRead? account;

  Future<List<MonthlyExpensePoint>> _fetch(BuildContext context) async {
    final FireflyIii api = context.read<FireflyService>().api;
    final CurrencyRead defaultCurrency = context
        .read<FireflyService>()
        .defaultCurrency;
    final TimeZoneHandler tzHandler = context.read<FireflyService>().tzHandler;

    // 「无分类」（L10NNONE，id="-1"）没有可查询的真实 id，
    // 直接返回空数据，让图表区显示为空，不抛异常。
    final int? categoryId = category == null
        ? null
        : int.tryParse(category!.id);
    final int? accountId = account == null ? null : int.tryParse(account!.id);
    if ((category != null && (categoryId == null || categoryId <= 0)) ||
        (account != null && (accountId == null || accountId <= 0))) {
      return const <MonthlyExpensePoint>[];
    }

    // 当月为终点，往回推 12 个月（含当月）。
    final DateTime now = tzHandler.sNow().setTimeOfDay(
      const TimeOfDay(hour: 12, minute: 0),
    );

    final List<MonthlyExpensePoint> points = <MonthlyExpensePoint>[];

    for (int i = 11; i >= 0; i--) {
      final DateTime month = DateTime(now.year, now.month - i, 1);
      final DateTime end = DateTime(now.year, now.month - i + 1, 1);
      final String start = DateFormat('yyyy-MM-dd', 'en_US').format(month);
      final String endStr = DateFormat('yyyy-MM-dd', 'en_US').format(end);

      double spent = 0;
      if (category != null) {
        // 分类详情：只取这一个分类。
        final Response<InsightGroup> resp = await api
            .v1InsightExpenseCategoryGet(
              start: start,
              end: endStr,
              categories: <int>[categoryId!],
            );
        if (resp.isSuccessful && resp.body != null) {
          for (InsightGroupEntry e in resp.body!) {
            if (e.currencyId == defaultCurrency.id) {
              spent += e.differenceFloat ?? 0;
            }
          }
        }
      } else if (account != null) {
        // 账户详情：只取这一个资产账户的支出。
        final Response<InsightGroup> resp = await api.v1InsightExpenseAssetGet(
          start: start,
          end: endStr,
          accounts: <int>[accountId!],
        );
        if (resp.isSuccessful && resp.body != null) {
          for (InsightGroupEntry e in resp.body!) {
            if (e.currencyId == defaultCurrency.id) {
              spent += e.differenceFloat ?? 0;
            }
          }
        }
      }

      points.add(
        MonthlyExpensePoint(DateFormat.yMMM().format(month), spent.abs()),
      );
    }

    return points;
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const .symmetric(horizontal: 12, vertical: 8),
      clipBehavior: .antiAlias,
      child: Padding(
        padding: const .fromLTRB(12, 16, 12, 8),
        child: Column(
          crossAxisAlignment: .start,
          children: <Widget>[
            Padding(
              padding: const .only(left: 4, bottom: 8),
              child: Text(
                S.of(context).monthlyExpenseTrendTitle,
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            SizedBox(
              height: 180,
              child: FutureBuilder<List<MonthlyExpensePoint>>(
                future: _fetch(context),
                builder:
                    (
                      BuildContext context,
                      AsyncSnapshot<List<MonthlyExpensePoint>> snapshot,
                    ) {
                      if (snapshot.connectionState == .waiting) {
                        return const Center(
                          child: CircularProgressIndicator.adaptive(),
                        );
                      }
                      if (snapshot.hasError || !snapshot.hasData) {
                        return Center(
                          child: Text(
                            S.of(context).monthlyExpenseTrendError,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                          ),
                        );
                      }
                      if (snapshot.data!.isEmpty) {
                        return Center(
                          child: Text(
                            S.of(context).monthlyExpenseTrendEmpty,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                          ),
                        );
                      }
                      return _buildChart(context, snapshot.data!);
                    },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildChart(BuildContext context, List<MonthlyExpensePoint> points) {
    // 均值作为「超支」阈值：高于均值 15% 记为偏高月份，标红提醒。
    final double avg = points.isEmpty
        ? 0
        : points.fold<double>(
                0,
                (double p, MonthlyExpensePoint e) => p + e.amount,
              ) /
              points.length;

    final charts.Color normalColor = charts.ColorUtil.fromDartColor(
      Theme.of(context).colorScheme.primary,
    );
    final charts.Color overColor = charts.ColorUtil.fromDartColor(
      Theme.of(context).extension<TransactionColors>()!.negativeColor!,
    );
    final charts.Color labelColor = charts.ColorUtil.fromDartColor(
      Theme.of(context).colorScheme.onSurfaceVariant,
    );

    return charts.BarChart(
      <charts.Series<MonthlyExpensePoint, String>>[
        charts.Series<MonthlyExpensePoint, String>(
          id: 'MonthlyExpense',
          domainFn: (MonthlyExpensePoint e, _) => e.label,
          measureFn: (MonthlyExpensePoint e, _) => e.amount,
          data: points,
          colorFn: (MonthlyExpensePoint e, _) =>
              (avg > 0 && e.amount > avg * 1.15) ? overColor : normalColor,
          labelAccessorFn: (MonthlyExpensePoint e, _) =>
              _compactAmount(e.amount),
          outsideLabelStyleAccessorFn: (_, _) =>
              charts.TextStyleSpec(color: labelColor, fontSize: 10),
        ),
      ],
      animate: true,
      barRendererDecorator: charts.BarLabelDecorator<String>(),
      primaryMeasureAxis: const charts.NumericAxisSpec(
        renderSpec: charts.NoneRenderSpec<num>(),
      ),
      domainAxis: charts.AxisSpec<String>(
        renderSpec: charts.SmallTickRendererSpec<String>(
          labelStyle: charts.TextStyleSpec(color: labelColor),
          labelRotation: -45,
        ),
      ),
      defaultInteractions: false,
    );
  }
}

class MonthlyExpensePoint {
  MonthlyExpensePoint(this.label, this.amount);

  final String label;
  final double amount;
}

/// 把金额缩成能塞进窄柱单行的短标签。
///
/// 12 个月的图每根柱子很窄，[charts.BarLabelDecorator] 会把超宽标签
/// 强制折行（如 `¥3,919` 折成 `¥3,9`/`19`）。这里用「万/千」缩写，
/// 最宽也就 4 个字符，保证单行不折。
String _compactAmount(double amount) {
  if (amount >= 10000) {
    final double v = amount / 10000;
    return v >= 100
        ? '${v.round()}万'
        : '${v.toStringAsFixed(v >= 10 ? 0 : 1)}万';
  }
  if (amount >= 1000) {
    final double v = amount / 1000;
    return '${v.toStringAsFixed(v >= 100 ? 0 : 1)}千';
  }
  return amount.round().toString();
}
