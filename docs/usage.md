# 使用说明

**Windows**　[下载 EXE](https://github.com/kemomimi520/437-skin-to-maV/releases/latest)，把一个或多个 `.msz` 或 4.3.7 皮肤文件夹拖到图标上。生成的 `.msp` 保存在输入旁边。

**网页版**　打开[在线转换器](https://om.pip.wang/tools/msz-to-msp/)，选择皮肤，完成后点文件名下载。

在 Malody V 中导入 `.msp`。更新已有皮肤时，用原始文件重新转换并导入。

## 指定保存位置

```powershell
.\Ma-Skin-Bridge-0.3.0-dev15.1-win-x64.exe ".\皮肤.msz" -o ".\Skin.msp"
```

## 从源码运行

在 Windows x64 上使用 Python 3.11。

```powershell
python -m pip install -r requirements.txt
python ma_skin_bridge.py ".\皮肤.msz"
```

## 构建单文件 EXE

```powershell
python -m pip install -r requirements-build.txt
python tools/build_exe.py
```

生成的 EXE 位于 `dist` 文件夹。
