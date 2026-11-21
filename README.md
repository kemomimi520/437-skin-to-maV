# 437-skin-to-maV

Malody 4.3.7 `.msz` / 皮肤文件夹 → Malody V 原生 Key (`.msp`, `free=false`) 皮肤转换工具。  
Convert legacy **Malody 4.3.7** Key-mode skins (`.msz` or skin folders) into **Malody V** native Key skin packages (`.msp`, `free=false`).

---

## 快速使用 / Quick Start

### 方式 1：Windows 单文件版（推荐 / Recommended）
前往 **Releases** 下载单个独立可执行文件 `msz转msp（把msz直接拖到上面）.exe`（无需解压、无需安装 Python、无 `.cmd` 脚本）：
- **直接拖拽转换**：把一个或多个 `.msz` 文件（或解压后的 4.3.7 皮肤文件夹）**直接拖到 `.exe` 图标上**，转换完成后会在原文件同级目录下自动生成原生 Key `.msp`（文件名空格自动规范为 `_` 以兼容 MaV 导入）。
- **双击打开**：若直接双击运行，也可以把文件/文件夹拖进黑框窗口后按回车转换。
- **命令行调用**：
  ```cmd
  "msz转msp（把msz直接拖到上面）.exe" "你的皮肤.msz"
  ```

### 方式 2：从源码运行 / Run from Source
需要 **Windows** + Python 3.11+（仅依赖 `pillow` 与 `protobuf`；内置 `converter/data/freetype250.dll` 用于 FreeType 2.5.0 字体度量与栅格化）：

```bash
pip install -r requirements.txt

# 直接转换 .msz 或 4.3.7 皮肤文件夹（输出到同级目录）
python -X utf8 ma_skin_bridge.py path/to/skin.msz

# 指定输出目录
python -X utf8 ma_skin_bridge.py path/to/skin.msz -o output/

# 自行打包单文件 Windows exe（需额外安装 pyinstaller）
pip install pyinstaller
python -X utf8 tools/build_exe.py
```

---

## 核心特性 / Features

- **原生 Key 后端 (`free=false`)**：保留 Malody V 原生 `ProcessorKey`、判定、计分、Replay 与成绩机制，不使用旧 Free 兼容模式替代判定器或修改计分/排名条件。
- **多键数 / 多平台 / 宽高比分支**：自动打包全部 `script-key-*K.mui` 键数、Windows / Android 入口与比例分支，并自动解绑非激活键数分支的原生 UI 触发器。
- **高性能 2D / 3D 渲染**：支持 Scale3 / Part3 / Scale3Part3 / Tile3 与 `@apply 3d` 面板 UI 投影，内置跨帧矩阵基向量缓存、近裁剪面网格拓扑/UV 解耦缓存、Sprite 四角 UV 弱表缓存及隐藏动画裁剪。
- **长条与贴图保真**：修正透明边缘溢色（black-fringe bleed）与图集半像素 UV 采样接缝，无挡板时自动隐藏闲置默认挡板图元。
- **Key 音联动原生设置**：转换后的 `@best` / `@cool` / `@good` / `@miss` 打击音效（`type=5006`）在单键与多键包中均实时遵循 Malody V 内置 Key 音开关（`key_sound` / `auto_key`）与打击音量，并自动静音非激活分支音效。
- **4.3.7 暂停键与左上角触控区**：当 `.mui` 未定义 `pause` 且原皮肤含 `ui-play-pause.png`（含透明占位图）时，按 4.3.7 布局在左上角生成暂停触控区；否则保留 MaV 默认暂停按钮。

---

## 项目结构 / Project Structure

```text
437-skin-to-maV/
├── ma_skin_bridge.py      # 统一入口（拖拽批量转换 + CLI）
├── converter/             # 核心编译器、原生 Key 后端、运行时 Lua 与内置数据
│   ├── app.py             # 拖拽/控制台前端
│   ├── cli.py             # 高级命令行参数入口
│   ├── msz.py             # .msz / 皮肤文件夹打包与原子导出
│   ├── native_key.py      # 原生 Key (free=false) 编译器
│   ├── *.lua              # 嵌入 .msp 的原生 Key 运行时适配脚本
│   └── data/              # protobuf 描述、4.3.7 缺省资源、FreeType 2.5.0 与字库
├── tools/
│   └── build_exe.py       # PyInstaller 单文件 exe 打包脚本
├── docs/
│   ├── usage.md           # 使用说明
│   └── STATUS.md          # 近期验证与状态摘要
├── tests/                 # 自动化回归测试
├── requirements.txt
└── LICENSE
```

---

## 开源协议与致谢 / License & Credits

本项目源码采用 [MIT License](LICENSE) 开源。  
内置运行时字体与光栅库遵循各自原许可证：
- FreeType (`converter/data/FreeType-LICENSE.txt`)
- Source Han Sans (`converter/data/SourceHan-LICENSE.txt`)
