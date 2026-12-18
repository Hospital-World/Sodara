"""Offline preflight, before constructing a local or distributable DMG."""
import argparse
import hashlib
import json
from pathlib import Path
import plistlib
import re
import subprocess


def require(ok, message):
    if not ok:
        raise SystemExit(message)


def output(*args):
    return subprocess.check_output(args, stderr=subprocess.STDOUT, text=True)


parser = argparse.ArgumentParser()
parser.add_argument("app", type=Path)
parser.add_argument("--distribution", action="store_true")
args = parser.parse_args()
repo = Path(__file__).resolve().parents[1]
contents = args.app / "Contents"
resources = contents / "Resources"
require(not args.app.is_symlink(), "Unexpected app symlink")
info = plistlib.loads((contents/"Info.plist").read_bytes())
require(info["CFBundleIdentifier"] == "app.sodara.studio", "Unexpected identifier")
require(re.fullmatch(r"\d+\.\d+\.\d+", info["CFBundleShortVersionString"]), "Invalid version")
require(info["CFBundleVersion"].isdigit(), "Invalid build number")
require(re.fullmatch(r"(rc\.\d+)?", info.get("SodaraReleaseChannel","")), "Invalid channel")
require(info["LSMinimumSystemVersion"] == "14.4", "Review deployment target")
output("codesign","--verify","--deep","--strict",args.app)
manifest = resources/"models.json"
require(manifest.read_bytes() == (repo/"resources/manifests/models.json").read_bytes(), "Stale manifest")
models = json.loads(manifest.read_bytes())
require(set(models) == {"small","tiny","medium","enhanced"} and len(models["small"])==4, "Incomplete catalog")
paths = {"Info.plist","_CodeSignature/CodeResources","MacOS/Sodara","MacOS/SodaraOCR"}
paths.update("Resources/"+name for name in ("models.json","SodaraFold.icns","SodaraMark.png","SodaraMenuTemplate.png","SodaraMenuTemplate@2x.png"))
for part in models["small"]:
    path = resources/"small"/part["name"]
    require(path.stat().st_size == part["size"] and hashlib.sha256(path.read_bytes()).hexdigest()==part["sha256"],"Small integrity failure")
    paths.add("Resources/small/"+part["name"])
notices = {p.name for p in (repo/"resources/licenses").glob("*.txt")}
require({"Apache-2.0.txt","Attribution.txt","ORT-notices.txt","ORT.txt","Toccata.txt","jsonhpp.txt","llama-dependencies.txt","llama.cpp.txt"} <= notices,"Licenses missing")
for name in notices:
    path=resources/"licenses"/name
    require(path.read_bytes()==(repo/"resources/licenses"/name).read_bytes(), "Notice mismatch: "+name)
    paths.add("Resources/licenses/"+name)
libs = {"lib"+n+".1.dylib" for n in ("ggml","ggml-base","ggml-blas","ggml-cpu","ggml-metal","mtmd","llama","onnxruntime")}
paths.update("Frameworks/"+name for name in libs)
actual=set()
for path in contents.rglob("*"):
    require(not path.is_symlink(),"Unexpected link: "+str(path))
    if path.is_file():
        actual.add(str(path.relative_to(contents)))
require(actual==paths,"Bundle file mismatch: "+str(actual^paths))
for name in sorted(paths):
    if not name.startswith(("Frameworks/","MacOS/")):
        continue
    path = contents/name
    require(output("lipo","-archs",path).strip()=="arm64","Unexpected architecture "+name)
    commands=output("otool","-l",path)
    require(not re.search(r"^\s*path /(?:Users/|opt/|private/|tmp/)",commands,re.M),"Nonportable rpath "+name)
    target = re.search(r"^\s*minos (\d+)\.(\d+)",commands,re.M)
    require(target and tuple(map(int,target.groups()))<=(14,4),"Check deployment target "+name)
    require(str(Path.home()).encode()+b"/" not in path.read_bytes(),"Builder path embedded in "+name)
    for line in output("otool","-L",path).splitlines()[1:]:
        dep = line.strip().split(" (")[0]
        require(dep.startswith(("/System/Library/","/usr/lib/")) or dep in {"@rpath/"+lib for lib in libs},"Unexpected dependency "+dep)
    if args.distribution:
        sig=output("codesign","-dv","--verbose=4",path)
        require("Authority=Developer ID Application:" in sig and "Timestamp=" in sig,"Developer ID signature and secure timestamp required for "+name)
        if name.startswith("MacOS/"):
            require("runtime" in sig,"Missing hardened runtime "+name)
print("Verified",info["CFBundleShortVersionString"],info.get("SodaraReleaseChannel",""),"build",info["CFBundleVersion"],len(paths),"files",len(notices),"license files")
