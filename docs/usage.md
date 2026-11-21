# 使用说明

## 1. Windows 单文件版（推荐）

工具已打包为单个独立可执行文件 `dist/msz转msp（把msz直接拖到上面）.exe`，无需安装 Python，也不需要任何 `.cmd` 启动脚本或额外文件夹。

### 日常转换（拖拽到 exe）
1. 准备好旧版 Malody 4.3.7 Key 皮肤文件（`.msz`）或解压后的皮肤文件夹（内含 `script-key-*K.mui`）。
2. **直接把文件或文件夹拖到 `msz转msp（把msz直接拖到上面）.exe` 图标上**（支持一次拖入多个）。
3. 弹出控制台显示转换进度；完成后会在原文件/文件夹的**同级目录**自动生成原生 Key 皮肤包 `.msp`（文件名空格与末尾小数点自动替换为 `_`，以兼容 Malody V 导入）。
4. 转换完成后按回车退出即可；若转换失败，会保留原有 `.msp` 并显示具体原因。

> 提示：如果直接双击打开了 `.exe`，也可以直接把 `.msz` 或皮肤文件夹拖进黑框窗口里按回车进行转换。

### 注意事项
- **禁止在原游戏安装目录内直接输出**：若输入文件位于 `Malody 4.3.7` 或 `Malody V` 安装目录内，程序会自动拒绝写入；请先复制到普通目录再拖入。
- **仅转换 Key 模式皮肤**：Slide / Pad / Taiko / Catch 等非 Key 模式皮肤会被自动识别并提示跳过。
- **不创建备份或修改原文件**：转换过程使用系统临时目录解包并在完成后自动清理，原始 `.msz` 全程只读。

---

## 2. 源码运行与命令行参数

安装依赖（Python 3.11+）：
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
