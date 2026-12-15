"""Build dist/KenshiTaskGroups_<version>.zip (version is read from TaskGroups.lua)."""
import os
import re
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MOD = 'KenshiTaskGroups'
SCRIPT = os.path.join(ROOT, MOD, 'scripts', 'init', 'TaskGroups.lua')

with open(SCRIPT, encoding='utf-8') as f:
    version = re.search(r"local VERSION = '([^']+)'", f.read()).group(1)

os.makedirs(os.path.join(ROOT, 'dist'), exist_ok=True)
out = os.path.join(ROOT, 'dist', f'{MOD}_{version}.zip')
with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED) as z:
    for base, _, files in os.walk(os.path.join(ROOT, MOD)):
        for name in sorted(files):
            path = os.path.join(base, name)
            z.write(path, os.path.relpath(path, ROOT))
print(out)
