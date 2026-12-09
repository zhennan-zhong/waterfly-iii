import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:waterflyiii/design/tokens.dart';
import 'package:waterflyiii/widgets/erroricon.dart';

final Logger log = Logger("Widgets.AutoCompleteText");

class AutoCompleteText<T extends Object> extends StatefulWidget {
  const AutoCompleteText({
    super.key,
    required this.textController,
    required this.focusNode,
    required this.labelText,
    required this.optionsBuilder,
    this.fieldKey,
    this.labelIcon,
    this.displayStringForOption = defaultStringForOption,
    this.disabled = false,
    this.onSelected,
    this.onChanged,
    this.style,
    this.errorText,
    this.errorIconOnly = false,
    this.optionsViewOffset = Offset.zero,
    this.flat = false,
    this.textAlign = TextAlign.start,
  });

  final TextEditingController textController;
  final FocusNode focusNode;
  final String labelText;
  final FutureOr<Iterable<T>> Function(TextEditingValue) optionsBuilder;
  final Key? fieldKey;
  final IconData? labelIcon;
  final String Function(T) displayStringForOption;
  final bool disabled;
  final void Function(T)? onSelected;
  final void Function(String)? onChanged;
  final TextStyle? style;
  final String? errorText;
  final bool errorIconOnly;
  final Offset optionsViewOffset;

  /// 行内模式：不加填充底、不加描边、不浮动标签，值直接以正文样式落在行上，
  /// 空值时把 [labelText] 当作占位文字。用于「明细组」这类已经处于卡片内部、
  /// 由外层行提供图标与分隔线的字段 —— 卡里再套一层灰框会形成「框套框」。
  final bool flat;

  final TextAlign textAlign;

  static String defaultStringForOption(dynamic option) {
    return option.toString();
  }

  @override
  State<AutoCompleteText<T>> createState() => _AutoCompleteTextState<T>();
}

