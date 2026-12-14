#!/usr/bin/env python3
"""Pin the local catalog payload. Never bundle a user-signed iOS app."""
from pathlib import Path
from zipfile import ZipFile
import argparse, hashlib, json, plistlib, shutil, tempfile, urllib.request

ROOT = Path(__file__).resolve().parents[2]
PUBLIC = '30aa3ec18a76773f5c577152e39711f64c55fd53fb44d8c6a3520674cee26ea0'
PERSONAL = 'd9486300d22d46a48c1ab2de183f58798d68a5149171fc921333af5d852ccf92'
URL = 'https://github.com/Omega-Omega-Omega/Omega-LocSim/releases/download/v3.5.0/omega-locsim-3.5.0-unsigned.ipa'
DEST = ROOT / 'SideStore/Omega/LocSim.omegapackage'

def validate(path):
    digest = hashlib.sha256(path.read_bytes()).hexdigest()
    if digest not in (PUBLIC, PERSONAL):
        raise SystemExit('Unrecognized LocSim package. Expected an unmodified, unsigned 3.5.0 release.')
    with ZipFile(path) as archive:
        [key] = [name for name in archive.namelist() if name.startswith('Payload/') and name.endswith('.app/Info.plist') and name.count('/') == 2]
        info = plistlib.loads(archive.read(key))
        if (info['CFBundleIdentifier'], info['CFBundleShortVersionString']) != ('com.omega.locsim', '3.5.0') or archive.testzip() is not None:
            raise SystemExit('Wrong bundle or corrupt package')
    return 'personal' if digest == PERSONAL else 'public'

def main():
    p = argparse.ArgumentParser()
    p.add_argument('--ipa',type=Path)
    p.add_argument('--public',action='store_true')
    args = p.parse_args()
    with tempfile.TemporaryDirectory() as temp:
        source = args.ipa or DEST
        if args.public or (not args.ipa and not DEST.exists()):
            source = Path(temp)/'LocSim.ipa'
            with urllib.request.urlopen(URL,timeout=90) as response, source.open('wb') as f:
                shutil.copyfileobj(response,f)
        edition = validate(source)
        if source.resolve() != DEST.resolve():
            shutil.copyfile(source,DEST)
        (DEST.parent / 'LocSim.edition').write_text(edition)
        print('Omega LocSim 3.5.0 •',edition,'• digest, bundle and ZIP verified')
if __name__ == '__main__': main()
