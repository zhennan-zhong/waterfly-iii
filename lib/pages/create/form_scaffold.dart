import 'dart:convert';

import 'package:chopper/chopper.dart';
import 'package:material_ui/material_ui.dart';
import 'package:waterflyiii/design/tokens.dart';

/// 「新建预算 / 存钱罐 / 账单」三个表单共用的外壳。
///
/// 三个表单字段数差别很大（3～6 个），但外观必须是同一套：
/// 顶部只有「关闭 / 标题 / 保存」，正文是白卡 + 填充字段，卡间 12dp。
/// 这样从任何一个入口进来，看到的都是同一件东西，而不是三个各写各的页面。
class CreateFormScaffold extends StatelessWidget {
  const CreateFormScaffold({
    super.key,
    required this.title,
    required this.saving,
    required this.onSave,
    required this.children,
  });

  final String title;
  final bool saving;
  final Future<void> Function() onSave;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.cPage,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close),
          tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
          onPressed: saving ? null : () => Navigator.of(context).maybePop(),
        ),
        title: Text(title),
        actions: <Widget>[
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              onPressed: saving ? null : onSave,
              child: saving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                    )
                  : Text(MaterialLocalizations.of(context).saveButtonLabel),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
        children: children,
      ),
    );
  }
}

/// 一组字段：白卡 + 12dp 内边距，字段之间 12dp。
///
/// 用卡而不是直接把字段摊在页面上，是因为页底 #F5F7FA 和填充色 #EDF1F6
/// 只差一级，字段会糊在背景里；白卡是这套设计里唯一的「容器」。
class FormSection extends StatelessWidget {
  const FormSection({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: const EdgeInsets.only(bottom: Tok.cardGap),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            for (int i = 0; i < children.length; i++) ...<Widget>[
              if (i > 0) const SizedBox(height: 12),
              children[i],
            ],
          ],
        ),
      ),
    );
  }
}

/// 与 [TextFormField] 同高的日期行：点击弹日期选择器，右侧可清除。
///
/// 不用 readOnly 的 TextFormField，是因为它需要一个只为显示服务的
/// controller，日期一变就得手动同步文本，容易和 state 脱节。
class FormDateField extends StatelessWidget {
  const FormDateField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.icon = Icons.event,
    this.allowClear = false,
    this.placeholder,
    this.firstDate,
    this.lastDate,
  });

  final String label;
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;
  final IconData icon;
  final bool allowClear;
  final String? placeholder;
  final DateTime? firstDate;
  final DateTime? lastDate;

  @override
  Widget build(BuildContext context) {
    final String text = value == null
        ? (placeholder ?? "")
        : MaterialLocalizations.of(
            context,
          ).formatMediumDate(value!);

    return InkWell(
      borderRadius: BorderRadius.circular(context.rControl),
      onTap: () async {
        final DateTime now = DateTime.now();
        final DateTime picked =
            await showDatePicker(
              context: context,
              initialDate: value ?? now,
              firstDate: firstDate ?? DateTime(now.year - 5),
              lastDate: lastDate ?? DateTime(now.year + 20),
            ) ??
            value ??
            now;
        onChanged(picked);
      },
      child: Container(
        height: 48,
        padding: const EdgeInsets.only(left: 12, right: 4),
        decoration: BoxDecoration(
          color: context.cFill,
          borderRadius: BorderRadius.circular(context.rControl),
        ),
        child: Row(
          children: <Widget>[
            Icon(icon, size: 20, color: context.cInkTertiary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  height: 18 / 13,
                  color: context.cInkSecondary,
                ),
              ),
            ),
            Text(
              text.isEmpty ? (placeholder ?? "") : text,
              style: TextStyle(
                fontSize: 15,
                height: 22 / 15,
                color: value == null ? context.cInkDisabled : context.cInk,
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
            if (allowClear && value != null)
              IconButton(
                icon: const Icon(Icons.close, size: 18),
                visualDensity: VisualDensity.compact,
                color: context.cInkTertiary,
                onPressed: () => onChanged(null),
              )
            else
              const SizedBox(width: 8),
          ],
        ),
      ),
    );
  }
}


/// 把失败的 chopper 响应变成一句能看懂的错。
///
/// Firefly 的 4xx 会在 body 里给 `{message, errors: {字段: [说明]}}`，
/// 直接取第一条带出来；只弹「错误」两个字的话，任何保存失败都无从下手。
String apiErrorText(Response<dynamic> response) {
  String detail = "";
  final Object? err = response.error;
  if (err is Map) {
    final Object? errors = err['errors'];
    if (errors is Map && errors.isNotEmpty) {
      final Object? first = errors.values.first;
      detail = (first is List && first.isNotEmpty)
          ? first.first.toString()
          : first.toString();
    }
    if (detail.isEmpty) {
      detail = (err['message'] ?? err['error'] ?? "").toString();
    }
  } else if (err != null) {
    detail = err.toString();
  }
  final String head = "HTTP ${response.statusCode}";
  return detail.isEmpty ? head : "$detail（$head）";
}

/// 同一套错误文案，但面向「自己发出去的 http 请求」。
///
/// Firefly 的 422 会把**每个**字段的提示塞进 `errors`，而 chopper 那条路径
/// 只显示第一条、后面的被 "(and N more errors)" 吃掉。这里把全部字段拼出来，
/// 一次就能看到到底缺什么。
String httpErrorText(int statusCode, String body) {
  String detail = "";
  try {
    final Object? decoded = jsonDecode(body);
    if (decoded is Map) {
      final Object? errors = decoded['errors'];
      if (errors is Map && errors.isNotEmpty) {
        detail = errors.entries
            .map((MapEntry<Object?, Object?> entry) {
              final Object? v = entry.value;
              final String msg = (v is List && v.isNotEmpty)
                  ? v.first.toString()
                  : v.toString();
              return "${entry.key}: $msg";
            })
            .join("；");
      }
      if (detail.isEmpty) {
        detail = (decoded['message'] ?? decoded['error'] ?? "").toString();
      }
    }
  } catch (_) {
    detail = body.replaceAll("\n", " ");
  }
  if (detail.length > 300) {
    detail = "${detail.substring(0, 300)}…";
  }
  final String head = "HTTP $statusCode";
  return detail.isEmpty ? head : "$detail（$head）";
}

/// 异常兜底：截断到一行，避免把整段 stack trace 弹到屏幕上。
String exceptionText(Object e) {
  final String s = e.toString().replaceAll("\n", " ");
  return s.length > 160 ? "${s.substring(0, 160)}…" : s;
}
