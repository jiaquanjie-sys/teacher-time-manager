import {test} from 'node:test';
import assert from 'node:assert/strict';
import {generateKeyPairSync,createHash} from 'node:crypto';
import {mkdtempSync,writeFileSync,readFileSync,mkdirSync,rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join,resolve} from 'node:path';
import {execFileSync} from 'node:child_process';
import {readUpdatePackage} from '../src/update-package.mjs';
import {verifyRelease} from '../src/updates.mjs';

test('single-file upgrade package roundtrip, signatures, corruption and truncation',async()=>{
 const dir=mkdtempSync(join(tmpdir(),'ttm-package-'));
 try {
  mkdirSync(join(dir,'data'));
  for(const path of ['teacher_time_manager.exe','ttm_updater.exe','data/app.so'])writeFileSync(join(dir,path),'fake binary '+path);
  writeFileSync(join(dir,'data/update-version.json'),JSON.stringify({version:'1.2.3',build:123}));
  writeFileSync(join(dir,'notes.txt'),'测试发布说明');
  const {privateKey,publicKey}=generateKeyPairSync('ed25519');
  writeFileSync(join(dir,'key.pem'),privateKey.export({type:'pkcs8',format:'pem'}));
  const output=join(dir,'release.ttmupdate');
  execFileSync(process.execPath,[resolve('tool/update-release.mjs'),'pack',dir,join(dir,'key.pem'),'1.2.3','123',join(dir,'notes.txt'),output]);
  const bytes=readFileSync(output),blob=new Blob([bytes]);
  const {envelope,files}=await readUpdatePackage(blob);
  const manifest=verifyRelease(envelope,publicKey);
  assert.equal(manifest.notes,'测试发布说明');assert.equal(files.size,4);
  for(const spec of manifest.files){const content=Buffer.from(await files.get(spec.path).arrayBuffer());assert.equal(createHash('sha256').update(content).digest('hex'),spec.sha256);}
  assert.equal(files.has('key.pem'),false);
  await assert.rejects(readUpdatePackage(blob.slice(0,bytes.length-1)));
  await assert.rejects(readUpdatePackage(new Blob([bytes,Buffer.from('extra')])));
  const bad=Buffer.from(bytes);bad[0]=0;await assert.rejects(readUpdatePackage(new Blob([bad])));
  const changed={...envelope,signature:Buffer.alloc(64).toString('base64')};assert.throws(()=>verifyRelease(changed,publicKey));
 } finally {rmSync(dir,{recursive:true,force:true});}
});
