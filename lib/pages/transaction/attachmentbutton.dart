import 'package:badges/badges.dart' as badges;
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:waterflyiii/animations.dart';
import 'package:waterflyiii/generated/l10n/app_localizations.dart';
import 'package:waterflyiii/generated/swagger_fireflyiii_api/firefly_iii.swagger.dart';
import 'package:waterflyiii/widgets/materialiconbutton.dart';

class AttachmentButton extends StatefulWidget {
  final List<AttachmentRead>? attachments;
  final Future<void> Function() onPressed;
  final bool saving;

  /// 金额卡右上角用的是「行内图标」形态：无实底、无圆形底，
  /// 只保留一个小回形针 + 数量角标。原来的实心主色圆点
  /// 和 44sp 的金额同处一屏，抢眼程度超过了页面主角。
  final bool plain;

  const AttachmentButton({
    super.key,
    required this.attachments,
    required this.onPressed,
    this.saving = false,
    this.plain = false,
  });

  @override
  State<AttachmentButton> createState() => _AttachmentButtonState();
}

class _AttachmentButtonState extends State<AttachmentButton> {
  late bool _hasAttachments;

  final Logger log = Logger("Pages.Transaction.AttachmentButton");

  @override
  void initState() {
    super.initState();

    log.finest(() => "initState()");
    _hasAttachments = widget.attachments?.isNotEmpty ?? false;
  }

  @override
  void didUpdateWidget(covariant AttachmentButton oldWidget) {
    super.didUpdateWidget(oldWidget);

    log.finest(() => "didUpdateWidget()");
    _hasAttachments = widget.attachments?.isNotEmpty ?? false;
    log.finest(() => "_hasAttachments: $_hasAttachments");
  }

  @override
  Widget build(BuildContext context) {
    log.finest(() => "build(${widget.attachments?.length ?? "null"})");

    return badges.Badge(
      badgeContent: Text(
        widget.attachments?.length.toString() ?? "..",
        style: Theme.of(context).textTheme.labelMedium!.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
      showBadge: _hasAttachments,
      badgeStyle: badges.BadgeStyle(
        badgeColor: Theme.of(context).colorScheme.surfaceContainerHighest,
      ),
      badgeAnimation: const badges.BadgeAnimation.scale(
        animationDuration: animDurationEmphasized,
        curve: animCurveEmphasized,
      ),
      child: MaterialIconButton(
        icon: Icons.attach_file,
        iconSize: widget.plain ? 20 : 24,
        foregroundColor: widget.plain
            ? Theme.of(context).colorScheme.onSurfaceVariant
            : null,
        backgroundColor: widget.plain ? Colors.transparent : null,
        tooltip: S.of(context).transactionAttachments,
        onPressed: widget.saving ? null : widget.onPressed,
      ),
    );
  }
}
