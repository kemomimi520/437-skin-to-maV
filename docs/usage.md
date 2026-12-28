# 使用说明

## 1. Windows 单文件版和网页版

从 [Releases](https://github.com/kemomimi520/437-skin-to-maV/releases/latest) 下载 Windows x64 单文件程序，或打开[在线转换器](https://om.pip.wang/tools/msz-to-msp/)。手机可直接使用浏览器转换。网页首次打开会加载 Pyodide 和所需的转换资源。

1. 选择 4.3.7 Key 皮肤包 `.msz` 或包含 `script-key-*K.mui` 的皮肤文件夹。
2. Windows 下将输入拖到 EXE 图标上，也可双击后将路径拖进窗口并按回车。网页端选择输入后等候转换。
3. EXE 默认把生成的 `.msp` 放在输入旁边。网页端点击结果中的文件名下载。多种键数可以共用一个包。
4. 导入 Malody V 后，在对应键数的 Key 谱面中检查效果。转换日志中的提示及包内的 `conversion-report.json` 会标出未验证项目。

原始输入按只读方式处理，输出路径应选在游戏安装目录之外。Windows 下可用 PowerShell 指定单个输入和输出位置。

```powershell
.\Ma-Skin-Bridge-0.3.0-dev14-win-x64.exe ".\皮肤.msz" -o ".\output\皮肤.msp"
Get-FileHash -Algorithm SHA256 -LiteralPath ".\output\皮肤.msp"
```

核对网页版和桌面版时请使用相同版本和同一个输入文件。原包与解压后的文件夹有不同的来源信息，可能生成不同的整包哈希。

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
