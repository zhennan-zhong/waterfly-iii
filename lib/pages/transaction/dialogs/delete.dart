import 'package:material_ui/material_ui.dart';
import 'package:waterflyiii/generated/l10n/app_localizations.dart';

/// 通用删除确认框。
///
/// 三个细节：
/// 1. 文案可传 —— 预算/账单/存钱罐复用同一个框，不能都喊「删除交易」。
/// 2. 确认后**不立刻关框** —— 删除是一次网络往返，框一关就只剩干等，
///    用户看到的是「点完没反应，过一会儿东西没了」。这里让按钮转圈，
///    请求回来再关框；等待期间取消也不给点，避免重复提交。
/// 3. 结果用 bool 回传：true = 删成功，false = 失败，null = 取消。
class DeletionConfirmDialog extends StatefulWidget {
  const DeletionConfirmDialog({
    super.key,
    this.title,
    this.message,
    this.onConfirm,
  });

  final String? title;
  final String? message;

  /// 真正执行删除的回调。返回 true 表示成功；抛异常按失败处理。
  /// 不传则退化成纯确认框（老行为，直接返回 true）。
  final Future<bool> Function()? onConfirm;

  @override
  State<DeletionConfirmDialog> createState() => _DeletionConfirmDialogState();
}

class _DeletionConfirmDialogState extends State<DeletionConfirmDialog> {
  bool _busy = false;

  Future<void> _confirm() async {
    final Future<bool> Function()? run = widget.onConfirm;
    if (run == null) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() => _busy = true);
    bool ok = false;
    try {
      ok = await run();
    } catch (_) {
      ok = false;
    }
    if (!mounted) {
      return;
    }
    Navigator.of(context).pop(ok);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      icon: const Icon(Icons.delete),
      title: Text(widget.title ?? S.of(context).transactionTitleDelete),
      clipBehavior: .hardEdge,
      actions: <Widget>[
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            foregroundColor: Theme.of(context).colorScheme.error,
            backgroundColor: Theme.of(context).colorScheme.errorContainer,
          ),
          onPressed: _busy ? null : _confirm,
          child: _busy
              ? SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Theme.of(context).colorScheme.error,
                  ),
                )
              : Text(MaterialLocalizations.of(context).deleteButtonTooltip),
        ),
      ],
      content: Text(widget.message ?? S.of(context).transactionDeleteConfirm),
    );
  }
}
