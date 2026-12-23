"""Prints the newest NebulaXR crash report as GitHub error lines: reason and the crashed thread."""
import glob, json, os

found = sorted(glob.glob(os.path.expanduser("~/Library/Logs/DiagnosticReports/**/NebulaXR*.ips"), recursive=True),
               key=os.path.getmtime)
if not found:
    print("::error::No crash report was written")
    raise SystemExit
report = json.loads(open(found[-1]).read().split("\n", 1)[1])
print("::error::" + json.dumps({k: report.get(k) for k in ("exception", "termination", "asi")})[:900])
images = report.get("usedImages", [])
thread = report["threads"][report.get("faultingThread", 0)]
frames = report.get("lastExceptionBacktrace") or thread["frames"]
lines = [f"{images[f['imageIndex']].get('name', '?')} {f.get('symbol', '?')} {f.get('sourceFile', '')}:{f.get('sourceLine', '')}"
         for f in frames[:28]]
print("::error::" + " | ".join(lines)[:3500])
