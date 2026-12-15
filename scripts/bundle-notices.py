"""Keep notices for linked bridges and packages used by the bundled editor."""
from pathlib import Path
import sys

notices = [
    "Touch Bar Studio builds on MTMR Designer by Jose and MTMR by Anton Palgunov.\n"
    "Source and credits are available at https://github.com/Caylum-Hudson/touch-bar-studio",
    Path("mtmr-src/LICENSE").read_text(),
]
for name in ("react", "react-dom", "scheduler", "@dnd-kit/core", "@dnd-kit/sortable",
             "@dnd-kit/utilities", "@dnd-kit/accessibility", "tslib"):
    candidates = sorted((Path("node_modules") / name).glob("LICENSE*"))
    if not candidates:
        raise SystemExit(f"Missing license file for bundled package: {name}")
    notices.append(name + "\n" + candidates[0].read_text())
Path(sys.argv[1]).write_text("\n\n".join(notices))
