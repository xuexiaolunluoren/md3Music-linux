import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';

/// 桌面端（Windows / Linux）便携包内嵌的中文默认字体（可商用、SIL OFL 1.1）。
///
/// 字体来源：Noto Sans SC / Source Han Sans（Adobe + Google，SIL OFL 1.1），
/// 取 GB2312 常用汉字 + 日文假名 + 韩文 Hangul 子集（约 2.4MB），按 OFL
/// 条件 3 改名为 **MD3MusicSans**（不使用保留字体名 Source），随便携包分发，
/// 不进入 Flutter assets，因此不会打进 Android APK。
///
/// 实例化字重为 **Medium（500）**：小字号笔画更实、更清晰。全局 UI、
/// MD3/AM 歌词、Windows 原生悬浮歌词统一使用本字体。
///
/// 字重钳制：字体内只有 500 一档，凡请求超过 500 的字重（主题里常见的
/// w600、以及歌词在桌面端的 w600~w900）都会触发 Skia/GDI 的假粗体合成
/// ——笔画被机械加粗，边缘发糊。用 [bundledAwareFontWeight] 在 Windows /
/// Linux 使用内置字体时把请求回落到 500（用真实字形渲染）；Android 与
/// 自定义字体不受影响。
///
/// Linux 移植：此前 Linux 走系统字体链，fontconfig 往往落到文泉驿正黑等
/// 仅含单一 Regular 的字族，再对 900 字重做假粗体合成，歌词笔画发糊。
/// 现在 Linux 构建同样把 `data/fonts/MD3MusicSans.ttf` 打进 bundle 并在
/// 启动时注册，默认字体、字重与 Windows 完全一致。
class WindowsDefaultFont {
  /// 字体族名（与 .ttf 内部 nameID 1 一致，FontLoader 与 C++ CreateFontW 共用）。
  static const String family = 'MD3MusicSans';

  /// 便携包内字体文件名（相对 <exe目录>/data/fonts/）。
  static const String fileName = 'MD3MusicSans.ttf';

  static String? _loadedFamily;
  static bool _attempted = false;

  static String? get loadedFamily => _loadedFamily;

  /// 该平台是否使用随包内置的 MD3MusicSans 作为默认可选字体。
  /// Windows 与 Linux 桌面共用同一份 TTF 与同一套字重钳制策略。
  static bool get supportsBundledFont => Platform.isWindows || Platform.isLinux;

  /// 内置字体的实际字重（Medium 500，单实例静态字体）。
  static const int bundledFontWeight = 500;

  /// 按「是否正在使用内置字体」钳制请求字重。
  ///
  /// Windows / Linux 且内置字体已注册时：请求字重高于 [bundledFontWeight]
  /// 一律回落到 500，避免 Skia/GDI 对单档静态字体做假粗体合成（机械加粗、
  /// 边缘发糊）。请求低于 500 保持原值（Skia 取最近档即 500 字形，无需合成）；
  /// Android / TV、内置字体未加载时原样返回。
  static FontWeight bundledAwareFontWeight(FontWeight requested) {
    if (!supportsBundledFont || _loadedFamily == null) return requested;
    return requested.value > bundledFontWeight
        ? const FontWeight(bundledFontWeight)
        : requested;
  }

  /// 字体文件的绝对路径（Windows 原生 C++ 悬浮窗也使用该路径；非桌面返回 null）。
  ///
  /// Windows: `<exe目录>/data/fonts/MD3MusicSans.ttf`。
  /// Linux: `<bundle目录>/data/fonts/MD3MusicSans.ttf`（resolvedExecutable 为
  /// `md3music-bin`，与 Windows 的相对布局一致）。
  static String? get bundledFontPath {
    if (!supportsBundledFont) return null;
    final directory = File(Platform.resolvedExecutable).parent.path;
    return '$directory${Platform.pathSeparator}data${Platform.pathSeparator}fonts'
        '${Platform.pathSeparator}$fileName';
  }

  static Future<void> load({String? fontFilePath}) async {
    if (!supportsBundledFont || _attempted) return;
    _attempted = true;
    final path = fontFilePath ?? bundledFontPath;
    if (path == null) return;
    final file = File(path);
    try {
      final bytes = await file.readAsBytes();
      final loader = FontLoader(family)
        ..addFont(Future.value(ByteData.sublistView(bytes)));
      await loader.load();
      _loadedFamily = family;
    } catch (error) {
      // 缺少字体时保留系统字体，不让应用启动失败。
      debugPrint('[WindowsDefaultFont] 字体未加载: $error');
    }
  }
}
