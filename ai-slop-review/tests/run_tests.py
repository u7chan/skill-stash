#!/usr/bin/env python3
"""scan_slop.py の回帰テスト。

- fixtures/slop: すべての規則が1件以上検出されること
- fixtures/clean: warn / error が0件であること

使い方: python tests/run_tests.py
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "scripts"))

import scan_slop  # noqa: E402


def main():
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")
    failed = False

    _, slop = scan_slop.scan([os.path.join(HERE, "fixtures", "slop")])
    found = {f.rule for f in slop}
    missing = sorted(set(scan_slop.RULES) - found)
    if missing:
        failed = True
        print(f"NG slop: 検出されなかった規則 {', '.join(missing)}")
    else:
        print(f"OK slop: {len(scan_slop.RULES)} 規則すべて検出（{len(slop)} 件）")

    _, clean = scan_slop.scan([os.path.join(HERE, "fixtures", "clean")])
    bad = [f for f in clean if f.severity in ("warn", "error")]
    if bad:
        failed = True
        print("NG clean: 誤検出")
        for f in bad:
            print(f"  {f.rule} {f.file}:{f.line} {f.snippet}")
    else:
        print(f"OK clean: warn/error なし（info {len(clean)} 件）")

    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
