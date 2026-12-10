import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:waterflyiii/design/theme_config.dart';
import 'package:waterflyiii/design/theme_provider.dart';
import 'package:waterflyiii/design/tokens.dart';
import 'package:waterflyiii/generated/l10n/app_localizations.dart';
import 'package:waterflyiii/settings.dart';

/// 主题工作室：预设一键套用 + 逐项调色 + 保存成自己的主题 + 恢复默认。
///
/// 所有改动都是「即时生效」的 —— 改一个色块，整个 App 立刻跟着变，
/// 不需要先保存再返回去看效果。代价是必须处理「没保存就离开」，
/// 这里用 PopScope 拦一道，给三个选择：放弃 / 保存 / 继续编辑。
class ThemeStudioPage extends StatefulWidget {
  const ThemeStudioPage({super.key});

  static Route<void> route() =>
      MaterialPageRoute<void>(builder: (_) => const ThemeStudioPage());

  @override
  State<ThemeStudioPage> createState() => _ThemeStudioPageState();
}

class _ThemeStudioPageState extends State<ThemeStudioPage> {
  late AppThemeConfig _draft;
  late AppThemeConfig _backup;
  late ThemeProvider _themes;
  bool _dirty = false;

  /// 下方设置区的滚动控制器（预览固定，只有这块滚）。
  final ScrollController _settingsScroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _themes = context.read<ThemeProvider>();
    _draft = _themes.active;
    _backup = _themes.active;
  }

  @override
  void dispose() {
    _settingsScroll.dispose();
    // 兜底：任何没走拦截就退出的路径（例如系统返回手势异常），
    // 都要把配色还原，不能让用户回来发现自己主题被改了却没保存。
    if (_dirty) {
      _themes.preview(_backup);
      unawaited(_themes.apply(_backup));
    }
    super.dispose();
  }

  void _edit(AppThemeConfig next) {
    setState(() {
      _draft = next;
      _dirty = true;
    });
    context.read<ThemeProvider>().preview(next);
  }

  void _setSlot(_ColorSlot slot, Color value) {
    _edit(
      _draft.copyWith(
        light: slot.write(_draft.light, value),
        // 手工改过任一槽之后，深色也重新自动推导，否则深色还停在旧推导值。
        clearDark: true,
      ),
    );
  }

  Future<void> _applyPreset(AppThemeConfig preset) async {
    setState(() {
      _draft = preset;
      _dirty = false;
    });
    await context.read<ThemeProvider>().apply(preset);
    if (mounted) {
      _toast(S.of(context).themeStudioApplied);
    }
  }

  Future<void> _resetDefault() async {
    final ThemeProvider themes = context.read<ThemeProvider>();
    setState(() {
      _draft = AppThemeConfig.defaultTheme;
      _dirty = false;
    });
    await themes.resetToDefault();
    _backup = AppThemeConfig.defaultTheme;
    if (mounted) {
      _toast(S.of(context).themeStudioResetDone);
    }
  }

  Future<void> _saveAs() async {
    final String? name = await _askName(_draft.name, isNew: true);
    if (name == null || !mounted) {
      return;
    }
    final ThemeProvider themes = context.read<ThemeProvider>();
    final AppThemeConfig saved = await themes.saveAs(name, _draft);
    if (!mounted) {
      return;
    }
    setState(() {
      _draft = saved;
      _backup = saved;
      _dirty = false;
    });
    _toast(S.of(context).themeStudioSavedDone);
  }

  Future<void> _overwrite() async {
    final ThemeProvider themes = context.read<ThemeProvider>();
    await themes.overwrite(_draft);
    if (!mounted) {
      return;
    }
    setState(() {
      _backup = _draft;
      _dirty = false;
    });
    _toast(S.of(context).themeStudioSavedDone);
  }

  Future<String?> _askName(String initial, {bool isNew = true}) async {
    final S s = S.of(context);
    final TextEditingController controller = TextEditingController(
      text: isNew ? "" : initial,
    );
    final String? result = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(s.themeStudioNameTitle),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(hintText: s.themeStudioNameHint),
          textInputAction: TextInputAction.done,
          onSubmitted: (String value) =>
              Navigator.of(context).pop(value.trim()),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: Text(s.themeStudioSave),
          ),
        ],
      ),
    );
    controller.dispose();
    return (result == null || result.isEmpty) ? null : result;
  }

  /// 有未保存改动时拦截返回。
  Future<void> _handlePop() async {
    final S s = S.of(context);
    if (!_dirty) {
      if (mounted) {
        Navigator.of(context).pop();
      }
      return;
    }
    final String? action = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(s.themeStudioDiscardTitle),
        content: Text(s.themeStudioDiscardBody),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop('keep'),
            child: Text(s.themeStudioKeepEditing),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop('discard'),
            child: Text(s.themeStudioDiscard),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop('save'),
            child: Text(s.themeStudioSaveAs),
          ),
        ],
      ),
    );
    if (!mounted) {
      return;
    }
    switch (action) {
      case 'discard':
        final ThemeProvider themes = context.read<ThemeProvider>();
        setState(() => _dirty = false);
        themes.preview(_backup);
        await themes.apply(_backup);
        if (mounted) {
          Navigator.of(context).pop();
        }
      case 'save':
        await _saveAs();
        if (!mounted) {
          return;
        }
        if (!_dirty) {
          Navigator.of(context).pop();
        }
      default:
        // 继续编辑
        break;
    }
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    final S s = S.of(context);
    final ThemeProvider themes = context.watch<ThemeProvider>();

    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (didPop) {
          return;
        }
        _handlePop();
      },
      child: Scaffold(
        appBar: AppBar(title: Text(s.themeStudioTitle)),
        body: Column(
          children: <Widget>[
            // 预览固定在上方：改颜色时手指在下面调，眼睛不用来回滚。
            _ThemePreview(
              palette: context.isDark ? _draft.darkPalette : _draft.light,
            ),
            Expanded(
              child: Scrollbar(
                controller: _settingsScroll,
                thumbVisibility: true,
                child: ListView(
                  controller: _settingsScroll,
                  padding: EdgeInsets.fromLTRB(
                    Tok.gutter,
                    12,
                    Tok.gutter,
                    Tok.gutter + MediaQuery.of(context).padding.bottom,
                  ),
                  children: <Widget>[
                    if (context.watch<SettingsProvider>().dynamicColors)
                      _DynamicColorsBanner(
                        onDisable: () {
                          context.read<SettingsProvider>().dynamicColors =
                              false;
                          setState(() {});
                        },
                      ),
                    _SectionHeader(title: s.themeStudioPresets),
                    _PresetStrip(active: _draft, onPick: _applyPreset),
                    const SizedBox(height: 20),
                    _SectionHeader(title: s.themeStudioColors),
                    _CardBox(
                      children: <Widget>[
                        for (final _ColorSlot slot in _ColorSlot.values)
                          _ColorRow(
                            slot: slot,
                            color: slot.read(_draft.light),
                            showDivider: slot != _ColorSlot.values.last,
                            onTap: () => _openColorEditor(slot),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        s.themeStudioDarkHint,
                        style: context.captionStyle(
                          color: context.cInkTertiary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    _SectionHeader(title: s.themeStudioRadius),
                    _RadiusPicker(
                      value: _draft.radius,
                      onChanged: (ThemeRadius value) =>
                          _edit(_draft.copyWith(radius: value)),
                    ),
                    const SizedBox(height: 20),
                    _SectionHeader(title: s.themeStudioSaved),
                    if (themes.custom.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 8,
                        ),
                        child: Text(
                          s.themeStudioNoSaved,
                          style: context.captionStyle(
                            color: context.cInkTertiary,
                          ),
                        ),
                      )
                    else
                      _CardBox(
                        children: <Widget>[
                          for (final AppThemeConfig item in themes.custom)
                            _SavedRow(
                              config: item,
                              isActive: item.id == themes.active.id,
                              onApply: () => _applyPreset(item),
                              onRename: () async {
                                final String? name = await _askName(
                                  item.name,
                                  isNew: false,
                                );
                                if (name != null) {
                                  await themes.rename(item.id, name);
                                }
                              },
                              onDelete: () => _deleteTheme(item),
                            ),
                        ],
                      ),
                    const SizedBox(height: 24),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: OutlinedButton(
                            onPressed: _resetDefault,
                            child: Text(s.themeStudioReset),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FilledButton(
                            onPressed: _dirty
                                ? (themes.activeIsCustom && !_draft.builtIn
                                      ? _overwrite
                                      : _saveAs)
                                : null,
                            child: Text(
                              themes.activeIsCustom && !_draft.builtIn
                                  ? s.themeStudioUpdate
                                  : s.themeStudioSaveAs,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _deleteTheme(AppThemeConfig item) async {
    final S s = S.of(context);
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(s.themeStudioDelete),
        content: Text(item.name),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(s.themeStudioDelete),
          ),
        ],
      ),
    );
    if (!(ok ?? false) || !mounted) {
      return;
    }
    final ThemeProvider themes = context.read<ThemeProvider>();
    await themes.delete(item.id);
    if (!mounted) {
      return;
    }
    setState(() {
      _draft = themes.active;
      _backup = themes.active;
      _dirty = false;
    });
    _toast(s.themeStudioDeleted);
  }

  Future<void> _openColorEditor(_ColorSlot slot) async {
    final S s = S.of(context);
    final Color before = slot.read(_draft.light);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext context) => _ColorEditorSheet(
        title: slot.label(s),
        initial: before,
        onChanged: (Color value) => _setSlot(slot, value),
      ),
    );
    if (!mounted) {
      return;
    }
    setState(() {});
  }
}

/// 需要用户能调的 10 个槽。其余颜色（描边、禁用态、主色容器）由它们推导，
/// 让「自由搭配」保持在可控范围内。
enum _ColorSlot {
  primary,
  page,
  surface,
  fill,
  hairline,
  ink,
  moneyIn,
  moneyOut,
  transfer,
  error;

  Color read(ThemePalette p) => switch (this) {
    primary => p.primary,
    page => p.page,
    surface => p.surface,
    fill => p.fill,
    hairline => p.hairline,
    ink => p.ink,
    moneyIn => p.moneyIn,
    moneyOut => p.moneyOut,
    transfer => p.transfer,
    error => p.error,
  };

  ThemePalette write(ThemePalette p, Color c) => switch (this) {
    primary => p.withPrimary(c),
    page => p.copyWith(page: c),
    surface => p.copyWith(surface: c),
    fill => p.copyWith(fill: c),
    hairline => p.copyWith(hairline: c),
    ink => p.copyWith(ink: c),
    moneyIn => p.copyWith(moneyIn: c),
    moneyOut => p.copyWith(moneyOut: c),
    transfer => p.copyWith(transfer: c),
    error => p.copyWith(error: c),
  };

  String label(S s) => switch (this) {
    primary => s.themeColorPrimary,
    page => s.themeColorPage,
    surface => s.themeColorSurface,
    fill => s.themeColorFill,
    hairline => s.themeColorHairline,
    ink => s.themeColorInk,
    moneyIn => s.themeColorIn,
    moneyOut => s.themeColorOut,
    transfer => s.themeColorTransfer,
    error => s.themeColorError,
  };
}

/// 固定在上方的实时预览：四屏小样，横向翻页。
///
/// 之前只有一张「一行支出 + 一行收入 + 两个按钮」的小卡片，改完色几乎看不出
/// 差别。现在按真实页面画四张缩略图（仪表盘 / 交易记录 / 预算 / 表单），
/// 覆盖页底、卡片、填充、发丝线、主色、收入、支出、转账这几类色槽，
/// 横向滑动切换，下面的设置区单独滚动。
class _ThemePreview extends StatefulWidget {
  const _ThemePreview({required this.palette});

  final ThemePalette palette;

  @override
  State<_ThemePreview> createState() => _ThemePreviewState();
}

class _ThemePreviewState extends State<_ThemePreview> {
  final PageController _controller = PageController(viewportFraction: 0.9);
  int _page = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final S s = S.of(context);
    final ThemePalette p = widget.palette;
    // 预览高度按屏幕高度浮动：矮屏上不至于把下面的设置区挤没。
    final double pageHeight = (MediaQuery.sizeOf(context).height * 0.28).clamp(
      176.0,
      228.0,
    );

    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        border: Border(bottom: BorderSide(color: p.hairline)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            child: Row(
              children: <Widget>[
                Text(
                  s.themeStudioPreview,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.2,
                    color: p.inkSecondary,
                  ),
                ),
                const Spacer(),
                Text(
                  "${_page + 1} / 4",
                  style: TextStyle(fontSize: 11, color: p.inkTertiary),
                ),
              ],
            ),
          ),
          SizedBox(
            height: pageHeight,
            child: PageView(
              controller: _controller,
              padEnds: false,
              onPageChanged: (int index) => setState(() => _page = index),
              children: <Widget>[
                _shell(
                  context,
                  p,
                  s.navigationMain,
                  _dashboardBody(context, p, s),
                ),
                _shell(
                  context,
                  p,
                  s.homeTabLabelTransactions,
                  _transactionsBody(context, p, s),
                ),
                _shell(context, p, s.generalBudget, _budgetBody(context, p, s)),
                _shell(
                  context,
                  p,
                  s.transactionTitleAdd,
                  _formBody(context, p, s),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              for (int i = 0; i < 4; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: i == _page ? 16 : 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: i == _page ? p.primary : p.hairline,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
        ],
      ),
    );
  }

  /// 一屏小样的外壳：迷你标题栏 + 页面底色 + 发丝线，撑满整个页格。
  Widget _shell(
    BuildContext context,
    ThemePalette p,
    String title,
    Widget body,
  ) {
    return Padding(
      padding: const EdgeInsets.only(left: 16, right: 8),
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: p.page,
          borderRadius: BorderRadius.circular(context.rCard),
          border: Border.all(color: p.hairline),
        ),
        child: Column(
          children: <Widget>[
            SizedBox(
              height: 32,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: <Widget>[
                    Icon(Icons.menu, size: 13, color: p.inkSecondary),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: p.ink,
                        ),
                      ),
                    ),
                    Icon(Icons.bookmark_border, size: 13, color: p.inkTertiary),
                    const SizedBox(width: 8),
                    Icon(
                      Icons.filter_alt_outlined,
                      size: 13,
                      color: p.inkTertiary,
                    ),
                  ],
                ),
              ),
            ),
            Container(height: 1, color: p.hairline),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
                child: body,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _dashboardBody(BuildContext context, ThemePalette p, S s) {
    return Column(
      children: <Widget>[
        Row(
          children: <Widget>[
            _stat(context, p, s.generalSpent, "4,808.10", p.moneyOut),
            const SizedBox(width: 8),
            _stat(context, p, s.generalIncome, "3,000.00", p.moneyIn),
          ],
        ),
        const SizedBox(height: 8),
        Expanded(
          child: Container(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(context.rCard),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Text(
                      s.generalBudget,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: p.ink,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      "11% · 62% · 102%",
                      style: TextStyle(fontSize: 9, color: p.inkTertiary),
                    ),
                  ],
                ),
                const Spacer(),
                _bar(p, 0.11, p.moneyIn),
                const Spacer(),
                _bar(p, 0.62, p.primary),
                const Spacer(),
                _bar(p, 1, p.moneyOut),
                const Spacer(),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _stat(
    BuildContext context,
    ThemePalette p,
    String label,
    String value,
    Color color,
  ) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 7, 10, 8),
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(context.rControl),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(label, style: TextStyle(fontSize: 9.5, color: p.inkTertiary)),
            const SizedBox(height: 2),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bar(ThemePalette p, double value, Color color) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(3),
      child: LinearProgressIndicator(
        value: value,
        minHeight: 6,
        color: color,
        backgroundColor: p.fill,
      ),
    );
  }

  Widget _transactionsBody(BuildContext context, ThemePalette p, S s) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          "12月9日 星期三",
          style: TextStyle(
            fontSize: 9.5,
            fontWeight: FontWeight.w600,
            color: p.inkTertiary,
          ),
        ),
        const SizedBox(height: 2),
        _txRow(
          context,
          p,
          s.themeStudioSampleName,
          "建设银行",
          "-10.00",
          p.moneyOut,
          Icons.arrow_back,
          p.moneyOut,
        ),
        _txRow(
          context,
          p,
          s.generalBudget,
          "中信银行信用卡",
          "-28.00",
          p.inkSecondary,
          Icons.swap_horiz,
          p.transfer,
        ),
        _txRow(
          context,
          p,
          s.generalIncome,
          "招商银行",
          "+3,000.00",
          p.moneyIn,
          Icons.arrow_forward,
          p.moneyIn,
        ),
      ],
    );
  }

  Widget _txRow(
    BuildContext context,
    ThemePalette p,
    String title,
    String subtitle,
    String amount,
    Color amountColor,
    IconData icon,
    Color iconColor,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: <Widget>[
          Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.14),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 14, color: iconColor),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: p.ink,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 9.5, color: p.inkTertiary),
                ),
              ],
            ),
          ),
          Text(
            amount,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: amountColor,
            ),
          ),
        ],
      ),
    );
  }

  Widget _budgetBody(BuildContext context, ThemePalette p, S s) {
    return Column(
      children: <Widget>[
        _budgetRow(
          context,
          p,
          s.themeStudioSampleName,
          "158.50 / 1,500",
          0.11,
          p.moneyIn,
        ),
        _budgetRow(
          context,
          p,
          s.generalIncome,
          "899.00 / 1,000",
          0.9,
          p.primary,
        ),
        _budgetRow(
          context,
          p,
          s.generalSpent,
          "1,536.40 / 1,500",
          1,
          p.moneyOut,
        ),
      ],
    );
  }

  Widget _budgetRow(
    BuildContext context,
    ThemePalette p,
    String name,
    String amount,
    double value,
    Color color,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                name,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: p.ink,
                ),
              ),
              const Spacer(),
              Text(
                amount,
                style: TextStyle(fontSize: 10, color: p.inkSecondary),
              ),
            ],
          ),
          const SizedBox(height: 6),
          _bar(p, value, color),
        ],
      ),
    );
  }

  Widget _formBody(BuildContext context, ThemePalette p, S s) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _field(context, p, s.themeStudioSampleName, false),
        const SizedBox(height: 8),
        _field(context, p, "-10.00", true),
        const Spacer(),
        Row(
          children: <Widget>[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              decoration: BoxDecoration(
                color: p.primary,
                borderRadius: BorderRadius.circular(context.rControl),
              ),
              child: Text(
                s.themeStudioSave,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: p.onPrimary,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: p.fill,
                borderRadius: BorderRadius.circular(context.rChip),
              ),
              child: Text(
                s.themeStudioSampleChip,
                style: TextStyle(fontSize: 10, color: p.ink),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _field(
    BuildContext context,
    ThemePalette p,
    String value,
    bool right,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: p.fill,
        borderRadius: BorderRadius.circular(context.rControl),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, color: p.ink),
            ),
          ),
          if (right)
            Text("CNY", style: TextStyle(fontSize: 9.5, color: p.inkTertiary)),
        ],
      ),
    );
  }
}

