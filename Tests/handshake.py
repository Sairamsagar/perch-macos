"""Check real installed CLI transports, isolated from user settings, without starting a turn."""
import tempfile, os, json, subprocess, select, time, shutil
for agent in ('codex','claude'):
    with tempfile.TemporaryDirectory() as root:
        env=dict(PATH=os.environ['PATH'],HOME=root,CODEX_HOME=root,CLAUDE_CONFIG_DIR=root,CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC='1',DISABLE_AUTOUPDATER='1',TERM='dumb')
        if agent=='codex':
            args=['app-server','--listen','stdio://']
            payload={'id':1,'method':'initialize','params':{'clientInfo':{'name':'quindeo','title':'Quindeo','version':'1.0'},'capabilities':{'experimentalApi':True}}}
        else:
            args=['--print','--verbose','--input-format','stream-json','--output-format','stream-json','--permission-mode','default','--permission-prompt-tool','stdio']
            payload={'type':'control_request','request_id':'init','request':{'subtype':'initialize'}}
        p=subprocess.Popen([shutil.which(agent),*args],env=env,cwd=root,stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.PIPE,bufsize=0)
        try:
            p.stdin.write(json.dumps(payload).encode()+b'\n')
            end=time.time()+12
            while time.time()<end and select.select([p.stdout],[],[],max(0,end-time.time()))[0]:
                line=p.stdout.readline()
                if not line:break
                d=json.loads(line)
                if (agent=='codex' and 'result' in d and d.get('id')==1) or (agent=='claude' and d.get('type')=='control_response' and d['response']['subtype']=='success'):
                    print(agent,'PASS initialization')
                    break
            else: raise RuntimeError(agent+' initialization timed out')
            if not line: print(agent,'failed',p.stderr.read(800))
        finally:
            p.terminate()
            try:p.wait(timeout=3)
            except subprocess.TimeoutExpired:p.kill();p.wait()
