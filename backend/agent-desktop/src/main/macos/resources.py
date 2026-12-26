"""Seal the fixed command policy and private-name rules inside the signed XPC binary."""
import json
from pathlib import Path
import plistlib
import re
import sys

source = Path(__file__).resolve().parent.parent / 'resources' / 'desktop'
client, service = (Path(arg) for arg in sys.argv[1:])
for bundle, name, identifier, kind in (
        (client, 'DontsShell', 'com.ddonts.dontsapp.flutter.shell', 'APPL'),
        (service, 'DontsShellWorker', 'com.ddonts.dontsapp.flutter.shell.worker', 'XPC!')):
    info = dict(CFBundleIdentifier=identifier, CFBundleExecutable=name, CFBundleName=name,
                CFBundleVersion='1', CFBundlePackageType=kind, LSMinimumSystemVersion='14.4')
    if kind == 'XPC!':
        info['XPCService'] = {'ServiceType': 'Application'}
    else:
        info['LSBackgroundOnly'] = True
    (bundle / 'Contents' / 'Info.plist').write_bytes(plistlib.dumps(info))

private = (source / 'private-name.regex').read_text().strip().replace('(?:', '(').replace('.*', '[^/]*')
private = re.sub('[a-z]', lambda match: '[' + match[0] + match[0].upper() + ']', private)
print('#define DA_PRIVATE ' + json.dumps('/([^/]+/)*([.][^/]+|' + private + ')(/|$)'))
print('#define DA_POLICY ' + json.dumps((source / 'shell.sbpl').read_text()))
here = Path(__file__).resolve().parent
read, lock = (here / 'git-read.sbpl').read_text().split('; Lock the prepared view')
print('#define DA_GIT_READ ' + json.dumps(read))
print('#define DA_GIT_LOCK ' + json.dumps(lock))
print('#define DA_GIT_PREPARE ' + json.dumps((here / 'git-view.sh').read_text()))
print('#define DA_JAVA ' + json.dumps((here / 'java.sbpl').read_text()))
print('#define DA_NODE ' + json.dumps((here / 'node.sbpl').read_text()))
