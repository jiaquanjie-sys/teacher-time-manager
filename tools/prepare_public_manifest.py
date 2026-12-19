"""Internal release inventory builder. Review and validate before exporting."""
from pathlib import Path
import json,re
from export_public import digest,dart_uris
root=Path(__file__).resolve().parent.parent
old=json.loads((root/'tools/public-export.json').read_text(encoding='utf-8'))
selected={}; packages=set()
def add(path,dest=None,reason='Shared basic framework dependency',license='Framework source-use license 1.0'):
    rel=path.relative_to(root).as_posix()
    selected[rel]={'source':rel,'destination':dest or rel,'sha256':digest(path),'classification':'public','license':license,'reason':reason,'reviewed':True}
    if '/config/' in (dest or rel):selected[rel]['publicConfig']=True
pending=[root/'app_flutter/lib/main_public.dart']
for name in ['framework_salary_history','framework_public_notifications','framework_public_ui','framework_public_workflow','framework_public_migrations','framework_basic_salary','framework_account_access','framework_account_gate']:
    pending.append(root/f'app_flutter/test/{name}_test.dart')
seen=set()
while pending:
    path=pending.pop().resolve()
    if path in seen:continue
    seen.add(path)
    assert path.is_relative_to(root)
    rel=path.relative_to(root).as_posix()
    assert not any(x in rel for x in ['/official/','/salary_framework/','/mobile/']),rel
    assert path.name not in ['grade_salary.dart','institution_salary.dart','student_hour_bonus.dart'],rel
    add(path)
    for uri in dart_uris(path.read_text(encoding='utf-8-sig')):
        if uri.startswith('dart:'):continue
        if uri.startswith('package:'):
            package,tail=uri[8:].split('/',1)
            if package!='teacher_time_manager':packages.add(package);continue
            q=root/'app_flutter/lib'/tail
        else:q=path.parent/uri
        pending.append(q)
migrations=json.loads((root/'migrations/manifest.json').read_text(encoding='utf-8-sig'))['migrations']
for rel in ['migrations/manifest.json',*migrations]:
    for prefix in ['', 'app_flutter/assets/project_root/']:add(root/(prefix+rel),reason='Schema and backward-compatible migrations; reviewed optional seeds excluded')
for path in (root/'app_flutter/windows').rglob('*'):
    if path.is_file() and 'ephemeral' not in path.parts and not path.name.startswith('generated_') and path.suffix not in ['.log','.tmp']:
        add(path,reason='Required Windows native runner/build input')
for path in (root/'app_flutter/third_party/sqlite-autoconf-3520000').rglob('*'):
    if path.is_file():add(path,reason='Vendored SQLite build source and preserved notices',license='SQLite public domain; autosetup LICENSE; tea license.terms and per-file notices')
for source,dest in {'pubspec.yaml':'app_flutter/pubspec.yaml','pubspec.lock':'app_flutter/pubspec.lock','client.example.json':'app_flutter/config/client.example.json','README.md':'README.md','BUILDING.md':'BUILDING.md','LICENSE':'LICENSE','THIRD_PARTY_NOTICES.md':'THIRD_PARTY_NOTICES.md','gitignore':'.gitignore'}.items():
    add(root/'packaging/public-framework'/source,dest,reason='Reviewed public packaging template')
add(root/'app_flutter/analysis_options.yaml',reason='Flutter static analysis configuration')
rows=list(selected.values())
for row in old['files']:
    if row['source'] in selected:continue
    row['classification']='official' if row['classification']=='official' else 'exclude'
    row['reviewed']=False;row['reason']='Not required by reviewed basic public entry; not exported'
    rows.append(row)
manifest={'schemaVersion':1,'status':'reviewed-basic-public-snapshot','allowedPackages':sorted(packages),'files':sorted(rows,key=lambda x:x['source'])}
(root/'tools/public-export.json').write_text(json.dumps(manifest,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
print(f'Runtime/test closure {len(seen)}, public files {len(selected)}, external packages '+','.join(sorted(packages)))