class _PresetStrip extends StatelessWidget {
  const _PresetStrip({required this.active, required this.onPick});

  final AppThemeConfig active;
  final ValueChanged<AppThemeConfig> onPick;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 92,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        itemCount: AppThemeConfig.presets.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (BuildContext context, int index) {
          final AppThemeConfig preset = AppThemeConfig.presets[index];
          final bool selected = preset.id == active.id;
          return GestureDetector(
            onTap: () => onPick(preset),
            child: Column(
              children: <Widget>[
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: preset.light.page,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: selected ? context.cPrimary : context.cHairline,
                      width: selected ? 2.5 : 1,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      color: preset.light.primary,
                      shape: BoxShape.circle,
                    ),
                    child: selected
                        ? Icon(
                            Icons.check,
                            size: 14,
                            color: preset.light.onPrimary,
                          )
                        : null,
                  ),
                ),
                const SizedBox(height: 6),
                SizedBox(
                  width: 60,
                  child: Text(
                    preset.builtIn
                        ? _presetLabel(S.of(context), preset)
                        : preset.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: context.captionStyle(
                      color: selected ? context.cInk : context.cInkTertiary,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// 内置预设的名字走本地化，用户自己保存的用原名。
  String _presetLabel(S s, AppThemeConfig preset) {
    return switch (preset.id) {
      'default' => s.themePresetDefault,
      'graphite' => s.themePresetGraphite,
      'pine' => s.themePresetPine,
      'indigo' => s.themePresetIndigo,
      'violet' => s.themePresetViolet,
      'clay' => s.themePresetClay,
      'wine' => s.themePresetWine,
      'midnight' => s.themePresetMidnight,
      _ => preset.name,
    };
  }
}

class _CardBox extends StatelessWidget {
  const _CardBox({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: context.cSurface,
        borderRadius: BorderRadius.circular(context.rCard),
        border: Border.all(color: context.cHairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(children: children),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.4,
          color: context.cInkTertiary,
        ),
      ),
    );
  }
}

class _ColorRow extends StatelessWidget {
  const _ColorRow({
    required this.slot,
    required this.color,
    required this.onTap,
    this.showDivider = true,
  });

  final _ColorSlot slot;
  final Color color;
  final VoidCallback onTap;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          border: showDivider
              ? Border(bottom: BorderSide(color: context.cHairline, width: 1))
              : null,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: <Widget>[
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(context.rChip),
                border: Border.all(color: context.cHairline),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                slot.label(S.of(context)),
                style: context.rowLabelStyle(),
              ),
            ),
            Text(
              encodeColor(color),
              style: context.captionStyle().copyWith(
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(width: 6),
            Icon(Icons.chevron_right, size: 18, color: context.cInkDisabled),
          ],
        ),
      ),
    );
  }
}

