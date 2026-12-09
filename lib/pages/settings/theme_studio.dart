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

  @override
  void initState() {
    super.initState();
    _themes = context.read<ThemeProvider>();
    _draft = _themes.active;
    _backup = _themes.active;
  }

  @override
  void dispose() {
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
        body: ListView(
          padding: EdgeInsets.fromLTRB(
            Tok.gutter,
            8,
            Tok.gutter,
            Tok.gutter + MediaQuery.of(context).padding.bottom,
          ),
          children: <Widget>[
            if (context.watch<SettingsProvider>().dynamicColors)
              _DynamicColorsBanner(
                onDisable: () {
                  context.read<SettingsProvider>().dynamicColors = false;
                  setState(() {});
                },
              ),
            _ThemeSampleCard(
              palette: context.isDark ? _draft.darkPalette : _draft.light,
            ),
            const SizedBox(height: 20),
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
                style: context.captionStyle(color: context.cInkTertiary),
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
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                child: Text(
                  s.themeStudioNoSaved,
                  style: context.captionStyle(color: context.cInkTertiary),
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

class _ThemeSampleCard extends StatelessWidget {
  const _ThemeSampleCard({required this.palette});

  final ThemePalette palette;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: palette.page,
        borderRadius: BorderRadius.circular(context.rCard),
        border: Border.all(color: context.cHairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            S.of(context).themeStudioPreview,
            style: context.captionStyle(color: palette.inkTertiary),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(context.rCard),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Text(
                      S.of(context).themeStudioSampleName,
                      style: context.rowLabelStyle(color: palette.ink),
                    ),
                    Text(
                      "-356.00",
                      style: context.rowValueStyle(color: palette.moneyOut),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Text(
                      S.of(context).themeStudioSampleIncome,
                      style: context.captionStyle(color: palette.inkTertiary),
                    ),
                    Text(
                      "+1,280.00",
                      style: context.rowValueStyle(color: palette.moneyIn),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Container(height: 1, color: palette.hairline),
                const SizedBox(height: 12),
                Row(
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: palette.primary,
                        borderRadius: BorderRadius.circular(context.rControl),
                      ),
                      child: Text(
                        S.of(context).themeStudioSampleButton,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: palette.onPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: palette.fill,
                        borderRadius: BorderRadius.circular(context.rChip),
                      ),
                      child: Text(
                        S.of(context).themeStudioSampleChip,
                        style: context.captionStyle(color: palette.ink),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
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
