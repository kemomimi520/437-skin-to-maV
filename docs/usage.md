# 使用说明

## 1. Windows 单文件版和网页版

从 [Releases](https://github.com/kemomimi520/437-skin-to-maV/releases/latest) 下载 Windows x64 单文件程序，或打开[在线转换器](https://om.pip.wang/tools/msz-to-msp/)。手机可直接使用浏览器转换。网页首次打开会加载 Pyodide 和所需的转换资源。

1. 选择 4.3.7 Key 皮肤包 `.msz` 或包含 `script-key-*K.mui` 的皮肤文件夹。
2. Windows 下将输入拖到 EXE 图标上，也可双击后将路径拖进窗口并按回车。网页端选择输入后等候转换。
3. EXE 默认把生成的 `.msp` 放在输入旁边。网页端点击结果中的文件名下载。多种键数可以共用一个包。
4. 导入 Malody V 后，在对应键数的 Key 谱面中检查效果。转换日志中的提示及包内的 `conversion-report.json` 会标出未验证项目。

**更新旧皮肤**时请重新转换原始输入并导入新生成的 MSP。渲染脚本保存在每个 MSP 内，更新 EXE 或刷新网页不会改变已经导入的皮肤。无需调整显示器刷新率、帧率上限或垂直同步。

原始输入按只读方式处理，输出路径应选在游戏安装目录之外。Windows 下可用 PowerShell 指定单个输入和输出位置。

```powershell
.\Ma-Skin-Bridge-0.3.0-dev15-win-x64.exe ".\皮肤.msz" -o ".\output\皮肤.msp"
Get-FileHash -Algorithm SHA256 -LiteralPath ".\output\皮肤.msp"
```

核对网页版和桌面版时请使用相同版本和同一个输入文件。原包与解压后的文件夹有不同的来源信息，可能生成不同的整包哈希。

### 怎样看帧率

游戏角落的 FPS 主要反映引擎更新速度。MaV 可以在多个引擎帧中沿用同一次音符位置更新。比较同一谱面、同一时段和相同设置下的 **1% low** 与 **0.1% low**，可以看出慢帧有没有改善。这两个数字越高，慢帧通常越短。偶发的卡顿还要看最长单帧耗时，越小越好。

在 165 Hz 显示器上，一个刷新周期约为 6.06 毫秒。游戏每秒可以更新上千次，屏幕仍然只能按设备和系统实际送显节奏更新。如果只有人物或打击动画看起来一格一格地动，还要看原皮肤每张贴图显示多久。例如每帧 40 毫秒的图集每秒只换 25 张。转换器保留这些动画的原始速度。

[查看本版的同谱实测、送显记录与验证范围](STATUS.md)

## 2. 源码运行与命令行参数

以下命令适用于安装了 Python 3.11 或更高版本的 Windows 环境。
```bash
pip install -r requirements.txt
```

常用命令：
```bash
# 直接转换 .msz 或皮肤文件夹（输出到同级目录）
python -X utf8 ma_skin_bridge.py "你的皮肤.msz"

# 同时批量转换多个皮肤
python -X utf8 ma_skin_bridge.py "皮肤A.msz" "皮肤B.msz"

# 指定输出目录或输出路径
python -X utf8 ma_skin_bridge.py "你的皮肤.msz" -o output/

# 也可以以模块方式运行
python -X utf8 -m converter "你的皮肤.msz"
```

---

## 3. 重新打包单文件 `.exe`

```bash
pip install pyinstaller
python -X utf8 tools/build_exe.py
```

构建完成后会在 `dist/msz转msp（把msz直接拖到上面）.exe` 生成全新的独立单文件可执行程序，不残留中间 `build/` 或 `.spec` 文件。
