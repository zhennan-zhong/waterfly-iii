import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:syncfusion_flutter_charts/charts.dart';
import 'package:waterflyiii/animations.dart';
import 'package:waterflyiii/generated/l10n/app_localizations.dart';
import 'package:waterflyiii/generated/swagger_fireflyiii_api/firefly_iii.swagger.dart';
import 'package:waterflyiii/pages/home/transactions.dart';
import 'package:waterflyiii/pages/home/transactions/filter.dart';
import 'package:waterflyiii/settings.dart';
import 'package:waterflyiii/widgets/charts.dart';

class CategoryChart extends StatelessWidget {
  const CategoryChart({super.key, required this.data, this.isTag = false});

  final List<InsightGroupEntry> data;
  final bool isTag;

  @override
  Widget build(BuildContext context) {
    List<LabelAmountChart> chartData = <LabelAmountChart>[];

    final int maxLabelLength =
        max(S.of(context).catNone.length, S.of(context).tagNone.length) + 2;

    for (InsightGroupEntry e in data) {
      if ((e.name?.isEmpty ?? true) || e.differenceFloat == 0) {
        continue;
      }
      String name = e.name!;
      if (name.length > maxLabelLength) {
        name = "${name.substring(0, maxLabelLength)}…";
      }
      chartData.add(LabelAmountChart(name, e.differenceFloat ?? 0));
    }

    chartData.sort(
      (LabelAmountChart a, LabelAmountChart b) => a.amount.compareTo(b.amount),
    );

    if (chartData.length > 5) {
      final LabelAmountChart otherData = chartData
          .skip(5)
          .reduce(
            (LabelAmountChart v, LabelAmountChart e) =>
                LabelAmountChart(S.of(context).catOther, v.amount + e.amount),
          );
      chartData = chartData.take(5).toList();

      if (otherData.amount != 0) {
        chartData.add(otherData);
      }
    }

    return Padding(
      padding: const .only(left: 12),
      child: SfCircularChart(
        legend: Legend(
          isVisible: true,
          position: .right,
          itemPadding: 4,
          textStyle: Theme.of(context).textTheme.labelLarge!.copyWith(
            fontWeight: .normal,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            overflow: TextOverflow.ellipsis,
          ),
          alignment: .center,
          isResponsive: false,
        ),
        series: <CircularSeries<LabelAmountChart, String>>[
          PieSeries<LabelAmountChart, String>(
            dataSource: chartData,
            xValueMapper: (LabelAmountChart data, _) => data.label,
            yValueMapper: (LabelAmountChart data, _) => data.amount.abs(),
            // 原来画的是绝对金额：细扇区的标签被 Syncfusion 挤到外面，
            // 引线互相压住（159/15 那一团），粗扇区的灰字又贴在饱和色上看不清。
            // 改成占比 + 白色字，标签只留在扇区里，图例负责说「是谁」。
            dataLabelMapper: (LabelAmountChart data, _) {
              final double total = chartData.fold(
                0.0,
                (double sum, LabelAmountChart e) => sum + e.amount.abs(),
              );
              if (total <= 0) {
                return "";
              }
              final double pct = data.amount.abs() / total * 100;
              if (pct < 0.5) {
                return "";
              }
              return pct < 1 ? "<1%" : "${pct.round()}%";
            },
            dataLabelSettings: DataLabelSettings(
              isVisible: !SettingsProvider.isPrivacyMode,
              labelPosition: ChartDataLabelPosition.inside,
              textStyle: Theme.of(context).textTheme.labelSmall!.copyWith(
                fontWeight: .w600,
                color: Colors.white,
              ),
            ),
            onPointTap: (ChartPointDetails pid) {
              if (pid.pointIndex == null ||
                  pid.dataPoints == null ||
                  pid.dataPoints![pid.pointIndex!] == null) {
                return;
              }
              final ChartPoint<String> chart = pid.dataPoints![pid.pointIndex!];
              final InsightGroupEntry category = data.firstWhere(
                (InsightGroupEntry e) => e.name == chart.x,
                orElse: () => const InsightGroupEntry(),
              );
              // Filters out the "other" category, if the user has none made himself
              if (category.name == null || category.id == null) {
                return;
              }
              Navigator.push(
                context,
                MaterialPageRoute<bool>(
                  builder: (BuildContext context) => Scaffold(
                    appBar: AppBar(title: Text(category.name!)),
                    body: HomeTransactions(
                      filters: TransactionFilters(
                        tag: !isTag
                            ? null
                            : TagRead(
                                id: category.id!,
                                type: "filter-tag",
                                attributes: TagModel(tag: category.name!),
                                links: const ObjectLink(),
                              ),
                        category: isTag
                            ? null
                            : CategoryRead(
                                id: category.id!,
                                type: "filter-category",
                                attributes: CategoryProperties(
                                  name: category.name!,
                                ),
                              ),
                      ),
                    ),
                  ),
                ),
              );
            },
            animationDuration:
                animDurationEmphasized.inMilliseconds.toDouble() * 2,
          ),
        ],
        palette: possibleChartColorsDart,
        margin: .zero,
      ),
    );
  }
}
