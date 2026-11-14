import {generateKeyPairSync,createPrivateKey,createPublicKey,sign} from 'node:crypto';
import {existsSync,readFileSync,writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {membership} from './membership.mjs';

// Separate online key: never use or deploy the offline update-signing key.
export function offlineLeaseIssuer(directory,db,clock) {
  const path=join(directory,'offline-lease-key.pem');
  if(!existsSync(path)) {
    const {privateKey}=generateKeyPairSync('ed25519');
    writeFileSync(path,privateKey.export({format:'pem',type:'pkcs8'}),{mode:0o600,flag:'wx'});
  }
  const key=createPrivateKey(readFileSync(path));
  const publicKey=createPublicKey(key).export({format:'der',type:'spki'}).subarray(-32).toString('base64');
  return {
    publicKey,
    issue(id,device) {
      if(typeof device!=='string'||!/^[a-f0-9]{32}$/.test(device)) throw Object.assign(new Error('设备标识无效'),{status:400});
      const now=clock(), state=membership(db,id,now);
      if(!state.active) throw Object.assign(new Error('账号当前没有离线编辑权限'),{status:403});
      const payload=Buffer.from(JSON.stringify({format:'ttm-offline-v1',userId:id,device,issued:now,
        expires:Math.min(now+86400000,state.expiresAt),membershipExpires:state.expiresAt}));
      return {payload:payload.toString('base64'),signature:sign(null,payload,key).toString('base64')};
    },
  };
}
