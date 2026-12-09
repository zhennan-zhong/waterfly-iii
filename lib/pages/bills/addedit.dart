import 'package:chopper/chopper.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:waterflyiii/auth.dart';
import 'package:waterflyiii/design/tokens.dart';
import 'package:waterflyiii/generated/l10n/app_localizations.dart';
import 'package:waterflyiii/generated/swagger_fireflyiii_api/firefly_iii.swagger.dart';
import 'package:waterflyiii/pages/create/form_scaffold.dart';

final Logger log = Logger("Pages.Bills.AddEdit");

/// 新建账单（订阅）。
///
/// Firefly 的账单匹配的是一段金额区间（amount_min / amount_max），
/// 手机端填一个数就同时写进两端 —— 绝大多数订阅就是固定金额，
/// 让人填两个数只会困惑。真正需要区间时再去网页端改。
class BillAddEditPage extends StatefulWidget {
  const BillAddEditPage({super.key});

  @override
  State<BillAddEditPage> createState() => _BillAddEditPageState();
}

class _BillAddEditPageState extends State<BillAddEditPage> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _amount = TextEditingController();
  final TextEditingController _notes = TextEditingController();

  static const List<BillRepeatFrequency> _frequencies = <BillRepeatFrequency>[
    BillRepeatFrequency.weekly,
    BillRepeatFrequency.monthly,
    BillRepeatFrequency.quarterly,
    BillRepeatFrequency.halfYear,
    BillRepeatFrequency.yearly,
  ];

  BillRepeatFrequency _freq = BillRepeatFrequency.monthly;
  DateTime _date = DateTime.now();
  DateTime? _endDate;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    _notes.dispose();
    super.dispose();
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
      final Response<BillSingle> resp = await api.v1BillsPost(
        body: BillStore(
          name: name,
          amountMin: amount.toStringAsFixed(2),
          amountMax: amount.toStringAsFixed(2),
          date: _date,
          endDate: _endDate,
          repeatFreq: _freq,
          active: true,
          notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
        ),
      );
      if (!resp.isSuccessful || resp.body == null) {
        log.severe("Create bill failed: ${apiErrorText(resp)}");
        if (mounted) {
          setState(() => _saving = false);
          _snack(apiErrorText(resp));
        }
        return;
      }
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } catch (e, stackTrace) {
      log.severe("Error while creating bill", e, stackTrace);
      if (mounted) {
        setState(() => _saving = false);
        _snack(exceptionText(e));
      }
    }
  }

  /// 枚举的 value 是 "half-year"，l10n 的 select 键是 "halfyear"。
  String _freqKey(BillRepeatFrequency f) => switch (f) {
    BillRepeatFrequency.halfYear => "halfyear",
    _ => f.value ?? "monthly",
  };

  @override
  Widget build(BuildContext context) {
    return CreateFormScaffold(
      title: S.of(context).billTitleAdd,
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
                      Icons.receipt_long_outlined,
                      size: 20,
                      color: context.cInkTertiary,
                    ),
                  ),
            ),
            DropdownButtonFormField<BillRepeatFrequency>(
              initialValue: _freq,
              isExpanded: true,
              decoration: context
                  .fieldDecoration(label: S.of(context).formLabelRepeat)
                  .copyWith(
                    prefixIcon: Icon(
                      Icons.repeat,
                      size: 20,
                      color: context.cInkTertiary,
                    ),
                  ),
              items: _frequencies
                  .map(
                    (BillRepeatFrequency f) =>
                        DropdownMenuItem<BillRepeatFrequency>(
                          value: f,
                          child: Text(
                            S.of(context).billsFrequency(_freqKey(f)),
                          ),
                        ),
                  )
                  .toList(),
              onChanged: (BillRepeatFrequency? value) {
                if (value != null) {
                  setState(() => _freq = value);
                }
              },
            ),
          ],
        ),
        FormSection(
          children: <Widget>[
            FormDateField(
              label: S.of(context).formLabelFirstDate,
              value: _date,
              onChanged: (DateTime? d) {
                if (d != null) {
                  setState(() => _date = d);
                }
              },
            ),
            FormDateField(
              label: S.of(context).formLabelEndDate,
              value: _endDate,
              allowClear: true,
              placeholder: S.of(context).formLabelEndDateNone,
              icon: Icons.event_busy,
              onChanged: (DateTime? d) => setState(() => _endDate = d),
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
