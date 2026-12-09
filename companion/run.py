#!/usr/bin/env python3
"""Run the companion from its source files, for development: python3 companion/run.py [--port N].
(Players get the single packed file, tools/build_companion.py.)"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from flightcompanion.main import main  # noqa: E402

if __name__ == "__main__":
    main()
