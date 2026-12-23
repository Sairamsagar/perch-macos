"""Verify CLI discovery and ACP initialization in empty temporary homes. Never sends a prompt."""
import json,os,subprocess,select,tempfile,shutil,time,sys,concurrent.futures
from pathlib import Path
search = [Path.home()/x for x in [".local/bin",".opencode/bin",".amp/bin",".droid/bin","Library/Application Support/Quindeo/Providers/bin"]]
path=os.pathsep.join(map(str,search))+':/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin'
def verify(tool):
    with tempfile.TemporaryDirectory(prefix='quindeo-check-') as root:
        env=dict(PATH=path,HOME=root,CODEX_HOME=root,CLAUDE_CONFIG_DIR=root,XDG_CONFIG_HOME=root+'/config',XDG_DATA_HOME=root+'/data',XDG_STATE_HOME=root+'/state',XDG_CACHE_HOME=root+'/cache',OPENCODE_DISABLE_AUTOUPDATE='1',KILO_DISABLE_AUTOUPDATE='1',DROID_DISABLE_AUTO_UPDATE='true',FACTORY_DROID_AUTO_UPDATE_ENABLED='false',DISABLE_AUTOUPDATER='1',GROK_HOME=root+'/.grok',DISABLE_TELEMETRY='1',CI='1',TERM='dumb')
        binary=shutil.which(tool,path=path)
        if not binary:return tool+" NOT FOUND"
        try:
            res=subprocess.run([binary,'--version'],cwd=root,env=env,timeout=18,capture_output=True)
            result=tool+" "+("OK " if not res.returncode else "ERROR ")+(res.stdout+res.stderr).decode(errors='replace').strip().split('\n')[0][:90]
        except Exception as e:return tool+" "+str(e)
        if tool in ('codex','claude','amp'):return result
        args={'agy':['acp','--disable-telemetry'],'droid':['exec','--output-format','acp'],'qwen':['--acp'],'copilot':['--acp'],'gemini':['--acp'],'grok':['agent','stdio']}.get(tool,['acp'])
        p=subprocess.Popen([binary,*args],env=env,cwd=root,stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.PIPE,bufsize=0)
        try:
            req={'jsonrpc':'2.0','id':1,'method':'initialize','params':{'protocolVersion':1,'clientCapabilities':{},'clientInfo':{'name':'quindeo','version':'1.2'}}}
            p.stdin.write(json.dumps(req).encode()+b'\n')
            end=time.time()+13
            while time.time()<end and select.select([p.stdout],[],[],max(0,end-time.time()))[0]:
                line=p.stdout.readline()
                if not line:break
                try:d=json.loads(line)
                except ValueError:continue
                if d.get('id')==1 and 'result' in d:
                    cap=d['result'].get('agentCapabilities',{})
                    return f"{result} ACP OK load={cap.get('loadSession')} image={cap.get('promptCapabilities',{}).get('image')}"
                if 'error' in d:return result+" "+str(d['error'])[:140]
            return result+" ACP unavailable "+(p.stderr.read(360).decode(errors='replace') if p.poll()!=None else 'timeout')
        finally:
            p.terminate()
            try:p.wait(timeout=3)
            except subprocess.TimeoutExpired:p.kill();p.wait()
if __name__=='__main__':
    with concurrent.futures.ThreadPoolExecutor(max_workers=3) as pool:
        for result in pool.map(verify,sys.argv[1:] or 'codex claude agy opencode copilot qwen kiro-cli kilo droid devin gemini grok amp'.split()): print(result,flush=True)
