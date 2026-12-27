from __future__ import annotations
import argparse, base64, hashlib, json, pathlib, plistlib, re, subprocess, sys, uuid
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
def release_contract(path):
    # One reviewed xcconfig; no Xcode variables, includes, duplicate or conditional keys.
    path=P(path)
    require(path.is_file() and not path.is_symlink() and path.stat().st_size<=4096,"missing or invalid owner-selected version contract")
    raw=path.read_bytes()
    text=raw.decode("ascii")
    values={}
    for line in text.splitlines():
        line=line.strip()
        if not line or line.startswith("//"): continue
        match=re.fullmatch(r"(MARKETING_VERSION|CURRENT_PROJECT_VERSION)\s*=\s*([0-9.]+)",line)
        require(bool(match),"unsupported version contract statement")
        k,v=match.groups()
        require(k not in values,"duplicate version setting")
        values[k]=v
    require(set(values)=={"MARKETING_VERSION","CURRENT_PROJECT_VERSION"},"missing required release version settings")
    # Cave policy deliberately narrower than Apple's 1–3 component build strings:
    # canonical SemVer numeric triplet and positive decimal build counter.
    require(bool(re.fullmatch(r"(?:0|[1-9][0-9]{0,8})\.(?:0|[1-9][0-9]{0,8})\.(?:0|[1-9][0-9]{0,8})",values["MARKETING_VERSION"])),"invalid marketing version")
    require(bool(re.fullmatch(r"[1-9][0-9]{0,8}",values["CURRENT_PROJECT_VERSION"])),"invalid positive build number")
    return {"marketing_version":values["MARKETING_VERSION"],"build_number":values["CURRENT_PROJECT_VERSION"],"version_contract_sha256":hashlib.sha256(raw).hexdigest()}
def build_settings_gate(path,contract_path,out):
    expected=release_contract(contract_path)
    rows=load(path)
    require(isinstance(rows,list),"invalid Xcode build settings report")
    apps=[r for r in rows if isinstance(r,dict) and r.get("target")=="Cave"]
    require(len(apps)==1,"missing or ambiguous Cave app target")
    bs=apps[0].get("buildSettings",{})
    require(isinstance(bs,dict) and bs.get("PRODUCT_BUNDLE_IDENTIFIER")=="cave.fixtures.Cave" and bs.get("GENERATE_INFOPLIST_FILE")=="YES","unexpected Xcode app target identity or plist generation")
    require(bs.get("MARKETING_VERSION")==expected["marketing_version"],"resolved MARKETING_VERSION differs from owner contract")
    require(bs.get("CURRENT_PROJECT_VERSION")==expected["build_number"],"resolved CURRENT_PROJECT_VERSION differs from owner contract")
    save(out,{"scope":"resolved Xcode fixture target settings",**expected})
def bundle_version(app,contract_path):
    expected=release_contract(contract_path)
    plist=app/"Info.plist"
    require(plist.is_file() and not plist.is_symlink() and plist.stat().st_size<=1048576,"missing or invalid generated Info.plist")
    with plist.open("rb") as f: info=plistlib.load(f)
    require(isinstance(info,dict) and info.get("CFBundleIdentifier")=="cave.fixtures.Cave","unexpected app bundle identity")
    require(info.get("CFBundleShortVersionString")==expected["marketing_version"],"generated CFBundleShortVersionString missing or differs from owner contract")
    require(info.get("CFBundleVersion")==expected["build_number"],"generated CFBundleVersion missing or differs from owner contract")
    return expected
def linked_system_libraries(binary):
    # lipo determines every existing slice; never assume the runner host architecture.
    archs=subprocess.run(["lipo","-archs",str(binary)],check=True,capture_output=True,text=True).stdout.split()
    require(bool(archs) and len(archs)==len(set(archs)) and set(archs)<= {"arm64","x86_64"},"unknown, duplicate or missing simulator Mach-O architecture")
    by_arch={}
    for arch in sorted(archs):
        lines=subprocess.run(["otool","-arch",arch,"-L",str(binary)],check=True,capture_output=True,text=True).stdout.splitlines()
        # Single-slice invocation may include its explicit architecture annotation.
        # Only the exact requested binary header is metadata, never a dependency line.
        require(len(lines)>1 and lines[0] in {f"{binary}:",f"{binary} (architecture {arch}):"},"missing or unexpected Mach-O architecture header")
        libs=[]
        for line in lines[1:]:
            require(bool(line) and line[0].isspace(),"unexpected non-dependency line in architecture listing")
            fields=line.strip().split(" (",1)
            require(len(fields)==2 and fields[1].startswith("compatibility version ") and ", current version " in fields[1] and fields[1].endswith(")"),"malformed dynamic dependency listing")
            name=fields[0]
            require((name.startswith("/usr/lib/") or name.startswith("/System/Library/")) and str(pathlib.PurePosixPath(name))==name and ".." not in pathlib.PurePosixPath(name).parts,f"non-system dynamic dependency: {name}")
            libs.append(name)
        require(bool(libs),f"no linked library evidence for {arch}")
        by_arch[arch]=sorted(set(libs))
    return by_arch
