"""Keep notices for linked bridges and packages used by the bundled editor."""
from pathlib import Path
import sys

bridge = Path("mtmr-src/MTMR/CBridge")
notices = [
    "Touch Bar Studio builds on MTMR Designer by Jose and MTMR by Anton Palgunov.\n"
    "Source and credits are available at https://github.com/Caylum-Hudson/touch-bar-studio",
    Path("mtmr-src/LICENSE").read_text(),
    (bridge / "LaunchAtLoginController.m").read_text().split("#import")[0],
    (bridge / "AMR_ANSIEscapeHelper.m").read_text().split("*/")[0] + "*/",
]
for name in ("react", "react-dom", "scheduler", "@dnd-kit/core", "@dnd-kit/sortable",
             "@dnd-kit/utilities", "@dnd-kit/accessibility", "tslib"):
    license_file = next((Path("node_modules") / name).glob("LICENSE*"))
    notices.append(name + "\n" + license_file.read_text())
Path(sys.argv[1]).write_text("\n\n".join(notices))
