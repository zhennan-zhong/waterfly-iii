import 'dart:convert';

import 'package:chopper/chopper.dart';
import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:waterflyiii/auth.dart';
import 'package:waterflyiii/design/tokens.dart';
import 'package:waterflyiii/generated/l10n/app_localizations.dart';
import 'package:waterflyiii/generated/swagger_fireflyiii_api/firefly_iii.swagger.dart';
import 'package:waterflyiii/pages/create/form_scaffold.dart';

final Logger log = Logger("Pages.Piggybank.AddEdit");

/// 新建存钱罐。
///
/// 必须挂在一个资产账户上 —— Firefly 的存钱罐本质是「从这个账户划走一笔钱」，
/// 所以账户下拉是必填项，没有资产账户时不允许保存。
class PiggyBankAddEditPage extends StatefulWidget {
  const PiggyBankAddEditPage({super.key});

  @override
  State<PiggyBankAddEditPage> createState() => _PiggyBankAddEditPageState();
}

class _PiggyBankAddEditPageState extends State<PiggyBankAddEditPage> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _target = TextEditingController();
  final TextEditingController _notes = TextEditingController();

  List<AccountRead> _accounts = <AccountRead>[];
  String? _accountId;
  DateTime _startDate = DateTime.now();
  DateTime? _targetDate;
  bool _saving = false;
  bool _loadingAccounts = true;

  @override
  void initState() {
    super.initState();
    _loadAccounts();
  }

  @override
  void dispose() {
    _name.dispose();
    _target.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _loadAccounts() async {
    try {
      final Response<AccountArray> resp = await context
          .read<FireflyService>()
          .api
          .v1AccountsGet(type: AccountTypeFilter.asset);
      if (!mounted) {
        return;
      }
      setState(() {
        _accounts = resp.body?.data ?? <AccountRead>[];
        _accountId = _accounts.isEmpty ? null : _accounts.first.id;
        _loadingAccounts = false;
      });
    } catch (e, stackTrace) {
      log.severe("Error while loading asset accounts", e, stackTrace);
      if (mounted) {
        setState(() => _loadingAccounts = false);
      }
    }
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  /// Firefly 只认 `yyyy-MM-dd`，本地化/时区在这种纯日期字段上没意义。
  String _ymd(DateTime d) =>
      "${d.year.toString().padLeft(4, "0")}-"
      "${d.month.toString().padLeft(2, "0")}-"
      "${d.day.toString().padLeft(2, "0")}";

  Future<void> _save() async {
    final String name = _name.text.trim();
    final double? target = double.tryParse(
      _target.text.trim().replaceAll(",", "."),
    );

    if (name.isEmpty) {
      _snack(S.of(context).formErrorRequired);
      return;
    }
    if (target == null || target <= 0) {
      _snack(S.of(context).formErrorAmountInvalid);
      return;
    }
    if (_accountId == null) {
      _snack(S.of(context).piggyFormErrorNoAccount);
      return;
    }

    setState(() => _saving = true);

    final FireflyService svc = context.read<FireflyService>();
    try {
      // 这个接口不能走 swagger 生成的那条路。服务端 422 的原文要求：
      //   accounts.0.account_id —— 生成模型只发 id，服务端按 account_id 校验，于是报「不存在」
      //   transaction_currency_id / transaction_currency_code —— 生成模型压根没有货币字段
      // 所以自己组 body 发出去：新旧两种字段名都给，谁认得用谁；货币两个都填。
      final AuthUser user = svc.user!;
      final CurrencyRead currency = svc.defaultCurrency;
      final Object idValue = int.tryParse(_accountId!) ?? _accountId!;
      final Uri uri = user.host.replace(
        pathSegments: <String>[...user.host.pathSegments, "v1", "piggy-banks"],
      );
      final Map<String, dynamic> body = <String, dynamic>{
        "name": name,
        "target_amount": target.toStringAsFixed(2),
        "current_amount": "0",
        "start_date": _ymd(_startDate),
        if (_targetDate != null) "target_date": _ymd(_targetDate!),
        "active": true,
        if (_notes.text.trim().isNotEmpty) "notes": _notes.text.trim(),
        // 顶层 account_id 是 5.x 的写法，6.x 用 accounts 数组；
        // 一起给，老版本不会被多余字段卡住，新版本直接忽略。
        "account_id": idValue,
        "transaction_currency_id": int.tryParse(currency.id) ?? currency.id,
        "transaction_currency_code": currency.attributes.code,
        "accounts": <Map<String, dynamic>>[
          <String, dynamic>{
            "id": idValue,
            "account_id": idValue,
            "current_amount": "0",
          },
        ],
      };

      final http.Client client = httpClient;
      late http.Response resp;
      try {
        resp = await client.post(
          uri,
          headers: <String, String>{
            ...user.headers(),
            "Content-Type": "application/json",
          },
          body: jsonEncode(body),
        );
      } finally {
        client.close();
      }
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        log.severe(
          "Create piggy bank failed: ${httpErrorText(resp.statusCode, resp.body)}",
        );
        if (mounted) {
          setState(() => _saving = false);
          _snack(httpErrorText(resp.statusCode, resp.body));
        }
        return;
      }
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } catch (e, stackTrace) {
      log.severe("Error while creating piggy bank", e, stackTrace);
      if (mounted) {
        setState(() => _saving = false);
        _snack(exceptionText(e));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return CreateFormScaffold(
      title: S.of(context).piggyTitleAdd,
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
              controller: _target,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: context
                  .fieldDecoration(
                    label: S.of(context).formLabelTargetAmount,
                    hint: "0.00",
                  )
                  .copyWith(
                    prefixIcon: Icon(
                      Icons.savings_outlined,
                      size: 20,
                      color: context.cInkTertiary,
                    ),
                  ),
            ),
            DropdownButtonFormField<String>(
              // 账户是异步拉的：加载完成时换一次 key，让表单字段用新的
              // initialValue 重建一次（FormField 不会自己跟随 initialValue 变化）。
              key: ValueKey<bool>(_loadingAccounts),
              initialValue: _accountId,
              isExpanded: true,
              decoration: context
                  .fieldDecoration(
                    label: S.of(context).generalAccount,
                    hint: _loadingAccounts ? "…" : null,
                  )
                  .copyWith(
                    prefixIcon: Icon(
                      Icons.account_balance_outlined,
                      size: 20,
                      color: context.cInkTertiary,
                    ),
                  ),
              items: _accounts
                  .map(
                    (AccountRead a) => DropdownMenuItem<String>(
                      value: a.id,
                      child: Text(
                        a.attributes.name,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: _accounts.isEmpty
                  ? null
                  : (String? value) => setState(() => _accountId = value),
            ),
          ],
        ),
        FormSection(
          children: <Widget>[
            FormDateField(
              label: S.of(context).formLabelStartDate,
              value: _startDate,
              onChanged: (DateTime? d) {
                if (d != null) {
                  setState(() => _startDate = d);
                }
              },
            ),
            FormDateField(
              label: S.of(context).formLabelTargetDate,
              value: _targetDate,
              allowClear: true,
              placeholder: S.of(context).formLabelTargetDateNone,
              icon: Icons.flag_outlined,
              onChanged: (DateTime? d) => setState(() => _targetDate = d),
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