def app_inventory(app,output,links_output,contract_path):
    binary=app/"Cave"
    require(binary.is_file() and not binary.is_symlink(),"unsigned fixture app executable missing")
    expected=bundle_version(app,contract_path)
    by_arch=linked_system_libraries(binary)
    save(links_output,{"scope":"main Mach-O dynamic link inventory, every simulator architecture; system frameworks, not external package SCA","architectures":sorted(by_arch),"system_links_by_architecture":by_arch,"system_links":sorted({name for names in by_arch.values() for name in names})})
    # Explicit first-party-only CycloneDX inventory; not an empty scanner verdict.
    save(output,fixture_app_document(expected,uuid.uuid4().urn))
def fixture_app_document(expected,serial):
    return {"bomFormat":"CycloneDX","specVersion":"1.5","serialNumber":serial,"version":1,"metadata":{"component":{"type":"application","name":"Cave fixture","version":expected["marketing_version"],"bom-ref":"cave-ios-fixture","properties":[{"name":"cave:build-number","value":expected["build_number"]},{"name":"cave:version-contract-sha256","value":expected["version_contract_sha256"]}]},"properties":[{"name":"cave:scope","value":"First-party unsigned fixture app; external package inventory empty, Apple system libraries separately recorded; no SDK CVE verdict"}]},"components":[]}
def fixture_app_attestation_gate(sbomfile,dependencies,contract_path,out):
    expected=release_contract(contract_path)
    d=load(sbomfile);deps=load(dependencies)
    serial=d.get("serialNumber")
    require(isinstance(serial,str) and re.fullmatch(r"urn:uuid:[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}",serial),"missing/invalid RFC 4122 UUIDv4 fixture SBOM serial")
    require(d==fixture_app_document(expected,serial),"fixture SBOM differs from exact unsigned app/version scope")
    require(deps=={"scope":"Swift manifest and committed Xcode project dependency inventory","external_packages":0,"vulnerability_sca":"N/A: no third-party package; SDK/toolchain CVEs not covered","vendor":"Apple platform SDK excluded from external package claim"} and type(deps["external_packages"]) is int,"missing or inconsistent zero-external dependency evidence")
    require(P(sbomfile).stat().st_size<=16*1024*1024,"SBOM exceeds pinned attestation parser size limit")
    save(out,{"status":"attestation_input_compatible","predicate_type":"https://cyclonedx.org/bom","spec_version":"1.5","serial_number":serial,"external_packages":0,"scope":"first-party unsigned simulator fixture; Apple system libraries separately recorded; no SDK CVE verdict","attestation_created":False,**expected})
def main():
    a=argparse.ArgumentParser();a.add_argument("mode",choices=["license","sarif","inventory","app","build-settings","app-attestation"]);a.add_argument("input");a.add_argument("output");a.add_argument("--dump");a.add_argument("--links");a.add_argument("--version-contract");a.add_argument("--dependencies")
    p=a.parse_args()
    try:
        if p.mode=="license":license_gate(P(p.input),p.output)
        elif p.mode=="sarif":sarif_gate(p.input,p.output)
        elif p.mode=="inventory":require(bool(p.dump),"missing swift package dump");inventory(P(p.input),p.dump,p.output)
        elif p.mode=="build-settings":
            require(bool(p.version_contract),"missing owner version contract")
            build_settings_gate(p.input,p.version_contract,p.output)
        elif p.mode=="app-attestation":
            require(bool(p.dependencies) and bool(p.version_contract),"missing dependency inventory or owner version contract")
            fixture_app_attestation_gate(p.input,p.dependencies,p.version_contract,p.output)
        else:
            require(bool(p.links),"missing dynamic library report path")
            require(bool(p.version_contract),"missing owner version contract")
            app_inventory(P(p.input),p.output,p.links,p.version_contract)
    except (ValueError,KeyError,TypeError,OSError,plistlib.InvalidFileException,subprocess.SubprocessError) as e:print(f"Security evidence HOLD: {e}",file=sys.stderr);return 1
    return 0
if __name__=="__main__":sys.exit(main())
