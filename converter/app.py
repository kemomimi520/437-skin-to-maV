"""Unified drag-and-drop & CLI entrypoint for 437-skin-to-maV (Ma Skin Bridge)."""
from __future__ import annotations

import ctypes
import os
from pathlib import Path
import sys
import time

from . import __version__
from .msz import batch_conflicts, convert_input

APP_VERSION = __version__
APP_TITLE = f'437-skin-to-maV ({APP_VERSION}) · Malody 4.3.7 -> Malody V 原生 Key 转换器'


def _configure_console() -> None:
    if os.name == 'nt':
        try:
            k32 = ctypes.windll.kernel32
            k32.SetConsoleOutputCP(65001)
            k32.SetConsoleCP(65001)
            k32.SetConsoleTitleW(APP_TITLE)
        except Exception:
            pass
    for stream in (sys.stdin, sys.stdout, sys.stderr):
        try:
            if stream is not None and hasattr(stream, 'reconfigure'):
                stream.reconfigure(encoding='utf-8', errors='replace')
        except Exception:
            pass


def owns_console() -> bool:
    """True only when launched in a dedicated Explorer console (double-click or drag-drop onto exe)."""
    if os.name != 'nt':
        return False
    try:
        if not (sys.stdin and sys.stdout and sys.stdin.isatty() and sys.stdout.isatty()):
            return False
        buf = (ctypes.c_uint32 * 4)()
        count = ctypes.windll.kernel32.GetConsoleProcessList(buf, 4)
        return count == 1
    except Exception:
        return False


def split_dropped_paths(raw: str) -> list[Path]:
    """Parse one or more Windows paths pasted or dragged into a console prompt."""
    text = raw.strip()
    if not text:
        return []
    if text.startswith('& '):
        text = text[2:].strip()
    # Fast path: the entire trimmed input (optionally wrapped in matching quotes) is a single existing path.
    unquoted = text[1:-1] if len(text) >= 2 and text[0] == text[-1] and text[0] in ('"', "'") else text
    if unquoted and Path(unquoted).exists():
        return [Path(unquoted)]

    tokens: list[str] = []
    buf: list[str] = []
    quote: str | None = None
    pos = 0
    while pos < len(text):
        ch = text[pos]
        pos += 1
        if quote:
            if quote == "'" and ch == "'" and text[pos:pos+1] == "'":
                # PowerShell escapes an apostrophe in a literal with two quotes.
                buf.append("'")
                pos += 1
            elif ch == quote:
                quote = None
            else:
                buf.append(ch)
        elif ch == '"' or (ch == "'" and not buf):
            quote = ch
        elif ch.isspace():
            if buf:
                tokens.append(''.join(buf))
                buf = []
        else:
            buf.append(ch)
    if buf:
        tokens.append(''.join(buf))
    return [Path(tok) for tok in tokens if tok]


def _format_size(path: Path) -> str:
    try:
        size = path.stat().st_size
    except OSError:
        return '?'
    if size >= 1024 * 1024:
        return f'{size / (1024 * 1024):.2f} MB'
    return f'{size / 1024:.1f} KB'


def run_batch(paths: list[Path]) -> int:
    total = len(paths)
    conflicts = batch_conflicts(paths)
    ok_count = 0
    fail_count = 0
    t_all = time.perf_counter()

    for idx, src in enumerate(paths, 1):
        print(f'\n[{idx}/{total}] 正在转换：{src.name}', flush=True)
        t0 = time.perf_counter()
        last_msg = ''
        is_tty = bool(sys.stdout and sys.stdout.isatty())
        inline_len = 0

        def clear_inline() -> None:
            nonlocal inline_len
            if inline_len > 0:
                print('\r' + (' ' * inline_len) + '\r', end='', flush=True)
                inline_len = 0

        def on_progress(msg: str) -> None:
            nonlocal last_msg, inline_len
            if msg == last_msg:
                return
            last_msg = msg
            if msg.startswith('正在生成原生组件：'):
                if is_tty:
                    line = f'  {msg}'
                    pad = max(0, inline_len - len(line))
                    print('\r' + line + (' ' * pad), end='', flush=True)
                    inline_len = len(line)
                return
            if msg.startswith('提示：') or msg.startswith('正在'):
                clear_inline()
                print(f'  {msg}', flush=True)

        try:
            if idx - 1 in conflicts:
                raise ValueError(f'多个输入会写入同一 MSP，已跳过冲突项：{conflicts[idx - 1]}')
            result = convert_input(src, progress=on_progress)
            clear_inline()
            outputs = list(result) if isinstance(result, (list, tuple)) else [result]
            elapsed = time.perf_counter() - t0
            print(f'[成功] 耗时 {elapsed:.2f}s，已生成原生 Key (.msp)：', flush=True)
            for out_path in outputs:
                print(f'  {out_path}', flush=True)
                print(f'  ({_format_size(out_path)})', flush=True)
            ok_count += 1
        except Exception as err:
            clear_inline()
            elapsed = time.perf_counter() - t0
            print(f'[失败] 耗时 {elapsed:.2f}s：{err}', file=sys.stderr, flush=True)
            fail_count += 1

    total_elapsed = time.perf_counter() - t_all
    print('\n' + '=' * 60, flush=True)
    print(f'全部完成：成功 {ok_count} 个，失败 {fail_count} 个（总耗时 {total_elapsed:.2f}s）', flush=True)
    return 0 if fail_count == 0 else 1


def _print_banner() -> None:
    print('=' * 60)
    print(f' {APP_TITLE}')
    print('=' * 60)
    print('用法：直接把 .msz 文件或 4.3.7 皮肤文件夹拖到本 exe 图标上即可转换！')
    print('      生成的原生 Key (.msp, free=false) 会自动保存在原文件同级目录。')
    print('      （也支持把文件直接拖进当前窗口后按回车转换；直接按回车退出）')
    print('=' * 60, flush=True)


def _interactive_loop() -> int:
    _print_banner()
    last_code = 0
    while True:
        try:
            line = input('\n请拖入 .msz 或皮肤文件夹路径（直接回车退出）：')
        except (EOFError, KeyboardInterrupt):
            break
        raw = line.strip()
        if not raw or raw.lower() in ('q', 'quit', 'exit'):
            break
        paths = split_dropped_paths(raw)
        if not paths:
            continue
        last_code = run_batch(paths)
    return last_code


def main(argv: list[str] | None = None) -> int:
    _configure_console()
    raw_args = list(sys.argv[1:] if argv is None else argv)

    no_pause = False
    if '--no-pause' in raw_args:
        no_pause = True
        raw_args = [a for a in raw_args if a != '--no-pause']

    if raw_args and raw_args[0] in ('-V', '--version'):
        print(f'437-skin-to-maV {APP_VERSION}')
        return 0

    # Any CLI flag (-h/--help, -o/--output, --keys, --ratio, --draft, --preview, etc.)
    # routes directly to the full CLI parser without pausing.
    if any(arg.startswith('-') for arg in raw_args):
        from .cli import main as cli_main
        return cli_main(raw_args)

    # Double-clicked with no arguments -> show banner + drag-into-window interactive prompt.
    if not raw_args:
        return _interactive_loop()

    # Drag-and-drop mode (one or more .msz files / 4.3.7 skin folders).
    code = run_batch([Path(a) for a in raw_args])
    if not no_pause and owns_console():
        try:
            input('\n按回车键退出...')
        except (EOFError, KeyboardInterrupt):
            pass
    return code
