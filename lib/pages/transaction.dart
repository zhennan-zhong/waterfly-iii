import 'dart:async';

import 'package:async/async.dart';
import 'package:chopper/chopper.dart' show Response;
import 'package:flutter/services.dart';
import 'package:flutter_sharing_intent/model/sharing_file.dart';
import 'package:image_picker/image_picker.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:waterflyiii/animations.dart';
import 'package:waterflyiii/auth.dart';
import 'package:waterflyiii/design/tokens.dart';
import 'package:waterflyiii/extensions.dart';
import 'package:waterflyiii/generated/l10n/app_localizations.dart';
import 'package:waterflyiii/generated/swagger_fireflyiii_api/firefly_iii.swagger.dart';
import 'package:waterflyiii/layout.dart';
import 'package:waterflyiii/pages/create/form_scaffold.dart';
import 'package:waterflyiii/notificationlistener.dart';
import 'package:waterflyiii/notifications/application/processing/prompted_transaction_resource_hydrator.dart';
import 'package:waterflyiii/notifications/application/processing/notification_transaction_intent_adapter.dart';
import 'package:waterflyiii/notifications/application/resources/firefly_currency_resolver.dart';
import 'package:waterflyiii/notifications/application/resources/firefly_resource_label_resolver.dart';
import 'package:waterflyiii/notifications/domain/planning/transaction_intent.dart';
import 'package:waterflyiii/notifications/domain/transactions/transaction_field.dart';
import 'package:waterflyiii/notifications/domain/transactions/transaction_patch.dart';
import 'package:waterflyiii/pages/navigation.dart';
import 'package:waterflyiii/pages/transaction/dialogs/delete.dart';
import 'package:waterflyiii/pages/transaction/headersection.dart';
import 'package:waterflyiii/pages/transaction/splitcard.dart';
import 'package:waterflyiii/pages/transaction/state.dart';
import 'package:waterflyiii/pages/transaction/tags.dart';
import 'package:waterflyiii/settings.dart';
import 'package:waterflyiii/stock.dart';
import 'package:waterflyiii/timezonehandler.dart';
import 'package:waterflyiii/widgets/autocompletetext.dart';

final Logger log = Logger("Pages.Transaction");

bool _savingInProgress = false;

class _NotificationAccountResolutionException implements Exception {
  const _NotificationAccountResolutionException(this.message);

  final String message;

  @override
  String toString() => message;
}

class TransactionPage extends StatefulWidget {
  const TransactionPage({
    super.key,
    this.transaction,
    this.notification,
    this.files,
    this.clone = false,
    this.accountId,
  });

  final TransactionRead? transaction;
  final NotificationTransaction? notification;
  final List<SharedFile>? files;
  final bool clone;
  final String? accountId;

  @override
  State<TransactionPage> createState() => _TransactionPageState();
}

