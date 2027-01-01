"""Report measured changed Dart logic. LCOV only counts executable lines and
instrumented branches. Missing branch instrumentation is explicitly unmeasured."""
import pathlib
import re
import subprocess
import sys

path = pathlib.Path(sys.argv[1])
base = sys.argv[2] if len(sys.argv) > 2 else ''
changed = {}
if base:
    diff = subprocess.check_output(['git','diff','--unified=0',base,'HEAD','--','lib'], text=True)
    file = None
    for line in diff.splitlines():
        if line.startswith('+++ b/'):
            file = line[6:]
        elif line.startswith('@@') and file:
            m = re.search(r'\+(\d+)(?:,(\d+))? @@',line)
            if m:
                start = int(m.group(1)); count = int(m.group(2) or 1)
                changed.setdefault(file,set()).update(range(start,start+count))
source = None
lines = {}
branches = {}
for row in path.read_text().splitlines():
    if row.startswith('SF:'):
        source = row[3:]
        if '/lib/' in source:
            source = 'lib/' + source.rsplit('/lib/',1)[1]
    elif source and row.startswith('DA:'):
        line, count, *rest = row[3:].split(',')
        key = (source, int(line)); lines[key] = lines.get(key,0)+int(count)
    elif source and row.startswith('BRDA:'):
        line, block, branch, count = row[5:].split(',')
        key = (source,int(line),block,branch)
        branches[key] = branches.get(key,0)+(int(count) if count != '-' else 0)

model='lib/ui/widgets/building_search_result.dart'
split=next(i for i,row in enumerate(pathlib.Path(model).read_text().splitlines(),1) if row.startswith('class BuildingSearchResult'))
def report(name, pred):
    for category, values in [('line',lines),('branch',branches)]:
        chosen = [n for key,n in values.items() if pred(key[0],key[1])]
        n=sum(v>0 for v in chosen)
        print(f'{name} {category}: {n}/{len(chosen)} ({100*n/len(chosen):.2f}%)' if chosen else f'{name} {category}: not instrumented')
        if chosen and n!=len(chosen):
            print('Uncovered', ', '.join(str(k) for k,v in values.items() if pred(k[0],k[1]) and not v))
report('Pure result model',lambda f,l:f==model and l<split)
report('Complete new result module',lambda f,l:f==model)
if changed:
    report('Changed executable Dart logic in targeted suite',lambda f,l:l in changed.get(f,set()))
else:
    print('Whole PR changed-line denominator unavailable without exact base')
