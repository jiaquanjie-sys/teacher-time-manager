import {generateKeyPairSync,sign,createHash} from 'node:crypto';
import {writeFileSync,mkdirSync} from 'node:fs';
const {privateKey,publicKey}=generateKeyPairSync('ed25519');
const contents=Object.fromEntries(['teacher_time_manager.exe','data/app.so','ttm_updater.exe'].map(path=>[path,`new-${path}`]));
const data={format:'ttm-update-v1',platform:'windows-x64',version:'0.2.24',build:25,notes:'测试清单',files:Object.entries(contents).map(([path,value])=>({path,size:Buffer.byteLength(value),sha256:createHash('sha256').update(value).digest('hex')}))};
const bytes=Buffer.from(JSON.stringify(data));
mkdirSync(new URL('../../app_flutter/test/fixtures/',import.meta.url),{recursive:true});
writeFileSync(new URL('../../app_flutter/test/fixtures/update-test.json',import.meta.url),JSON.stringify({publicKey:Buffer.from(publicKey.export({format:'jwk'}).x,'base64url').toString('base64'),envelope:{payload:bytes.toString('base64'),signature:sign(null,bytes,privateKey).toString('base64')},contents}));
