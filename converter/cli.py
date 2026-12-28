"""Command-line entry point for the native Key compiler."""
from __future__ import annotations

import argparse
import json
from pathlib import Path
import sys
import zipfile

from .msz import convert_input


def main(argv=None):
    parser = argparse.ArgumentParser(description='Malody 4.3.7 → Malody V 原生 Key 皮肤转换')
    parser.add_argument('source', type=Path, help='旧版 .msz 或皮肤文件夹')
    parser.add_argument('--output', '-o', type=Path, help='目标文件夹或 .msp 文件路径')
    # Recognize retired flags so automation gets a clear failure, never an
    # apparently successful conversion that silently ignored its arguments.
    parser.add_argument('--keys', default='all', help=argparse.SUPPRESS)
    for name in ('--ratio', '--ui-rounding-height', '--native-font-bank'):
        parser.add_argument(name, help=argparse.SUPPRESS)
    for name in ('--draft', '--preview', '--native-font-runtime-cache'):
        parser.add_argument(name, action='store_true', help=argparse.SUPPRESS)
    args = parser.parse_args(argv)
    try:
        if (args.keys != 'all' or args.ratio is not None or args.ui_rounding_height is not None
                or args.native_font_bank is not None or args.native_font_runtime_cache
                or args.draft or args.preview):
            raise ValueError('指定了已停用的旧版参数。原生 Key 入口自动选择键数和宽高比分支，仅支持 -o 指定输出。')
        generated = convert_input(args.source, output=args.output)
        packages = list(generated) if isinstance(generated, (list, tuple)) else [generated]
        payload = {'source': str(args.source), 'package': str(packages[0]), 'free': False}
        if len(packages) > 1:
            payload['packages'] = [str(p) for p in packages]
        print(json.dumps(payload, ensure_ascii=False))
        return 0
    except (ValueError, OSError, zipfile.BadZipFile, zipfile.LargeZipFile, NotImplementedError) as error:
        print(str(error), file=sys.stderr)
        return 1


if __name__ == '__main__':
    raise SystemExit(main())
