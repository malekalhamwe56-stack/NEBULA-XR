"""Downloads Apple's Core ML conversion of Depth Anything V2 Small (Apache-2.0) into the app.
Run by the build; the app still builds without it, and 2D-to-3D then reports that it is missing."""
import json, os, sys, urllib.request

REPO = "apple/coreml-depth-anything-v2-small"
NAME = "DepthAnythingV2SmallF16.mlpackage"
dest = os.path.join(os.path.dirname(__file__), "..", "App", "Resources", "Models")

def get(url):
    with urllib.request.urlopen(url, timeout=120) as response:
        return response.read()

try:
    listing = json.loads(get(f"https://huggingface.co/api/models/{REPO}/tree/main/{NAME}?recursive=true"))
    files = [item["path"] for item in listing if item.get("type") == "file"]
    if not files:
        raise RuntimeError("no files listed")
    for path in files:
        target = os.path.join(dest, path)
        os.makedirs(os.path.dirname(target), exist_ok=True)
        with open(target, "wb") as out:
            out.write(get(f"https://huggingface.co/{REPO}/resolve/main/{path}"))
    print(f"::notice::Depth model added ({len(files)} files)")
except Exception as error:  # the build continues without 2D-to-3D
    print(f"::warning::Depth model not downloaded: {error}")
    sys.exit(0)
