// Included in admin-app.js at build/source preparation time.
async function renderUpdates() {
  const d=await api('updates');
  if(view!=='updates')return;
  $('content').innerHTML=`<div class="card"><h2>上传更新草稿</h2><p>选择一个 .ttmupdate 升级包即可。上传校验完成后，点击发布向用户推送。</p><label>升级包<input id="update-package" type="file" accept=".ttmupdate"></label><button id="upload-update">上传草稿 / 继续上传</button></div><p class="hint">「强制安装」：客户端显示不可关闭的更新提示，下载期间只读，下载完成后重启安装。「最低可同步版本」：已发布版本中设置的最高值生效，低于该版本或不带版本信息的电脑端不能推送与重新连接同步（只读，本机待提交修改保留）；安卓端只读不受影响。都不设置即关闭。</p>${table(['版本','构建号','状态','说明','强制安装','最低可同步版本','操作'],d.rows.map(r=>row([escape(r.version),escape(r.build),escape(r.status),escape(r.notes),r.forceInstall?'<span class="badge bad">强制</span>':'否',escape(r.minimumSyncVersion??'未设置'),(r.status==='draft'?`<button data-publish-update="${r.build}">发布</button>`:r.status==='published'?`<button data-withdraw-update="${r.build}">撤下</button>`:'已撤下')+(r.status!=='withdrawn'?`<button class="secondary" data-update-policy="${r.build}" data-force="${r.forceInstall?1:0}" data-minimum="${escape(r.minimumSyncVersion??'')}">设置强制与最低版本</button>`:'')])))} `;
  $('upload-update').onclick=async()=>{
    const button=$('upload-update');button.disabled=true;
    try {
      const input=$('update-package').files[0];if(!input)throw Error('请选择升级包');
      const {readUpdatePackage}=await import('/admin/update-package.mjs');
      const {envelope,files:local}=await readUpdatePackage(input);
      const draft=await api('updates/draft',envelope);
      for(const spec of draft.missing) {
        const file=local.get(spec.path);if(!file||file.size!==spec.size)throw Error(`文件缺失或长度不符：${spec.path}`);
        let offset=0,complete=false;
        while(!complete) {
          message(`上传 ${spec.path}：${Math.floor(offset/Math.max(spec.size,1)*100)}%`);
          const bytes=new Uint8Array(await file.slice(offset,offset+512*1024).arrayBuffer());
          let binary='';for(let i=0;i<bytes.length;i+=8192)binary+=String.fromCharCode(...bytes.subarray(i,i+8192));
          const result=await api('updates/chunk',{sha256:spec.sha256,size:spec.size,offset,data:btoa(binary)});
          offset=result.offset;complete=result.complete;
        }
      }
      await render();message('草稿上传完成，尚未发布。');
    }catch(e){message(e.message,true);}finally{button.disabled=false;}
  };
  document.querySelectorAll('[data-update-policy]').forEach(button=>button.onclick=async()=>{
    const build=Number(button.dataset.updatePolicy);
    const force=confirm(`构建号 ${build}：是否设为「强制安装」？\n确定 = 强制安装；取消 = 不强制`);
    const minimum=prompt('最低可同步版本（例如 0.2.37；留空表示不设置）',button.dataset.minimum);
    if(minimum===null)return;
    if(minimum.trim()&&!/^\d+\.\d+\.\d+$/.test(minimum.trim())){message('版本号格式应为 x.y.z',true);return;}
    if(!confirm(`确认保存：强制安装=${force?'是':'否'}，最低可同步版本=${minimum.trim()||'不设置'}？最低可同步版本会立即让更低版本的电脑端停止推送。`))return;
    button.disabled=true;
    try{await api('updates/policy',{build,forceInstall:force,minimumSyncVersion:minimum.trim()||null});await render();message('更新策略已保存');}catch(e){message(e.message,true);button.disabled=false;}
  });
  document.querySelectorAll('[data-publish-update],[data-withdraw-update]').forEach(button=>button.onclick=async()=>{
    const publish=button.dataset.publishUpdate,build=Number(publish??button.dataset.withdrawUpdate);
    if(!confirm(publish?'确认发布此版本？用户将收到更新提示。':'确认撤下此版本？已下载或已安装的版本不会自动回退。'))return;
    button.disabled=true;
    try{await api(`updates/${publish?'publish':'withdraw'}`,{build});await render();}catch(e){message(e.message,true);button.disabled=false;}
  });
}
