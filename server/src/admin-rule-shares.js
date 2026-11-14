// 分享管理（与 admin-app.js、admin-rules.js 共用 api / table / row / escape / date / pager / message / run / pre）。
const shareStateLabels={active:'有效',expired:'已过期',revoked:'已撤销',taken_down:'已下架'};
const shareActionLabels={create:'创建分享',new_version:'发布新版本',expiry:'修改有效期',revoke:'分享者撤销',take_down:'管理员下架'};
const shareFilter={q:'',status:''};
const shareExpiryText=r=>r.expiresAt==null?'长期有效':date(r.expiresAt);
async function renderRuleShares(current,version){
  const d=await api(`rules/shares?q=${encodeURIComponent(shareFilter.q)}&status=${encodeURIComponent(shareFilter.status)}&page=${page}`);
  if(view!==current||version!==renderVersion)return;
  $('content').innerHTML=`<form id="share-search-form" class="toolbar"><input name="q" placeholder="分享码、规则包 ID、分享者手机号 / 姓名 / 账号 ID" value="${escape(shareFilter.q)}" maxlength="100"><select name="status"><option value="">全部状态</option>${Object.entries(shareStateLabels).map(([k,v])=>`<option value="${k}" ${shareFilter.status===k?'selected':''}>${v}</option>`).join('')}</select><button>查询</button></form><p class="hint">分享码只有知道码的人能使用，不提供公开搜索；导入次数按导入的账号计（同一账号只计一次，分享者自己不计）。下架后该分享码不能再读取或导入，已导入的用户不受影响。</p>`+
    table(['分享码','规则包','版本','状态','有效期至','导入次数','版本数','分享者','创建 / 更新','操作'],d.rows.map(r=>row([`<code>${escape(r.code)}</code>`,`${escape(r.name)}<br><code>${escape(r.packageId)}</code>`,escape(r.version),`${r.status==='active'?'<span class="badge">有效</span>':`<span class="badge bad">${escape(shareStateLabels[r.status])}</span>`}${r.takedownReason?`<br><span class="note">${escape(r.takedownReason)}</span>`:''}`,escape(shareExpiryText(r)),r.importCount,r.versions,`${escape(r.ownerName||r.ownerId)}<br><span class="muted">${escape(r.ownerPhone)}</span>`,`${date(r.created)}<br>${date(r.updated)}`,
      `<button class="secondary" data-share-view="${escape(r.code)}">详情</button>${r.status==='taken_down'?'':`<button class="danger" data-share-take-down="${escape(r.code)}">下架</button>`}`])))+pager(d.total)+'<div id="share-detail"></div>';
  $('share-search-form').onsubmit=e=>{e.preventDefault();const form=e.currentTarget;shareFilter.q=form.elements.q.value.trim();shareFilter.status=form.elements.status.value;page=1;run(render);};
  for(const b of $('content').querySelectorAll('[data-share-view]'))b.onclick=()=>run(async()=>{
    const s=await api(`rules/shares/detail?code=${encodeURIComponent(b.dataset.shareView)}`);
    $('share-detail').innerHTML=`<div class="card"><h2>${escape(s.name)} ${escape(s.version)}（${escape(shareStateLabels[s.status])}）</h2><p class="hint">分享码 <code>${escape(s.code)}</code> · 规则包 ${escape(s.packageId)} · 摘要 <code>${escape(s.contentHash)}</code> · 有效期至 ${escape(shareExpiryText(s))} · 导入 ${s.importCount} 次（${s.importers} 个账号）<br>分享者 ${escape(s.ownerName||s.ownerId)} ${escape(s.ownerPhone)}</p>${s.description?`<p>${escape(s.description)}</p>`:''}${s.takedownReason?`<p class="error-text">下架原因：${escape(s.takedownReason)}</p>`:''}<h3>版本历史</h3>${table(['版本','规则包 ID','摘要','发布时间'],s.history.map(h=>row([escape(h.version),escape(h.packageId),`<code>${escape(h.contentHash.slice(0,12))}</code>`,date(h.created)])))}<h3>操作记录</h3>${table(['时间','操作','操作人','版本','有效期','原因'],s.events.map(e=>row([date(e.created),escape(shareActionLabels[e.action]??e.action),escape(e.actor==='owner'?'分享者':e.actor),escape(e.version),e.action==='create'||e.action==='expiry'?escape(e.expiresAt==null?'长期有效':date(e.expiresAt)):'',`<span class="note">${escape(e.reason)}</span>`])))}<details><summary>当前版本内容（只含规则包本身，不含参数、课时和学生资料）</summary>${pre(s.content)}</details></div>`;
    $('share-detail').scrollIntoView();
  });
  for(const b of $('content').querySelectorAll('[data-share-take-down]'))b.onclick=()=>run(async()=>{
    const reason=reasonPrompt(`下架分享 ${b.dataset.shareTakeDown}：请填写原因（必填，例如内容不当、刷量）。下架后不能恢复，分享码不能再读取或导入。`);if(reason===null)return;
    b.disabled=true;try{await api('rules/shares/take-down',{code:b.dataset.shareTakeDown,reason});await render();message('已下架并记录日志');}finally{if(b.isConnected)b.disabled=false;}
  });
}
