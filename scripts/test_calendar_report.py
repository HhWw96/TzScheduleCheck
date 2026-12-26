"""Ensure real CLI decisions survive HTML export and user-defined room mappings."""
from pathlib import Path
import json
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def run(cmd, root, code=0):
    p = subprocess.run(cmd,cwd=root,capture_output=True,timeout=40)
    if p.returncode != code:
        raise ValueError((p.returncode, p.stdout[:160], p.stderr[:300]))
    return p.stdout


def test(path):
    for name,code in [('original',1),('cancelled',0),('moved',0),('unmatched',2)]:
        data=run(['node','dist/calendar.js',f'scripts/calendar/weekly/{name}.ics','scripts/calendar/rooms.json','examples/tzdb/2026a','examples/tzdb/2026b'],ROOT,code)
        json_doc=json.loads(data)
        (path/'report.json').write_bytes(data)
        generated=run(['node','scripts/report.mjs',path/'report.json','-'],ROOT)
        assert b'"exit":'+str(code).encode() in generated
    assert json_doc['report']['exit_code']==1 and json_doc['exit_code']==2
    for key,value in [('exit_code',1),('issues',[]),('normalized_sha256','bad')]:
        (path/'report.json').write_bytes(json.dumps({**json_doc,key:value}).encode())
        run(['node','scripts/report.mjs',path/'report.json','-'],ROOT,1)
    alt=(ROOT/'scripts/calendar/weekly/original.ics').read_text('utf8').replace('LOCATION:Lab','LOCATION:Studio A',1)
    (path/'alias.ics').write_bytes(alt.encode())
    (path/'map.json').write_bytes(json.dumps({"Lab":"one","Studio A":"one"}).encode())
    cmd=['node','dist/calendar.js',path/'alias.ics',path/'map.json','examples/tzdb/2026a','examples/tzdb/2026b']
    assert len(json.loads(run(cmd,ROOT,1))['report']['new_conflicts'])==1
    (path/'map.json').write_bytes(json.dumps({"Lab":"one","Studio A":"two"}).encode())
    assert len(json.loads(run(cmd,ROOT,0))['report']['new_conflicts'])==0

    print("4 calendar results reproduced, 3 altered reports rejected, 2 room mappings checked")


if __name__ == "__main__":
    if not __debug__:
        raise RuntimeError("Expected assertions to be enabled")
    with tempfile.TemporaryDirectory() as tmp:
        test(Path(tmp))
