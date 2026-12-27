from __future__ import annotations
import argparse, base64, json, pathlib, re, subprocess, sys
from urllib.parse import urlsplit
P=pathlib.Path
def load(path):
    def pairs(xs):
        d={}
        for k,v in xs:
            if k in d: raise ValueError(f"duplicate JSON key {k}")
            d[k]=v
        return d
    return json.loads(P(path).read_text(encoding="utf-8"), object_pairs_hook=pairs)
def save(path,data):
    P(path).write_text(json.dumps(data,indent=2,sort_keys=True)+"\n",encoding="utf-8")
def require(ok,msg):
    if not ok: raise ValueError(msg)
def tracked(root):
    p=subprocess.run(["git","-C",str(root),"ls-files","-z"],check=True,capture_output=True)
    return [x.decode("utf-8") for x in p.stdout.split(b"\0") if x]
def license_gate(root,out):
    choices=[n for n in tracked(root) if re.fullmatch(r"(LICENSE|LICENCE|COPYING)(\.(txt|md))?",n,re.I)]
    present=[n for n in choices if (root/n).is_file() and not (root/n).is_symlink() and (root/n).stat().st_size>100]
    save(out,{"first_party_license":"declared" if present else "HOLD","paths":present,"legal_review":"not_asserted"})
    require(bool(present),"HOLD: no owner-selected first-party license text; do not infer one")
def sarif_gate(path,out):
    files=sorted(P(path).rglob("*.sarif"))
    require(bool(files),"missing CodeQL SARIF")
    total=0;run_count=0;findings=0;files_count=0
    for p in files:
        d=load(p)
        require(d.get("version")=="2.1.0" and isinstance(d.get("runs"),list) and d["runs"],"malformed SARIF")
        for r in d["runs"]:
            require("codeql" in r.get("tool",{}).get("driver",{}).get("name","").lower(),"not CodeQL output")
            require(isinstance(r.get("results"),list),"missing SARIF results")
            for inv in r.get("invocations",[]):
                require(inv.get("executionSuccessful",True) is True,"analysis invocation unsuccessful")
            run_count+=1
            findings+=len(r["results"])
            files_count+=len(r.get("artifacts",[]))
    save(out,{"scanner":"CodeQL","files":len(files),"runs":run_count,"findings":findings,"sarif_artifact_entries":files_count,"scope":"configured supported language; extraction limitations apply"})
    require(run_count>0 and findings==0,"CodeQL security findings present")

def inventory(root,dump,out):
    d=load(dump)
    require(d.get("name")=="CaveUI","wrong Swift package")
    require(d.get("dependencies")==[],"external Swift packages require explicit resolved lock + scanner")
    files=tracked(root)
    unsupported=[f for f in files if pathlib.PurePosixPath(f).name.lower() in {"package.resolved","podfile","podfile.lock","cartfile","cartfile.resolved"} or re.search(r"\.(xcframework|framework|dylib|a|artifactbundle)(/|$)",f,re.I)]
    require(not unsupported,"dependency file/binary requires reviewed inventory")
    pbx=[f for f in files if f.endswith(".pbxproj")]
    require(bool(pbx),"Xcode project missing")
    for f in pbx:
        s=(root/f).read_text(encoding="utf-8")
        require(not re.search(r"XC(?:Remote|Local)SwiftPackageReference|XCSwiftPackageProductDependency",s),"Xcode package reference requires explicit resolved inventory")
    save(out,{"scope":"Swift manifest and committed Xcode project dependency inventory","external_packages":0,"vulnerability_sca":"N/A: no third-party package; SDK/toolchain CVEs not covered","vendor": "Apple platform SDK excluded from external package claim"})
def app_inventory(app,output,links_output):
    binary=app/"Cave"
    require(binary.is_file() and not binary.is_symlink(),"unsigned fixture app executable missing")
    plist=app/"Info.plist"
    import plistlib
    with plist.open("rb") as f: info=plistlib.load(f)
    require(info.get("CFBundleIdentifier")=="cave.fixtures.Cave","unexpected app bundle identity")
    version=info.get("CFBundleShortVersionString") or info.get("CFBundleVersion")
    require(bool(version),"missing first-party app version")
    links=subprocess.run(["otool","-L",str(binary)],check=True,capture_output=True,text=True).stdout.splitlines()[1:]
    require(bool(links),"no linked library evidence")
    dylibs=[]
    for l in links:
        name=l.strip().split(" (",1)[0]
        require(name.startswith("/usr/lib/") or name.startswith("/System/Library/"),f"non-system dynamic dependency: {name}")
        dylibs.append(name)
    save(links_output,{"scope":"main Mach-O dynamic link inventory; system frameworks, not external package SCA","system_links":sorted(set(dylibs))})
    # Explicit first-party-only CycloneDX inventory; not an empty scanner verdict.
    save(output,{"bomFormat":"CycloneDX","specVersion":"1.5","version":1,"metadata":{"component":{"type":"application","name":"Cave fixture","version":str(version),"bom-ref":"cave-ios-fixture"},"properties":[{"name":"cave:scope","value":"First-party unsigned fixture app; external package inventory empty, Apple system libraries separately recorded; no SDK CVE verdict"}]},"components":[]})
def main():
    a=argparse.ArgumentParser();a.add_argument("mode",choices=["license","sarif","inventory","app"]);a.add_argument("input");a.add_argument("output");a.add_argument("--dump");a.add_argument("--links")
    p=a.parse_args()
    try:
        if p.mode=="license":license_gate(P(p.input),p.output)
        elif p.mode=="sarif":sarif_gate(p.input,p.output)
        elif p.mode=="inventory":require(bool(p.dump),"missing swift package dump");inventory(P(p.input),p.dump,p.output)
        else:require(bool(p.links),"missing dynamic library report path");app_inventory(P(p.input),p.output,p.links)
    except (ValueError,KeyError,TypeError,OSError,subprocess.SubprocessError) as e:print(f"Security evidence HOLD: {e}",file=sys.stderr);return 1
    return 0
if __name__=="__main__":sys.exit(main())
