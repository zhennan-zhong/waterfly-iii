import 'dart:async';

import 'package:animations/animations.dart';
import 'package:chopper/chopper.dart' show Response;
import 'package:flutter/services.dart';
import 'package:infinite_scroll_pagination/infinite_scroll_pagination.dart';
import 'package:intl/intl.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:waterflyiii/auth.dart';
import 'package:waterflyiii/extensions.dart';
import 'package:waterflyiii/generated/l10n/app_localizations.dart';
import 'package:waterflyiii/generated/swagger_fireflyiii_api/firefly_iii.swagger.dart';
import 'package:waterflyiii/design/tokens.dart';
import 'package:waterflyiii/pages/home.dart';
import 'package:waterflyiii/pages/home/transactions/filter.dart';
import 'package:waterflyiii/pages/create/form_scaffold.dart';
import 'package:waterflyiii/pages/transaction.dart';
import 'package:waterflyiii/pages/transaction/dialogs/delete.dart';
import 'package:waterflyiii/settings.dart';
import 'package:waterflyiii/stock.dart';
import 'package:waterflyiii/theme.dart';
import 'package:waterflyiii/timezonehandler.dart';
import 'package:waterflyiii/widgets/listview_pagedchildbuilder.dart';
import 'package:waterflyiii/widgets/privacybutton.dart';

class TransactionSum {
  double withdrawals = 0;
  double deposits = 0;
  double transfers = 0;

  double get total => deposits - withdrawals;
}

class HomeTransactions extends StatefulWidget {
  const HomeTransactions({super.key, this.filters});

  final TransactionFilters? filters;

  @override
  State<HomeTransactions> createState() => _HomeTransactionsState();
}

