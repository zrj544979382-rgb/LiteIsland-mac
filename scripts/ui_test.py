#!/usr/bin/env python3
"""Native GUI or explicitly separate model/persistence verification; never unlock the Mac."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import uuid

root=Path(__file__).resolve().parent.parent
args=sys.argv[1:]
progress_flags=[a for a in args if a in ('--progress-check','--progress-model','--utility-check','--order-check')]
args=[a for a in args if a not in progress_flags]
model_only='--model-only' in args
args=[value for value in args if value!='--model-only']
output=Path(args[0]).resolve() if args else root/'.build/ui-evidence'
output.mkdir(parents=True,exist_ok=True)
exe=root/'.build/LiteIsland.app/Contents/MacOS/NotchTodo'
if not exe.exists():
    print('BLOCK: build app first',file=sys.stderr)
    sys.exit(2)

def run_case(folder,data_dir,flags,extra_env=None):
    folder.mkdir(parents=True,exist_ok=True)
    run_id=uuid.uuid4().hex
    env=dict(os.environ,NOTCHTODO_DATA_DIR=str(data_dir),NOTCHTODO_TEST_OUTPUT=str(folder),NOTCHTODO_TEST_RUN_ID=run_id)
    if extra_env:
        env.update(extra_env)
    try:
        result=subprocess.run([str(exe),'--self-test',*flags],env=env,capture_output=True,text=True,timeout=65)
    except subprocess.TimeoutExpired as err:
        partial=(err.stdout or b'')+(err.stderr or b'')
        (folder/'native-ui.log').write_bytes(partial if isinstance(partial,bytes) else partial.encode())
        print('BLOCK: native test timed out',file=sys.stderr)
        return None
    log=result.stdout+result.stderr
    (folder/'native-ui.log').write_text(log)
    print(log,end='')
    report=folder/'native-ui-results.json'
    if result.returncode or not report.exists():
        return None
    obj=json.loads(report.read_text())
    if obj.get('run_id')!=run_id or len(obj.get('cases',[]))!=obj.get('executed') or obj.get('executed',0)<=0 or obj.get('failed',1)!=0 or any(x.get('pass') is not True for x in obj.get('cases',[])):
        return None
    return obj

with tempfile.TemporaryDirectory(prefix='007-native-data-') as directory:
    data_dir=Path(directory)
    if progress_flags:
        if not run_case(output,data_dir,progress_flags):
            sys.exit(1)
        if not run_case(output/'restart',data_dir,['--order-cold' if '--order-check' in progress_flags else '--utility-restore' if '--utility-check' in progress_flags else '--progress-cold']):
            sys.exit(1)
        sys.exit(0)
    first=run_case(output,data_dir,['--model-contract'] if model_only else [])
    if first is None:
        sys.exit(1)
    expected=output/'workspace-expected.json'
    if not expected.is_file():
        print('BLOCK: current run did not produce cold-restore baseline',file=sys.stderr)
        sys.exit(1)
    cold=run_case(output/'cold-restore',data_dir,['--restore-check'],{'NOTCHTODO_EXPECTED_SNAPSHOT':str(expected)})
    if cold is None:
        sys.exit(1)
    bad_root=data_dir/'corrupt-case'
    bad_root.mkdir()
    original=b'{corrupt-test-only'
    (bad_root/'state.json').write_bytes(original)
    bad=run_case(output/'read-only',bad_root,['--expect-read-only'])
    if bad is None or (bad_root/'state.json').read_bytes()!=original:
        sys.exit(1)
    summary={'scope':'MODEL_AND_COLD_RESTORE_ONLY_NOT_GUI_PASS' if model_only else 'NATIVE_GUI_AND_COLD_RESTORE',
             'first_executed':first['executed'],'cold_executed':cold['executed'],'read_only_executed':bad['executed'],
             'gui_gate':'NOT_PASSED_BY_MODEL_RUN' if model_only else 'PASS_NATIVE_EVENTS_ONLY',
             'desktop_gate':'NOT_RUN'}
    (output/'suite-summary.json').write_text(json.dumps(summary,ensure_ascii=False,indent=2))
    print(json.dumps(summary,ensure_ascii=False))
