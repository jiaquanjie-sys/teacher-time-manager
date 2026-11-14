// Shared with the admin browser. Slice the local file; never unpack paths or
// load a whole release into memory. The server still verifies the signature.
export const updatePackageMagic = 'TTMUPD1\n';
export async function readUpdatePackage(file) {
  if(file.size<12 || file.size>1024**3+3*1024**2+12)throw Error('升级包大小无效');
  const header=new Uint8Array(await file.slice(0,12).arrayBuffer());
  if(new TextDecoder().decode(header.subarray(0,8))!==updatePackageMagic)throw Error('请选择有效的 .ttmupdate 升级包');
  const length=new DataView(header.buffer,header.byteOffset,header.byteLength).getUint32(8,true);
  if(!length || length>3*1024**2 || 12+length>file.size)throw Error('升级包清单损坏');
  const envelope=JSON.parse(await file.slice(12,12+length).text());
  const raw=Uint8Array.from(atob(envelope.payload),c=>c.charCodeAt(0));
  const manifest=JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(raw));
  if(manifest.format!=='ttm-update-v1'||!Array.isArray(manifest.files)||!manifest.files.length||manifest.files.length>10000)throw Error('升级包格式不支持');
  const files=new Map(),names=new Set();let offset=12+length;
  for(const spec of manifest.files){
    if(typeof spec.path!=='string'||names.has(spec.path.toLowerCase())||!Number.isSafeInteger(spec.size)||spec.size<0||spec.size>256*1024**2||offset+spec.size>file.size)throw Error('升级包文件目录损坏');
    names.add(spec.path.toLowerCase());
    files.set(spec.path,file.slice(offset,offset+spec.size));offset+=spec.size;
  }
  if(offset!==file.size)throw Error('升级包长度不匹配');
  return {envelope,files};
}
