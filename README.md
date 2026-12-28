# 437-skin-to-maV

Malody 4.3.7 `.msz` / 皮肤文件夹 → Malody V 原生 Key (`.msp`, `free=false`) 皮肤转换工具。  
Convert legacy **Malody 4.3.7** Key-mode skins (`.msz` or skin folders) into **Malody V** native Key skin packages (`.msp`, `free=false`).

[下载 Windows 版](https://github.com/kemomimi520/437-skin-to-maV/releases/latest) · [在线转换](https://om.pip.wang/tools/msz-to-msp/) · [使用说明](docs/usage.md) · [验证范围](docs/STATUS.md)

**v0.3.0-dev15** 减少了长条、数字和特效在游戏中的重复计算，保留宽长条和 4.3.7 默认 Combo 动画。要让已有皮肤用上优化，请用原始 `.msz` 或 4.3.7 皮肤文件夹重新转换，再导入 MaV。

此版本供测试。游戏负责输入、判定、计分和 Replay。Android 实机、皮肤上传和真人正常游玩的成绩上传仍待验证。

## 快速使用 / Quick Start

### Windows

从 [Releases](https://github.com/kemomimi520/437-skin-to-maV/releases/latest) 下载 `Ma-Skin-Bridge-0.3.0-dev15-win-x64.exe`。将一个或多个 `.msz` 或 4.3.7 皮肤文件夹拖到 EXE 图标上。默认在输入旁边生成 `.msp`，无需安装 Python。

输入位于游戏安装目录时，用 `-o` 指定游戏目录外的输出位置。下面的命令适用于 PowerShell。

```powershell
.\Ma-Skin-Bridge-0.3.0-dev15-win-x64.exe --version
.\Ma-Skin-Bridge-0.3.0-dev15-win-x64.exe ".\皮肤.msz" -o ".\output\皮肤.msp"
```

### 浏览器

打开[在线转换器](https://om.pip.wang/tools/msz-to-msp/)，等到“转换器已就绪”后选择皮肤，完成后点击文件名下载。页面会联网加载转换程序、字体和所需资源。普通转换在浏览器内完成，提交反馈是另一个操作。

### 从源码运行

使用 Windows、Python 3.11 或更高版本。运行时依赖 Pillow 和 protobuf。内置的 FreeType 2.5.0 用于字体度量和栅格化。

```powershell
python -m pip install -r requirements.txt
python -X utf8 ma_skin_bridge.py ".\皮肤.msz" -o ".\output\皮肤.msp"
python -X utf8 -m unittest discover -s tests -p "test_*.py" -v

# 可选，打包本地单文件 EXE
python -m pip install pyinstaller
python -X utf8 tools/build_exe.py
```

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
