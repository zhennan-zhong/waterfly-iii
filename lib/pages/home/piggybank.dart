import 'dart:convert';

import 'package:chopper/chopper.dart' show Response;
import 'package:collection/collection.dart';
import 'package:infinite_scroll_pagination/infinite_scroll_pagination.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:waterflyiii/animations.dart';
import 'package:waterflyiii/auth.dart';
import 'package:waterflyiii/design/tokens.dart';
import 'package:waterflyiii/pages/create/form_scaffold.dart';
import 'package:waterflyiii/pages/piggybank/addedit.dart';
import 'package:waterflyiii/extensions.dart';
import 'package:waterflyiii/generated/l10n/app_localizations.dart';
import 'package:waterflyiii/generated/swagger_fireflyiii_api/firefly_iii.swagger.dart';
import 'package:waterflyiii/pages/home.dart';
import 'package:waterflyiii/pages/home/piggybank/chart.dart';
import 'package:waterflyiii/pages/transaction/dialogs/delete.dart';
import 'package:waterflyiii/settings.dart';
import 'package:waterflyiii/theme.dart';
import 'package:waterflyiii/widgets/input_number.dart';
import 'package:waterflyiii/widgets/listview_pagedchildbuilder.dart';
import 'package:waterflyiii/widgets/materialiconbutton.dart';
import 'package:waterflyiii/widgets/privacybutton.dart';

class AccountStatusData {
  const AccountStatusData({
    required this.account,
    required this.currency,
    required this.accountBalance,
    required this.totalInPiggyBanks,
    required this.availableBalance,
    required this.savePerMonth,
  });

  final AccountRead account;
  final CurrencyRead currency;
  final double accountBalance;
  final double totalInPiggyBanks;
  final double availableBalance;
  final double savePerMonth;
}

class HomePiggybank extends StatefulWidget {
  const HomePiggybank({super.key});

  @override
  State<HomePiggybank> createState() => _HomePiggybankState();
}

