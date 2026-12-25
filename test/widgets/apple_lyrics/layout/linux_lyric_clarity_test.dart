import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:md3music/core/platform_capabilities.dart';
import 'package:md3music/widgets/apple_lyrics/layout/lyric_layout.dart';
import 'package:md3music/widgets/apple_lyrics/layout/lyric_preferences.dart';
import 'package:md3music/widgets/apple_lyrics/renderers/line_renderer.dart';
import 'package:md3music/widgets/apple_lyrics/renderers/word_renderer.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Linux 桌面歌词清晰度回归（对齐手机歌词页的可读性）。
///
/// 背景：Linux 版沿用移动端 AM 歌词基线——非当前行 alpha 只有 0.2、
/// 每个字再叠 MaskFilter 柔边、模糊封面背景只有 35% 蒙版——在高分屏 +
/// 浅色封面上歌词灰软难辨。Linux 桌面改为：
///   - 关闭柔边抗锯齿（原生锐利抗锯齿）；
///   - 未播基线抬到 0.72 且不再二次减半；
///   - 关闭按行距渐隐，非当前行亮度一致；
///   - 翻译副行亮度 0.72；
///   - 播放页背景蒙版提高到 65%。
/// 同时锁定 Windows 等平台仍保持原 AM 默认，不产生跨平台回归。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final prefs = LyricPreferences.instance;

  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await prefs.reset();
  });

  test('Linux 默认关闭柔边与按行距渐隐，未播基线为 0.72', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await prefs.reset();

    expect(isLinuxDesktop, isTrue);
    expect(prefs.softEdgeAntiAlias, isFalse,
        reason: 'MaskFilter.blur 在 HiDPI 上让字形边缘发糊，Linux 默认必须关闭');
    expect(prefs.useLineDistanceOpacity, isFalse,
        reason: '非当前行应保持与手机歌词页一致的统一亮度');
    expect(prefs.unplayedOpacity, closeTo(0.72, 1e-9));
    expect(prefs.playedOpacity, closeTo(1.0, 1e-9));

    expect(LyricLayout.alphaBase, closeTo(0.72, 1e-9));
    expect(LyricLayout.brightAlphaFor(1.0), closeTo(1.0, 1e-9));
    expect(LyricLayout.darkAlphaFor(0.0), closeTo(0.72, 1e-9));
    expect(LyricLayout.darkAlphaFor(1.0), closeTo(0.72, 1e-9));
    expect(LyricLayout.translationOpacity, closeTo(0.72, 1e-9));
    expect(LyricLayout.aboveLineAlpha, closeTo(0.72, 1e-9));
    expect(
      LyricLayout.auxAlphaFor(
        isPlayed: true,
        mainAlpha: LyricLayout.playedOpacity,
      ),
      closeTo(0.72, 1e-9),
    );
  });

  test('Linux 行渲染：非当前行与当前行未唱字均为 0.72，已唱字 1.0', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await prefs.reset();

    final LineRenderer inactive = LineRenderer();
    inactive.setLineState(
      isActive: false,
      scale: LyricLayout.inactiveScale,
      blurActive: false,
    );
    for (int i = 0; i < 240; i++) {
      inactive.tick(1 / 60);
    }
    expect(inactive.targetAlpha, closeTo(0.72, 1e-9));
    expect(inactive.currentAlpha, closeTo(0.72, 1e-9));

    final WordRenderer active = WordRenderer();
    active.setLineState(isActive: true, scale: LyricLayout.activeScale);
    expect(active.sweepDarkAlpha, closeTo(0.72, 1e-9),
        reason: '当前行未唱部分必须与下方未播行同亮，不能淡到看不见');
    expect(active.dynamicBrightAlpha, closeTo(1.0, 1e-9));
    expect(active.dynamicDarkAlpha, closeTo(0.72, 1e-9));
  });

  test('Linux 仍尊重用户显式覆盖，reset 回到清晰默认', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    SharedPreferences.setMockInitialValues(<String, Object>{
      'lyric_soft_edge_antialias': true,
      'lyric_unplayed_opacity': 0.5,
      'lyric_line_distance_opacity': true,
    });
    await prefs.load();
    expect(prefs.softEdgeAntiAlias, isTrue);
    expect(prefs.unplayedOpacity, closeTo(0.5, 1e-9));
    expect(prefs.useLineDistanceOpacity, isTrue);

    await prefs.reset();
    expect(prefs.softEdgeAntiAlias, isFalse);
    expect(prefs.unplayedOpacity, closeTo(0.72, 1e-9));
    expect(prefs.useLineDistanceOpacity, isFalse);
  });

  test('Windows 等非 Linux 平台保持原 AM 默认', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await prefs.reset();

    expect(isLinuxDesktop, isFalse);
    expect(prefs.softEdgeAntiAlias, isTrue);
    expect(prefs.useLineDistanceOpacity, isTrue);
    expect(prefs.unplayedOpacity, closeTo(0.4, 1e-9));
    expect(LyricLayout.alphaBase, closeTo(0.2, 1e-9));
    expect(LyricLayout.translationOpacity, closeTo(0.5, 1e-9));
    expect(LyricLayout.aboveLineAlpha, closeTo(0.5, 1e-9));
  });

  test('Linux 播放页蒙版提高到 65%，其他平台保持 35%', () {
    final source =
        File('lib/modules/player/full_player_am.dart').readAsStringSync();
    expect(source, contains('isLinuxDesktop'));
    expect(source, contains('Color(0xA6000000)'));
    expect(source, contains('Color(0x59000000)'));
  });
}