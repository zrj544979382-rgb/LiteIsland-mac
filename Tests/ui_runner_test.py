"""A prior successful JSON must not turn a launch-with-no-tests into a PASS."""
from pathlib import Path
import json
import runpy
import subprocess
import sys
import tempfile
from unittest.mock import patch

root=Path(__file__).resolve().parent.parent
with tempfile.TemporaryDirectory(prefix='007-stale-runner-') as folder:
    output=Path(folder)
    (output/'native-ui-results.json').write_text(json.dumps({'executed':36,'failed':0,'cases':[{'pass':True}]*36}))
    fake=subprocess.CompletedProcess([],0,stdout='',stderr='')
    actual_exists=Path.exists
    expected_binary=root/'.build/LiteIsland.app/Contents/MacOS/NotchTodo'
    def fixture_binary_exists(path):
        return True if path == expected_binary else actual_exists(path)
    with patch.object(Path,'exists',new=fixture_binary_exists),patch.object(sys,'argv',[str(root/'scripts/ui_test.py'),folder]),patch.object(subprocess,'run',return_value=fake):
        try:
            runpy.run_path(str(root/'scripts/ui_test.py'),run_name='__main__')
            code=0
        except SystemExit as err:
            code=err.code
    if code != 1:
        print('FAIL stale report gate returned',code,'expected exact validation failure 1, not setup error')
        sys.exit(1)
    print('PASS stale report rejected with nonzero exit',code)
