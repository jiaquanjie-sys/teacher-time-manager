from pathlib import Path
import hashlib,tarfile,json
root=Path(__file__).resolve().parents[2]
s=(root/'server/src/server.mjs').read_text(encoding='utf-8-sig')
s=s.replace("import {installSupportDiagnostics,createSupportDiagnostics} from './support-diagnostics.mjs';\n",'')
s=s.replace('  installSupportDiagnostics(db);\n  const supportDiagnostics=createSupportDiagnostics({db,clock,rate});\n','')
a=s.index("      if(path.startsWith('/v1/support/')){")
b=s.index('      const client = schemas.negotiate(req.headers);',a)
s=s[:a]+s[b:]
expected='7c354d96b633dc853789a6be957102172706753943a1561f5a3b9f2fd7ce463a'
hashes=[hashlib.sha256(s.encode()).hexdigest(),hashlib.sha256(s.replace('\n','\r\n').encode()).hexdigest()]
assert expected in hashes,hashes
with tarfile.open(root/'server/deploy/support-update.tar','w') as tar:
 for name in ['src/server.mjs','src/support-diagnostics.mjs','tool/support-operator.mjs']:
  tar.add(root/'server'/name,arcname=name)
print('Original server hash verified; support package created')