class _HomePiggybankState extends State<HomePiggybank>
    with AutomaticKeepAliveClientMixin {
  final Logger log = Logger("Pages.Home.Piggybank");

  final int _numberOfItemsPerRequest = 100;
  PagingState<int, PiggyBankRead> _pagingState =
      PagingState<int, PiggyBankRead>();

  List<AccountStatusData> _accountStatusData = <AccountStatusData>[];

  @override
  void initState() {
    super.initState();
    // Add top-right action to open Available Amounts bottom sheet
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<PageActions>().set(widget.key!, <Widget>[
        IconButton(
          icon: const Icon(Icons.add),
          tooltip: S.of(context).piggyTitleAdd,
          onPressed: _createPiggybank,
        ),
        IconButton(
          icon: const Icon(Icons.account_balance_wallet_outlined),
          tooltip: S.of(context).homePiggyAvailableAmounts,
          onPressed: _showAvailableAmountsSheet,
        ),
        const PrivacyButton(),
      ]);
    });
  }

  /// 新建存钱罐：成功后把分页状态重置一次，等于重新拉第一页。
  Future<void> _createPiggybank() async {
    final NavigatorState nav = Navigator.of(context);
    final bool? created = await nav.push<bool>(
      MaterialPageRoute<bool>(builder: (_) => const PiggyBankAddEditPage()),
    );
    if ((created ?? false) && mounted) {
      setState(() => _pagingState = _pagingState.reset());
    }
  }

  /// 长按存钱罐 → 删除。只删罐子本身，已经发生的交易不受影响。
  Future<void> _deletePiggy(
    BuildContext rowContext,
    PiggyBankRead piggy,
  ) async {
    final bool? ok = await showDialog<bool>(
      context: rowContext,
      builder: (BuildContext context) => DeletionConfirmDialog(
        title: S.of(context).piggyTitleDelete,
        message: S.of(context).piggyDeleteConfirm,
        onConfirm: () => _deletePiggyRequest(piggy),
      ),
    );
    if ((ok ?? false) && mounted) {
      setState(() => _pagingState = _pagingState.reset());
    }
  }

  /// 真正发 DELETE。对话框负责转圈，这里只回结果 + 弹错误。
  Future<bool> _deletePiggyRequest(PiggyBankRead piggy) async {
    try {
      final FireflyService svc = context.read<FireflyService>();
      final Response<dynamic> resp = await svc.api.v1PiggyBanksIdDelete(
        id: piggy.id,
      );
      if (!resp.isSuccessful) {
        log.severe("Delete piggy bank failed: ${apiErrorText(resp)}");
        _showError(apiErrorText(resp));
        return false;
      }
      return true;
    } catch (e, stackTrace) {
      log.severe("Error while deleting piggy bank", e, stackTrace);
      _showError(exceptionText(e));
      return false;
    }
  }

  void _showError(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _fetchPage() async {
    if (_pagingState.isLoading) return;

    try {
      final FireflyIii api = context.read<FireflyService>().api;
      final CurrencyRead defaultCurrency = context
          .read<FireflyService>()
          .defaultCurrency;

      final int pageKey = _pagingState.nextIntPageKey;
      log.finest(
        "Getting page $pageKey (${_pagingState.pages.length} pages loaded)",
      );

      final Response<PiggyBankArray> respPiggies = await api.v1PiggyBanksGet(
        page: pageKey,
        limit: _numberOfItemsPerRequest,
      );
      apiThrowErrorIfEmpty(respPiggies, mounted ? context : null);

      final List<PiggyBankRead> piggyList = respPiggies.body!.data;
      piggyList.sortByCompare(
        (PiggyBankRead element) => element.attributes.objectGroupOrder,
        (int? a, int? b) => (a ?? 0).compareTo(b ?? 0),
      );
      final bool isLastPage = piggyList.length < _numberOfItemsPerRequest;

      if (mounted) {
        setState(() {
          _pagingState = _pagingState.copyWith(
            pages: <List<PiggyBankRead>>[..._pagingState.pages, piggyList],
            keys: <int>[..._pagingState.keys, pageKey],
            hasNextPage: !isLastPage,
            isLoading: false,
            error: null,
          );
        });
      }

      // Account Status populating
      // 1) Fetch ALL piggy banks across pages and aggregate totals per account
      final Map<String, double> accountIdToPiggyTotal = <String, double>{};
      for (final PiggyBankRead piggy in piggyList) {
        if (!(piggy.attributes.active ?? false)) continue;
        if (piggy.attributes.accounts == null) continue;
        for (final PiggyBankAccountRead acc in piggy.attributes.accounts!) {
          if ((acc.accountId ?? '').isEmpty) continue;
          final double amt = double.tryParse(acc.currentAmount ?? "") ?? 0;
          accountIdToPiggyTotal.update(
            acc.accountId!,
            (double prev) => prev + amt,
            ifAbsent: () => amt,
          );
        }
      }
      if (accountIdToPiggyTotal.isEmpty) {
        if (mounted) {
          setState(() {
            _accountStatusData = <AccountStatusData>[];
          });
        }
        return;
      }

      // 2) Build status data only for the accounts referenced by the piggy banks
      final List<AccountStatusData> statusData = <AccountStatusData>[];
      for (final MapEntry<String, double> entry
          in accountIdToPiggyTotal.entries) {
        final String accountId = entry.key;
        final (
          Response<AccountSingle> respAcc,
          Response<PiggyBankArray> respPiggies,
        ) = await (
          api.v1AccountsIdGet(id: accountId),
          api.v1AccountsIdPiggyBanksGet(id: accountId),
        ).wait;
        apiThrowErrorIfEmpty(respAcc, mounted ? context : null);
        apiThrowErrorIfEmpty(respPiggies, mounted ? context : null);

        final AccountRead account = respAcc.body!.data;
        final List<PiggyBankRead> piggies = respPiggies.body!.data;

        final double accountBalance =
            double.tryParse(account.attributes.currentBalance ?? "") ?? 0;
        final double totalInPiggyBanks = entry.value;
        final double availableBalance = accountBalance - totalInPiggyBanks;
        final double savePerMonth = piggies
            .map(
              (PiggyBankRead element) =>
                  double.tryParse(element.attributes.savePerMonth ?? "") ?? 0,
            )
            .sum;

        CurrencyRead currency = CurrencyRead(
          id: account.attributes.currencyId ?? "0",
          type: "currencies",
          attributes: CurrencyProperties(
            code: account.attributes.currencyCode ?? "",
            name: "",
            symbol: account.attributes.currencySymbol ?? "",
            decimalPlaces: account.attributes.currencyDecimalPlaces,
          ),
        );
        if (currency.id == "0") {
          currency = defaultCurrency;
        }

        statusData.add(
          AccountStatusData(
            account: account,
            currency: currency,
            accountBalance: accountBalance,
            totalInPiggyBanks: totalInPiggyBanks,
            availableBalance: availableBalance,
            savePerMonth: savePerMonth,
          ),
        );
      }

      if (mounted) {
        setState(() {
          _accountStatusData = statusData;
        });
      }
    } catch (e, stackTrace) {
      log.severe("_fetchPage()", e, stackTrace);
      if (mounted) {
        setState(() {
          _pagingState = _pagingState.copyWith(error: e, isLoading: false);
        });
      }
    }
  }

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    log.finest(() => "build()");

    // For privacy mode
    context.watch<SettingsProvider>().privacyMode;

    int lastGroupId = -1;

    return RefreshIndicator.adaptive(
      onRefresh: () => Future<void>.sync(
        () => setState(() {
          _pagingState = _pagingState.reset();
        }),
      ),
      child: PagedListView<int, PiggyBankRead>(
        state: _pagingState,
        fetchNextPage: _fetchPage,
        builderDelegate: customPagedChildBuilderDelegate<PiggyBankRead>(
          itemBuilder: (BuildContext context, PiggyBankRead piggy, int index) {
            Widget? groupHeader;
            final int groupId =
                (int.tryParse(piggy.attributes.objectGroupId ?? "") ?? 0);
            if (groupId != lastGroupId &&
                groupId != 0 &&
                (piggy.attributes.objectGroupTitle ?? "").isNotEmpty) {
              lastGroupId = groupId;
              groupHeader = Padding(
                padding: const .only(top: 16, left: 16),
                child: Text(
                  piggy.attributes.objectGroupTitle ?? "(no title)",
                  textAlign: .start,
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              );
            }
            final double currentAmount =
                double.tryParse(piggy.attributes.currentAmount ?? "") ?? 0;
            final CurrencyRead currency = CurrencyRead(
              id: piggy.attributes.currencyId ?? "0",
              type: "currencies",
              attributes: CurrencyProperties(
                code: piggy.attributes.currencyCode ?? "",
                name: "",
                symbol: piggy.attributes.currencySymbol ?? "",
                decimalPlaces: piggy.attributes.currencyDecimalPlaces,
              ),
            );
            final double targetAmount =
                double.tryParse(piggy.attributes.targetAmount ?? "") ?? 0;
            if (!(piggy.attributes.active ?? false)) {
              return const SizedBox.shrink();
            }
            String subtitle = "";
            if (piggy.attributes.accounts?.isNotEmpty ?? false) {
              if (piggy.attributes.accounts!.length == 1 &&
                  (piggy.attributes.accounts!.first.name?.isNotEmpty ??
                      false)) {
                subtitle = S
                    .of(context)
                    .homePiggyLinked(piggy.attributes.accounts!.first.name!);
              } else if (piggy.attributes.accounts!.length > 1) {
                subtitle = S
                    .of(context)
                    .homePiggyLinked(
                      piggy.attributes.accounts!
                          .map((PiggyBankAccountRead e) => e.name ?? "")
                          .join(", "),
                    );
              }
            }

            return Column(
              crossAxisAlignment: .start,
              children: <Widget>[
                groupHeader ?? const SizedBox.shrink(),
                ListTile(
                  title: Text(piggy.attributes.name),
                  // 右侧金额 + 百分比占了不少宽度，账号名一旦折行会把整行
                  // 撑成三行（截图里「卡」被挤到下一行）。截断比折行干净。
                  subtitle: Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  shape: const RoundedRectangleBorder(
                    borderRadius: .only(
                      topLeft: .circular(16),
                      bottomLeft: .circular(16),
                    ),
                  ),
                  isThreeLine: false,
                  leading: CircleAvatar(
                    child: Container(
                      constraints: const BoxConstraints(
                        minHeight: 40,
                        maxHeight: 40,
                        minWidth: 40,
                        maxWidth: 40,
                      ),
                      decoration: BoxDecoration(
                        shape: .circle,
                        gradient: LinearGradient(
                          begin: .bottomCenter,
                          end: .topCenter,
                          stops: <double>[
                            0,
                            (piggy.attributes.percentage ?? 0) / 100,
                            (piggy.attributes.percentage ?? 0) / 100,
                          ],
                          colors: <Color>[
                            Theme.of(context).colorScheme.primaryContainer,
                            Theme.of(context).colorScheme.primaryContainer,
                            Theme.of(
                              context,
                            ).colorScheme.surfaceContainerHighest,
                          ],
                        ),
                      ),
                      child: const Icon(Icons.savings_outlined),
                    ),
                  ),
                  trailing: RichText(
                    textAlign: .end,
                    maxLines: 2,
                    text: TextSpan(
                      style: Theme.of(context).textTheme.bodyMedium,
                      children: <InlineSpan>[
                        TextSpan(
                          text: currency.fmt(currentAmount),
                          style: Theme.of(context).textTheme.titleMedium!
                              .copyWith(
                                color: context.balanceColor(currentAmount),
                                fontWeight: .bold,
                                fontFeatures: const <FontFeature>[
                                  .tabularFigures(),
                                ],
                              ),
                        ),
                        targetAmount != 0
                            ? const TextSpan(text: "\n")
                            : const TextSpan(),
                        targetAmount != 0
                            ? TextSpan(
                                text: S
                                    .of(context)
                                    .numPercentOf(
                                      (piggy.attributes.percentage ?? 0) / 100,
                                      currency.fmt(targetAmount),
                                    ),
                              )
                            : const TextSpan(),
                      ],
                    ),
                  ),
                  onLongPress: () => _deletePiggy(context, piggy),
                  onTap: () {
                    showDialog<void>(
                      context: context,
                      builder: (BuildContext context) =>
                          PiggyDetails(piggy: piggy),
                    ).then((_) => setState(() {}));
                  },
                ),
                piggy.attributes.percentage != null
                    ? Padding(
                        // 原来进度条是 ListTile 的兄弟节点、直接铺满整行宽度，
                        // 无内缩无圆角，看起来像一条 4dp 的分隔线。
                        padding: const .fromLTRB(16, 0, 16, 14),
                        child: ClipRRect(
                          borderRadius: .circular(2),
                          child: LinearProgressIndicator(
                            value: piggy.attributes.percentage! / 100,
                            minHeight: 4,
                          ),
                        ),
                      )
                    : const Divider(height: 0),
              ],
            );
          },
          noItemsFoundIndicatorBuilder: (BuildContext context) => Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  // 原来是 200dp 的实心黑猪，体积和重量都超过了页面标题，
                  // 空状态不该是页面上最响的东西。改成 88 的浅色圆底 + 44 线性图标。
                  Container(
                    width: 88,
                    height: 88,
                    decoration: BoxDecoration(
                      color: context.cFill,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.savings_outlined,
                      size: 44,
                      color: context.cInkTertiary,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    S.of(context).homePiggyNoAccounts,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 17,
                      height: 24 / 17,
                      fontWeight: FontWeight.w600,
                      color: context.cInk,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    S.of(context).homePiggyNoAccountsSubtitle,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14,
                      height: 20 / 14,
                      color: context.cInkTertiary,
                    ),
                  ),
                  const SizedBox(height: 20),
                  FilledButton.tonalIcon(
                    onPressed: _createPiggybank,
                    icon: const Icon(Icons.add, size: 18),
                    label: Text(S.of(context).piggyTitleAdd),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showAvailableAmountsSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      // showDragHandle: true,
      builder: (BuildContext context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height / 3,
          ),
          child: Column(
            mainAxisSize: .min,
            children: <Widget>[
              const SizedBox(height: 8),
              ListTile(
                title: Text(
                  S.of(context).homePiggyAvailableAmounts,
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: .bold),
                ),
              ),
              const Divider(indent: 8, endIndent: 8),
              if (_accountStatusData.isEmpty)
                Flexible(
                  child: Center(
                    child: Text(
                      S.of(context).homePiggyNoAccounts,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                )
              else
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: _accountStatusData.length,
                    itemBuilder: (BuildContext _, int i) =>
                        _accountStatusRow(context, _accountStatusData[i]),
                  ),
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  Widget _accountStatusRow(BuildContext context, AccountStatusData statusData) {
    return Padding(
      padding: const .symmetric(horizontal: 16, vertical: 12),
      child: Row(
        crossAxisAlignment: .start,
        children: <Widget>[
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: .start,
              children: <Widget>[
                Text(
                  statusData.account.attributes.name,
                  maxLines: 1,
                  overflow: .ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text(
                  S
                      .of(context)
                      .homePiggyTotal(
                        statusData.currency.fmt(statusData.accountBalance),
                      ),
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 4,
            child: Column(
              crossAxisAlignment: .end,
              children: <Widget>[
                Text(
                  statusData.currency.fmt(statusData.availableBalance),
                  textAlign: .end,
                  style: Theme.of(context).textTheme.titleMedium!.copyWith(
                    color: context.balanceColor(statusData.availableBalance),
                    fontWeight: .bold,
                    fontFeatures: const <FontFeature>[.tabularFigures()],
                  ),
                ),
                Text(
                  S
                      .of(context)
                      .homePiggyInPiggyBanks(
                        statusData.currency.fmt(statusData.totalInPiggyBanks),
                      ),
                  textAlign: .end,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                if (statusData.savePerMonth != 0)
                  Text(
                    S
                        .of(context)
                        .homePiggySavePerMonth(
                          statusData.currency.fmt(statusData.savePerMonth),
                        ),
                    textAlign: .end,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class PiggyDetails extends StatefulWidget {
  const PiggyDetails({super.key, required this.piggy});

  final PiggyBankRead piggy;

  @override
  State<PiggyDetails> createState() => _PiggyDetailsState();
}

class _PiggyDetailsState extends State<PiggyDetails> {
  final Logger log = Logger("Pages.Home.Piggybank.Details");

  DateTime? selectedTime;
  double? selectedValue;

  Future<List<PiggyBankEventRead>> _fetchChart() async {
    final FireflyIii api = context.read<FireflyService>().api;

    final Response<PiggyBankEventArray> response = await api
        .v1PiggyBanksIdEventsGet(id: currentPiggy.id);
    apiThrowErrorIfEmpty(response, mounted ? context : null);

    return response.body!.data.sortedBy<DateTime>(
      (PiggyBankEventRead e) =>
          e.attributes.createdAt ?? e.attributes.updatedAt ?? DateTime.now(),
    );
  }

  late PiggyBankRead currentPiggy;

  @override
  void initState() {
    super.initState();

    currentPiggy = widget.piggy;
  }

  @override
  Widget build(BuildContext context) {
    log.finest(() => "build()");
    final double currentAmount =
        double.tryParse(currentPiggy.attributes.currentAmount ?? "") ?? 0;
    final double targetAmount =
        double.tryParse(currentPiggy.attributes.targetAmount ?? "") ?? 0;
    final double leftAmount =
        double.tryParse(currentPiggy.attributes.leftToSave ?? "") ?? 0;
    final DateTime? startDate = currentPiggy.attributes.startDate?.toLocal();
    final DateTime? targetDate = currentPiggy.attributes.targetDate?.toLocal();
    final double savePerMonth =
        double.tryParse(currentPiggy.attributes.savePerMonth ?? "") ?? 0;
    final CurrencyRead currency = CurrencyRead(
      id: currentPiggy.attributes.currencyId ?? "0",
      type: "currencies",
      attributes: CurrencyProperties(
        code: currentPiggy.attributes.currencyCode ?? "",
        name: "",
        symbol: currentPiggy.attributes.currencySymbol ?? "",
        decimalPlaces: currentPiggy.attributes.currencyDecimalPlaces,
      ),
    );
    final bool hasMultipleAccounts =
        (currentPiggy.attributes.accounts?.length ?? 1) > 1;

    String infoText = "";

    if (targetAmount != 0) {
      infoText += S.of(context).homePiggyTarget(currency.fmt(targetAmount));
      infoText += "\n";
    }
    if (!hasMultipleAccounts) {
      infoText += S.of(context).homePiggySaved(currency.fmt(currentAmount));
      infoText += "\n";
    } else {
      infoText += S.of(context).homePiggySavedMultiple;
      infoText += "\n";
      for (PiggyBankAccountRead e in currentPiggy.attributes.accounts!) {
        infoText +=
            "• ${e.name}: ${currency.fmt(double.tryParse(e.currentAmount ?? "") ?? 0)}\n";
      }
    }
    if (leftAmount != 0) {
      infoText += S.of(context).homePiggyRemaining(currency.fmt(leftAmount));
      infoText += "\n";
    }
    if (startDate != null) {
      infoText += S.of(context).homePiggyDateStart(startDate);
      infoText += "\n";
    }
    if (targetDate != null) {
      infoText += S.of(context).homePiggyDateTarget(targetDate);
      infoText += "\n";
    }
    if (savePerMonth != 0) {
      infoText += S
          .of(context)
          .homePiggySavePerMonth(currency.fmt(savePerMonth));
      infoText += "\n";
    }

    return SimpleDialog(
      title: Text(currentPiggy.attributes.name),
      clipBehavior: .hardEdge,
      children: <Widget>[
        currentPiggy.attributes.percentage != null
            ? LinearProgressIndicator(
                value: currentPiggy.attributes.percentage! / 100,
              )
            : const Divider(height: 0),
        Padding(
          padding: const .fromLTRB(24, 12, 24, 0),
          child: Text(infoText.trim()),
        ),
        AnimatedHeight(
          child: FutureBuilder<List<PiggyBankEventRead>>(
            future: _fetchChart(),
            builder:
                (
                  BuildContext context,
                  AsyncSnapshot<List<PiggyBankEventRead>> snapshot,
                ) {
                  if (snapshot.connectionState == .done && snapshot.hasData) {
                    if (snapshot.data!.isEmpty) {
                      return Padding(
                        padding: const .fromLTRB(24, 12, 24, 0),
                        child: Text(S.of(context).homeTransactionsEmpty),
                      );
                    }

                    return Padding(
                      padding: const .symmetric(horizontal: 24),
                      child: SizedBox(
                        height: 300,
                        width: MediaQuery.of(context).size.width,
                        child: PiggyChart(currentPiggy, snapshot.data!),
                      ),
                    );
                  } else if (snapshot.hasError) {
                    log.severe(
                      "error fetching chart",
                      snapshot.error,
                      snapshot.stackTrace,
                    );
                    Navigator.of(context).pop();
                    return const SizedBox.shrink();
                  } else {
                    return const Padding(
                      padding: .all(8),
                      child: Center(
                        child: CircularProgressIndicator.adaptive(),
                      ),
                    );
                  }
                },
          ),
        ),
        OverflowBar(
          alignment: .end,
          spacing: 12,
          overflowSpacing: 12,
          children: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(),

              child: Text(MaterialLocalizations.of(context).closeButtonLabel),
            ),
            FilledButton.tonalIcon(
              onPressed: () async {
                final PiggyBankSingle? newPiggy =
                    await showDialog<PiggyBankSingle>(
                      context: context,
                      builder: (BuildContext context) =>
                          PiggyAdjustBalance(piggy: currentPiggy),
                    );
                if (newPiggy == null) {
                  return;
                }
                setState(() {
                  currentPiggy = newPiggy.data;
                });
              },
              icon: const Icon(Icons.price_change_outlined, size: 18),
              label: Text(S.of(context).piggyAddMoney),
            ),
            const SizedBox(width: 12),
          ],
        ),
      ],
    );
  }
}

class PiggyAdjustBalance extends StatefulWidget {
  const PiggyAdjustBalance({super.key, required this.piggy});

  final PiggyBankRead piggy;

  @override
  State<PiggyAdjustBalance> createState() => _PiggyAdjustBalanceState();
}

class _PiggyAdjustBalanceState extends State<PiggyAdjustBalance> {
  final Logger log = Logger("Pages.Home.Piggybank.AdjustBalance");

  final TextEditingController _amountTextController = TextEditingController();
  TransactionTypeProperty _transactionType = .deposit;

  late double currentAmount;
  late CurrencyRead currency;
  late bool hasMultipleAccounts;
  late List<DropdownMenuEntry<String>> allAccountNames;
  String? selectedAccount;

  @override
  void initState() {
    super.initState();

    currentAmount =
        double.tryParse(widget.piggy.attributes.currentAmount ?? "") ?? 0;
    hasMultipleAccounts = (widget.piggy.attributes.accounts?.length ?? 1) > 1;
    currency = CurrencyRead(
      id: widget.piggy.attributes.currencyId ?? "0",
      type: "currencies",
      attributes: CurrencyProperties(
        code: widget.piggy.attributes.currencyCode ?? "",
        name: "",
        symbol: widget.piggy.attributes.currencySymbol ?? "",
        decimalPlaces: widget.piggy.attributes.currencyDecimalPlaces,
      ),
    );
    allAccountNames = widget.piggy.attributes.accounts!
        .map(
          (PiggyBankAccountRead e) =>
              DropdownMenuEntry<String>(value: e.accountId!, label: e.name!),
        )
        .toList(growable: false);
  }

  @override
  void dispose() {
    _amountTextController.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SimpleDialog(
      title: Text(S.of(context).homePiggyAdjustDialogTitle),
      clipBehavior: .hardEdge,
      children: <Widget>[
        Padding(
          padding: const .symmetric(horizontal: 24),
          child: Column(
            crossAxisAlignment: .start,
            children: <Widget>[
              if (!hasMultipleAccounts)
                Text(S.of(context).homePiggySaved(currency.fmt(currentAmount))),
              if (hasMultipleAccounts) ...<Widget>[
                Text(S.of(context).homePiggySavedMultiple),
                ...widget.piggy.attributes.accounts!.map(
                  (PiggyBankAccountRead e) => Text(
                    "• ${e.name}: ${currency.fmt(double.tryParse(e.currentAmount ?? "") ?? 0)}",
                  ),
                ),
              ],
              const SizedBox(height: 16),
              if (hasMultipleAccounts) ...<Widget>[
                const SizedBox(height: 16),
                DropdownMenu<String>(
                  dropdownMenuEntries: allAccountNames,
                  label: Text(S.of(context).generalAccount),
                  leadingIcon: const Icon(Icons.account_balance_outlined),
                  onSelected: (String? e) => selectedAccount = e,
                  width: MediaQuery.of(context).size.width - 128 - 24,
                ),
                const SizedBox(height: 16),
              ],
              Row(
                children: <Widget>[
                  MaterialIconButton(
                    icon: _transactionType.icon,
                    foregroundColor: Colors.white,
                    backgroundColor: context.transactionColor(_transactionType),
                    onPressed: () {
                      setState(() {
                        if (_transactionType == .deposit) {
                          _transactionType = .withdrawal;
                        } else {
                          _transactionType = .deposit;
                        }
                      });
                    },
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: NumberInput(
                      controller: _amountTextController,
                      hintText: "0.00",
                      decimals: currency.attributes.decimalPlaces ?? 2,
                      prefixText: "${currency.attributes.code} ",
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        OverflowBar(
          alignment: .end,
          spacing: 12,
          overflowSpacing: 12,
          children: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(MaterialLocalizations.of(context).closeButtonLabel),
            ),
            FilledButton(
              onPressed: () async {
                final FireflyIii api = context.read<FireflyService>().api;
                final NavigatorState nav = Navigator.of(context);

                FocusScope.of(context).unfocus();
                // Amount handling
                double amount = NumberInput.evaluateAndUpdate(
                  _amountTextController,
                  decimals: currency.attributes.decimalPlaces ?? 2,
                );
                if (amount == 0) {
                  nav.pop();
                  return;
                }
                if (_transactionType == .withdrawal) {
                  amount *= -1;
                }
                final List<PiggyBankAccountUpdate> accounts =
                    <PiggyBankAccountUpdate>[];
                if (!hasMultipleAccounts) {
                  final double totalAmount = currentAmount + amount;
                  accounts.add(
                    PiggyBankAccountUpdate(
                      accountId:
                          widget.piggy.attributes.accounts!.first.accountId,
                      currentAmount: totalAmount.toString(),
                    ),
                  );
                  log.finest(
                    () =>
                        "New piggy bank total = $totalAmount out of $currentAmount + $amount",
                  );
                } else {
                  for (PiggyBankAccountRead e
                      in widget.piggy.attributes.accounts!) {
                    accounts.add(
                      PiggyBankAccountUpdate(
                        accountId: e.accountId,
                        currentAmount: selectedAccount == e.accountId
                            ? ((double.tryParse(e.currentAmount ?? "") ?? 0) +
                                      amount)
                                  .toString()
                            : e.currentAmount,
                      ),
                    );
                  }
                }

                final Response<PiggyBankSingle> resp = await api
                    .v1PiggyBanksIdPut(
                      id: widget.piggy.id,
                      body: PiggyBankUpdate(accounts: accounts),
                    );
                if (!resp.isSuccessful || resp.body == null) {
                  late String error;
                  try {
                    final ValidationErrorResponse valError = .fromJson(
                      json.decode(resp.error.toString()),
                    );
                    if (context.mounted) {
                      error = valError.message ?? S.of(context).errorUnknown;
                    } else {
                      error = "[nocontext] Unknown error";
                    }
                  } catch (e) {
                    if (context.mounted) {
                      error = S.of(context).errorUnknown;
                    } else {
                      error = "[nocontext] Unknown error.";
                    }
                  }

                  if (context.mounted) {
                    await showDialog<void>(
                      context: context,
                      builder: (BuildContext context) => AlertDialog(
                        icon: const Icon(Icons.error),
                        title: Text(S.of(context).generalError),
                        clipBehavior: .hardEdge,
                        actions: <Widget>[
                          FilledButton(
                            child: Text(S.of(context).generalDismiss),
                            onPressed: () => Navigator.of(context).pop(),
                          ),
                        ],
                        content: Text(error),
                      ),
                    );
                  }
                  return;
                }
                nav.pop(resp.body);
              },
              child: Text(MaterialLocalizations.of(context).saveButtonLabel),
            ),
            const SizedBox(width: 12),
          ],
        ),
      ],
    );
  }
}
