import 'package:chopper/chopper.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:waterflyiii/auth.dart';
import 'package:waterflyiii/design/tokens.dart';
import 'package:waterflyiii/generated/l10n/app_localizations.dart';
import 'package:waterflyiii/generated/swagger_fireflyiii_api/firefly_iii.swagger.dart';
import 'package:waterflyiii/pages/create/form_scaffold.dart';

final Logger log = Logger("Pages.Budgets.AddEdit");

/// 新建预算。
///
/// Firefly 里「预算」本身只有名字，金额是挂在它下面的「限额」（budget limit），
/// 所以这里一次做两步：先建预算，再给当前周期补一条限额 —— 否则回到仪表盘
/// 是看不到这个预算的（限额为空时那张卡会整块隐藏）。
class BudgetAddEditPage extends StatefulWidget {
  const BudgetAddEditPage({super.key});

  @override
  State<BudgetAddEditPage> createState() => _BudgetAddEditPageState();
}

class _BudgetAddEditPageState extends State<BudgetAddEditPage> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _amount = TextEditingController();
  final TextEditingController _notes = TextEditingController();

  static const List<String> _periods = <String>[
    "monthly",
    "quarterly",
    "half-year",
    "yearly",
  ];

  String _period = "monthly";
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    _notes.dispose();
    super.dispose();
  }

  /// 当前周期的起止日。DateTime 的月份溢出会自己进位，
  /// 所以 (y, m + 1, 0) 就是「这个月最后一天」。
  (DateTime, DateTime) _range(String period) {
    final DateTime now = DateTime.now();
    switch (period) {
      case "quarterly":
        final int q = ((now.month - 1) ~/ 3) * 3 + 1;
        return (DateTime(now.year, q, 1), DateTime(now.year, q + 3, 0));
      case "half-year":
        final int h = now.month <= 6 ? 1 : 7;
        return (DateTime(now.year, h, 1), DateTime(now.year, h + 6, 0));
      case "yearly":
        return (DateTime(now.year, 1, 1), DateTime(now.year, 12, 31));
      case "monthly":
      default:
        return (
          DateTime(now.year, now.month, 1),
          DateTime(now.year, now.month + 1, 0),
        );
    }
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _save() async {
    final String name = _name.text.trim();
    final double? amount = double.tryParse(
      _amount.text.trim().replaceAll(",", "."),
    );

    if (name.isEmpty) {
      _snack(S.of(context).formErrorRequired);
      return;
    }
    if (amount == null || amount <= 0) {
      _snack(S.of(context).formErrorAmountInvalid);
      return;
    }

    setState(() => _saving = true);

    final FireflyIii api = context.read<FireflyService>().api;
    try {
      final Response<BudgetSingle> created = await api.v1BudgetsPost(
        body: BudgetStore(
          name: name,
          notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
        ),
      );
      if (!created.isSuccessful || created.body == null) {
        if (mounted) {
          setState(() => _saving = false);
          _snack(apiErrorText(created));
        }
        return;
      }

      final String id = created.body!.data.id;
      final (DateTime, DateTime) range = _range(_period);
      final Response<BudgetLimitSingle> limit = await api.v1BudgetsIdLimitsPost(
        id: id,
        body: BudgetLimitStore(
          budgetId: id,
          start: range.$1,
          end: range.$2,
          amount: amount.toStringAsFixed(2),
          period: _period,
        ),
      );
      if (!limit.isSuccessful) {
        // 预算本体已经建出来了，但限额没建上。仪表盘那张卡是按「限额」
        // 渲染的，没有限额就整条不显示 —— 留着就是一个看不见的僵尸预算，
        // 而用户重试一次又会多一个同名预算。所以这里回滚掉，只留一句错。
        try {
          await api.v1BudgetsIdDelete(id: id);
        } catch (e, stackTrace) {
          log.warning("Rollback of budget $id failed", e, stackTrace);
        }
        if (mounted) {
          setState(() => _saving = false);
          _snack(apiErrorText(limit));
        }
        return;
      }

      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } catch (e, stackTrace) {
      log.severe("Error while creating budget", e, stackTrace);
      if (mounted) {
        setState(() => _saving = false);
        _snack(exceptionText(e));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return CreateFormScaffold(
      title: S.of(context).budgetTitleAdd,
      saving: _saving,
      onSave: _save,
      children: <Widget>[
        FormSection(
          children: <Widget>[
            TextFormField(
              controller: _name,
              textCapitalization: TextCapitalization.sentences,
              decoration: context
                  .fieldDecoration(label: S.of(context).formLabelName)
                  .copyWith(
                    prefixIcon: Icon(
                      Icons.title,
                      size: 20,
                      color: context.cInkTertiary,
                    ),
                  ),
            ),
            TextFormField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: context
                  .fieldDecoration(
                    label: S.of(context).generalBalance,
                    hint: "0.00",
                  )
                  .copyWith(
                    prefixIcon: Icon(
                      Icons.payments_outlined,
                      size: 20,
                      color: context.cInkTertiary,
                    ),
                  ),
            ),
            DropdownButtonFormField<String>(
              initialValue: _period,
              isExpanded: true,
              decoration: context
                  .fieldDecoration(label: S.of(context).formLabelPeriod)
                  .copyWith(
                    prefixIcon: Icon(
                      Icons.repeat,
                      size: 20,
                      color: context.cInkTertiary,
                    ),
                  ),
              items: _periods
                  .map(
                    (String p) => DropdownMenuItem<String>(
                      value: p,
                      child: Text(S.of(context).billsFrequency(_freqKey(p))),
                    ),
                  )
                  .toList(),
              onChanged: (String? value) {
                if (value != null) {
                  setState(() => _period = value);
                }
              },
            ),
          ],
        ),
        FormSection(
          children: <Widget>[
            TextFormField(
              controller: _notes,
              minLines: 1,
              maxLines: 4,
              decoration: context
                  .fieldDecoration(
                    label: S.of(context).transactionFormLabelNotes,
                  )
                  .copyWith(
                    prefixIcon: Icon(
                      Icons.description,
                      size: 20,
                      color: context.cInkTertiary,
                    ),
                  ),
            ),
          ],
        ),
      ],
    );
  }
}

/// 把周期值映射到 l10n 里 billsFrequency 认的键（half-year → halfyear）。
String _freqKey(String period) => switch (period) {
  "half-year" => "halfyear",
  _ => period,
};