class _HomeTransactionsState extends State<HomeTransactions>
    with AutomaticKeepAliveClientMixin {
  final Logger log = Logger("Pages.Home.Transaction");

  final int _numberOfPostsPerRequest = 50;
  late PagingState<int, TransactionRead> _pagingState;

  /// 哪些交易需要渲染日期分隔条，按交易组 id 记录。
  ///
  /// 以前记的是列表下标（`List<int> _rowsWithDate`），于是插入新交易、删掉
  /// 一条或翻页之后所有下标整体位移，旧下标会落到别的条目上，同一天的几条
  /// 交易就被拆进好几个分组（同一天出现两三个日期标题）。改成按 id 记录，
  /// 并在每次 build 时按列表顺序整体重算，跟顺序和分页彻底解耦。
  final Set<String> _dateHeaderIds = <String>{};
  late TransStock _stock;
  late TimeZoneHandler _tzHandler;

  TransactionSum _txSum = TransactionSum();
  final List<String> _txSumUsed = <String>[];

  final TransactionFilters _filters = TransactionFilters();
  final ValueNotifier<bool> _tagsHidden = ValueNotifier<bool>(false);
  final Map<String, double> _runningBalancesByTransactionId =
      <String, double>{};
  double? _lastCalculatedBalance;

  // ── 批量选择模式 ─────────────────────────────────────
  bool _selectionMode = false;
  final Set<String> _selectedIds = <String>{};
  final Set<TransactionRead> _selectedTransactions = <TransactionRead>{};

  void _enterSelectionMode(TransactionRead item) {
    setState(() {
      _selectionMode = true;
      _selectedIds.clear();
      _selectedTransactions.clear();
      _selectedIds.add(item.id);
      _selectedTransactions.add(item);
    });
  }

  void _toggleSelection(TransactionRead item) {
    setState(() {
      if (_selectedIds.contains(item.id)) {
        _selectedIds.remove(item.id);
        _selectedTransactions.remove(item);
      } else {
        _selectedIds.add(item.id);
        _selectedTransactions.add(item);
      }
      if (_selectedIds.isEmpty) {
        _selectionMode = false;
      }
    });
  }

  void _exitSelectionMode() {
    setState(() {
      _selectionMode = false;
      _selectedIds.clear();
      _selectedTransactions.clear();
    });
  }

  bool _isRevenueOrExpense(ShortAccountTypeProperty? type) {
    return type == ShortAccountTypeProperty.revenue ||
        type == ShortAccountTypeProperty.expense;
  }

  @override
  void initState() {
    super.initState();

    _tzHandler = context.read<FireflyService>().tzHandler;
    _pagingState = PagingState<int, TransactionRead>();
    _tagsHidden.value = context.read<SettingsProvider>().hideTags;

    // Only add filter button when in own tab
    if (widget.filters == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        context.read<PageActions>().set(widget.key!, <Widget>[
          ValueListenableBuilder<bool>(
            valueListenable: _tagsHidden,
            builder: (BuildContext context, bool value, _) => IconButton(
              icon: const Icon(Icons.bookmarks_outlined),
              selectedIcon: Icon(
                Icons.bookmarks,
                color: Theme.of(context).colorScheme.primary,
              ),
              isSelected: !value,
              tooltip: S.of(context).homeTransactionsSettingsShowTags,
              onPressed: () {
                final SettingsProvider settings = context
                    .read<SettingsProvider>();
                settings.hideTags = !settings.hideTags;
                _tagsHidden.value = settings.hideTags;
              },
            ),
          ),
          ChangeNotifierProvider<TransactionFilters>.value(
            value: _filters,
            builder: (BuildContext context, _) => IconButton(
              icon: const Icon(Icons.filter_alt_outlined),
              selectedIcon: Icon(
                Icons.filter_alt,
                color: Theme.of(context).colorScheme.primary,
              ),
              isSelected: context.watch<TransactionFilters>().hasFilters,
              tooltip: S.of(context).homeTransactionsActionFilter,
              onPressed: () async {
                final TransactionFilters oldFilters = _filters.copyWith();
                final SettingsProvider settings = context
                    .read<SettingsProvider>();
                final bool oldShowFutureTXs = settings.showFutureTXs;
                final TransactionDateFilter oldTransactionDateFilter =
                    settings.transactionDateFilter;
                final bool? ok = await showDialog<bool>(
                  context: context,
                  builder: (BuildContext context) => FilterDialog(
                    // passed by reference -> auto updated
                    filters: _filters,
                  ),
                );
                if (ok == null || !ok) {
                  if (settings.showFutureTXs != oldShowFutureTXs) {
                    settings.showFutureTXs = oldShowFutureTXs;
                    _txSum = TransactionSum();
                    _txSumUsed.clear();
                    setState(() {
                      _pagingState = _pagingState.reset();
                    });
                  }
                  if (settings.transactionDateFilter !=
                      oldTransactionDateFilter) {
                    await settings.setTransactionDateFilter(
                      oldTransactionDateFilter,
                    );
                    _txSum = TransactionSum();
                    _txSumUsed.clear();
                    setState(() {
                      _pagingState = _pagingState.reset();
                    });
                  }
                  _filters.account = oldFilters.account;
                  _filters.budget = oldFilters.budget;
                  _filters.category = oldFilters.category;
                  _filters.currency = oldFilters.currency;
                  _filters.text = oldFilters.text;
                  _filters.bill = oldFilters.bill;
                  _filters.tag = oldFilters.tag;

                  return;
                }
                if (oldFilters == _filters &&
                    settings.showFutureTXs == oldShowFutureTXs &&
                    settings.transactionDateFilter ==
                        oldTransactionDateFilter) {
                  return;
                }
                _filters.updateFilters();
                _txSum = TransactionSum();
                _txSumUsed.clear();
                setState(() {
                  _pagingState = _pagingState.reset();
                });
              },
            ),
          ),
          const PrivacyButton(),
        ]);
      });
    }

    _stock = context.read<FireflyService>().transStock!;
    _stock.addListener(notifRefresh);
  }

  @override
  void dispose() {
    _stock.removeListener(notifRefresh);

    super.dispose();
  }

  void notifRefresh() {
    setState(() {
      _lastCalculatedBalance = null;
      _pagingState = _pagingState.reset();
    });
  }

  Future<void> _fetchPage() async {
    if (_pagingState.isLoading) return;

    final TransStock? stock = context.read<FireflyService>().transStock;
    if (stock == null) {
      throw Exception("Stock not available");
    }

    setState(() {
      _pagingState = _pagingState.copyWith(isLoading: true, error: null);
    });

    try {
      late TransStockRead stockResponse;

      final int pageKey = _pagingState.nextIntPageKey;
      log.finest(
        "Getting page $pageKey (${_pagingState.pages.length} pages loaded)",
      );

      if (widget.filters != null) {
        _filters.account = widget.filters!.account;
        _filters.text = widget.filters!.text;
        _filters.currency = widget.filters!.currency;
        _filters.category = widget.filters!.category;
        _filters.budget = widget.filters!.budget;
        _filters.bill = widget.filters!.bill;
        _filters.tag = widget.filters!.tag;
        _filters.updateFilters();
      }

      // Get start date
      late DateTime startDate;
      final DateTime now = _tzHandler.sNow().clearTime();
      switch (context.read<SettingsProvider>().transactionDateFilter) {
        case .currentMonth:
          startDate = now.copyWith(day: 1);
          break;
        case .currentYear:
          startDate = now.copyWith(month: 1, day: 1);
          break;
        case .last30Days:
          startDate = now.subtract(const Duration(days: 30));
          break;
        case .lastYear:
          startDate = now.copyWith(year: now.year - 1);
          break;
        default:
          // Don't use 0 seconds, as DST & stuff might throw an error:
          // "The start must be a date after 1970-01-02."
          startDate = DateTime.fromMillisecondsSinceEpoch(
            365 * 24 * 60 * 60 * 1000,
          );
          break;
      }

      // Faster than searching for an account, and also has cache (stock) behind
      // This search should never have additional filters!
      if (widget.filters?.account != null) {
        stockResponse = await stock.getAccount(
          id: _filters.account!.id,
          page: pageKey,
          limit: _numberOfPostsPerRequest,
          type: .all,
          start: context.read<SettingsProvider>().showFutureTXs
              ? null
              : DateFormat('yyyy-MM-dd', 'en_US').format(startDate),
          end: context.read<SettingsProvider>().showFutureTXs
              ? null
              : DateFormat('yyyy-MM-dd', 'en_US').format(now),
        );
      } else if (_filters.hasFilters) {
        String query = _filters.text ?? "";
        if (_filters.account != null) {
          query = "account_id:${_filters.account!.id} $query";
        }
        if (_filters.currency != null) {
          query = "currency_is:${_filters.currency!.attributes.code} $query";
        }
        if (_filters.category != null) {
          query = (_filters.category!.id == "-1")
              ? "has_no_category:true $query"
              : "category_is:\"${_filters.category!.attributes.name}\" $query";
        }
        if (_filters.budget != null) {
          query = (_filters.budget!.id == "-1")
              ? "has_no_budget:true $query"
              : "budget_is:\"${_filters.budget!.attributes.name}\" $query";
        }
        if (_filters.bill != null) {
          query = (_filters.bill!.id == "-1")
              ? "has_no_bill:true $query"
              : "bill_is:\"${_filters.bill!.attributes.name}\" $query";
        }
        if (_filters.tag != null) {
          query = "tag_is:\"${_filters.tag!.attributes.tag}\" $query";
        }
        query =
            "date_after:${DateFormat('yyyy-MM-dd', 'en_US').format(startDate)} $query";
        if (!context.read<SettingsProvider>().showFutureTXs) {
          query = "date_before:today $query";
        }
        log.fine(() => "Search query: $query");
        stockResponse = await stock.getSearch(
          query: query,
          page: pageKey,
          limit: _numberOfPostsPerRequest,
        );
      } else {
        stockResponse = await stock.get(
          page: pageKey,
          limit: _numberOfPostsPerRequest,
          type: .all,
          end: context.read<SettingsProvider>().showFutureTXs
              ? null
              : DateFormat('yyyy-MM-dd', 'en_US').format(now),
          start: DateFormat('yyyy-MM-dd', 'en_US').format(startDate),
        );
      }

      final List<TransactionRead> transactionList = stockResponse.data;

      if (_filters.account != null) {
        final AccountRead account = _filters.account!;
        // Attempt to retrieve the opening balance
        double balance =
            _lastCalculatedBalance ??
            double.tryParse(account.attributes.currentBalance!) ??
            0.0;
        // If the account is a revenue/expense account, we need to invert the balance
        if (_lastCalculatedBalance == null &&
            _isRevenueOrExpense(account.attributes.type)) {
          balance *= -1;
        }
        for (TransactionRead item in transactionList) {
          _runningBalancesByTransactionId[item.id] = balance;
          // Attempt to retrieve the transaction total amount
          for (TransactionSplit tx in item.attributes.transactions) {
            final double amount = double.tryParse(tx.amount) ?? 0.0;
            // Should never be the case
            if (amount == 0.0) {
              continue;
            }

            if (tx.type == .withdrawal) {
              balance += amount;
            } else if (tx.type == .transfer) {
              if (tx.destinationId == account.id) {
                balance -= amount;
              } else {
                balance += amount;
              }
            } else {
              balance -= amount;
            }
          }
          _lastCalculatedBalance = balance;
        }
      }
      for (TransactionRead item in transactionList) {
        if (_txSumUsed.contains(item.id)) {
          continue;
        }
        _txSumUsed.add(item.id);
        for (TransactionSplit tx in item.attributes.transactions) {
          // pcAmount can be an empty string (foreign currency transactions),
          // which made double.parse() throw and silently emptied the list.
          final double pcAmount =
              double.tryParse(tx.pcAmount ?? "") ??
              double.tryParse(tx.amount) ??
              0.0;
          switch (tx.type) {
            case .deposit:
              _txSum.deposits += pcAmount;
              break;
            case .withdrawal:
              _txSum.withdrawals += pcAmount;
              break;
            case .transfer:
              _txSum.transfers += pcAmount;
              break;
            case .openingBalance:
            case .reconciliation:
            case .swaggerGeneratedUnknown:
            // do nothing, ignore
          }
        }
      }

      final bool isLastPage;
      if (stockResponse.pagination != null) {
        isLastPage =
            stockResponse.pagination!.currentPage ==
            stockResponse.pagination!.totalPages;
      } else {
        isLastPage = transactionList.length < _numberOfPostsPerRequest;
      }

      if (mounted) {
        setState(() {
          _pagingState = _pagingState.copyWith(
            pages: <List<TransactionRead>>[
              ..._pagingState.pages,
              transactionList,
            ],
            keys: <int>[..._pagingState.keys, pageKey],
            hasNextPage: !isLastPage,
            isLoading: false,
            error: null,
          );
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

  /// 第一页加载失败时展示真实错误，而不是分页库那句固定的
  /// 「Something went wrong / The application has encountered an unknown error」。
  /// 请求超时、服务端返回 5xx、解析失败各有各的原因，这里把 error 原文摊开，
  /// 并提供一个原地重试的入口。
  Widget _buildFirstPageError(BuildContext context, Object error) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(Icons.cloud_off, size: 36, color: context.cInkSecondary),
          const SizedBox(height: 12),
          Text(
            S.of(context).errorUnknown,
            style: context.rowValueStyle(color: context.cInk),
          ),
          const SizedBox(height: 8),
          SelectableText(
            error.toString(),
            maxLines: 6,
            textAlign: TextAlign.center,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: context.cInkSecondary),
          ),
          const SizedBox(height: 16),
          FilledButton.tonal(
            onPressed: () {
              setState(() {
                _pagingState = _pagingState.reset();
              });
            },
            child: Text(S.of(context).formButtonTryAgain),
          ),
        ],
      ),
    );
  }

  /// 按「上一页 → 下一页、页内顺序」重算每条交易是否需要日期标题。
  ///
  /// 只依赖交易自身的日期，不依赖 build 顺序，所以 ListView 乱序构建、
  /// 翻页追加、局部重建都不会重复插入日期标题。
  void _recomputeDateHeaders() {
    _dateHeaderIds.clear();
    DateTime? previousDay;
    for (final List<TransactionRead> page in _pagingState.pages) {
      for (final TransactionRead item in page) {
        final List<TransactionSplit> splits = item.attributes.transactions;
        if (splits.isEmpty) {
          continue;
        }
        final DateTime day = _tzHandler
            .sTime(splits.first.date)
            .toLocal()
            .clearTime();
        if (previousDay == null || day != previousDay) {
          _dateHeaderIds.add(item.id);
          previousDay = day;
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    log.finest(() => "build()");
    super.build(context);

    _recomputeDateHeaders();

    return Stack(
      children: <Widget>[
        RefreshIndicator.adaptive(
          onRefresh: () => Future<void>.sync(() {
            _txSum = TransactionSum();
            _txSumUsed.clear();
            context.read<FireflyService>().transStock!.clear();
            setState(() {
              _lastCalculatedBalance = null;
              _pagingState = _pagingState.reset();
            });
          }),
          child: PagedListView<int, TransactionRead>(
            state: _pagingState,
            fetchNextPage: _fetchPage,
            builderDelegate: customPagedChildBuilderDelegate<TransactionRead>(
              itemBuilder: transactionRowBuilder,
              firstPageErrorIndicatorBuilder:
                  (BuildContext context, Object error) =>
                      _buildFirstPageError(context, error),
              noMoreItemsIndicatorBuilder: (BuildContext context) {
                final CurrencyRead defaultCurrency = context
                    .read<FireflyService>()
                    .defaultCurrency;
                return Padding(
                  padding: const .symmetric(horizontal: 8),
                  child: Column(
                    children: <Widget>[
                      const Divider(),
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
                                S.of(context).transactionTypeDeposit,
                                style: Theme.of(context).textTheme.bodyLarge!
                                    .copyWith(fontWeight: .bold),
                              ),
                              Text(
                                S.of(context).transactionTypeWithdrawal,
                                style: Theme.of(context).textTheme.bodyLarge!
                                    .copyWith(fontWeight: .bold),
                              ),
                              Text(
                                S.of(context).transactionTypeTransfer,
                                style: Theme.of(context).textTheme.bodyLarge!
                                    .copyWith(fontWeight: .bold),
                              ),
                            ],
                          ),

                          TableRow(
                            children: <Widget>[
                              Text(
                                defaultCurrency.fmt(_txSum.deposits),
                                style: Theme.of(context).textTheme.bodyMedium!
                                    .copyWith(
                                      color: Theme.of(context)
                                          .extension<TransactionColors>()!
                                          .positiveColor,
                                      fontWeight: .bold,
                                      fontFeatures: const <FontFeature>[
                                        .tabularFigures(),
                                      ],
                                    ),
                              ),
                              Text(
                                defaultCurrency.fmt(_txSum.withdrawals),
                                style: Theme.of(context).textTheme.bodyMedium!
                                    .copyWith(
                                      color: Theme.of(context)
                                          .extension<TransactionColors>()!
                                          .negativeColor,
                                      fontWeight: .bold,
                                      fontFeatures: const <FontFeature>[
                                        .tabularFigures(),
                                      ],
                                    ),
                              ),
                              Text(
                                defaultCurrency.fmt(_txSum.transfers),
                                style: Theme.of(context).textTheme.bodyMedium!
                                    .copyWith(
                                      color: Theme.of(context)
                                          .extension<TransactionColors>()!
                                          .transferColor,
                                      fontWeight: .bold,
                                      fontFeatures: const <FontFeature>[
                                        .tabularFigures(),
                                      ],
                                    ),
                              ),
                            ],
                          ),
                          const TableRow(
                            children: <Widget>[
                              SizedBox(height: 8),
                              SizedBox.shrink(),
                              SizedBox.shrink(),
                            ],
                          ),
                          TableRow(
                            children: <Widget>[
                              const SizedBox.shrink(),
                              Align(
                                alignment: .centerRight,
                                child: Text(
                                  "${S.of(context).generalSum}:  ",
                                  style: Theme.of(context).textTheme.bodyLarge!
                                      .copyWith(fontWeight: .bold),
                                ),
                              ),
                              Text(
                                defaultCurrency.fmt(_txSum.total),
                                style: Theme.of(context).textTheme.bodyLarge!
                                    .copyWith(
                                      color: context.balanceColor(_txSum.total),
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
                      // Padding for FAB
                      const SizedBox(height: 76),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
        //itemExtent: 80,
        if (_selectionMode)
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: _buildSelectionBar(context),
          ),
      ],
    );
  }

  /// 批量选择模式的底部操作条：改分类 + 删除。
  Widget _buildSelectionBar(BuildContext context) {
    return Material(
      elevation: 4,
      borderRadius: BorderRadius.circular(16),
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const .symmetric(horizontal: 8, vertical: 6),
          child: Row(
            children: <Widget>[
              IconButton(
                icon: const Icon(Icons.close),
                tooltip: MaterialLocalizations.of(context).cancelButtonLabel,
                onPressed: _exitSelectionMode,
              ),
              Text(
                S.of(context).transactionBatchModeSelected(_selectedIds.length),
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: () => _batchEditCategory(context),
                icon: const Icon(Icons.category_outlined, size: 18),
                label: Text(S.of(context).transactionBatchEditCategory),
              ),
              TextButton.icon(
                onPressed: () => _batchDelete(context),
                icon: const Icon(Icons.delete_outline, size: 18),
                label: Text(S.of(context).transactionBatchDelete),
                style: TextButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 批量改分类：弹分类选择框，选定后逐笔更新 journal 的分类。
  Future<void> _batchEditCategory(BuildContext context) async {
    final FireflyIii api = context.read<FireflyService>().api;
    final List<TransactionRead> selected = _selectedTransactions.toList();

    AutocompleteCategory? picked;
    try {
      picked = await showDialog<AutocompleteCategory>(
        context: context,
        builder: (BuildContext context) => _CategoryPickerDialog(api: api),
      );
    } catch (e, stackTrace) {
      log.severe("Error fetching categories for batch edit", e, stackTrace);
    }
    if (picked == null || !context.mounted) {
      return;
    }
    final AutocompleteCategory chosen = picked;

    int success = 0;
    for (final TransactionRead item in selected) {
      // 一次 PUT 更新整个交易的分类：把该交易的所有 split 都带上，
      // 每个 split 只改 categoryId/categoryName，其余字段保持 null
      // （Firefly III 对 null 字段保留原值）。
      // 若存在缺 journalId 的 split（异常数据），整笔跳过，避免误伤。
      if (item.attributes.transactions.any(
        (TransactionSplit s) => (s.transactionJournalId?.isEmpty ?? true),
      )) {
        continue;
      }
      final List<TransactionSplitUpdate> splits = item.attributes.transactions
          .map(
            (TransactionSplit split) => TransactionSplitUpdate(
              transactionJournalId: split.transactionJournalId,
              categoryId: chosen.id,
              categoryName: chosen.name,
            ),
          )
          .toList();
      try {
        final Response<TransactionSingle> resp = await api.v1TransactionsIdPut(
          id: item.id,
          body: TransactionUpdate(transactions: splits),
        );
        if (resp.isSuccessful) {
          success++;
        }
      } catch (e, stackTrace) {
        log.severe("Error updating category for ${item.id}", e, stackTrace);
      }
    }

    if (!context.mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(S.of(context).transactionBatchCategoryUpdated(success)),
        behavior: SnackBarBehavior.floating,
      ),
    );
    _exitSelectionMode();
    context.read<FireflyService>().transStock!.clear();
    setState(() {
      _lastCalculatedBalance = null;
      _pagingState = _pagingState.reset();
    });
  }

  /// 批量删除：确认后逐笔删除。
  Future<void> _batchDelete(BuildContext context) async {
    final FireflyIii api = context.read<FireflyService>().api;
    final List<TransactionRead> selected = _selectedTransactions.toList();

    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => DeletionConfirmDialog(
        title: S.of(context).transactionBatchDelete,
        message: S.of(context).transactionBatchDeleteConfirm(selected.length),
        onConfirm: () async {
          int success = 0;
          for (final TransactionRead item in selected) {
            try {
              final Response<dynamic> resp = await api.v1TransactionsIdDelete(
                id: item.id,
              );
              if (resp.isSuccessful) {
                success++;
              }
            } catch (e, stackTrace) {
              log.severe("Error deleting ${item.id}", e, stackTrace);
            }
          }
          return success == selected.length;
        },
      ),
    );

    if (!(ok ?? false) || !context.mounted) {
      return;
    }
    _exitSelectionMode();
    _txSum = TransactionSum();
    _txSumUsed.clear();
    context.read<FireflyService>().transStock!.clear();
    setState(() {
      _lastCalculatedBalance = null;
      _pagingState = _pagingState.reset();
    });
  }

  Widget transactionRowBuilder(
    BuildContext context,
    TransactionRead item,
    int index,
  ) {
    final List<TransactionSplit> transactions = item.attributes.transactions;
    if (transactions.isEmpty) {
      return Text(S.of(context).homeTransactionsEmpty);
    }
    String category = "";
    int categories = 0;
    String notes = "";
    bool hasAttachments = false;
    double amount = 0.0;
    final Map<String, double> foreignAmounts = <String, double>{};
    final Map<String, CurrencyRead> foreignCurrencies =
        <String, CurrencyRead>{};
    String foreignText = "";
    String sourceName = "";
    String destinationName = "";
    bool sourceNameSet = false;
    bool destinationNameSet = false;
    List<String> tags = <String>[];
    late bool reconciled;
    for (TransactionSplit trans in transactions) {
      if (trans.categoryName?.isNotEmpty ?? false) {
        categories++;
        if (category.isEmpty) {
          category = trans.categoryName!;
        }
      }
      if (trans.notes?.isNotEmpty ?? false) {
        if (notes.isNotEmpty) {
          notes += "\n";
        }
        notes += trans.notes!.trim();
      }
      if (trans.hasAttachments ?? false) {
        hasAttachments = true;
      }
      if (trans.tags?.isNotEmpty ?? false) {
        tags = trans.tags!;
      }
      amount += double.tryParse(trans.amount) ?? 0.0;
      if (trans.foreignAmount?.isNotEmpty ?? false) {
        final double foreignAmount = double.parse(trans.foreignAmount!);
        final String foreignSymbol =
            trans.foreignCurrencySymbol ?? trans.foreignCurrencyCode ?? "";
        if (foreignAmount != 0 && foreignSymbol.isNotEmpty) {
          foreignAmounts[foreignSymbol] =
              (foreignAmounts[foreignSymbol] ?? 0) + foreignAmount;
          foreignCurrencies[foreignSymbol] = CurrencyRead(
            id: trans.foreignCurrencyId ?? "0",
            type: "currencies",
            attributes: CurrencyProperties(
              code: trans.foreignCurrencyCode ?? "",
              name: "",
              symbol: trans.foreignCurrencySymbol ?? "",
              decimalPlaces: trans.foreignCurrencyDecimalPlaces,
            ),
          );
        }
      }
      // Account names may be missing (e.g. opening balance or reconciliation
      // transactions, or splits referencing a deleted account). Never assert
      // on them: a null check here throws during build and the whole list
      // below that row turns into the release-mode error placeholder.
      final String transSourceName = trans.sourceName ?? "";
      final String transDestinationName = trans.destinationName ?? "";
      if (!sourceNameSet) {
        sourceName = transSourceName;
        sourceNameSet = true;
      } else if (sourceName != transSourceName) {
        sourceName = S.of(context).generalMultiple;
      }
      if (!destinationNameSet) {
        destinationName = transDestinationName;
        destinationNameSet = true;
      } else if (destinationName != transDestinationName) {
        destinationName = S.of(context).generalMultiple;
      }
    }
    if (categories > 1) {
      category = S.of(context).homeTransactionsMultipleCategories(categories);
    }

    // Title
    late String title;
    if (item.attributes.groupTitle?.isNotEmpty ?? false) {
      title = item.attributes.groupTitle!;
    } else {
      title = transactions.first.description;
    }
    // Subtitle
    final List<InlineSpan> subtitle = <InlineSpan>[];
    if (hasAttachments) {
      subtitle.add(
        const WidgetSpan(
          baseline: .ideographic,
          alignment: .middle,
          child: Padding(
            padding: .only(right: 2),
            child: Icon(Icons.attachment),
          ),
        ),
      );
    }
    if (transactions.first.type == .transfer) {
      subtitle.add(
        TextSpan(text: "(${S.of(context).transactionTypeTransfer})"),
      );
      subtitle.add(
        const WidgetSpan(
          baseline: .ideographic,
          alignment: .middle,
          child: Padding(
            padding: .only(right: 2),
            child: Icon(Icons.arrow_right_alt),
          ),
        ),
      );
    }
    subtitle.add(
      TextSpan(
        text:
            (transactions.first.type == .withdrawal ||
                transactions.first.type == .transfer)
            ? destinationName
            : sourceName,
      ),
    );
    subtitle.add(const TextSpan(text: "\n"));
    if (category.isNotEmpty) {
      // 分类不用斜体：中文字形被机械倾斜后笔画糊在一起，
      // 而且「倾斜」和本设计用字重/灰度建立层级的方式不兼容。
      subtitle.add(TextSpan(text: category));
    }
    if (notes.isNotEmpty) {
      subtitle.add(TextSpan(text: "\n$notes"));
    }

    reconciled = transactions.first.reconciled ?? false;
    final CurrencyRead currency = CurrencyRead(
      id: transactions.first.currencyId ?? "0",
      type: "currencies",
      attributes: CurrencyProperties(
        code: transactions.first.currencyCode ?? "",
        name: transactions.first.currencyName ?? "",
        symbol: transactions.first.currencySymbol ?? "",
        decimalPlaces: transactions.first.currencyDecimalPlaces,
      ),
    );
    if (foreignAmounts.isNotEmpty) {
      foreignAmounts.forEach((String cur, double amount) {
        if (foreignCurrencies.containsKey(cur)) {
          foreignText += "${foreignCurrencies[cur]!.fmt(amount)} ";
        }
      });
      foreignText += " ";
    }

    // Account balance
    late double balance;
    CurrencyRead accountCurrency = currency;
    if (_filters.account != null) {
      accountCurrency = CurrencyRead(
        id: _filters.account!.attributes.currencyId ?? "0",
        type: "currencies",
        attributes: CurrencyProperties(
          code: _filters.account!.attributes.currencyCode ?? "",
          name: _filters.account!.attributes.currencyName ?? "",
          symbol: _filters.account!.attributes.currencySymbol ?? "",
          decimalPlaces: _filters.account!.attributes.currencyDecimalPlaces,
        ),
      );
      // 只有「源账户余额」这一个字段有值还不够 —— 当这条交易的目标账户
      // 正是当前查看的账户时，取的是 destinationBalanceAfter，而转账类交易
      // 里它可能是 null（服务端未回填余额）。原来直接 `!` 强解，
      // 整条列表项就会 build 失败、被 ErrorWidget 替换成一块红色提示。
      final TransactionSplit? firstTx = transactions.isEmpty
          ? null
          : transactions.first;
      final String? afterBalance =
          firstTx?.destinationId == _filters.account?.id
          ? firstTx?.destinationBalanceAfter
          : firstTx?.sourceBalanceAfter;
      balance =
          double.tryParse(afterBalance ?? "") ??
          _runningBalancesByTransactionId[item.id] ??
          0;
      if (balance != 0 &&
          _filters.account!.attributes.type != ShortAccountTypeProperty.asset) {
        balance *= -1;
      }
    }

    Widget transactionWidget = OpenContainer(
      openBuilder: (BuildContext context, Function closedContainer) =>
          TransactionPage(transaction: item),
      openColor: Theme.of(context).cardColor,
      closedColor: Theme.of(context).cardColor,
      // 四角统一：原来只有左侧圆角、右侧直角，行与行之间的缝隙里
      // 会露出一道「台阶」，看起来像卡片被切了一刀。
      closedShape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(context.rCard),
      ),
      closedElevation: 0,
      closedBuilder: (BuildContext context, Function openContainer) =>
          GestureDetector(
            onLongPressStart: (LongPressStartDetails details) async {
              if (_selectionMode) {
                _toggleSelection(item);
                return;
              }
              final Size screenSize = MediaQuery.of(context).size;
              final Offset offset = details.globalPosition;
              unawaited(HapticFeedback.vibrate());
              final Function? func = await showMenu<Function>(
                context: context,
                position: .fromLTRB(
                  offset.dx,
                  offset.dy,
                  screenSize.width - offset.dx,
                  screenSize.height - offset.dy,
                ),
                items: <PopupMenuEntry<Function>>[
                  PopupMenuItem<Function>(
                    value: () {
                      _enterSelectionMode(item);
                    },
                    child: Row(
                      children: <Widget>[
                        const Icon(Icons.checklist),
                        const SizedBox(width: 12),
                        Text(S.of(context).transactionBatchMode),
                      ],
                    ),
                  ),
                  const PopupMenuDivider(),
                  PopupMenuItem<Function>(
                    value: () async {
                      final bool? ok = await Navigator.push(
                        context,
                        MaterialPageRoute<bool>(
                          builder: (BuildContext context) =>
                              TransactionPage(transaction: item, clone: true),
                        ),
                      );
                      if (ok ?? false) {
                        _txSum = TransactionSum();
                        _txSumUsed.clear();
                        if (context.mounted) {
                          context.read<FireflyService>().transStock!.clear();
                        }
                      }
                      setState(() {
                        _lastCalculatedBalance = null;
                        _pagingState = _pagingState.reset();
                      });
                    },
                    child: Row(
                      children: <Widget>[
                        const Icon(Icons.copy),
                        const SizedBox(width: 12),
                        Text(S.of(context).transactionDuplicate),
                      ],
                    ),
                  ),
                  const PopupMenuDivider(),
                  PopupMenuItem<Function>(
                    value: () async {
                      final FireflyIii api = context.read<FireflyService>().api;
                      final bool? ok = await showDialog<bool>(
                        context: context,
                        builder: (BuildContext context) =>
                            DeletionConfirmDialog(
                              onConfirm: () async {
                                // 删除期间对话框自己转圈，这里只负责发请求和报错。
                                try {
                                  final Response<dynamic> resp = await api
                                      .v1TransactionsIdDelete(id: item.id);
                                  if (!resp.isSuccessful) {
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        SnackBar(
                                          content: Text(apiErrorText(resp)),
                                          behavior: SnackBarBehavior.floating,
                                        ),
                                      );
                                    }
                                    return false;
                                  }
                                  return true;
                                } catch (e) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(exceptionText(e)),
                                        behavior: SnackBarBehavior.floating,
                                      ),
                                    );
                                  }
                                  return false;
                                }
                              },
                            ),
                      );
                      if (!(ok ?? false)) {
                        return;
                      }

                      _txSum = TransactionSum();
                      _txSumUsed.clear();
                      if (context.mounted) {
                        context.read<FireflyService>().transStock!.clear();
                      }
                      setState(() {
                        _lastCalculatedBalance = null;
                        _pagingState = _pagingState.reset();
                      });
                    },
                    child: Row(
                      children: <Widget>[
                        const Icon(Icons.delete),
                        const SizedBox(width: 12),
                        Text(
                          MaterialLocalizations.of(context).deleteButtonTooltip,
                        ),
                      ],
                    ),
                  ),
                ],
                clipBehavior: .hardEdge,
              );
              if (func == null) {
                return;
              }
              func();
            },
            child: ListTile(
              onTap: () {
                if (_selectionMode) {
                  _toggleSelection(item);
                } else {
                  openContainer();
                }
              },
              leading: _selectionMode
                  ? Checkbox(
                      value: _selectedIds.contains(item.id),
                      onChanged: (bool? _) => _toggleSelection(item),
                    )
                  : CircleAvatar(
                      foregroundColor: Colors.white,
                      backgroundColor: context.transactionColor(
                        transactions.first.type,
                      ),
                      child: Icon(transactions.first.type.icon),
                    ),
              title: Row(
                crossAxisAlignment: .start,
                children: <Widget>[
                  // Front part
                  Expanded(
                    child: Text(title, maxLines: 1, overflow: .ellipsis),
                  ),
                  const SizedBox(width: 8),
                  // Trailing part
                  RichText(
                    textAlign: .end,
                    maxLines: 1,
                    text: TextSpan(
                      style: Theme.of(context).textTheme.bodyMedium,
                      children: <InlineSpan>[
                        if (foreignText.isNotEmpty)
                          TextSpan(
                            text: foreignText,
                            style: Theme.of(context).textTheme.bodySmall!
                                .copyWith(
                                  color: Theme.of(context)
                                      .extension<TransactionColors>()!
                                      .transferColor,
                                  fontFeatures: const <FontFeature>[
                                    .tabularFigures(),
                                  ],
                                ),
                          ),
                        TextSpan(
                          text: currency.fmt(amount),
                          style: Theme.of(context).textTheme.titleMedium!
                              .copyWith(
                                color:
                                    transactions.first.type != .reconciliation
                                    ? context.transactionColor(
                                        transactions.first.type,
                                      )
                                    : (transactions.first.sourceType ==
                                          .reconciliationAccount)
                                    ? Theme.of(context)
                                          .extension<TransactionColors>()!
                                          .positiveColor
                                    : Theme.of(context)
                                          .extension<TransactionColors>()!
                                          .negativeColor,
                                fontFeatures: const <FontFeature>[
                                  .tabularFigures(),
                                ],
                              ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              subtitle: Column(
                crossAxisAlignment: .start,
                children: <Widget>[
                  Row(
                    crossAxisAlignment: .start,
                    children: <Widget>[
                      // Front part
                      Expanded(
                        child: RichText(
                          overflow: .ellipsis,
                          maxLines: 2,
                          text: TextSpan(
                            style: Theme.of(context).textTheme.bodyMedium,
                            children: subtitle,
                          ),
                        ),
                      ),
                      // Trailing part
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: MediaQuery.of(context).size.width * 0.4,
                        ),
                        child: RichText(
                          textAlign: .end,
                          maxLines: 1,
                          overflow: .ellipsis,
                          text: TextSpan(
                            style: Theme.of(context).textTheme.bodyMedium,
                            children: <InlineSpan>[
                              if (reconciled)
                                const WidgetSpan(
                                  baseline: .ideographic,
                                  alignment: .middle,
                                  child: Padding(
                                    padding: .only(right: 2),
                                    child: Icon(Icons.check),
                                  ),
                                ),
                              if (_filters.account != null)
                                TextSpan(
                                  text: accountCurrency.fmt(balance),
                                  style: Theme.of(context).textTheme.bodyMedium!
                                      .copyWith(
                                        fontFeatures: const <FontFeature>[
                                          .tabularFigures(),
                                        ],
                                      ),
                                ),
                              if (_filters.account == null)
                                TextSpan(
                                  text: switch (transactions.first.type) {
                                    .deposit => destinationName,
                                    .openingBalance => "",
                                    .reconciliation => "",
                                    _ => sourceName,
                                  },
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (!context.watch<SettingsProvider>().hideTags &&
                      tags.isNotEmpty) ...<Widget>[
                    Wrap(
                      children: tags
                          .map(
                            (String tag) => Card(
                              child: Padding(
                                padding: const .all(6.0),
                                child: Row(
                                  mainAxisSize: .min,
                                  children: <Widget>[
                                    const Icon(Icons.label_outline, size: 16),
                                    const SizedBox(width: 5),
                                    Flexible(
                                      child: RichText(
                                        overflow: .fade,
                                        text: TextSpan(
                                          style: Theme.of(
                                            context,
                                          ).textTheme.bodyMedium,
                                          text: tag,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  ],
                ],
              ),
              isThreeLine: true,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(context.rCard),
              ),
            ),
          ),
      onClosed: (bool? refresh) async {
        if (_filters.account != null) {
          // Reset last balance calculated
          final FireflyIii api = context.read<FireflyService>().api;
          // Retrieve the account to get the current balance
          final Response<AccountSingle> respAccount = await api.v1AccountsIdGet(
            id: _filters.account!.id,
          );
          apiThrowErrorIfEmpty(respAccount, mounted ? context : null);
          final AccountRead account = respAccount.body!.data;
          _lastCalculatedBalance =
              double.tryParse(account.attributes.currentBalance!) ?? 0.0;
          // If the account is a revenue/expense account, we need to invert the balance
          if (_isRevenueOrExpense(account.attributes.type)) {
            _lastCalculatedBalance = _lastCalculatedBalance != null
                ? _lastCalculatedBalance! * -1
                : 0;
          }
        }

        if (refresh ?? false == true) {
          _txSum = TransactionSum();
          _txSumUsed.clear();
          if (context.mounted) {
            context.read<FireflyService>().transStock!.clear();
          }
        }
        setState(() {
          _lastCalculatedBalance = null;
          _pagingState = _pagingState.reset();
        });
      },
    );

    // Date
    final DateTime date = _tzHandler.sTime(transactions.first.date).toLocal();
    // 是否显示日期分隔条完全由 _recomputeDateHeaders() 预计算好的集合决定，
    // 不再在 build 里维护「上一个日期」，避免构建顺序影响结果。
    if (_dateHeaderIds.contains(item.id)) {
      transactionWidget = Column(
        crossAxisAlignment: .start,
        children: <Widget>[
          Padding(
            padding: const .fromLTRB(16, 16, 0, 6),
            child: Text(
              DateFormat.yMMMMEEEEd().format(date),
              style: TextStyle(
                fontSize: 13,
                height: 18 / 13,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.2,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          transactionWidget,
        ],
      );
    }

    return transactionWidget;
  }
}

/// 批量改分类用的分类选择对话框。
///
/// 拉取全部分类（按名称排序），点击即选中并返回；也可输入过滤。
class _CategoryPickerDialog extends StatefulWidget {
  const _CategoryPickerDialog({required this.api});

  final FireflyIii api;

  @override
  State<_CategoryPickerDialog> createState() => _CategoryPickerDialogState();
}

class _CategoryPickerDialogState extends State<_CategoryPickerDialog> {
  final Logger log = Logger("Pages.Home.Transaction.CategoryPicker");

  late Future<List<AutocompleteCategory>> _categoriesFuture;

  @override
  void initState() {
    super.initState();
    _categoriesFuture = _fetch();
  }

  Future<List<AutocompleteCategory>> _fetch() async {
    final Response<AutocompleteCategoryArray> resp = await widget.api
        .v1AutocompleteCategoriesGet(limit: 200);
    if (!resp.isSuccessful || resp.body == null) {
      throw Exception("Failed to load categories: ${resp.error}");
    }
    final List<AutocompleteCategory> list = resp.body!.toList();
    list.sort(
      (AutocompleteCategory a, AutocompleteCategory b) =>
          a.name.compareTo(b.name),
    );
    return list;
  }

  @override
  Widget build(BuildContext context) {
    return SimpleDialog(
      title: Text(S.of(context).transactionBatchEditCategory),
      clipBehavior: .hardEdge,
      children: <Widget>[
        SizedBox(
          width: double.maxFinite,
          height: MediaQuery.of(context).size.height * 0.6,
          child: FutureBuilder<List<AutocompleteCategory>>(
            future: _categoriesFuture,
            builder:
                (
                  BuildContext context,
                  AsyncSnapshot<List<AutocompleteCategory>> snapshot,
                ) {
                  if (snapshot.connectionState == .waiting) {
                    return const Center(
                      child: CircularProgressIndicator.adaptive(),
                    );
                  }
                  if (snapshot.hasError || !snapshot.hasData) {
                    return Center(child: Text(S.of(context).generalError));
                  }
                  return ListView.builder(
                    itemCount: snapshot.data!.length,
                    itemBuilder: (BuildContext context, int index) {
                      final AutocompleteCategory cat = snapshot.data![index];
                      return ListTile(
                        title: Text(cat.name),
                        onTap: () => Navigator.of(context).pop(cat),
                      );
                    },
                  );
                },
          ),
        ),
      ],
    );
  }
}
