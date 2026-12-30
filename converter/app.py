"""Unified drag-and-drop & CLI entrypoint for 437-skin-to-maV (Ma Skin Bridge)."""
from __future__ import annotations

import ctypes
import os
from pathlib import Path
import sys
import time

from . import __version__
from .msz import batch_conflicts, convert_input

APP_VERSION = __version__ + '.1'
APP_TITLE = f'MaSkin Bridge v{APP_VERSION}'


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


def run_batch(paths: list[Path]) -> int:
    total = len(paths)
    conflicts = batch_conflicts(paths)
    failed = 0
    started = time.perf_counter()
    terminal = bool(sys.stdout and sys.stdout.isatty())

    for idx, src in enumerate(paths, 1):
        prefix = f'[{idx}/{total}] ' if total > 1 else ''
        print(f'{prefix}正在转换 {src.name}', flush=True)
        inline = False

        def clear_progress() -> None:
            nonlocal inline
            if inline:
                print('\r' + ' ' * 48 + '\r', end='', flush=True)
                inline = False

        def on_progress(message: str) -> None:
            nonlocal inline
            if message.startswith('提示：'):
                clear_progress()
                print(message, flush=True)
            elif terminal and message.startswith(('转换 ', '合并皮肤资源', '正在生成 MSP')):
                clear_progress()
                print(message, end='', flush=True)
                inline = True

        try:
            if idx - 1 in conflicts:
                raise ValueError(f'多个输入指向同一文件 {conflicts[idx - 1]}')
            result = convert_input(src, progress=on_progress)
            clear_progress()
            outputs = result if isinstance(result, (list, tuple)) else [result]
            for out_path in outputs:
                print(f'已保存 {out_path}', flush=True)
        except Exception as err:
            clear_progress()
            print(f'转换失败　{err}', file=sys.stderr, flush=True)
            failed += 1

    if total > 1:
        elapsed = time.perf_counter() - started
        print(f'完成 {total - failed}/{total}　用时 {elapsed:.1f} 秒', flush=True)
    return int(failed > 0)


def _print_banner() -> None:
    print(APP_TITLE)
    print('将 .msz 或皮肤文件夹拖入窗口，按回车转换。', flush=True)


def _interactive_loop() -> int:
    _print_banner()
    last_code = 0
    while True:
        try:
            line = input('\n皮肤路径（留空退出）> ')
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
            input('\n回车退出')
        except (EOFError, KeyboardInterrupt):
            pass
    return code
