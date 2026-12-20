import 'package:intl/intl.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:waterflyiii/design/tokens.dart';
import 'package:waterflyiii/extensions.dart';
import 'package:waterflyiii/generated/l10n/app_localizations.dart';
import 'package:waterflyiii/generated/swagger_fireflyiii_api/firefly_iii.swagger.dart';
import 'package:waterflyiii/pages/transaction/attachmentbutton.dart';
import 'package:waterflyiii/pages/transaction/dialogs/attachments.dart';
import 'package:waterflyiii/pages/transaction/state.dart';
import 'package:waterflyiii/theme.dart';
import 'package:waterflyiii/widgets/firefly_transaction_title_autocomplete.dart';
import 'package:waterflyiii/widgets/input_number.dart';

final Logger log = Logger("Pages.Transaction.TransactionHeaderSection");

/// 交易页头部：一张卡里放三件事 —— 这笔是什么（类型）、多少钱（主角）、
/// 什么时候（日期时间合并为一行）。
///
/// 与原实现的差别：
/// 1. 金额从「和备注同级的输入框」变成 44/52 的居中大数字，全页唯一的视觉量级；
/// 2. 日期和时间原来各占一个描边大框，现在合并成一行只读值，点击先选日期再选时间；
/// 3. 类型不再是浮在账户字段上的悬浮徽章，改成卡片左上角的小胶囊（只读，由账户推导）。
class TransactionHeaderSection extends StatefulWidget {
  final TransactionState tx;
  final TextEditingController totalAmountTC;
  final FocusNode totalAmountFN;
  final bool saving;
  final bool readOnly;

  const TransactionHeaderSection({
    super.key,
    required this.tx,
    required this.totalAmountTC,
    required this.totalAmountFN,
    required this.saving,
    required this.readOnly,
  });

  @override
  State<TransactionHeaderSection> createState() =>
      _TransactionHeaderSectionState();
}

