"""Inspect optional root-service packages without installing them or requesting root."""
import pathlib
import plistlib
import re
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET

app, install, remove = map(lambda value: pathlib.Path(value).resolve(), sys.argv[1:4])
service = "com.gd182.Vitals.ProcessMonitor"
helper = "Library/PrivilegedHelperTools/" + service
clients = helper + ".clients"
daemon = "Library/LaunchDaemons/" + service + ".plist"

def run(*args, **kwargs):
    return subprocess.run(args, text=True, capture_output=True, check=True, **kwargs).stdout

with tempfile.TemporaryDirectory(prefix="vitals-installer-checks-") as temporary:
    root = pathlib.Path(temporary)
    for package, mode in [(install, "install"), (remove, "remove")]:
        expanded = root / mode
        run("/usr/sbin/pkgutil", "--expand-full", str(package), str(expanded))
        info = ET.parse(expanded / "PackageInfo").getroot()
        assert info.attrib["auth"] == "root"
        assert info.attrib["identifier"] == service + "." + mode
        for script in (expanded / "Scripts").iterdir():
            run("/bin/bash", "-n", str(script))
            # Installer scripts must refuse an alternate volume before performing privileged work.
            result = subprocess.run(["/bin/bash", str(script), str(package), "/", "/Volumes/Other"], capture_output=True)
            assert result.returncode == 64
        if mode == "remove":
            script = (expanded / "Scripts/postinstall").read_text()
            assert "/bin/rm -f " in script and "rm -rf" not in script
            assert all("/" + name in script for name in [helper, clients, daemon])
            continue
        payload = expanded / "Payload"
        files = {str(path.relative_to(payload)) for path in payload.rglob("*") if path.is_file()}
        assert files == {helper, clients, daemon}, files
        assert (payload / helper).read_bytes() == (app / "Contents/Library/HelperTools/VitalsProcessHelper").read_bytes()
        run("/usr/bin/codesign", "--verify", "--strict", str(payload / helper))
        requirement = (payload / clients).read_text().strip()
        assert re.fullmatch(r'cdhash H"[0-9a-f]{40}"( or cdhash H"[0-9a-f]{40}")*', requirement)
        run("/usr/bin/codesign", "--verify", "--strict", "-R", "=" + requirement, str(app))
        bad = subprocess.run(["/usr/bin/codesign", "--verify", "-R", '=cdhash H"' + "0" * 40 + '"', str(app)], capture_output=True)
        assert bad.returncode != 0
        records = run("/usr/bin/lsbom", "-f", "-l", str(expanded / "Bom")).splitlines()
        for name in [helper, clients, daemon]:
            record = next(line.split("\t") for line in records if line.split("\t")[0] == "./" + name)
            assert record[2] == "0/0", record
            assert record[1] == ("100755" if name == helper else "100644"), record
        launch = plistlib.loads((payload / daemon).read_bytes())
        assert launch["Label"] == service and launch["UserName"] == "root"
        assert launch["ProgramArguments"] == ["/" + helper]
        assert launch["MachServices"] == {service: True}
        assert not launch.get("KeepAlive") and not launch.get("RunAtLoad")
print("Installer payload, root ownership, code hashes, fixed paths and uninstaller checks passed (no installation)")
