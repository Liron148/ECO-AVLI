"""Prints reduced screenshots as base64 so they can be reviewed from the build log alone."""
import base64, json, pathlib, subprocess, sys

out = pathlib.Path(sys.argv[1])
pictures = {}
for manifest in out.glob("*/manifest.json"):
    for test in json.loads(manifest.read_text()):
        for a in test.get("attachments", []):
            name = a.get("suggestedHumanReadableName", a["exportedFileName"]).split("_")[0]
            pictures[name] = manifest.parent / a["exportedFileName"]
if (out / "received-from-app.png").exists():
    pictures["received-from-app"] = out / "received-from-app.png"
for name, path in sorted(pictures.items()):
    if path.suffix.lower() not in (".png", ".jpg", ".jpeg", ".heic"):
        continue
    small = pathlib.Path("/tmp") / f"{path.stem}-small.jpg"
    kind = ["-s", "format", "png"] if name == "received-from-app" else ["-s", "format", "jpeg", "-s", "formatOptions", "62"]
    if name == "received-from-app":
        small = small.with_suffix(".png")
    if subprocess.run(["sips", *kind, "-Z", "900", str(path), "--out", str(small)], capture_output=True).returncode:
        continue
    data = base64.b64encode(small.read_bytes()).decode()
    print(f"SHOT-BEGIN {name}{small.suffix}")
    for i in range(0, len(data), 4000):
        print("SHOT " + data[i:i + 4000])
    print("SHOT-END")