class _RadiusPicker extends StatelessWidget {
  const _RadiusPicker({required this.value, required this.onChanged});

  final ThemeRadius value;
  final ValueChanged<ThemeRadius> onChanged;

  @override
  Widget build(BuildContext context) {
    final S s = S.of(context);
    final Map<ThemeRadius, String> labels = <ThemeRadius, String>{
      ThemeRadius.compact: s.themeStudioRadiusCompact,
      ThemeRadius.standard: s.themeStudioRadiusStandard,
      ThemeRadius.soft: s.themeStudioRadiusSoft,
    };
    return Row(
      children: <Widget>[
        for (final ThemeRadius r in ThemeRadius.values) ...<Widget>[
          Expanded(
            child: GestureDetector(
              onTap: () => onChanged(r),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(
                  color: r == value
                      ? context.cPrimaryContainer
                      : context.cSurface,
                  borderRadius: BorderRadius.circular(context.rControl),
                  border: Border.all(
                    color: r == value ? context.cPrimary : context.cHairline,
                    width: r == value ? 1.5 : 1,
                  ),
                ),
                child: Column(
                  children: <Widget>[
                    Container(
                      width: 34,
                      height: 22,
                      decoration: BoxDecoration(
                        color: context.cFill,
                        borderRadius: BorderRadius.circular(r.card / 2),
                        border: Border.all(color: context.cHairline),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      labels[r]!,
                      style: context.captionStyle(
                        color: r == value
                            ? context.cPrimary
                            : context.cInkSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (r != ThemeRadius.values.last) const SizedBox(width: 10),
        ],
      ],
    );
  }
}

class _SavedRow extends StatelessWidget {
  const _SavedRow({
    required this.config,
    required this.isActive,
    required this.onApply,
    required this.onRename,
    required this.onDelete,
  });

  final AppThemeConfig config;
  final bool isActive;
  final VoidCallback onApply;
  final VoidCallback onRename;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onApply,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: <Widget>[
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: config.light.primary,
                shape: BoxShape.circle,
                border: Border.all(color: context.cHairline),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                config.name,
                style: context.rowLabelStyle(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (isActive)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Icon(Icons.check, size: 18, color: context.cPrimary),
              ),
            PopupMenuButton<String>(
              icon: Icon(
                Icons.more_horiz,
                size: 20,
                color: context.cInkSecondary,
              ),
              onSelected: (String value) {
                if (value == 'rename') {
                  onRename();
                } else if (value == 'delete') {
                  onDelete();
                }
              },
              itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
                PopupMenuItem<String>(
                  value: 'rename',
                  child: Text(S.of(context).themeStudioRename),
                ),
                PopupMenuItem<String>(
                  value: 'delete',
                  child: Text(S.of(context).themeStudioDelete),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 调色面板：三段 HSV 滑块 + hex 输入。
///
/// 改动会立刻回调给页面（[_ThemeStudioPageState._setSlot]），
/// 所以拖动滑块时整个 App 都在实时变色 —— 这比看一个独立的小预览准得多。
class _ColorEditorSheet extends StatefulWidget {
  const _ColorEditorSheet({
    required this.title,
    required this.initial,
    required this.onChanged,
  });

  final String title;
  final Color initial;
  final ValueChanged<Color> onChanged;

  @override
  State<_ColorEditorSheet> createState() => _ColorEditorSheetState();
}

class _ColorEditorSheetState extends State<_ColorEditorSheet> {
  late HSVColor _hsv;
  late Color _tupleColor;
  final TextEditingController _hex = TextEditingController();

  @override
  void initState() {
    super.initState();
    _hsv = HSVColor.fromColor(widget.initial);
    _tupleColor = widget.initial;
    _hex.text = encodeColor(widget.initial);
  }

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  void _push(HSVColor next) {
    final Color c = next.toColor();
    setState(() {
      _hsv = next;
      _tupleColor = c;
      _hex.text = encodeColor(c);
    });
    widget.onChanged(c);
  }

  void _fromHex(String raw) {
    final Color? parsed = decodeColor(raw);
    if (parsed == null) {
      return;
    }
    setState(() {
      _hsv = HSVColor.fromColor(parsed);
      _tupleColor = parsed;
    });
    widget.onChanged(parsed);
  }

  @override
  Widget build(BuildContext context) {
    final S s = S.of(context);
    return Padding(
      padding: EdgeInsets.only(
        left: Tok.gutter,
        right: Tok.gutter,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: _tupleColor,
                  borderRadius: BorderRadius.circular(context.rControl),
                  border: Border.all(color: context.cHairline),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  widget.title,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: context.cInk,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(MaterialLocalizations.of(context).okButtonLabel),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _slider(
            label: "H",
            value: _hsv.hue,
            max: 360,
            gradient: const <Color>[
              Color(0xFFFF0000),
              Color(0xFFFFFF00),
              Color(0xFF00FF00),
              Color(0xFF00FFFF),
              Color(0xFF0000FF),
              Color(0xFFFF00FF),
              Color(0xFFFF0000),
            ],
            onChanged: (double v) => _push(_hsv.withHue(v)),
          ),
          _slider(
            label: "S",
            value: _hsv.saturation,
            max: 1,
            gradient: <Color>[
              _hsv.withSaturation(0).toColor(),
              _hsv.withSaturation(1).toColor(),
            ],
            onChanged: (double v) =>
                _push(_hsv.withSaturation(v.clamp(0.0, 1.0).toDouble())),
          ),
          _slider(
            label: "V",
            value: _hsv.value,
            max: 1,
            gradient: <Color>[
              _hsv.withValue(0).toColor(),
              _hsv.withValue(1).toColor(),
            ],
            onChanged: (double v) =>
                _push(_hsv.withValue(v.clamp(0.0, 1.0).toDouble())),
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  controller: _hex,
                  decoration: InputDecoration(
                    labelText: s.themeStudioHex,
                    isDense: true,
                  ),
                  textCapitalization: TextCapitalization.characters,
                  onSubmitted: _fromHex,
                  onChanged: (String value) {
                    if (value.length >= 6) {
                      _fromHex(value);
                    }
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
        ],
      ),
    );
  }

  Widget _slider({
    required String label,
    required double value,
    required double max,
    required List<Color> gradient,
    required ValueChanged<double> onChanged,
  }) {
    return Row(
      children: <Widget>[
        SizedBox(width: 16, child: Text(label, style: context.captionStyle())),
        Expanded(
          child: Stack(
            alignment: Alignment.center,
            children: <Widget>[
              Container(
                height: 8,
                margin: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(4),
                  gradient: LinearGradient(colors: gradient),
                ),
              ),
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 0,
                  overlayShape: SliderComponentShape.noOverlay,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 9,
                  ),
                  activeTrackColor: Colors.transparent,
                  inactiveTrackColor: Colors.transparent,
                  thumbColor: _tupleColor,
                ),
                child: Slider(
                  value: value.clamp(0.0, max).toDouble(),
                  max: max,
                  onChanged: onChanged,
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          width: 40,
          child: Text(
            max > 1 ? value.round().toString() : value.toStringAsFixed(2),
            textAlign: TextAlign.end,
            style: context.captionStyle(),
          ),
        ),
      ],
    );
  }
}

/// 动态取色（跟随系统壁纸）开着时，主题配色不会生效。
/// 不主动提示的话，用户会以为「调色没反应」。
class _DynamicColorsBanner extends StatelessWidget {
  const _DynamicColorsBanner({required this.onDisable});

  final VoidCallback onDisable;

  @override
  Widget build(BuildContext context) {
    final S s = S.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 10),
      decoration: BoxDecoration(
        color: context.cPrimaryContainer,
        borderRadius: BorderRadius.circular(context.rCard),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.auto_awesome, size: 18, color: context.cPrimary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  s.themeStudioDynamicOn,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: context.cPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: onDisable,
              child: Text(s.themeStudioDynamicOff),
            ),
          ),
        ],
      ),
    );
  }
}
