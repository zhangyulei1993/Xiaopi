"""Run inside a disposable Linux container; all Docker/HTTP operations are stubs."""
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import tarfile
import tempfile

script = Path('/work/scripts/apply-production-release.sh')
revision = 'a' * 40
for case in ('success', 'low-memory', 'locked', 'api-failure', 'site-failure'):
    with tempfile.TemporaryDirectory() as temp:
        p = Path(temp)
        root, bundle, bins = p/'root', p/'bundle', p/'bin'
        for directory in (root/'releases', root/'uploads', root/'site/assets', bundle/'admin-dist/assets', bins):
            directory.mkdir(parents=True)
        (root/'.env').write_text('TEST_ONLY=true\n')
        (root/'old.yml').write_text('services: {}\n')
        (root/'site/index.html').write_text('old page')
        (root/'site/.user.ini').write_text('preserve BaoTa settings')
        (root/'site/.well-known').mkdir()
        (bundle/'admin-dist/index.html').write_text('new page')
        (bundle/'admin-dist/assets/new.js').write_text('new asset')
        (bundle/'images.tar').write_text('test image stub')
        (bundle/'manifest.txt').write_text(revision+'\nall\n')
        source = p/'source/docker'
        source.mkdir(parents=True)
        for name in ('docker-compose.yml', 'docker-compose.server.yml'):
            (source/name).write_text('services: {}\n')
        with tarfile.open(bundle/'source.tar.gz', 'w:gz') as archive:
            archive.add(source, arcname='docker')
        (bundle/'checksums.sha256').write_text(''.join(hashlib.sha256((bundle/name).read_bytes()).hexdigest()+'  '+name+'\n' for name in ('manifest.txt','source.tar.gz','images.tar')))
        vhost=Path('/www/server/panel/vhost/nginx/admin.xiaopizufang.cn.conf')
        vhost.parent.mkdir(parents=True, exist_ok=True)
        vhost.write_text('server {\n root '+str(root/'site')+';\n}\n')
        stubs = {
            'docker': '''#!/usr/bin/env python3
import os,sys
from pathlib import Path
a=sys.argv[1:];r=os.environ['TEST_ROOT']
with open(r+'/calls','a') as f:f.write(' '.join(a)+'\\n')
if a[0]=='image':print('amd64')
elif a[0]=='inspect' and '--format' in a:
 fmt=a[a.index('--format')+1]
 if '.Config.Image' in fmt:print('old-api' if a[1]=='xiaopi-api' else 'old-admin')
 elif 'project.config_files' in fmt:print(r+'/old.yml')
 elif 'project.working_dir' in fmt:print(r)
 elif '.Mounts' in fmt:print(r+'/uploads')
 elif 'image.revision' in fmt:print('b'*40)
''',
            'awk': '''#!/bin/bash
if [[ "$*" == *"/proc/meminfo"* ]]; then echo "$TEST_MEMORY"; else exec /usr/bin/awk "$@"; fi
''',
            'ps': '#!/bin/sh\nexit 0\n',
            'nginx': '#!/bin/sh\nexit 0\n',
            'sleep': '#!/bin/sh\nexit 0\n',
            'curl': '''#!/usr/bin/env python3
import os,sys
from pathlib import Path
if any('/api/health' in a for a in sys.argv):
 if os.environ['TEST_CASE']=='api-failure':raise SystemExit(7)
 print('{"code":0}')
else:print('wrong site' if os.environ['TEST_CASE']=='site-failure' else (Path(os.environ['TEST_ROOT'])/'site/index.html').read_text(),end='')
''',
        }
        for name, text in stubs.items():
            target=bins/name;target.write_text(text);target.chmod(0o755)
        env=os.environ.copy()
        env.update(PATH=str(bins)+':'+env['PATH'],TEST_ROOT=str(root),TEST_MEMORY='100' if case=='low-memory' else '900',TEST_CASE=case)
        lock=None
        if case=='locked':
            import fcntl
            lock=open(root/'.deploy.lock','w');fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        result=subprocess.run(['bash',str(script),'--apply',str(root)],cwd=bundle,env=env,capture_output=True,text=True)
        if lock:lock.close()
        calls=(root/'calls').read_text() if (root/'calls').exists() else ''
        assert not any(x in calls for x in (' build ', 'npm ', 'go build')), calls
        if case=='success':
            assert result.returncode==0,result.stdout+result.stderr
            assert (root/'site/index.html').read_text()=='new page'
        else:
            assert result.returncode!=0,case
            assert (root/'site/index.html').read_text()=='old page',case
            if case in ('low-memory','locked'):assert 'load -i' not in calls
            else:
                assert 'rollback-images.yml up -d --no-build --no-deps api admin' in calls,calls
                assert 'tag old-api xiaopi-api:rollback-' in calls,calls
                assert 'tag old-admin xiaopi-admin:rollback-' in calls,calls
        assert (root/'site/.user.ini').read_text()=='preserve BaoTa settings'
        assert (root/'site/.well-known').is_dir()
        print(case+': PASS')
