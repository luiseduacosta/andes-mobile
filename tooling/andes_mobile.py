#!/usr/bin/env python3
"""Convenience launcher for the ANDES mobile corpus pipeline."""

from __future__ import annotations

import sys
from pathlib import Path

TOOLING_DIR = Path(__file__).resolve().parent
if str(TOOLING_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLING_DIR))

from andes_pipeline.cli import main  # noqa: E402

if __name__ == "__main__":
    raise SystemExit(main())