class _TransactionPageState extends State<TransactionPage>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  final Logger log = Logger("Pages.Transaction.Page");

  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TransactionState _tx;

  late TransactionTypeProperty _lastTXType;
  late TimeZoneHandler _tzHandler;

  // Common fields
  final TextEditingController _commonSourceTC = TextEditingController();
  final FocusNode _commonSourceFN = FocusNode();
  final TextEditingController _commonDestinationTC = TextEditingController();
  final FocusNode _commonDestinationFN = FocusNode();

  // Magic moving!
  // https://m3.material.io/styles/motion/easing-and-duration/applying-easing-and-duration
  final List<AnimationController> _cardsAnimationController =
      <AnimationController>[];
  final List<Animation<double>> _cardsAnimation = <Animation<double>>[];

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);

    _tzHandler = context.read<FireflyService>().tzHandler;
    // opening an existing transaction, extract information
    if (widget.transaction != null) {
      _tx = .fromExisting(widget.transaction!, _tzHandler, clone: widget.clone);
      _tx.updateAmount();
      // Card Animations
      for (int i = 0; i < _tx.splits.length; i++) {
        _cardsAnimationController.add(
          AnimationController(
            // height 1 = visible - enter = fwd (0->1), exit = reverse (1->0)
            value: 1.0,
            duration: animDurationEmphasizedDecelerate,
            reverseDuration: animDurationEmphasizedDecelerate,
            vsync: this,
          ),
        );
        final int i = _cardsAnimationController.length - 1;
        _cardsAnimationController.last.addStatusListener(
          (AnimationStatus status) => deleteCardAnimated(i)(status),
        );
        _cardsAnimation.add(
          CurvedAnimation(
            parent: _cardsAnimationController.last,
            curve: animCurveEmphasizedDecelerate,
            reverseCurve: animCurveEmphasizedAccelerate,
          ),
        );
      }
      if (_tx.attachments == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          updateAttachmentCount();
        });
      }
    } else {
      // New transaction
      _tx = TransactionState(context.read<FireflyService>().defaultCurrency);
      splitTransactionAdd();

      if (widget.notification != null) {
        _tx.date = _tzHandler
            .notificationTXTime(widget.notification!.date)
            .toLocal();
      } else {
        _tx.date = _tzHandler.newTXTime().toLocal();
      }

      final List<String> autoTags = context.read<SettingsProvider>().autoTagAll;
      for (String s in autoTags) {
        _tx.splits.first.tags.add(s);
      }

      WidgetsBinding.instance.addPostFrameCallback((_) async {
        _tx.splits.first.titleFN.requestFocus();
        if (widget.notification != null) {
          try {
            await _applyNotificationIntent(
              widget.notification!.intent,
              widget.notification!.date,
            );
          } catch (error, stackTrace) {
            log.severe(
              "Failed to resolve notification transaction resources",
              error,
              stackTrace,
            );
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(error.toString()), behavior: .floating),
              );
            }
          }
          if (mounted) {
            final List<String> autoTagsNL = context
                .read<SettingsProvider>()
                .autoTagNL;
            for (String s in autoTagsNL) {
              _tx.splits.first.tags.add(s);
            }
          }
        }

        // Created from account screen, set account already
        if (widget.accountId != null && mounted) {
          final FireflyIii api = context.read<FireflyService>().api;
          final Response<AccountSingle> response = await api.v1AccountsIdGet(
            id: widget.accountId,
          );
          if (response.isSuccessful && response.body != null) {
            final AccountRead acc = response.body!.data;
            final AutocompleteAccount option = AutocompleteAccount(
              id: acc.id,
              name: acc.attributes.name,
              nameWithBalance: acc.attributes.name,
              type: AccountTypeProperty.assetAccount.value!,
              currencyId: acc.attributes.currencyId ?? "",
              currencyName: acc.attributes.currencyName ?? "",
              currencyCode: acc.attributes.currencyCode ?? "",
              currencySymbol: acc.attributes.currencySymbol ?? "",
              currencyDecimalPlaces: acc.attributes.currencyDecimalPlaces ?? 2,
            );
            _tx.selectSourceAccount(option);
          } else {
            log.warning("api account fetch failed");
          }
        }
        // Created from a file share to app
        if (widget.files != null && widget.files!.isNotEmpty) {
          for (SharedFile file in widget.files!) {
            if (file.value == null || file.value!.isEmpty) {
              continue;
            }
            final XFile xfile = XFile(file.value!);
            _tx.addAttachment(
              AttachmentRead(
                type: "attachments",
                id: _tx.attachments!.length.toString(),
                attributes: AttachmentProperties(
                  attachableType: .transactionjournal,
                  attachableId: "FAKE",
                  filename: xfile.name,
                  uploadUrl: xfile.path,
                  size: await xfile.length(),
                ),
                links: const ObjectLink(),
              ),
            );
          }
        }
        unawaited(onTXChanged());
      });
    }

    _lastTXType = _tx.type;
    _tx.addListener(onTXChanged);
    onTXChanged();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _commonSourceTC.dispose();
    _commonSourceFN.dispose();
    _commonDestinationTC.dispose();
    _commonDestinationFN.dispose();

    _tx.dispose();
    for (AnimationController a in _cardsAnimationController) {
      a.dispose();
    }

    super.dispose();
  }

  // Opening the notification shade (or any other overlay) takes window focus
  // away from the app, which drops the text field's focus and closes the
  // keyboard. Remember the focused field and restore it afterwards so typing
  // can continue right away (issue #764).
  FocusNode? _focusBeforeInterruption;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final FocusNode? node = _focusBeforeInterruption;
      _focusBeforeInterruption = null;
      if (node == null || node.context == null) return;
      // Focus can be dropped just before or just after the resume callback,
      // so re-check once the current frame has been built.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || node.context == null || node.hasFocus) return;
        final FocusNode? current = FocusManager.instance.primaryFocus;
        if (current != null && current != node && current.hasFocus) return;
        node.requestFocus();
      });
      return;
    }

    final FocusNode? focused = FocusManager.instance.primaryFocus;
    if (focused != null && focused.hasFocus && focused.context != null) {
      _focusBeforeInterruption = focused;
    }
  }

  void Function(AnimationStatus) deleteCardAnimated(int i) {
    return (AnimationStatus status) {
      if (status == .dismissed) {
        splitTransactionRemove(i);
      }
    };
  }

  void splitTransactionAdd() {
    log.fine(() => "splitTransactionAdd()");
    _tx.splitAdd();

    _cardsAnimationController.add(
      AnimationController(
        // height 0 = invisible - enter = fwd (0->1), exit = reverse (1->0)
        value: 0.0,
        duration: animDurationEmphasizedDecelerate,
        reverseDuration: animDurationEmphasizedAccelerate,
        vsync: this,
      ),
    );
    final int i = _cardsAnimationController.length - 1;
    _cardsAnimationController.last.addStatusListener(
      (AnimationStatus status) => deleteCardAnimated(i)(status),
    );
    _cardsAnimation.add(
      CurvedAnimation(
        parent: _cardsAnimationController.last,
        curve: animCurveEmphasizedDecelerate,
        reverseCurve: animCurveEmphasizedAccelerate,
      ),
    );

    log.finer(() => "new split #: ${_tx.splits.length}");

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _cardsAnimationController.last.forward();
    });
  }

  void splitTransactionRemove(int i) {
    log.fine(() => "removing split $i");
    _tx.splitRemove(i);

    _cardsAnimationController.removeAt(i).dispose();
    _cardsAnimation.removeAt(i);

    // Update summary values
    if (!_tx.split) {
      // This is similar to the web interface --> summary text gets deleted when split is removed.
      if (_tx.splits.first.titleTC.text.isNotEmpty) {
        _tx.groupTitleTC.text = _tx.splits.first.titleTC.text;
      }
    }

    // Redo animationcallbacks due to new "i"s
    for (int i = 0; i < _cardsAnimationController.length; i++) {
      // ignore: invalid_use_of_protected_member
      _cardsAnimationController[i].clearStatusListeners();
      _cardsAnimationController[i].addStatusListener(
        (AnimationStatus status) => deleteCardAnimated(i)(status),
      );
    }

    log.finer(() => "remaining split #: ${_tx.splits.length}");
  }

  Future<void> updateAttachmentCount() async {
    log.finest(() => "updateAttachmentCount()");

    try {
      final FireflyIii api = context.read<FireflyService>().api;
      final Response<AttachmentArray> response = await api
          .v1TransactionsIdAttachmentsGet(id: widget.transaction?.id);
      apiThrowErrorIfEmpty(response, mounted ? context : null);

      _tx.attachments = response.body!.data;
    } catch (e, stackTrace) {
      log.severe("Error while fetching attachments from API", e, stackTrace);
    }
  }

  /// 保存按钮的可用条件，和 onPressed 里的校验保持同一套：账户、类型、标题。
  /// 以前按钮一直是实心的，点了才弹 snackbar 说「缺标题」，等于让用户白点一次。
  bool get _canSave {
    if (_savingInProgress) {
      return false;
    }
    if (_tx.ownAccountID == null || _tx.type == .swaggerGeneratedUnknown) {
      return false;
    }
    return _tx.groupTitleTC.text.trim().isNotEmpty ||
        _tx.splits.any(
          (TransactionSplitState split) => split.titleTC.text.trim().isNotEmpty,
        );
  }

  @override
  Widget build(BuildContext context) {
    log.finest(() => "build()");

    final List<Widget> actions = <Widget>[
      if (!_tx.newTX) ...<Widget>[
        TransactionDeleteButton(transactionId: widget.transaction?.id),
        const SizedBox(width: 8),
      ],
      ListenableBuilder(
        listenable: Listenable.merge(<Listenable>[
          _tx.groupTitleTC,
          for (final TransactionSplitState split in _tx.splits) split.titleTC,
        ]),
        builder: (BuildContext context, Widget? _) => FilledButton(
          onPressed: !_canSave
              ? null
              : () async {
                  final ScaffoldMessengerState msg = ScaffoldMessenger.of(
                    context,
                  );
                  final NavigatorState nav = Navigator.of(context);
                  final FireflyIii api = context.read<FireflyService>().api;
                  final AuthUser? user = context.read<FireflyService>().user;
                  final TransStock? stock = context
                      .read<FireflyService>()
                      .transStock;

                  // Sanity checks
                  String? error;

                  if (_tx.ownAccountID == null) {
                    error = S.of(context).transactionErrorNoAssetAccount;
                  }
                  if (_tx.groupTitleTC.text.isEmpty &&
                      _tx.splits.first.titleTC.text.isEmpty) {
                    error = S.of(context).transactionErrorTitle;
                  }
                  if (user == null || stock == null) {
                    error = S.of(context).errorAPIUnavailable;
                  }
                  if (_tx.type == .swaggerGeneratedUnknown) {
                    error = S.of(context).transactionErrorNoAccounts;
                  }
                  if (error != null) {
                    msg.showSnackBar(
                      SnackBar(content: Text(error), behavior: .floating),
                    );
                    return;
                  }
                  // Do stuff
                  setState(() {
                    _savingInProgress = true;
                  });
                  // Fires calculation of text fields
                  FocusScope.of(context).unfocus();

                  late final TransactionRead newTX;

                  try {
                    newTX = await _tx.save(api, user!);
                  } catch (e, stack) {
                    log.severe("Failed to save transaction", e, stack);
                    error = e.toString();
                    if (error.isEmpty) {
                      error = (context.mounted
                          ? S.of(context).errorUnknown
                          : "[nocontext] Unknown error.");
                    }
                    msg.showSnackBar(
                      SnackBar(content: Text(error), behavior: .floating),
                    );
                    setState(() {
                      _savingInProgress = false;
                    });
                    return;
                  }

                  final String? historyEntryId =
                      widget.notification?.historyEntryId;
                  if (historyEntryId != null) {
                    try {
                      final bool linked =
                          await linkNotificationTransactionHistory(
                            historyEntryId: historyEntryId,
                            transactionId: newTX.id,
                          );
                      if (!linked) {
                        log.warning(
                          'Could not link transaction ${newTX.id} to notification history $historyEntryId because the history entry is unavailable.',
                        );
                      }
                    } catch (error, stackTrace) {
                      log.warning(
                        'Could not link transaction ${newTX.id} to notification history $historyEntryId.',
                        error,
                        stackTrace,
                      );
                    }
                  }

                  // Update stock
                  await stock!.setTransaction(newTX);

                  // Done saving
                  setState(() => _savingInProgress = false);

                  if (nav.canPop()) {
                    // Popping true means that the TX list will be refreshed.
                    // This should only happen if:
                    // 1. it is a new transaction
                    // 2. the date has been changed (changing the order of the TX list)
                    nav.pop(
                      widget.transaction == null ||
                          _tx.date !=
                              _tzHandler.sTime(
                                widget
                                    .transaction!
                                    .attributes
                                    .transactions
                                    .first
                                    .date,
                              ),
                    );
                  } else {
                    // Launched from notification
                    // https://stackoverflow.com/questions/45109557/flutter-how-to-programmatically-exit-the-app
                    await SystemChannels.platform.invokeMethod(
                      'SystemNavigator.pop',
                    );
                    await nav.pushReplacement(
                      MaterialPageRoute<bool>(
                        builder: (BuildContext context) => const NavPage(),
                      ),
                    );
                  }
                },
          child: _savingInProgress
              ? const SizedBox(
                  width: 25,
                  height: 25,
                  child: CircularProgressIndicator(strokeWidth: 3),
                )
              : Text(MaterialLocalizations.of(context).saveButtonLabel),
        ),
      ),
      const SizedBox(width: 16),
    ];
    final Widget body = PopScope(
      canPop: !_savingInProgress,
      child: Form(
        key: _formKey,
        child: ListView(
          shrinkWrap: true,
          scrollCacheExtent: const .pixels(10000),
          padding: const .symmetric(horizontal: 24, vertical: 16),
          children: _transactionDetailBuilder(context),
        ),
      ),
    );
    if (context.read<LayoutProvider>().currentSize >= .expanded &&
        _tx.newTX &&
        !widget.clone) {
      // Via FAB opened in a dialog
      return body;
    } else {
      return Scaffold(
        appBar: AppBar(
          title: Text(
            _tx.newTX
                ? S.of(context).transactionTitleAdd
                : S.of(context).transactionTitleEdit,
          ),
          actions: actions,
        ),
        body: body,
      );
    }
  }

  List<Widget> _transactionDetailBuilder(BuildContext context) {
    log.fine(() => "transactionDetailBuilder()");
    log.finer(() => "splits: ${_tx.splits.length}, split? ${_tx.split}");

    final List<Widget> childs = <Widget>[];
    const Widget hDivider = SizedBox(height: 16);

    CancelableOperation<Response<AutocompleteAccountArray>>? fetchOpSource;
    CancelableOperation<Response<AutocompleteAccountArray>>? fetchOpDestination;

    // Title + Amount
    childs.add(
      TransactionHeaderSection(
        tx: _tx,
        totalAmountTC: _tx.totalAmountTC,
        totalAmountFN: _tx.totalAmountFN,
        saving: _savingInProgress,
        readOnly: _tx.reconciled && _tx.initiallyReconciled,
      ),
    );
    childs.add(hDivider);

    // 账户区：源 / 目标。
    // 两张字段收进同一张卡、各占一行，与下方「明细组」同为行形态 ——
    // 原先是「金额卡 → 两张裸填充框 → 明细卡」，页面上同时出现卡片、裸框、
    // 行三种层级，读起来没有结构。顺带 2×64+16=144dp 收到 2×52=104dp。
    childs.add(
      Card(
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _accountRow(
              context,
              icon: Icons.logout,
              child: AutoCompleteText<AutocompleteAccount>(
                flat: true,
                labelText: S.of(context).generalSourceAccount,
                labelIcon: Icons.logout,
                textController: _commonSourceTC,
                focusNode: _commonSourceFN,
                errorIconOnly: true,
                onChanged: (String val) {
                  _tx.setSourceAccount(val);
                },
                onSelected: (AutocompleteAccount option) {
                  _tx.selectSourceAccount(option);
                },
                displayStringForOption: (AutocompleteAccount option) =>
                    option.name,
                optionsBuilder: (TextEditingValue textEditingValue) async {
                  try {
                    unawaited(fetchOpSource?.cancel());

                    final FireflyIii api = context.read<FireflyService>().api;
                    fetchOpSource =
                        CancelableOperation<
                          Response<AutocompleteAccountArray>
                        >.fromFuture(
                          api.v1AutocompleteAccountsGet(
                            query: textEditingValue.text,
                            types: _tx.destinationAccountType
                                .allowedOpposingTypes(false),
                          ),
                        );
                    final Response<AutocompleteAccountArray>? response =
                        await fetchOpSource?.valueOrCancellation();
                    if (response == null) {
                      // Cancelled
                      return const Iterable<AutocompleteAccount>.empty();
                    }
                    apiThrowErrorIfEmpty(response, mounted ? context : null);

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
                disabled:
                    _savingInProgress ||
                    (_tx.reconciled && _tx.initiallyReconciled) ||
                    _commonSourceTC.text ==
                        "<${S.of(context).generalMultiple}>",
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(left: 48),
              child: Container(height: 1, color: context.cHairline),
            ),
            _accountRow(
              context,
              icon: Icons.login,
              child: AutoCompleteText<AutocompleteAccount>(
                flat: true,
                labelText: S.of(context).generalDestinationAccount,
                labelIcon: Icons.login,
                textController: _commonDestinationTC,
                focusNode: _commonDestinationFN,
                onChanged: (String val) {
                  _tx.setDestinationAccount(val);
                },
                errorIconOnly: true,
                displayStringForOption: (AutocompleteAccount option) =>
                    option.name,
                onSelected: (AutocompleteAccount option) {
                  _tx.selectDestinationAccount(option);
                },
                optionsBuilder: (TextEditingValue textEditingValue) async {
                  try {
                    unawaited(fetchOpDestination?.cancel());

                    final FireflyIii api = context.read<FireflyService>().api;
                    fetchOpDestination =
                        CancelableOperation<
                          Response<AutocompleteAccountArray>
                        >.fromFuture(
                          api.v1AutocompleteAccountsGet(
                            query: textEditingValue.text,
                            types: _tx.sourceAccountType.allowedOpposingTypes(
                              true,
                            ),
                          ),
                        );
                    final Response<AutocompleteAccountArray>? response =
                        await fetchOpDestination?.valueOrCancellation();
                    if (response == null) {
                      // Cancelled
                      return const Iterable<AutocompleteAccount>.empty();
                    }
                    apiThrowErrorIfEmpty(response, mounted ? context : null);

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
                disabled:
                    _savingInProgress ||
                    (_tx.reconciled && _tx.initiallyReconciled) ||
                    _commonDestinationTC.text ==
                        "<${S.of(context).generalMultiple}>",
              ),
            ),
          ],
        ),
      ),
    );

    // 卡片之间统一 16dp：原来「金额卡 → 账户卡」是 16，
    // 「账户卡 → 明细卡」却是 0（两张卡直接贴边），同一列出现两种节奏。
    childs.add(hDivider);

    // Cards with (Split Title), Category, (Split Amount), Tags, Notes
    for (int i = 0; i < _tx.splits.length; i++) {
      if (i > 0) {
        childs.add(hDivider);
      }
      childs.add(
        SizeTransition(
          sizeFactor: _cardsAnimation[i],
          axis: .vertical,
          child: _buildSplitWidget(context, i),
        ),
      );
    }
    childs.add(hDivider);
    // 拆分交易：从底部大蓝按钮降级为列表末行的文字入口。
    // 它是动作而不是字段，混进卡片里会被读成又一项属性；做成整行可点即可。
    childs.add(
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: _savingInProgress
              ? null
              : () => _tx.reconciled && _tx.initiallyReconciled
                    ? null
                    : splitTransactionAdd(),
          icon: const Icon(Icons.call_split, size: 18),
          label: Text(S.of(context).transactionSplitAdd),
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            foregroundColor: Theme.of(context).colorScheme.primary,
            textStyle: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ),
    );

    return childs;
  }

  Future<void> onTXChanged() async {
    log.finest(() => "onTXChanged()");

    _commonSourceTC.text = _tx.hasCommonSourceAccount
        ? _tx.splits.first.sourceAccountTC.text
        : "<${S.of(context).generalMultiple}>";

    _commonDestinationTC.text = _tx.hasCommonDestinationAccount
        ? _tx.splits.first.destinationAccountTC.text
        : "<${S.of(context).generalMultiple}>";

    if (_tx.type != _lastTXType) {
      await handleTXTypeChange();
      _lastTXType = _tx.type;
    }

    setState(() {});
  }

  Future<void> handleTXTypeChange() async {
    // 类型徽章现在常驻在头部卡片左上角，不再需要「短暂展开」的动画状态，
    // 这里只负责让页面按新类型重绘一次。
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _applyNotificationIntent(
    TransactionIntent intent,
    DateTime receivedAt,
  ) async {
    final PromptedTransactionResources resources =
        await PromptedTransactionResourceHydrator(
          labelResolver: context.read<FireflyResourceLabelResolver>(),
          currencyResolver: context.read<FireflyCurrencyResolver>(),
        ).hydrate(intent.patch);
    if (!mounted) return;
    final TransactionPatch patch = resources.patch;
    final TransactionSplitState split = _tx.splits.first;
    final String? sourceId = patch.values[TransactionField.sourceAccount];
    final String? destinationId =
        patch.values[TransactionField.destinationAccount];

    _tx.type = TransactionTypeProperty.swaggerGeneratedUnknown;
    _tx.sourceAccountType = AccountTypeProperty.swaggerGeneratedUnknown;
    _tx.destinationAccountType = AccountTypeProperty.swaggerGeneratedUnknown;
    _tx.ownAccountID = null;
    split.sourceAccountTC.text =
        patch.resourceReferences[TransactionField.sourceAccount]?.id ??
        patch.displayValue(TransactionField.sourceAccount);
    split.destinationAccountTC.text =
        patch.resourceReferences[TransactionField.destinationAccount]?.id ??
        patch.displayValue(TransactionField.destinationAccount);
    split.titleTC.text = patch.values[TransactionField.title] ?? '';
    split.noteTC.text = patch.values[TransactionField.notes] ?? '';
    final String? categoryId =
        patch.resourceReferences[TransactionField.category]?.id;
    if (categoryId == null) {
      split.categoryTC.text = patch.displayValue(TransactionField.category);
    } else {
      split.setCategoryResource(
        id: categoryId,
        name: patch.displayValue(TransactionField.category),
      );
    }
    split.tags = Tags(<String>[
      ...patch.tags,
      if (patch.displayValue(TransactionField.tag).trim().isNotEmpty)
        patch.displayValue(TransactionField.tag).trim(),
    ]);

    final double? amount = double.tryParse(
      (patch.values[TransactionField.amount] ?? '').replaceAll(',', '.'),
    );
    if (amount != null) {
      split.localAmount = amount;
      split.localAmountUpdateText();
    }

    final DateTime date = NotificationTransactionIntentAdapter.transactionDate(
      patch,
      fallbackDate: receivedAt,
    );
    _tx.date = _tzHandler.notificationTXTime(date).toLocal();

    final String? billId = patch.values[TransactionField.subscription];
    if (billId != null) {
      split.bill = BillRead(
        type: 'bill',
        id: billId,
        attributes: BillProperties(
          name: patch.displayValue(TransactionField.subscription),
          amountMin: '',
          amountMax: '',
          date: receivedAt,
          repeatFreq: BillRepeatFrequency.swaggerGeneratedUnknown,
        ),
      );
    }

    final String? piggyBankId = patch.values[TransactionField.piggyBank];
    if (piggyBankId != null) {
      split.piggy = PiggyBankRead(
        type: 'piggybank',
        id: piggyBankId,
        attributes: PiggyBankProperties(
          name: patch.displayValue(TransactionField.piggyBank),
        ),
        links: const ObjectLink(),
      );
    }

    final FireflyIii api = context.read<FireflyService>().api;
    if (sourceId != null) {
      final AutocompleteAccount? sourceAccount =
          await _resolveNotificationAccount(
            api,
            value: sourceId,
            displayName:
                patch.resourceReferences[TransactionField.sourceAccount]?.id ??
                patch.displayValue(TransactionField.sourceAccount),
            isResourceReference: patch.resourceReferences.containsKey(
              TransactionField.sourceAccount,
            ),
          );
      if (sourceAccount != null) {
        _tx.selectSourceAccount(sourceAccount);
      }
    }
    if (destinationId != null) {
      final AutocompleteAccount?
      destinationAccount = await _resolveNotificationAccount(
        api,
        value: destinationId,
        displayName:
            patch.resourceReferences[TransactionField.destinationAccount]?.id ??
            patch.displayValue(TransactionField.destinationAccount),
        isResourceReference: patch.resourceReferences.containsKey(
          TransactionField.destinationAccount,
        ),
      );
      if (destinationAccount != null) {
        _tx.selectDestinationAccount(destinationAccount);
      }
    }

    final String? currencyId = patch.values[TransactionField.currency];
    if (currencyId != null) {
      final FireflyCurrency? currency = resources.currency;
      final String code =
          currency?.code ?? patch.displayValue(TransactionField.currency);
      _tx.localCurrency = CurrencyRead(
        type: 'currencies',
        id: currencyId,
        attributes: CurrencyProperties(
          code: code,
          name: currency?.name ?? patch.displayValue(TransactionField.currency),
          symbol: currency?.symbol ?? code,
          decimalPlaces:
              currency?.decimalPlaces ??
              _tx.localCurrency.attributes.decimalPlaces,
        ),
      );
      _tx.includeCurrencyInStore = true;
      split.localAmountUpdateText();
    }
  }

  Future<AutocompleteAccount?> _resolveNotificationAccount(
    FireflyIii api, {
    required String value,
    required String displayName,
    required bool isResourceReference,
  }) async {
    final String unavailableMessage = S
        .of(context)
        .notificationsTransactionAccountUnavailable(displayName);
    String query = displayName;
    if (isResourceReference) {
      final Response<AccountSingle> accountResponse = await api.v1AccountsIdGet(
        id: value,
      );
      apiThrowErrorIfEmpty(accountResponse, mounted ? context : null);
      query = accountResponse.body!.data.attributes.name;
    }
    final Response<AutocompleteAccountArray> response = await api
        .v1AutocompleteAccountsGet(query: query);
    apiThrowErrorIfEmpty(response, mounted ? context : null);
    for (final AutocompleteAccount account in response.body!) {
      final bool matches = isResourceReference
          ? account.id == value
          : account.name.toLowerCase() == value.toLowerCase();
      if (matches) return account;
    }
    if (!isResourceReference) return null;
    throw _NotificationAccountResolutionException(unavailableMessage);
  }

  /// 账户行：左图标 20 + 内容，行高与「明细组」完全一致。
  Widget _accountRow(
    BuildContext context, {
    required IconData icon,
    required Widget child,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Row(
          children: <Widget>[
            Icon(icon, size: 20, color: context.cInkTertiary),
            const SizedBox(width: 12),
            Expanded(child: child),
          ],
        ),
      ),
    );
  }

  Widget _buildSplitWidget(BuildContext context, int i) {
    return TransactionSplitCard(
      index: i,
      readOnly: _tx.reconciled && _tx.initiallyReconciled,
      saving: _savingInProgress,
      split: _tx.splits[i],
      tx: _tx,
      onDelete: _cardsAnimationController[i].reverse,
    );
  }
}

class TransactionDeleteButton extends StatelessWidget {
  const TransactionDeleteButton({super.key, required this.transactionId});

  final String? transactionId;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: const Icon(Icons.delete),
      tooltip: MaterialLocalizations.of(context).deleteButtonTooltip,
      onPressed: _savingInProgress
          ? null
          : () async {
              final FireflyIii api = context.read<FireflyService>().api;
              final NavigatorState nav = Navigator.of(context);
              final bool? ok = await showDialog<bool>(
                context: context,
                builder: (BuildContext context) => DeletionConfirmDialog(
                  // 对话框负责转圈，删完才关；失败不退出编辑页。
                  onConfirm: () async {
                    try {
                      final Response<dynamic> resp = await api
                          .v1TransactionsIdDelete(id: transactionId);
                      if (!resp.isSuccessful) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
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
              if (ok ?? false) {
                nav.pop(true);
              }
            },
    );
  }
}

class TransactionNote extends StatelessWidget {
  const TransactionNote({super.key, required this.textController});

  final TextEditingController textController;

  @override
  Widget build(BuildContext context) {
    final Logger log = Logger("Pages.Transaction.Note");

    log.finest(() => "build()");
    // 备注不再是独立填充框：它已经是「明细组」里的一行，
    // 由外层行提供图标与分隔线，这里只负责一段可换行的正文。
    return TextFormField(
      enabled: !_savingInProgress,
      controller: textController,
      maxLines: null,
      minLines: 1,
      style: context.rowValueStyle(),
      decoration: InputDecoration(
        isDense: true,
        filled: false,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        disabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        hintText: S.of(context).transactionFormLabelNotes,
        hintStyle: context.rowValueStyle(color: context.cInkDisabled),
      ),
    );
  }
}

class TransactionCategory extends StatelessWidget {
  const TransactionCategory({
    super.key,
    required this.textController,
    required this.focusNode,
  });

  final TextEditingController textController;
  final FocusNode focusNode;

  @override
  Widget build(BuildContext context) {
    final Logger log = Logger("Pages.Transaction.Category");

    CancelableOperation<Response<AutocompleteCategoryArray>>? fetchOp;

    log.finest(() => "build()");
    return AutoCompleteText<String>(
      flat: true,
      disabled: _savingInProgress,
      labelText: S.of(context).generalCategory,
      labelIcon: Icons.assignment,
      textController: textController,
      focusNode: focusNode,
      optionsBuilder: (TextEditingValue textEditingValue) async {
        try {
          unawaited(fetchOp?.cancel());

          final FireflyIii api = context.read<FireflyService>().api;
          fetchOp =
              CancelableOperation<
                Response<AutocompleteCategoryArray>
              >.fromFuture(
                api.v1AutocompleteCategoriesGet(query: textEditingValue.text),
              );
          final Response<AutocompleteCategoryArray>? response = await fetchOp
              ?.valueOrCancellation();
          if (response == null) {
            // Cancelled
            return const Iterable<String>.empty();
          }
          apiThrowErrorIfEmpty(response, context.mounted ? context : null);

          return response.body!.map((AutocompleteCategory e) => e.name);
        } catch (e, stackTrace) {
          log.severe(
            "Error while fetching autocomplete from API",
            e,
            stackTrace,
          );
          return const Iterable<String>.empty();
        }
      },
    );
  }
}

class TransactionBudget extends StatefulWidget {
  const TransactionBudget({
    super.key,
    required this.textController,
    required this.focusNode,
  });

  final TextEditingController textController;
  final FocusNode focusNode;

  @override
  State<TransactionBudget> createState() => _TransactionBudgetState();
}

class _TransactionBudgetState extends State<TransactionBudget> {
  final Logger log = Logger("Pages.Transaction.Budget");

  // Initial string is empty, as we expect it to be ok
  // (either empty or loaded from db)
  String? _budgetId = "";

  @override
  void initState() {
    super.initState();

    widget.focusNode.addListener(() async {
      if (widget.focusNode.hasFocus) {
        return;
      }
      if (widget.textController.text.isEmpty) {
        setState(() {
          _budgetId = "";
        });
        return;
      }
      try {
        final FireflyIii api = context.read<FireflyService>().api;
        final Response<AutocompleteBudgetArray> response = await api
            .v1AutocompleteBudgetsGet(query: widget.textController.text);
        apiThrowErrorIfEmpty(response, mounted ? context : null);

        if (mounted) {
          if (response.body!.isEmpty ||
              (response.body!.length > 1 &&
                  response.body!.first.name != widget.textController.text)) {
            setState(() {
              _budgetId = null;
            });
          } else {
            widget.textController.text = response.body!.first.name;
            setState(() {
              _budgetId = response.body!.first.id;
            });
          }
        }
      } catch (e, stackTrace) {
        log.severe("Error while fetching autocomplete from API", e, stackTrace);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    CancelableOperation<Response<AutocompleteBudgetArray>>? fetchOp;

    log.finest(() => "build()");
    return AutoCompleteText<AutocompleteBudget>(
      flat: true,
      disabled: _savingInProgress,
      labelText: S.of(context).generalBudget,
      labelIcon: Icons.payments,
      textController: widget.textController,
      focusNode: widget.focusNode,
      errorText: _budgetId == null
          ? S.of(context).transactionErrorInvalidBudget
          : null,
      errorIconOnly: true,
      displayStringForOption: (AutocompleteBudget option) => option.name,
      onSelected: (AutocompleteBudget option) {
        setState(() {
          _budgetId = option.id;
        });
      },
      optionsBuilder: (TextEditingValue textEditingValue) async {
        try {
          unawaited(fetchOp?.cancel());

          final FireflyIii api = context.read<FireflyService>().api;
          fetchOp =
              CancelableOperation<Response<AutocompleteBudgetArray>>.fromFuture(
                api.v1AutocompleteBudgetsGet(query: textEditingValue.text),
              );
          final Response<AutocompleteBudgetArray>? response = await fetchOp
              ?.valueOrCancellation();
          if (response == null) {
            // Cancelled
            return const Iterable<AutocompleteBudget>.empty();
          }
          apiThrowErrorIfEmpty(response, mounted ? context : null);

          return response.body!;
        } catch (e, stackTrace) {
          log.severe(
            "Error while fetching autocomplete from API",
            e,
            stackTrace,
          );
          return const Iterable<AutocompleteBudget>.empty();
        }
      },
    );
  }
}
