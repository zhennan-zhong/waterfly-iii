import 'dart:async';

import 'package:async/async.dart';
import 'package:chopper/chopper.dart' show Response;
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:waterflyiii/auth.dart';
import 'package:waterflyiii/design/tokens.dart';
import 'package:waterflyiii/extensions.dart';
import 'package:waterflyiii/generated/l10n/app_localizations.dart';
import 'package:waterflyiii/generated/swagger_fireflyiii_api/firefly_iii.swagger.dart';
import 'package:waterflyiii/pages/transaction.dart';
import 'package:waterflyiii/pages/transaction/dialogs/bill.dart';
import 'package:waterflyiii/pages/transaction/dialogs/currency.dart';
import 'package:waterflyiii/pages/transaction/dialogs/piggy.dart';
import 'package:waterflyiii/pages/transaction/state.dart';
import 'package:waterflyiii/pages/transaction/tags.dart';
import 'package:waterflyiii/pages/transaction/title.dart';
import 'package:waterflyiii/widgets/autocompletetext.dart';
import 'package:waterflyiii/widgets/input_number.dart';

final Logger log = Logger("Pages.Transaction.SplitCard");

/// 交易的「明细组」。
///
/// 布局规则（与添加交易设计稿一致）：
/// 1. 所有字段都是**行**，不是输入框：左图标 20、中内容、右操作图标，
///    行高 52，行间 1dp 发丝线（缩进到文字左边缘）。
///    卡片里再套一层灰填充框会形成「框套框」，整页都是方框就没有重点了。
/// 2. 卡片级操作（对账 / 账单 / 外币 / 存钱罐）收进卡片底部一条工具行。
///    原实现把它们竖排在卡片右侧 48dp 的窄列里，因为行高恰好接近，
///    看起来像每行各自的按钮，语义完全错位（预算行旁边是日历、备注行旁边是猪）。
/// 3. 工具行 48dp，但换掉原来 4 个 56dp 输入框 + 3 个 16dp 间隙（272dp），
///    净省约 44dp。
class TransactionSplitCard extends StatelessWidget {
  const TransactionSplitCard({
    super.key,
    required this.split,
    required this.tx,
    required this.index,
    required this.saving,
    required this.readOnly,
    required this.onDelete,
  });

  final TransactionSplitState split;
  final TransactionState tx;
  final int index;
  final bool saving;
  final bool readOnly;
  final TickerFuture Function() onDelete;

