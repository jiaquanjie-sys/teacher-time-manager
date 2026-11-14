// Offline signing only. Never deploy the private key to the server.
import {generateKeyPairSync,createPrivateKey,createPublicKey,sign,createHash} from 'node:crypto';
import {readFileSync,writeFileSync,mkdirSync,readdirSync,existsSync,openSync,writeSync,closeSync,renameSync,unlinkSync} from 'node:fs';
import {resolve,join,relative,extname} from 'node:path';
import {verifyRelease,safeUpdatePath} from '../src/updates.mjs';
const [command,...args]=process.argv.slice(2);
if(command==='init') {
  const keyFile=resolve(args[0]);
  if(existsSync(keyFile)) throw Error('私钥已存在，禁止覆盖');
  const {privateKey,publicKey}=generateKeyPairSync('ed25519');
  mkdirSync(resolve(keyFile,'..'),{recursive:true});
  writeFileSync(keyFile,privateKey.export({type:'pkcs8',format:'pem'}),{mode:0o600,flag:'wx'});
  writeFileSync(new URL('../src/update-public-key.pem',import.meta.url),publicKey.export({type:'spki',format:'pem'}));
  const raw=Buffer.from(publicKey.export({format:'jwk'}).x,'base64url').toString('base64');
  writeFileSync(new URL('../../app_flutter/lib/domain/services/update_trust.dart',import.meta.url),`// Public verification key. Private key stays offline.\nconst updatePublicKey = '${raw}';\n`);
  console.log('签名密钥已初始化；请离线备份私钥，勿上传服务器。');
} else if(command==='sign'||command==='pack') {
  const [rootArg,keyFile,version,buildArg,notesFile,output]=args;
  const root=resolve(rootArg),files=[];
  const built=JSON.parse(readFileSync(join(root,'data','update-version.json'),'utf8').replace(/^\uFEFF/,''));
  if(built.version!==version||built.build!==Number(buildArg))throw Error('清单版本必须与实际构建版本一致，请先执行 build-updatable.ps1');
  const ignorableRootFiles = new Set(['native_assets.json']);
  function ignorableRootFile(name) {
    const ext = extname(name);
    return ext === '.exp' || ext === '.lib' || ext === '.pdb' || ignorableRootFiles.has(name);
  }
  function scan(dir) {for(const entry of readdirSync(dir,{withFileTypes:true})) {
    const file=join(dir,entry.name),path=relative(root,file).replaceAll('\\','/');
    if(entry.isSymbolicLink()) throw Error('发布目录不允许符号链接');
    if(entry.isDirectory()) {if(path==='data'||path.startsWith('data/'))scan(file);}
    else if(safeUpdatePath(path)) {const bytes=readFileSync(file);files.push({path,size:bytes.length,sha256:createHash('sha256').update(bytes).digest('hex')});}
    else if(path.startsWith('data/'))throw Error(`资源路径不受支持，禁止生成不完整更新包：${path}`);
    else if(!ignorableRootFile(entry.name))process.stderr.write(`警告：根目录文件未包含在更新包内：${path}\n`);
  }}
  scan(root);files.sort((a,b)=>a.path.localeCompare(b.path,'en'));
  const key=createPrivateKey(readFileSync(keyFile));
  const payload=Buffer.from(JSON.stringify({format:'ttm-update-v1',platform:'windows-x64',version,build:Number(buildArg),notes:readFileSync(notesFile,'utf8'),files}));
  const envelope={payload:payload.toString('base64'),signature:sign(null,payload,key).toString('base64')};
  verifyRelease(envelope,createPublicKey(key));
  if(command==='sign')writeFileSync(output,JSON.stringify(envelope));
  else {
    if(!output.endsWith('.ttmupdate'))throw Error('升级包须使用 .ttmupdate 扩展名');
    if(existsSync(output))throw Error('输出文件已存在，请选择新的文件名');
    const temporary=output+'.partial';const fd=openSync(temporary,'wx');
    const writeAll=bytes=>{let offset=0;while(offset<bytes.length)offset+=writeSync(fd,bytes,offset,bytes.length-offset);};
    try {
      const json=Buffer.from(JSON.stringify(envelope));const header=Buffer.alloc(12);
      header.write('TTMUPD1\n');header.writeUInt32LE(json.length,8);writeAll(header);writeAll(json);
      for(const spec of files){const bytes=readFileSync(join(root,spec.path));
        if(bytes.length!==spec.size||createHash('sha256').update(bytes).digest('hex')!==spec.sha256)throw Error('打包期间文件发生变化，请重新构建');
        writeAll(bytes);
      }
    }catch(e){closeSync(fd);unlinkSync(temporary);throw e;}
    closeSync(fd);renameSync(temporary,output);
  }
  console.log(`已生成${command==='pack'?'单文件升级包':'签名清单'}：${files.length} 个文件；尚未上传或发布。`);
} else {throw Error('用法: init <private.pem> 或 pack <Release目录> <private.pem> <version> <build> <notes.txt> <release.ttmupdate>');}