class _TransactionHeaderSectionState extends State<TransactionHeaderSection> {
  @override
  Widget build(BuildContext context) {
    log.finest("build()");
    final bool isSplit = widget.tx.split;

    return Container(
      decoration: BoxDecoration(
        color: context.cSurface,
        borderRadius: BorderRadius.circular(context.rCard),
        // 不再描边：下面「账户卡」「明细卡」都是无边框纯白卡，
        // 只有金额卡带一圈细边，同页出现两种卡片形态。
        // 金额卡靠 44sp 数字和留白立住，不靠描边。
      ),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              _typeBadge(context),
              const Spacer(),
              _buildAttachmentButton(context),
            ],
          ),
          const SizedBox(height: 4),
          _buildAmount(context, isSplit),
          const SizedBox(height: 2),
          _buildTitle(context, isSplit),
          Container(height: 1, color: context.cHairline),
          _buildDateTimeRow(context),
        ],
      ),
    );
  }

  // ── 类型胶囊 ─────────────────────────────────────────────
  Widget _typeBadge(BuildContext context) {
    final TransactionTypeProperty type = widget.tx.type;
    if (type == TransactionTypeProperty.swaggerGeneratedUnknown) {
      return const SizedBox(height: 24);
    }
    final Color color = context.transactionColor(type);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(type.verticalIcon, size: 14, color: color),
          const SizedBox(width: 4),
          Text(
            type.friendlyName(context),
            style: TextStyle(
              fontSize: 12,
              height: 16 / 12,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAttachmentButton(BuildContext context) {
    return AttachmentButton(
      attachments: widget.tx.attachments,
      saving: widget.saving,
      plain: true,
      onPressed: () async {
        final List<AttachmentRead> dialogAttachments =
            widget.tx.attachments ?? <AttachmentRead>[];
        await showDialog<List<AttachmentRead>>(
          context: context,
          builder: (BuildContext context) => AttachmentDialog(
            attachments: dialogAttachments,
            transactionId: widget.tx.splits.first.journalID,
          ),
        );
        widget.tx.attachments = dialogAttachments;
      },
    );
  }

  // ── 金额（页面主角）────────────────────────────────────────
  Widget _buildAmount(BuildContext context, bool isSplit) {
    if (widget.tx.splits.isEmpty) {
      return const SizedBox.shrink();
    }

    final TransactionSplitState split = widget.tx.splits.first;
    final TextEditingController controller = isSplit
        ? widget.totalAmountTC
        : split.localAmountTC;
    final bool editable = !isSplit && !widget.saving && !widget.readOnly;
    final CurrencyRead currency = widget.tx.localCurrency;
    final int decimals = currency.attributes.decimalPlaces ?? 2;

    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (BuildContext context, TextEditingValue value, Widget? _) {
        // 数字宽度随内容增长，让 ¥ 始终贴着数字，而不是浮在卡片左边。
        final int len = value.text.isEmpty ? 4 : value.text.length;
        final double fieldWidth = (len * 27.0 + 14).clamp(120.0, 300.0);
        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Text(
                currency.attributes.symbol,
                style: context.currencyStyle(),
              ),
            ),
            const SizedBox(width: 4),
            SizedBox(
              width: fieldWidth,
              child: NumberInput(
                controller: controller,
                decimals: decimals,
                disabled: !editable,
                flat: true,
                textAlign: TextAlign.center,
                style: context.amountStyle(
                  color: isSplit ? context.cInkSecondary : context.cInk,
                ),
                hintText: currency.zero(),
                hintStyle: context.amountStyle(color: context.cInkDisabled),
                onChanged: isSplit
                    ? null
                    : (String val) {
                        log.finest(() => "_buildAmount: onChanged($val)");
                        split.localAmount = double.tryParse(val) ?? 0;
                      },
              ),
            ),
          ],
        );
      },
    );
  }

  // ── 交易名称 ─────────────────────────────────────────────
  Widget _buildTitle(BuildContext context, bool isSplit) {
    // 名称是「金额」下面的一句说明，不是又一张表单：
    // 去掉填充底和浮动标签，只留一行居中的文字，聚焦可见光标。
    final TextStyle titleStyle = TextStyle(
      fontSize: 17,
      height: 24 / 17,
      fontWeight: FontWeight.w500,
      color: isSplit ? context.cInkSecondary : context.cInk,
    );
    if (isSplit) {
      return FireflyTransactionTitleAutocomplete(
        flat: true,
        disabled: widget.saving,
        textAlign: TextAlign.center,
        style: titleStyle,
        labelText: S.of(context).transactionFormLabelTitle,
        textController: widget.tx.groupTitleTC,
        focusNode: widget.tx.groupTitleFN,
      );
    }
    final TransactionSplitState split = widget.tx.splits.first;
    return FireflyTransactionTitleAutocomplete(
      flat: true,
      disabled: widget.saving,
      textAlign: TextAlign.center,
      style: titleStyle,
      labelText: S.of(context).transactionFormLabelTitle,
      textController: split.titleTC,
      focusNode: split.titleFN,
    );
  }

  // ── 日期 + 时间（合并一行）──────────────────────────────────
  Widget _buildDateTimeRow(BuildContext context) {
    // 订阅 dateTC/timeTC：这两个控制器才是日期时间的唯一事实来源，
    // TransactionState.date 的 setter 已经会改写它们的 text 并 notify。
    // 用 ValueListenableBuilder 直接听控制器，改完日期/时间后无需父级
    // setState 也能立刻刷新，彻底摆脱「选完不刷新」这类时序 bug。
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: widget.tx.dateTC,
      builder: (BuildContext context, TextEditingValue _, Widget? _) {
        return ValueListenableBuilder<TextEditingValue>(
          valueListenable: widget.tx.timeTC,
          builder: (BuildContext context, TextEditingValue _, Widget? _) {
            final String date = widget.tx.dateTC.text;
            final String time = widget.tx.timeTC.text;
            return InkWell(
              onTap: widget.saving ? null : _pickDateTime,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Row(
                  children: <Widget>[
                    Icon(
                      Icons.schedule,
                      size: 18,
                      color: context.cInkSecondary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        date,
                        style: context.rowValueStyle(
                          color: context.cInkSecondary,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      time,
                      style: context.rowValueStyle(
                        color: context.cInkSecondary,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(
                      Icons.chevron_right,
                      size: 18,
                      color: context.cInkDisabled,
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _pickDateTime() async {
    final DateTime? pickedDate = await showDatePicker(
      context: context,
      initialDate: widget.tx.date,
      locale: Locale(
        Intl.defaultLocale!.split("_").first,
        Intl.defaultLocale!.split("_").last,
      ),
      firstDate: DateTime(2000),
      lastDate: DateTime(2101),
    );
    if (pickedDate == null || !mounted) {
      return;
    }
    widget.tx.date = tz.TZDateTime.from(
      widget.tx.date.copyWith(
        year: pickedDate.year,
        month: pickedDate.month,
        day: pickedDate.day,
      ),
      widget.tx.date.location,
    );
    // _buildDateTimeRow 现在用 ValueListenableBuilder 订阅 dateTC/timeTC，
    // setter 改写控制器 text 后会自动刷新；这里保留 setState 只是兜底，
    // 保证 showTimePicker 之前这次改动在极端情况下也能落到帧上。
    setState(() {});

    final TimeOfDay? pickedTime = await showTimePicker(
      context: context,
      initialTime: widget.tx.date.getTimeOfDay(),
    );
    if (pickedTime == null || !mounted) {
      return;
    }
    widget.tx.date = widget.tx.date.setTimeOfDay(pickedTime);
  }
}
