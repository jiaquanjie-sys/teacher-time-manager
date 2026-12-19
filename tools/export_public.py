"""Export only individually reviewed, fingerprinted public inputs (Python stdlib)."""
import argparse, hashlib, json, re, shutil
from pathlib import Path, PurePosixPath

def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def safe(root, relative):
    if not isinstance(relative,str) or not relative or "\\" in relative or ":" in relative:
        raise ValueError("Invalid path")
    p=PurePosixPath(relative)
    if p.is_absolute() or any(x in ("..", ".") for x in p.parts):
        raise ValueError("Path traversal")
    result=root.joinpath(*p.parts)
    for item in [result,*result.parents]:
        if item==root:break
        if item.is_symlink() or (hasattr(item,'is_junction') and item.is_junction()):
            raise ValueError("Link boundary")
    if not result.resolve().is_relative_to(root.resolve()):raise ValueError("Escaped root")
    return result

def dart_uris(text):
    for directive in re.findall(r"(?m)^\s*(?:import|export|part)\s+(?!of\b)[^;]+;",text):
        yield from re.findall(r"['\"]([^'\"]+)['\"]",directive)

def validate(root, manifest):
    rows=[r for r in manifest['files'] if r['classification']=='public']
    destinations={}
    for row in rows:
        if not row.get('reviewed') or not row.get('license') or not row.get('reason'):raise ValueError('Unreviewed input')
        source=safe(root,row['source']); safe(root,row['destination'])
        key=row['destination'].casefold()
        if key in destinations:raise ValueError('Duplicate destination')
        if not source.is_file() or digest(source)!=row['sha256']:raise ValueError('Source fingerprint mismatch: '+row['source'])
        destinations[key]=row
    for row in rows:
        dest=row['destination'];source=safe(root,row['source'])
        if dest.endswith('.dart'):
            for uri in dart_uris(source.read_text(encoding='utf-8-sig')):
                if uri.startswith('dart:'):continue
                if uri.startswith('package:'):
                    package,rel=uri[8:].split('/',1)
                    if package!='teacher_time_manager':
                        if package not in manifest['allowedPackages']:raise ValueError('Unreviewed package: '+package)
                        continue
                    dependency=PurePosixPath('app_flutter/lib')/rel
                else:
                    # Normalize relative Dart imports without allowing export path traversal.
                    import posixpath
                    dependency=PurePosixPath(posixpath.normpath(str(PurePosixPath(dest).parent/uri)))
                if str(dependency).casefold() not in destinations:raise ValueError('Unlisted import: '+dest+' -> '+str(dependency))
        if dest=='app_flutter/pubspec.yaml':
            text=source.read_text(encoding='utf-8')
            for asset in re.findall(r'^    - (assets/[^\n]+)',text,re.M):
                prefix='app_flutter/'+asset.strip()
                if not any(k.startswith(prefix.casefold()) for k in destinations):raise ValueError('Missing asset: '+prefix)
        if '/config/' in dest:
            if not row.get('publicConfig'):raise ValueError('Unreviewed configuration')
            value=json.loads(source.read_text(encoding='utf-8'))
            if value!={'TTM_CLOUD_URL':'https://api.teacherdesk.top'}:raise ValueError('Unexpected client configuration')
    return rows

def export(root,manifest,target=None):
    rows=validate(root,manifest)
    if target is None:return len(rows)
    target=target.absolute()
    if target==root or target.is_symlink() or (hasattr(target,'is_junction') and target.is_junction()):raise ValueError('Invalid target')
    for parent in target.parents:
        if parent.is_symlink() or (hasattr(parent,'is_junction') and parent.is_junction()):raise ValueError('Target link boundary')
    if target.exists() and any(target.iterdir()):raise ValueError('Target must be empty')
    target.mkdir(parents=True,exist_ok=True)
    for row in rows:
        output=safe(target,row['destination']);output.parent.mkdir(parents=True,exist_ok=True)
        shutil.copyfile(safe(root,row['source']),output)
        if digest(output)!=row['sha256']:raise ValueError('Copy mismatch')
    return len(rows)

if __name__=='__main__':
    parser=argparse.ArgumentParser();parser.add_argument('--root',type=Path,default=Path(__file__).resolve().parent.parent)
    parser.add_argument('--manifest',default='tools/public-export.json');parser.add_argument('--target',type=Path)
    args=parser.parse_args();root=args.root.resolve()
    count=export(root,json.loads(safe(root,args.manifest).read_text(encoding='utf-8')),args.target)
    print(('Exported' if args.target else 'Validated')+f' {count} individually reviewed files')
