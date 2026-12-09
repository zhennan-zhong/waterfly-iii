import 'dart:async';
import 'dart:convert';

import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:waterflyiii/design/theme_config.dart';

final Logger _log = Logger("Design.ThemeProvider");

/// 主题的唯一真源。
///
/// 三类东西：
///  - `presets`：内置预设，不可删改，随时可套用；
///  - `custom`：用户保存下来的主题；
///  - `active`：当前生效的那一个（工作室里改色时会被临时替换，实现实时预览）。
class ThemeProvider extends ChangeNotifier {
  static const String _kActive = "THEME_ACTIVE_V1";
  static const String _kSaved = "THEME_SAVED_V1";

  static final SharedPreferencesAsync _prefs = SharedPreferencesAsync();

  AppThemeConfig _active = AppThemeConfig.defaultTheme;
  AppThemeConfig get active => _active;

  final List<AppThemeConfig> _custom = <AppThemeConfig>[];
  List<AppThemeConfig> get custom => List<AppThemeConfig>.unmodifiable(_custom);

  List<AppThemeConfig> get presets => AppThemeConfig.presets;

  bool _loaded = false;
  bool get loaded => _loaded;

  bool get isDefault => _active.isDefault;

  /// 当前生效主题是否为用户保存过的（决定「保存」按钮是新建还是覆盖）。
  bool get activeIsCustom =>
      _custom.any((AppThemeConfig t) => t.id == _active.id);

  Future<void> load() async {
    try {
      final String? rawSaved = await _prefs.getString(_kSaved);
      if (rawSaved != null && rawSaved.isNotEmpty) {
        final Object? decoded = jsonDecode(rawSaved);
        if (decoded is List) {
          for (final Object? item in decoded) {
            if (item is Map<String, dynamic>) {
              try {
                _custom.add(AppThemeConfig.fromJson(item));
              } catch (e) {
                _log.warning("skip broken saved theme: $e");
              }
            }
          }
        }
      }

      final String? rawActive = await _prefs.getString(_kActive);
      if (rawActive != null && rawActive.isNotEmpty) {
        final Object? decoded = jsonDecode(rawActive);
        if (decoded is Map<String, dynamic>) {
          _active = AppThemeConfig.fromJson(decoded);
        }
      }
    } catch (e, s) {
      // 主题读失败不该挡住启动：退回默认主题，其余功能照常。
      _log.severe("failed to load theme", e, s);
      _active = AppThemeConfig.defaultTheme;
    } finally {
      _loaded = true;
      notifyListeners();
    }
  }

  /// 实时预览：只改内存，不落盘。工作室里每动一下颜色都走这里。
  void preview(AppThemeConfig config) {
    if (config.toJsonString() == _active.toJsonString()) {
      return;
    }
    _active = config;
    notifyListeners();
  }

  /// 正式应用（预设点击、保存后确认）。
  Future<void> apply(AppThemeConfig config) async {
    _active = config;
    notifyListeners();
    await _persistActive();
  }

  Future<AppThemeConfig> saveAs(String name, AppThemeConfig draft) async {
    final AppThemeConfig saved = draft.copyWith(
      id: "custom_${DateTime.now().millisecondsSinceEpoch}",
      name: name.trim().isEmpty ? "Custom" : name.trim(),
      builtIn: false,
    );
    _custom.add(saved);
    _active = saved;
    notifyListeners();
    await _persistActive();
    await _persistSaved();
    return saved;
  }

  /// 覆盖保存已存在的自定义主题（同名同 id）。
  Future<void> overwrite(AppThemeConfig draft) async {
    final int i = _custom.indexWhere((AppThemeConfig t) => t.id == draft.id);
    if (i < 0) {
      return;
    }
    _custom[i] = draft;
    _active = draft;
    notifyListeners();
    await _persistActive();
    await _persistSaved();
  }

  Future<void> rename(String id, String name) async {
    final int i = _custom.indexWhere((AppThemeConfig t) => t.id == id);
    if (i < 0 || name.trim().isEmpty) {
      return;
    }
    _custom[i] = _custom[i].copyWith(name: name.trim());
    if (_active.id == id) {
      _active = _custom[i];
    }
    notifyListeners();
    await _persistSaved();
    if (_active.id == id) {
      await _persistActive();
    }
  }

  Future<void> delete(String id) async {
    _custom.removeWhere((AppThemeConfig t) => t.id == id);
    if (_active.id == id) {
      _active = AppThemeConfig.defaultTheme;
      await _persistActive();
    }
    notifyListeners();
    await _persistSaved();
  }

  /// 恢复默认：当前主题回到设计稿配色，自定义列表保留（只是不再生效）。
  Future<void> resetToDefault() async {
    _active = AppThemeConfig.defaultTheme;
    notifyListeners();
    await _persistActive();
  }

  Future<void> _persistActive() async {
    try {
      await _prefs.setString(_kActive, _active.toJsonString());
    } catch (e, s) {
      _log.warning("failed to persist active theme: $e $s");
    }
  }

  Future<void> _persistSaved() async {
    try {
      await _prefs.setString(
        _kSaved,
        jsonEncode(_custom.map((AppThemeConfig t) => t.toJson()).toList()),
      );
    } catch (e, s) {
      _log.warning("failed to persist saved themes: $e $s");
    }
  }
}
