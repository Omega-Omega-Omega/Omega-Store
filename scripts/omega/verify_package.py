#!/usr/bin/env python3
from zipfile import ZipFile
from io import BytesIO
import plistlib, json, hashlib, sys, pathlib, subprocess, tempfile
from catalog import PERSONAL, PUBLIC

def check(condition, reason):
    if not condition:
        raise SystemExit(reason)

def inspect(z, base, bundle):
    info = plistlib.loads(z.read(base + 'Info.plist'))
    check(info['CFBundleIdentifier'] == bundle, 'Wrong identifier for ' + base)
    item = z.getinfo(base + info['CFBundleExecutable'])
    check((item.external_attr >> 16) & 0o111, 'Executable bit missing')
    with tempfile.TemporaryDirectory() as t:
        binary = pathlib.Path(t) / 'binary'
        binary.write_bytes(z.read(item))
        arch = subprocess.check_output(['lipo', '-archs', str(binary)]).decode().strip()
        check(arch == 'arm64', arch)
        target = subprocess.check_output(['xcrun', 'vtool', '-show-build', str(binary)]).decode()
        check('platform IOS' in target and 'SIMULATOR' not in target, 'Wrong runtime slice')
        ent = plistlib.loads(subprocess.check_output(['codesign','-d','--entitlements',':-',str(binary)],stderr=subprocess.DEVNULL))
        check(ent['com.apple.security.application-groups'] == ['group.com.omega.store'], 'Invalid shared group')
    return info

def validate(path):
    base = 'Payload/OmegaStore.app/'
    with ZipFile(path) as z:
        files = z.namelist()
        check(z.testzip() is None and len(files) == len(set(files)), 'Bad zip or duplicate')
        check(all(s.startswith(base) or s == 'Payload/' for s in files), 'Unexpected payload')
        check(not any(s.lower().endswith(('.devicepackage','.p12','.pfx','.p8','.mobileprovision','.mobiledevicepairing','.sideconf','.pem','.key')) for s in files), 'Private file in payload')
        info = inspect(z, base, 'com.omega.store')
        check('OmegaLocalSigningSetup' not in info, 'Development-only signing receiver enabled')
        check(b'--omega-receive-identity' not in z.read(base + info['CFBundleExecutable']), 'Unexpected identity receiver in release')
        check('OmegaLocSimDigest' not in info, 'Personal LocSim signing metadata in distribution build')
        check(info['CFBundleDisplayName'] == 'Omega Store', 'Wrong app name')
        check(info['CFBundleIcons']['CFBundlePrimaryIcon']['CFBundleIconName'] == 'OmegaStore', 'Wrong primary icon')
        check('OmegaStoreFace' in info['CFBundleIcons'].get('CFBundleAlternateIcons',{}), 'Missing full centered face')
        check('omegastore' in [scheme for item in info['CFBundleURLTypes'] for scheme in item['CFBundleURLSchemes']], 'URL scheme missing')
        check(info['CFBundleShortVersionString'] == '1.0.0', 'Wrong app version')
        inspect(z,base+'PlugIns/AltWidgetExtension.appex/','com.omega.store.AltWidget')
        with ZipFile(BytesIO(z.read(base+'SideBackup.ipa'))) as helper:
            check(helper.testzip() is None, 'Bad backup helper')
            inspect(helper,'Payload/SideBackup.app/','com.omega.store.SideBackup')
        snapshot = z.read(base + 'omega-apps.json')
        source = json.loads(snapshot)
        expected = pathlib.Path(__file__).resolve().parents[2] / 'SideStore/Omega/omega-apps.json'
        check(snapshot == expected.read_bytes(), 'Catalog snapshot mismatch')
        check(source['name'] == 'Omega Apps' and source['sourceURL'] ==
              'https://raw.githubusercontent.com/Omega-Omega-Omega/Omega-LocSim/main/omega-apps.json',
              'Unexpected subscription')
        check(any(app['bundleIdentifier'] == 'com.omega.locsim' and
                  any(v['sha256'] == PUBLIC for v in app['versions']) for app in source['apps']),
              'Missing verified public LocSim release')
        check('livecontainer' in info['LSApplicationQueriesSchemes'], 'Cannot detect LiveContainer')
        edition = z.read(base+'LocSim.edition').decode()
        expected = {'public': PUBLIC, 'personal': PERSONAL}[edition]
        check(hashlib.sha256(z.read(base+'LocSim.omegapackage')).hexdigest() == expected, 'Corrupt LocSim payload')
        print('Verified Omega Store 1.0.0 • device arm64 • widget • backup helper • icons • URL scheme • code entitlements • LocSim 3.5.0',edition)

if __name__ == '__main__': validate(sys.argv[1])
