from PIL import Image
from collections import Counter
from pathlib import Path
import json
palette=['f7efdf','cfd9b2','a5c6c9','fffaf0','f0d3a4','cdb896','ecdcc0']
results={}
for file in sorted(Path('evidence').glob('paper-*.png')):
    rgb=Image.open(file).convert('RGB')
    pixels=Counter(rgb.getdata())
    counts={s:pixels[tuple(bytes.fromhex(s))] for s in palette}
    results[file.name]=counts
    # Reject all-background, blank or merely a status banner screenshot.
    if sum(count>80 for count in counts.values()) < 3:
        raise SystemExit(f'{file}: insufficient rendered palette {counts}')
Path('evidence/palette.json').write_text(json.dumps(results,indent=2))
if len(results)!=2: raise SystemExit('expected two paper screenshots')
print(results)
