import json, tempfile, subprocess, unittest, plistlib
from unittest.mock import patch
from pathlib import Path
import security_gate as g
class GateTests(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory()
        self.root=Path(self.temp.name)
        self.out=self.root/"out.json"
    def tearDown(self): self.temp.cleanup()
    def jsonfile(self,name,obj):
        p=self.root/name;p.write_text(json.dumps(obj));return p
    def repo(self):
        subprocess.run(["git","init","-q",str(self.root)],check=True)
    def commit_path(self,path,contents):
        p=self.root/path;p.parent.mkdir(parents=True,exist_ok=True);p.write_text(contents)
        subprocess.run(["git","-C",str(self.root),"add",path],check=True)
    def sarif(self,results=None,driver="CodeQL",invocations=None):
        d=self.root/"sarif";d.mkdir()
        (d/"scan.sarif").write_text(json.dumps({"version":"2.1.0","runs":[{"tool":{"driver":{"name":driver}},"results":results or [],"invocations":invocations or [{"executionSuccessful":True}]}]}))
        return d
    def test_sarif_clean(self): g.sarif_gate(self.sarif(),self.out)
    def test_sarif_missing(self):
        with self.assertRaises(ValueError):g.sarif_gate(self.root,self.out)
    def test_sarif_findings(self):
        with self.assertRaises(ValueError):g.sarif_gate(self.sarif([{"ruleId":"test"}]),self.out)
    def test_sarif_wrong_tool(self):
        with self.assertRaises(ValueError):g.sarif_gate(self.sarif(driver="other"),self.out)
    def test_sarif_incomplete(self):
        with self.assertRaises(ValueError):g.sarif_gate(self.sarif(invocations=[{"executionSuccessful":False}]),self.out)
    def test_license_absent(self):
        self.repo()
        with self.assertRaises(ValueError):g.license_gate(self.root,self.out)
        self.assertEqual(json.loads(self.out.read_text())["first_party_license"],"HOLD")
    def test_license_untracked(self):
        self.repo();(self.root/"LICENSE").write_text("a"*101)
        with self.assertRaises(ValueError):g.license_gate(self.root,self.out)
    def test_license_declared(self):
        self.repo();self.commit_path("LICENSE","fixture owner-selected license text "+"a"*101)
        g.license_gate(self.root,self.out)
    def ios(self,dependencies=None,project="fixture project"):
        self.repo();self.commit_path("Cave.xcodeproj/project.pbxproj",project)
        return self.jsonfile("dump.json",{"name":"CaveUI","dependencies":dependencies or []})
    def test_zero_external(self):g.inventory(self.root,self.ios(),self.out)
    def test_remote_dependency(self):
        p=self.ios([{"sourceControl":"fixture"}])
        with self.assertRaises(ValueError):g.inventory(self.root,p,self.out)
    def test_remote_pbx(self):
        p=self.ios(project="XCRemoteSwiftPackageReference")
        with self.assertRaises(ValueError):g.inventory(self.root,p,self.out)
    def test_vendored_binary(self):
        p=self.ios();self.commit_path("vendor/libfixture.a","fixture")
        with self.assertRaises(ValueError):g.inventory(self.root,p,self.out)
    def test_package_resolved(self):
        p=self.ios();self.commit_path("Package.resolved","{}")
        with self.assertRaises(ValueError):g.inventory(self.root,p,self.out)
class VersionContractTests(unittest.TestCase):
    # Values here are intentionally synthetic and supplied to the gate through
    # a temporary owner-shaped contract; not project release declarations.
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory();self.root=Path(self.temp.name)
        self.contract=self.root/"Version.xcconfig";self.contract.write_text("MARKETING_VERSION = 7.12.34\nCURRENT_PROJECT_VERSION = 56\n")
        self.app=self.root/"Cave.app";self.app.mkdir();(self.app/"Cave").write_bytes(b"synthetic unsigned binary")
        self.info={"CFBundleIdentifier":"cave.fixtures.Cave","CFBundleShortVersionString":"7.12.34","CFBundleVersion":"56"}
        self.settings={"target":"Cave","buildSettings":{"PRODUCT_BUNDLE_IDENTIFIER":"cave.fixtures.Cave","GENERATE_INFOPLIST_FILE":"YES","MARKETING_VERSION":"7.12.34","CURRENT_PROJECT_VERSION":"56"}}
        self.out=self.root/"out.json"; self.links=self.root/"links.json"
    def tearDown(self):self.temp.cleanup()
    def plist(self):
        with (self.app/"Info.plist").open("wb") as f:plistlib.dump(self.info,f)
    def settings_report(self,rows=None):
        p=self.root/"settings.json";p.write_text(json.dumps([self.settings] if rows is None else rows));return p
    def test_exact_both_plist_and_settings(self):
        self.plist();expected=g.bundle_version(self.app,self.contract);g.build_settings_gate(self.settings_report(),self.contract,self.out)
        self.assertEqual(expected["marketing_version"],"7.12.34");self.assertEqual(expected["build_number"],"56");self.assertEqual(json.loads(self.out.read_text())["version_contract_sha256"],expected["version_contract_sha256"])
    def test_missing_contract(self):
        self.contract.unlink();self.plist()
        with self.assertRaises(ValueError):g.bundle_version(self.app,self.contract)
    def test_missing_marketing_no_fallback_to_build(self):
        del self.info["CFBundleShortVersionString"];self.plist()
        with self.assertRaises(ValueError):g.bundle_version(self.app,self.contract)
    def test_missing_build_no_fallback_to_marketing(self):
        del self.info["CFBundleVersion"];self.plist()
        with self.assertRaises(ValueError):g.bundle_version(self.app,self.contract)
    def test_wrong_marketing(self):
        self.info["CFBundleShortVersionString"]="7.12.35";self.plist()
        with self.assertRaises(ValueError):g.bundle_version(self.app,self.contract)
    def test_wrong_build(self):
        self.info["CFBundleVersion"]="57";self.plist()
        with self.assertRaises(ValueError):g.bundle_version(self.app,self.contract)
    def test_numeric_plist_build_not_string(self):
        self.info["CFBundleVersion"]=56;self.plist()
        with self.assertRaises(ValueError):g.bundle_version(self.app,self.contract)
    def test_wrong_bundle(self):
        self.info["CFBundleIdentifier"]="another.fixture";self.plist()
        with self.assertRaises(ValueError):g.bundle_version(self.app,self.contract)
    def test_invalid_contract(self):
        for version in ["7.12","07.12.34","7.12.34-beta","$(VALUE)","7.12.34;"]:
            with self.subTest(version=version):
                self.contract.write_text(f"MARKETING_VERSION = {version}\nCURRENT_PROJECT_VERSION = 56\n")
                with self.assertRaises(ValueError):g.release_contract(self.contract)
    def test_duplicate_or_include(self):
        original=self.contract.read_text()
        for line in ["MARKETING_VERSION = 7.12.34",'#include "alternate.xcconfig"',"MARKETING_VERSION[sdk=iphoneos*] = 7.12.34"]:
            with self.subTest(line=line):
                self.contract.write_text(original+line+"\n")
                with self.assertRaises(ValueError):g.release_contract(self.contract)
    def test_wrong_resolved_settings(self):
        self.settings["buildSettings"]["CURRENT_PROJECT_VERSION"]="57"
        with self.assertRaises(ValueError):g.build_settings_gate(self.settings_report(),self.contract,self.out)
    def test_duplicate_app_target(self):
        with self.assertRaises(ValueError):g.build_settings_gate(self.settings_report([self.settings,self.settings]),self.contract,self.out)
    def test_bundle_and_sbom_identity(self):
        self.plist()
        # Explicitly mocked otool; this tests serialization and gate behavior,
        # not actual Mach-O inspection or Xcode execution.
        binary=self.app/"Cave"
        with patch.object(g.subprocess,"run",side_effect=[
            subprocess.CompletedProcess([],0,"arm64\n",""),
            subprocess.CompletedProcess([],0,f"{binary}:\n /usr/lib/libSystem.B.dylib (compatibility version 1.0.0, current version 1.0.0)\n","")]):
            g.app_inventory(self.app,self.out,self.links,self.contract)
        import uuid
        d=json.loads(self.out.read_text());self.assertEqual(uuid.UUID(d["serialNumber"]).version,4);self.assertEqual(d["components"],[])
        component=d["metadata"]["component"]
        self.assertEqual(component["version"],"7.12.34")
        prop={x["name"]:x["value"] for x in component["properties"]}
        self.assertEqual(prop["cave:build-number"],"56")
        self.assertEqual(prop["cave:version-contract-sha256"],g.release_contract(self.contract)["version_contract_sha256"])
    def empty_dependencies(self):
        p=self.root/"dependencies.json"
        p.write_text(json.dumps({"scope":"Swift manifest and committed Xcode project dependency inventory","external_packages":0,"vulnerability_sca":"N/A: no third-party package; SDK/toolchain CVEs not covered","vendor":"Apple platform SDK excluded from external package claim"}))
        return p
    def test_attestation_valid_serial_and_exact_fixture_scope(self):
        import uuid
        expected=g.release_contract(self.contract)
        bom=self.root/"bom.json"
        original=g.fixture_app_document(expected,uuid.uuid4().urn)
        bom.write_text(json.dumps(original))
        g.fixture_app_attestation_gate(bom,self.empty_dependencies(),self.contract,self.out)
        verdict=json.loads(self.out.read_text())
        self.assertEqual(verdict["predicate_type"],"https://cyclonedx.org/bom")
        self.assertEqual(verdict["external_packages"],0);self.assertFalse(verdict["attestation_created"])
        self.assertEqual(uuid.UUID(verdict["serial_number"]).version,4)
        other=g.fixture_app_document(expected,uuid.uuid4().urn)
        self.assertNotEqual(original.pop("serialNumber"),other.pop("serialNumber"))
        self.assertEqual(original,other)
    def test_attestation_rejects_missing_invalid_or_changed_fixture(self):
        import uuid
        expected=g.release_contract(self.contract);bom=self.root/"bom.json";deps=self.empty_dependencies()
        original=g.fixture_app_document(expected,uuid.uuid4().urn)
        for key,value in [("serialNumber",None),("serialNumber","urn:uuid:fake"),("specVersion","1.7"),("components",[{"name":"unverified"}]),("metadata",{"component":{"name":"release app"}})]:
            d=dict(original)
            if value is None:d.pop(key)
            else:d[key]=value
            bom.write_text(json.dumps(d))
            with self.subTest(key=key,value=value),self.assertRaises(ValueError):g.fixture_app_attestation_gate(bom,deps,self.contract,self.out)
        bom.write_text(json.dumps(original));d=json.loads(deps.read_text());d["external_packages"]=1;deps.write_text(json.dumps(d))
        with self.assertRaises(ValueError):g.fixture_app_attestation_gate(bom,deps,self.contract,self.out)
class UniversalMachOLinksTests(unittest.TestCase):
    # Synthetic otool/lipo output fixtures; no claim of actual Apple tools here.
    binary=Path("/fixture/Cave.app/Cave")
    def dep(self,path):
        return "  "+path+" (compatibility version 1.0.0, current version 2.0.0)\n"
    def result(self,text):return subprocess.CompletedProcess([],0,text,"")
    def run_mock(self,archs,*outputs):
        with patch.object(g.subprocess,"run",side_effect=[self.result(archs),*(self.result(o) for o in outputs)]) as call:
            by_arch=g.linked_system_libraries(self.binary)
            return by_arch,[x.args[0] for x in call.call_args_list]
    def test_universal_header_and_all_slices(self):
        a=f"{self.binary} (architecture arm64):\n"+self.dep("/usr/lib/libSystem.B.dylib")
        x=f"{self.binary} (architecture x86_64):\n"+self.dep("/System/Library/Frameworks/Foundation.framework/Foundation")
        rows,args=self.run_mock("x86_64 arm64\n",a,x)
        self.assertEqual(rows,{"arm64":["/usr/lib/libSystem.B.dylib"],"x86_64":["/System/Library/Frameworks/Foundation.framework/Foundation"]})
        self.assertEqual(args,[["lipo","-archs",str(self.binary)],["otool","-arch","arm64","-L",str(self.binary)],["otool","-arch","x86_64","-L",str(self.binary)]])
    def test_single_slice_without_annotation(self):
        rows,_=self.run_mock("arm64\n",f"{self.binary}:\n"+self.dep("/usr/lib/libSystem.B.dylib"))
        self.assertEqual(set(rows),{"arm64"})
    def test_non_system_in_second_slice_rejected(self):
        with self.assertRaisesRegex(ValueError,"non-system dynamic dependency"):
            self.run_mock("arm64 x86_64",f"{self.binary}:\n"+self.dep("/usr/lib/libSystem.B.dylib"),f"{self.binary}:\n"+self.dep("@rpath/Plugin.dylib"))
    def test_self_path_dependency_not_allowed(self):
        with self.assertRaisesRegex(ValueError,"non-system dynamic dependency"):
            self.run_mock("arm64",f"{self.binary}:\n"+self.dep(str(self.binary)))
    def test_wrong_header_or_second_header_rejected(self):
        for body in [f"{self.binary} (architecture x86_64):\n"+self.dep("/usr/lib/libSystem.B.dylib"),f"{self.binary}:\n"+self.dep("/usr/lib/libSystem.B.dylib")+f"{self.binary} (architecture x86_64):\n"]:
            with self.subTest(body=body),self.assertRaises(ValueError):self.run_mock("arm64",body)
    def test_invalid_missing_duplicate_arch_rejected(self):
        for arch in ["","arm64 arm64","arm64 arm64e","mips"]:
            with self.subTest(arch=arch),self.assertRaises(ValueError):self.run_mock(arch)
    def test_malformed_or_empty_dependency_list(self):
        for body in [f"{self.binary}:\n",f"{self.binary}:\n /usr/lib/libSystem.B.dylib\n",f"{self.binary}:\n"+self.dep("/usr/lib/../local/libevil.dylib")]:
            with self.subTest(body=body),self.assertRaises(ValueError):self.run_mock("arm64",body)
if __name__=="__main__":unittest.main()