class _AutoCompleteTextState<T extends Object>
    extends State<AutoCompleteText<T>> {
  bool _justSelected = false;

  @override
  void initState() {
    super.initState();

    widget.textController.addListener(_handleTextChanges);
  }

  void _handleTextChanges() {
    log.finest(() => "_handleTextChanges: ${widget.textController.text}");
    if (mounted) {
      setState(() {
        if (widget.textController.text.isEmpty && widget.onChanged != null) {
          widget.onChanged!("");
        }
      });
    }
  }

  /// 行尾只允许一个图标：有校验错误时优先显示错误，否则有值才显示清除。
  Widget? _buildSuffix(
    BuildContext context,
    TextEditingController controller,
    FocusNode focusNode,
  ) {
    if (widget.errorText != null && widget.errorIconOnly) {
      return const ErrorIcon(true);
    }
    if (controller.text.isEmpty) {
      return null;
    }
    return IconButton(
      visualDensity: .compact,
      tooltip: MaterialLocalizations.of(context).deleteButtonTooltip,
      onPressed: () => setState(() {
        controller.clear();
        focusNode.requestFocus();
      }),
      icon: const Icon(Icons.clear, size: 18),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) =>
          RawAutocomplete<T>(
            textEditingController: widget.textController,
            focusNode: widget.focusNode,
            onSelected: (T option) {
              log.finest(() => "onSelected: $option");
              _justSelected = true;
              widget.onSelected?.call(option);
            },
            displayStringForOption: widget.displayStringForOption,
            fieldViewBuilder:
                (
                  BuildContext context,
                  TextEditingController textEditingController,
                  FocusNode focusNode,
                  void onFieldSubmitted,
                ) => TextFormField(
                  key: widget.fieldKey,
                  controller: textEditingController,
                  focusNode: focusNode,
                  onChanged: (String value) {
                    log.finest(() => "onChanged: $value");
                    widget.onChanged?.call(value);
                  },
                  readOnly: widget.disabled,
                  enabled: !widget.disabled,
                  decoration: widget.flat
                      // 行内模式：值就是一行正文，空时用占位文字，聚焦时也不描边。
                      ? InputDecoration(
                          isDense: true,
                          filled: false,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          disabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 12,
                          ),
                          hintText: widget.labelText,
                          hintStyle:
                              (widget.style ??
                                      TextStyle(
                                        fontSize: 15,
                                        height: 22 / 15,
                                        fontWeight: FontWeight.w400,
                                        color: context.cInk,
                                      ))
                                  .copyWith(color: context.cInkDisabled),
                          suffixIcon: _buildSuffix(
                            context,
                            textEditingController,
                            focusNode,
                          ),
                          errorText: widget.errorText,
                          errorStyle: widget.errorIconOnly
                              ? const TextStyle(fontSize: 0)
                              : null,
                        )
                      : InputDecoration(
                          // 设计稿：选择类字段不用描边输入框，改用浅填充 + 12 圆角，
                          // 靠“有值/占位”与右侧图标区分状态，避免整页都是框。
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(
                              context.rControl,
                            ),
                            borderSide: BorderSide.none,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(
                              context.rControl,
                            ),
                            borderSide: BorderSide.none,
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(
                              context.rControl,
                            ),
                            borderSide: BorderSide(
                              color: context.cPrimary,
                              width: 1.5,
                            ),
                          ),
                          filled: true,
                          fillColor: context.cFill,
                          labelText: widget.labelText,
                          icon: (widget.labelIcon != null)
                              ? Icon(widget.labelIcon)
                              : null,
                          suffixIcon: _buildSuffix(
                            context,
                            textEditingController,
                            focusNode,
                          ),
                          errorText: widget.errorText,
                          errorStyle: widget.errorIconOnly
                              ? const TextStyle(fontSize: 0)
                              : null,
                        ),
                  enableSuggestions: true,
                  style: widget.disabled
                      ? widget.style?.copyWith(
                          color: Theme.of(context).disabledColor,
                        )
                      : widget.style,
                  onTapOutside: (_) {
                    final BuildContext? ctx =
                        FocusManager.instance.primaryFocus?.context;
                    if (!focusNode.hasFocus || ctx == null) {
                      return;
                    }
                    Actions.invoke(ctx, const DismissIntent());
                  },
                  textAlign: widget.textAlign,
                  textCapitalization: .sentences,
                ),
            optionsViewBuilder:
                (
                  BuildContext context,
                  void Function(T) onOptionSelected,
                  Iterable<T> options,
                ) => Transform.translate(
                  offset: widget.optionsViewOffset,
                  child: Align(
                    alignment: .topLeft,
                    child: Padding(
                      padding: .only(left: widget.labelIcon == null ? 0 : 40),
                      child: Material(
                        elevation: 4.0,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight: 200,
                            maxWidth:
                                constraints.biggest.width -
                                (widget.labelIcon == null ? 0 : 40),
                          ),
                          child: ListView.builder(
                            padding: .zero,
                            itemCount: options.length,
                            shrinkWrap: true,
                            itemBuilder: (BuildContext context, int index) {
                              final T option = options.elementAt(index);
                              return InkWell(
                                onTap: () => onOptionSelected(option),
                                child: Builder(
                                  builder: (BuildContext context) {
                                    final bool highlight =
                                        AutocompleteHighlightedOption.of(
                                          context,
                                        ) ==
                                        index;
                                    if (highlight) {
                                      SchedulerBinding.instance
                                          .addPostFrameCallback((_) {
                                            Scrollable.ensureVisible(
                                              context,
                                              alignment: 0.5,
                                            );
                                          });
                                    }
                                    return Container(
                                      color: highlight
                                          ? Theme.of(context).focusColor
                                          : null,
                                      padding: const .all(16.0),
                                      child: Text(
                                        widget.displayStringForOption(option),
                                      ),
                                    );
                                  },
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            optionsBuilder: (TextEditingValue textEditingValue) async {
              log.finest(() => "optionsBuilder: ${textEditingValue.text}");
              if (_justSelected) {
                log.finest(
                  () => "optionsBuilder suppressed because justSelected",
                );
                _justSelected = false;
                return <T>[];
              }
              return await widget.optionsBuilder(textEditingValue);
            },
          ),
    );
  }
}
