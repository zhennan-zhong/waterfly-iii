import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:waterflyiii/auth.dart';
import 'package:waterflyiii/extensions.dart';
import 'package:waterflyiii/generated/l10n/app_localizations.dart';
import 'package:waterflyiii/generated/swagger_fireflyiii_api/firefly_iii.swagger.dart';
import 'package:waterflyiii/theme.dart';
import 'package:waterflyiii/timezonehandler.dart';

class BudgetList extends StatelessWidget {
  const BudgetList({
    super.key,
    required this.budgetInfos,
    required this.snapshot,
    this.onDelete,
  });

  final Map<String, BudgetProperties> budgetInfos;
  final AsyncSnapshot<List<BudgetLimitRead>> snapshot;

  /// 长按删除。预算卡里每条预算没有自己的按钮位，长按是最省空间的入口，
  /// 也和交易列表的长按菜单同一个手势。
  final void Function(BudgetLimitRead limit, String name)? onDelete;

  @override
  Widget build(BuildContext context) {
    final TimeZoneHandler tzHandler = context.read<FireflyService>().tzHandler;

    return SizedBox(
      child: Padding(
        padding: const .fromLTRB(12, 0, 12, 12),
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final List<Widget> widgets = <Widget>[];
            final int tsNow = tzHandler.sNow().millisecondsSinceEpoch;

            double totalBudgeted = 0;
            double totalSpent = 0;

            for (BudgetLimitRead budget in snapshot.data!) {
              final List<Widget> stackWidgets = <Widget>[];
              late double spent;
              if (budget.attributes.spent?.isNotEmpty ?? false) {
                spent =
                    (double.tryParse(
                              budget.attributes.spent!.first.sum ?? "",
                            ) ??
                            0)
                        .abs();
              } else {
                spent = 0;
              }
              final double available =
                  double.tryParse(budget.attributes.amount ?? "") ?? 0;

              final int tsStart = tzHandler
                  .sTime(budget.attributes.start!)
                  .millisecondsSinceEpoch;
              final int tsEnd = tzHandler
                  .sTime(budget.attributes.end!)
                  .millisecondsSinceEpoch;
              final bool alreadyPassed = tsNow > tsEnd;
              late double passedDays;
              if (tsEnd == tsStart) {
                passedDays = 2; // Hides the bar
              } else {
                passedDays = (tsNow - tsStart) / (tsEnd - tsStart);
                if (passedDays > 1) {
                  passedDays = 2; // Hides the bar
                }
              }

              final BudgetProperties? budgetInfo =
                  budgetInfos[budget.attributes.budgetId];
              if (budgetInfo == null || available == 0) {
                continue;
              }

              totalBudgeted += available;
              totalSpent += spent;

              final CurrencyRead currency = CurrencyRead(
                id: budget.attributes.currencyId ?? "0",
                type: "currencies",
                attributes: CurrencyProperties(
                  code: budget.attributes.currencyCode ?? "",
                  name: budget.attributes.currencyName ?? "",
                  symbol: budget.attributes.currencySymbol ?? "",
                  decimalPlaces: budget.attributes.currencyDecimalPlaces,
                ),
              );
              Color lineColor = Theme.of(
                context,
              ).extension<TransactionColors>()!.positiveColor!;
              final double value = (spent / available).clamp(0.0, 1.0);
              if (spent > available) {
                // 超支：整条填满红色。原实现用 `value % 1` 只画出溢出的那几个
                // 百分点（102% 就是 2%），剩下的轨道又被涂成绿色 positive，
                // 结果超支的行看起来反而像「一切正常」。
                lineColor = Theme.of(
                  context,
                ).extension<TransactionColors>()!.negativeColor!;
              }

              if (widgets.isNotEmpty) {
                widgets.add(const SizedBox(height: 8));
              }
              widgets.add(
                Row(
                  children: <Widget>[
                    // 环形进度：一眼看出这条预算花到几成。超支时整环变红。
                    SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        value: value,
                        strokeWidth: 2.5,
                        backgroundColor: Theme.of(
                          context,
                        ).colorScheme.surfaceContainerHighest,
                        color: lineColor,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: RichText(
                        text: TextSpan(
                          children: <InlineSpan>[
                            TextSpan(
                              text: budgetInfo.name,
                              style: Theme.of(context).textTheme.titleSmall!
                                  .copyWith(
                                    color: alreadyPassed
                                        ? Theme.of(context)
                                              .extension<TransactionColors>()!
                                              .neutralColor
                                        : null,
                                  ),
                            ),
                            TextSpan(
                              text:
                                  budget.attributes.period?.isNotEmpty ?? false
                                  ? S
                                        .of(context)
                                        .homeMainBudgetInterval(
                                          tzHandler
                                              .sTime(budget.attributes.start!)
                                              .toLocal(),
                                          tzHandler
                                              .sTime(budget.attributes.end!)
                                              .toLocal(),
                                          budget.attributes.period!,
                                        )
                                  : S
                                        .of(context)
                                        .homeMainBudgetIntervalSingle(
                                          tzHandler
                                              .sTime(budget.attributes.start!)
                                              .toLocal(),
                                          tzHandler
                                              .sTime(budget.attributes.end!)
                                              .toLocal(),
                                        ),
                              style: Theme.of(context).textTheme.bodyMedium!
                                  .copyWith(
                                    color: alreadyPassed
                                        ? Theme.of(context)
                                              .extension<TransactionColors>()!
                                              .neutralColor
                                        : null,
                                  ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (spent > available)
                      Padding(
                        padding: const .only(left: 8),
                        child: Container(
                          padding: const .symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: lineColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            S.of(context).budgetOverspentWarning,
                            style: TextStyle(
                              fontSize: 12,
                              height: 16 / 12,
                              fontWeight: .w600,
                              color: lineColor,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              );
              stackWidgets.add(
                Row(
                  mainAxisAlignment: .spaceBetween,
                  children: <Widget>[
                    Text(
                      S.of(context).numPercent(spent / available),
                      style: Theme.of(
                        context,
                      ).textTheme.labelLarge!.copyWith(color: lineColor),
                    ),
                    Text(
                      S
                          .of(context)
                          .homeMainBudgetSum(
                            currency.fmt(
                              (available - spent).abs(),
                              decimalDigits: 0,
                            ),
                            (spent > available) ? "over" : "leftfrom",
                            currency.fmt(available, decimalDigits: 0),
                          ),
                      style: Theme.of(
                        context,
                      ).textTheme.labelLarge!.copyWith(color: lineColor),
                    ),
                  ],
                ),
              );
              stackWidgets.add(
                Positioned.fill(
                  // 文字行 20dp 之后留 2dp 呼吸位：原来条子紧贴字底，
                  // 满格时看着像给金额划了条下划线。
                  top: 22,
                  bottom: 2,
                  child: LinearProgressIndicator(
                    color: lineColor,
                    value: value,
                  ),
                ),
              );
              widgets.add(
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onLongPress: onDelete == null
                      ? null
                      : () => onDelete!(budget, budgetInfo.name),
                  child: LayoutBuilder(
                    builder:
                        (BuildContext context, BoxConstraints constraints) =>
                            Stack(
                              children: <Widget>[
                                // 文字行 20 + 间隙 2 + 进度条 4 + 底部 2
                                const SizedBox(height: 28),
                                ...stackWidgets,
                                Positioned(
                                  left: constraints.biggest.width * passedDays,
                                  // 只压住进度条，不再伸进文字区，
                                  // 否则这根「今天」刻度会划到金额上。
                                  top: 21,
                                  bottom: 1,
                                  width: 3,
                                  child: Container(
                                    color: (spent / available > passedDays)
                                        ? Theme.of(context)
                                              .extension<TransactionColors>()!
                                              .negativeColor
                                        : Theme.of(context)
                                              .extension<TransactionColors>()!
                                              .transferColor,
                                  ),
                                ),
                              ],
                            ),
                  ),
                ),
              );
            }

            // Summary line above the budgets with the total budgeted, spent
            // and left amounts (summed in the default currency, like the
            // categories overview).
            if (totalBudgeted > 0) {
              final CurrencyRead defaultCurrency = context
                  .read<FireflyService>()
                  .defaultCurrency;
              final double totalLeft = totalBudgeted - totalSpent;
              widgets.insert(0, const Divider());
              widgets.insert(
                0,
                Table(
                  //border: TableBorder.all(), // :DEBUG:
                  columnWidths: const <int, TableColumnWidth>{
                    0: FlexColumnWidth(),
                    1: FlexColumnWidth(),
                    2: FlexColumnWidth(),
                  },
                  children: <TableRow>[
                    TableRow(
                      children: <Widget>[
                        Text(
                          S.of(context).generalBudget,
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                        Text(
                          S.of(context).generalSpent,
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                        Text(
                          S.of(context).generalLeft,
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                      ],
                    ),
                    TableRow(
                      children: <Widget>[
                        Text(
                          defaultCurrency.fmt(totalBudgeted),
                          style: const TextStyle(
                            fontFeatures: <FontFeature>[.tabularFigures()],
                          ),
                        ),
                        Text(
                          defaultCurrency.fmt(totalSpent),
                          style: const TextStyle(
                            fontFeatures: <FontFeature>[.tabularFigures()],
                          ),
                        ),
                        Text(
                          defaultCurrency.fmt(totalLeft),
                          style: TextStyle(
                            color: context.balanceColor(totalLeft),
                            fontWeight: .bold,
                            fontFeatures: const <FontFeature>[
                              .tabularFigures(),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }

            return Column(crossAxisAlignment: .start, children: widgets);
          },
        ),
      ),
    );
  }
}
