#!/usr/bin/env python3
"""Use an explicitly selected Codex CLI home. Emit only the rate-limit result."""
import json, os, pathlib, subprocess, sys, tempfile
if len(sys.argv)!=3:
    sys.exit('Usage: codex-report.py CODEX_HOME NEW_REPORT.json')
home=pathlib.Path(sys.argv[1]).expanduser().resolve(strict=True)
with tempfile.TemporaryDirectory() as work:
    proc=subprocess.Popen(['codex','app-server','--listen','stdio://'],cwd=work,
        env=dict(os.environ,CODEX_HOME=str(home)),stdin=subprocess.PIPE,stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,text=True)
    def send(message):
        print(json.dumps(message),file=proc.stdin,flush=True)
    def call(i,method,params):
        send(dict(id=i,method=method,params=params))
        for line in proc.stdout:
            msg=json.loads(line)
            if msg.get('id')==i:
                if 'result' not in msg: sys.exit('Check CLI login and rate-limit access.')
                return msg['result']
        sys.exit('CLI disconnected.')
    try:
        call(1,'initialize',dict(clientInfo=dict(name='quotabar',version='0.1')))
        send(dict(method='initialized'))
        result=call(2,'account/rateLimits/read',None)
        with open(sys.argv[2],'x') as report:
            os.fchmod(report.fileno(),0o600)
            json.dump({k:result[k] for k in ['rateLimits','rateLimitsByLimitId'] if k in result},report)
    finally:
        proc.terminate()
        proc.wait(timeout=5)
