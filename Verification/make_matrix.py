"""Writes docs/FEATURE_MATRIX.md from App/Resources/features.json. --check only compares."""
import json, pathlib, sys
from collections import Counter

root = pathlib.Path(__file__).resolve().parent.parent
features = json.loads((root / "App/Resources/features.json").read_text())
names = {"built": "Built", "partial": "Partial", "onGlasses": "On the glasses",
         "needsServer": "Needs a paid server", "notPossible": "Not allowed by iOS", "planned": "Not built"}
classes = {"realtime": "Real-time", "aiAdvanced": "AI advanced", "cloud": "Cloud ultra", "experimental": "Experimental"}
count = Counter(f["status"] for f in features)
lines = [
    "# Feature matrix", "",
    "Generated from `App/Resources/features.json` by `Verification/make_matrix.py`. **Built** and **Partial** mean the "
    "code exists and compiles; none of it is yet verified on a physical iPhone or on the glasses.", "",
    ", ".join(f"{names[k]}: {count[k]}" for k in names if count[k]) + ".", "",
    "| # | Feature | Status | Class | Unit tests | Needs | What exists / limitation | Acceptance |",
    "|--|--|--|--|--|--|--|--|",
]
for f in features:
    cells = [str(f["id"]), f["name"]["en"], names[f["status"]], classes[f["execution"]], f.get("tests", "—"),
             f["requires"], f["note"]["en"], f["acceptance"]]
    lines.append("| " + " | ".join(c.replace("|", "/") for c in cells) + " |")
text = "\n".join(lines) + "\n"
out = root / "docs/FEATURE_MATRIX.md"
if "--check" in sys.argv:
    if out.read_text() != text:
        print("docs/FEATURE_MATRIX.md is out of date")
        sys.exit(1)
else:
    out.write_text(text)
print("feature matrix:", dict(count))
