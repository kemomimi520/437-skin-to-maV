# Malody 4.3.7 `.msz` -> Malody V `.msp` 状态报告

更新时间：2026-11-21

## 交付状态（Windows 原生 Key · `free=false`）

- **合规机制**：已启用 `meta.free = false` 原生 Key 转换导出（`native_ui.lua` + 原生 `ProcessorKey` / `NoteLayer` / `JudgeLogicKey` / Replay），旧版 Free 模式导出（`compile_skin` / `compile_preview`）继续保持停用。
- **核心转换与运行时能力**：
  - [converter/msz.py](../converter/msz.py) & [converter/native_multikey.py](../converter/native_multikey.py)：支持 `.msz` 与皮肤文件夹全分支（多键数 / PC / Android / 宽高比）合规打包，采用显式字段白名单重写模块句柄（避免误改配置关键字），支持 `-o` 直接输出到目标路径而不污染源目录。
  - [converter/native_source_input.lua](../converter/native_source_input.lua) & [converter/legacy_scroll.lua](../converter/legacy_scroll.lua)：支持 Malody V 原生 Key 全部谱面格式（`.mc` / `.osu` / `.sm` / `.bms` / `.qua` / VividStasis）及 `Const` / `Less` Mod，通过纯 C# `ChartPlayer.onChartLoaded` 委托在 Loading 阶段提前预解析谱面并消除开局卡顿与 Note 抢跑。
  - [converter/native_key.py](../converter/native_key.py) & [converter/native_ui.lua](../converter/native_ui.lua)：
    - 修复部分贴图缺失回退、`size` 负值/纵横比锁定、黑色 LN 头部透明溢色（`_bleed_transparent_rgb`）与 `overlap_image` UV 接缝、轨道无挡板时闲置默认挡板抑制（`syncIdleDefaultCover`）。
    - 转换 `@best` / `@cool` / `@good` / `@miss` 打击音效（`type=5006`）并在单键/多键包中正确加前缀写入 `ui['hitsounds']`；`native_ui.lua` 采用类型驱动反射兜底，实时同步 Malody V 的 `key_sound` / `auto_key` / `hit_volume` 设置，强制静音非激活分支 `SkinRuntimeSound`，并在暂停恢复第 0 帧立刻同步。
    - 修复 `p3Rigid` 2D 刚体优化、`UpdateProjectedFast` 长条断押变灰样式更新、`NativeUiMusicbar.Resolve` O(1) 索引、`LegacyLifetime` 退役内存释放、`w` 单位横轴宽高比缩放与 Android `/system/fonts/` 字体回退。
  - [converter/app.py](../converter/app.py) & `tools/build_exe.py`：统一拖拽/控制台与单文件 `.exe` 打包前端。

## 最近一次完整验证实证

1. **全量单元测试**（`python -X utf8 -m unittest discover -s tests -p "test_*.py"`）：全部通过（含新增 `.sm`/预加载/Key 音 5 层/结构化句柄/Android 字体回归测试）。
2. **实机 `--read-only-install` `ScenePlay` 验证（Windows `Malody V.exe`，2026-11-17）**：
   - `PE直轨改.msp` Key 音开关对照：
     - `key_sound=0, hit_volume=30`（`output/probe-pe-final-off`）：`KeySoundBase.zjt=false`，激活分支 `k4_windows_native-sound-best/cool/good` 的实际 `cdm` 音量全部为 **`0.0`**，`native_skin_lua_errors=[]`，`binary_files_unchanged=True`。
     - `key_sound=1, hit_volume=30`（`output/probe-pe-final-on`）：`KeySoundBase.zjt=true`、`zvs=0.30000001192093`，激活分支 `k4_windows_native-sound-best/cool/good` 实际 `cdm` 音量全部同步为 **`0.30000001192093`**；透明 `ui-play-pause.png` 生成的 `SkinActionPause` 激活于屏幕左上角 `[0, 10] - [100, 110]`（`raycast_target=true`）。
   - `最终版3安卓.msp` & `SHIFTED_6_EXPRESSIVE_HARMONY.msp` 暂停控制与视觉验证：
     - `最终版3安卓`（含全透明 `ui-play-pause.png`）：左上角不可见且 `SkinActionPause` 激活于 `[0, 10] - [100, 110]`（`raycast_target=true`）。
     - `SHIFTED 6`（无 `#pause` 且无 `ui-play-pause.png`）：原生 `WidgetButtonPause` 激活显示于左上角（`active=true`）。

## 保留的未验证边界

- `skin_upload_verified = false`、`normal_score_submission_verified = false`、`full_acceptance = false`：需在线下/线上客户端实测皮肤上传及正常联网游玩成绩上传。
- 本轮 `.sm` 4K / 开局预加载 / 单多键 Key 音修复尚待实机 `--read-only-install` 与 Android 实机端到端复验。