  @override
  Widget build(BuildContext context) {
    final List<Widget> rows = <Widget>[];

    // ── 拆分模式：本卡片的标题（删除拆分收在行尾）────────────────
    if (tx.split) {
      rows.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
          child: Row(
            children: <Widget>[
              Expanded(child: _buildTitle(context)),
              IconButton(
                icon: const Icon(Icons.delete_outline),
                onPressed: (saving || readOnly)
                    ? null
                    : () {
                        log.fine(() => "marking $index for deletion");
                        onDelete();
                      },
                tooltip: S.of(context).transactionSplitDelete,
              ),
            ],
          ),
        ),
      );
    }

    // ── 拆分模式：源 / 目标账户 ────────────────────────────────
    if (tx.showSplitSourceAccounts) {
      rows.add(
        _detailRow(
          context,
          icon: Icons.logout,
          child: _buildSourceAccount(context),
        ),
      );
    }
    if (tx.showSplitDestinationAccounts) {
      rows.add(
        _detailRow(
          context,
          icon: Icons.login,
          child: _buildDestinationAccount(context),
        ),
      );
    }

    // ── 类别（恒定）───────────────────────────────────────────
    rows.add(
      _detailRow(
        context,
        icon: Icons.assignment_outlined,
        child: TransactionCategory(
          textController: split.categoryTC,
          focusNode: split.categoryFN,
        ),
      ),
    );

    // ── 预算（仅支出）─────────────────────────────────────────
    if (tx.type == .withdrawal) {
      rows.add(
        _detailRow(
          context,
          icon: Icons.payments_outlined,
          child: TransactionBudget(
            textController: split.budgetTC,
            focusNode: split.budgetFN,
          ),
        ),
      );
    }

    // ── 外币金额 / 本币金额（拆分或已选外币时）─────────────────
    if (tx.split || split.foreignCurrency != null) {
      rows.add(
        _detailRow(
          context,
          icon: (split.foreignCurrency != null)
              ? Icons.currency_exchange
              : Icons.monetization_on_outlined,
          child: NumberInput(
            controller: (split.foreignCurrency != null)
                ? split.foreignAmountTC
                : split.localAmountTC,
            hintText:
                split.foreignCurrency?.zero() ?? split.localCurrency.zero(),
            decimals:
                split.foreignCurrency?.attributes.decimalPlaces ??
                split.localCurrency.attributes.decimalPlaces ??
                2,
            prefixText:
                "${split.foreignCurrency?.attributes.code ?? split.localCurrency.attributes.code} ",
            onChanged: (String string) {
              if (split.foreignCurrency != null) {
                split.foreignAmount = double.tryParse(string) ?? 0;
              } else {
                split.localAmount = double.tryParse(string) ?? 0;
              }
            },
            disabled: saving || readOnly,
          ),
        ),
      );

      if (split.foreignCurrency != null) {
        rows.add(
          _detailRow(
            context,
            icon: Icons.account_balance_wallet_outlined,
            child: NumberInput(
              controller: split.localAmountTC,
              hintText: split.localCurrency.zero(),
              decimals: split.localCurrency.attributes.decimalPlaces ?? 2,
              prefixText: "${split.localCurrency.attributes.code} ",
              onChanged: (String string) {
                split.localAmount = double.tryParse(string) ?? 0;
              },
              disabled: saving || readOnly,
            ),
          ),
        );
      }
    }

    // ── 标签（恒定）───────────────────────────────────────────
    rows.add(
      _detailRow(
        context,
        icon: Icons.bookmarks_outlined,
        child: TransactionTags(
          interactable: !saving,
          textController: split.tagsTC,
          tagsController: split.tags,
        ),
      ),
    );

    // ── 备注（恒定）───────────────────────────────────────────
    rows.add(
      _detailRow(
        context,
        icon: Icons.notes,
        child: TransactionNote(textController: split.noteTC),
      ),
    );

    return Card(
      key: ValueKey<int>(index),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (int i = 0; i < rows.length; i += 1) ...<Widget>[
            if (i > 0) _hairline(context),
            rows[i],
          ],
          _hairline(context),
          _actionToolbar(context),
        ],
      ),
    );
  }

  // ── 行 ─────────────────────────────────────────────────────
  Widget _detailRow(
    BuildContext context, {
    required IconData icon,
    required Widget child,
    Widget? trailing,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: Tok.rowHeight),
        child: Row(
          children: <Widget>[
            Icon(icon, size: 20, color: context.cInkTertiary),
            const SizedBox(width: 12),
            Expanded(child: child),
            ?trailing,
          ],
        ),
      ),
    );
  }

  Widget _hairline(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 48),
    child: Container(height: 1, color: context.cHairline),
  );

  // ── 卡片底部工具行 ───────────────────────────────────────────
  Widget _actionToolbar(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
      child: Row(
        children: <Widget>[
          _toolButton(
            context,
            icon: Icons.done_all,
            label: S.of(context).generalReconcile,
            selected: tx.reconciled,
            onPressed: saving
                ? null
                : () {
                    tx.reconciled = !tx.reconciled;
                    tx.initiallyReconciled = false;
                    tx.notify();
                  },
          ),
          _toolButton(
            context,
            icon: Icons.calendar_today_outlined,
            selectedIcon: Icons.event_available,
            label: S.of(context).generalBill,
            selected: split.bill != null,
            onPressed: saving ? null : () => _pickBill(context),
          ),
          _toolButton(
            context,
            icon: Icons.currency_exchange,
            label: S.of(context).generalCurrency,
            selected: split.foreignCurrency != null,
            onPressed: saving
                ? null
                : !readOnly
                ? () => _pickCurrency(context)
                : null,
          ),
          // 存钱罐只在新建交易时出现（与 Firefly 网页端一致）
          if (tx.newTX)
            _toolButton(
              context,
              icon: Icons.savings_outlined,
              selectedIcon: Icons.savings,
              label: S.of(context).homeTabLabelPiggybanks,
              selected: split.piggy != null,
              onPressed: saving ? null : () => _pickPiggy(context),
            ),
          // 拆分模式下补一个「单独账户」入口
          if (tx.split)
            _toolButton(
              context,
              icon: Icons.add_business,
              label: S.of(context).generalAccount,
              selected: false,
              onPressed: saving || readOnly
                  ? null
                  : () {
                      if (!tx.showSplitSourceAccounts && tx.type == .deposit) {
                        split.sourceAccountTC.text = "";
                      } else {
                        split.destinationAccountTC.text = "";
                      }
                      tx.notify();
                    },
            ),
        ],
      ),
    );
  }

  Widget _toolButton(
    BuildContext context, {
    required IconData icon,
    IconData? selectedIcon,
    required String label,
    required bool selected,
    required VoidCallback? onPressed,
  }) {
    final Color fg = selected ? context.cPrimary : context.cInkSecondary;
    return Expanded(
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(10),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          decoration: BoxDecoration(
            color: selected ? context.cPrimaryContainer : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                selected ? (selectedIcon ?? icon) : icon,
                size: 20,
                color: fg,
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10,
                  height: 13 / 10,
                  fontWeight: FontWeight.w500,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── 资源选择 ───────────────────────────────────────────────
  Future<void> _pickBill(BuildContext context) async {
    BillRead? newBill = await showDialog<BillRead>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) => BillDialog(currentBill: split.bill),
    );
    // Back button returns "null"
    if (newBill == null) {
      return;
    }
    // Delete bill returns id "0"
    if (newBill.id.isEmpty || newBill.id == "0") {
      newBill = null;
    }
    if (newBill != split.bill) {
      split.bill = newBill;
      tx.notify();
    }
  }

  Future<void> _pickCurrency(BuildContext context) async {
    CurrencyRead? newCurrency = await showDialog<CurrencyRead>(
      context: context,
      builder: (BuildContext context) => CurrencyDialog(
        currentCurrency: split.foreignCurrency ?? split.localCurrency,
      ),
    );
    if (newCurrency == null) {
      return;
    }

    if (newCurrency.id == split.localCurrency.id) {
      newCurrency = null;
      split.foreignAmount = 0;
      split.foreignAmountTC.text = "";
    }

    log.fine(
      () => "adding foreign currency ${newCurrency?.id ?? "null"} for $index",
    );

    split.foreignCurrency = newCurrency;
    tx.notify();
  }

  Future<void> _pickPiggy(BuildContext context) async {
    PiggyBankRead? newPiggy = await showDialog<PiggyBankRead>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) => PiggyDialog(currentPiggy: split.piggy),
    );
    if (newPiggy == null) {
      return;
    }
    if (newPiggy.id.isEmpty || newPiggy.id == "0") {
      newPiggy = null;
    }
    if (newPiggy != split.piggy) {
      split.piggy = newPiggy;
      tx.notify();
    }
  }

  Widget _buildTitle(BuildContext context) => Row(
    children: <Widget>[
      TransactionTitle(
        textController: split.titleTC,
        focusNode: split.titleFN,
        savingInProgress: saving,
      ),
    ],
  );

  Widget _buildSourceAccount(BuildContext context) {
    CancelableOperation<Response<AutocompleteAccountArray>>? fetchOp;

    return AutoCompleteText<AutocompleteAccount>(
      flat: true,
      disabled: saving,
      labelText: S.of(context).generalSourceAccount,
      labelIcon: Icons.logout,
      textController: split.sourceAccountTC,
      focusNode: split.sourceAccountFN,
      displayStringForOption: (AutocompleteAccount option) => option.name,
      // onChanged not required - monitored via FocusNode
      onSelected: (AutocompleteAccount option) {
        split.sourceAccountTC.text = option.name;
        // Notify to remove text field again
        if (tx.hasCommonSourceAccount) {
          tx.notify();
        }
      },
      optionsBuilder: (TextEditingValue textEditingValue) async {
        try {
          unawaited(fetchOp?.cancel());

          final FireflyIii api = context.read<FireflyService>().api;
          fetchOp =
              CancelableOperation<
                Response<AutocompleteAccountArray>
              >.fromFuture(
                api.v1AutocompleteAccountsGet(
                  query: textEditingValue.text,
                  types: tx.destinationAccountType.allowedOpposingTypes(false),
                ),
              );
          final Response<AutocompleteAccountArray>? response = await fetchOp
              ?.valueOrCancellation();
          if (response == null) {
            // Cancelled
            return const Iterable<AutocompleteAccount>.empty();
          }
          apiThrowErrorIfEmpty(response, context.mounted ? context : null);

          return response.body!;
        } catch (e, stackTrace) {
          log.severe(
            "Error while fetching autocomplete from API",
            e,
            stackTrace,
          );
          return const Iterable<AutocompleteAccount>.empty();
        }
      },
    );
  }

  Widget _buildDestinationAccount(BuildContext context) {
    CancelableOperation<Response<AutocompleteAccountArray>>? fetchOp;

    return AutoCompleteText<AutocompleteAccount>(
      flat: true,
      disabled: saving,
      labelText: S.of(context).generalDestinationAccount,
      labelIcon: Icons.login,
      textController: split.destinationAccountTC,
      focusNode: split.destinationAccountFN,
      // onChanged not required - monitored via FocusNode
      onSelected: (AutocompleteAccount option) {
        split.destinationAccountTC.text = option.name;
        // Notify to remove text field again
        if (tx.hasCommonDestinationAccount) {
          tx.notify();
        }
      },
      displayStringForOption: (AutocompleteAccount option) => option.name,
      optionsBuilder: (TextEditingValue textEditingValue) async {
        try {
          final FireflyIii api = context.read<FireflyService>().api;
          fetchOp =
              CancelableOperation<
                Response<AutocompleteAccountArray>
              >.fromFuture(
                api.v1AutocompleteAccountsGet(
                  query: textEditingValue.text,
                  types: tx.sourceAccountType.allowedOpposingTypes(true),
                ),
              );
          final Response<AutocompleteAccountArray>? response = await fetchOp
              ?.valueOrCancellation();
          if (response == null) {
            // Cancelled
            return const Iterable<AutocompleteAccount>.empty();
          }
          apiThrowErrorIfEmpty(response, context.mounted ? context : null);

          return response.body!;
        } catch (e, stackTrace) {
          log.severe(
            "Error while fetching autocomplete from API",
            e,
            stackTrace,
          );
          return const Iterable<AutocompleteAccount>.empty();
        }
      },
    );
  }
}
