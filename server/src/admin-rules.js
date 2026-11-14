// 官方机构、规则包、试算器、计薪组与账本追踪（与 admin-app.js 共用 api / table / row / escape / message / run）。
const ruleViews={'rule-institutions':'官方机构','rule-packages':'规则包','rule-trial':'规则试算器','rule-groups':'计薪组查看','rule-ledger':'账本与计算追踪','rule-shares':'分享管理'};
const rulePolicy={optional:'可选更新',required:'必须更新'};
const ruleStatus={draft:'草稿',published:'已发布',retired:'已下架'};
const ruleState={editing:null,detail:null,account:'',query:''};
const fen=n=>n==null?'—':`${(Number(n)/100).toFixed(2)} 元`;
const pre=value=>`<pre class="code">${escape(typeof value==='string'?value:JSON.stringify(value,null,2))}</pre>`;
const reasonPrompt=label=>{const value=prompt(label);if(value===null)return null;if(!value.trim())throw Error('请填写原因');return value.trim();};
const trialTemplates={
  session:{lesson:{type:'regular',minutes:90},grade:{key:'senior_1'}},
  month:{period:{key:'2026-11'},timezone:'Asia/Shanghai',students:{s1:{gradeKey:'junior_high'}},lessons:[{id:'n1',studentId:'s1',type:'regular',minutes:120,date:'2026-11-02',utc:'2026-11-02T02:00:00Z'},{id:'t1',studentId:'s1',type:'trial',minutes:40,date:'2026-11-08',utc:'2026-11-08T02:00:00Z'}]},
};
function parseJson(text,label){if(!text.trim())return null;try{return JSON.parse(text);}catch{throw Error(`${label}不是有效的 JSON`);}}
function problemsHtml(report){
  if(!report)return '';
  const gates=(report.gates??[]).map(g=>`<span class="badge ${g.status==='passed'?'':'bad'}">${escape(g.title??g.gate)}：${escape(g.status)}</span>`).join(' ');
  const problems=(report.problems??[]).map(p=>`<li><strong>${escape(p.code)}</strong> ${escape(p.path??'')}：${escape(p.message)}</li>`).join('');
  const translation=report.gates?.find(g=>g.gate==='translation')?.text;
  return `<div class="rule-report"><p>${report.accepted?'<span class="badge">三道检查通过</span>':'<span class="badge bad">检查未通过</span>'} ${gates}</p>${problems?`<ol class="problems">${problems}</ol><details><summary>可复制给 AI 的修改说明</summary>${pre(report.aiText??'')}</details>`:''}${translation?`<details><summary>中文回译（请核对）</summary>${pre(translation)}</details>`:''}</div>`;
}
async function renderRules(current,version){
  $('title').textContent=ruleViews[current];
  const stale=()=>view!==current||version!==renderVersion;
  if(current==='rule-shares')return renderRuleShares(current,version);
  if(current==='rule-institutions'){
    const d=await api('rules/institutions');if(stale())return;
    $('content').innerHTML=`<form id="rule-institution-form" class="card issue"><h2>新增官方机构</h2><label>名称<input name="name" maxlength="80" required></label><label>机构 ID（可选，小写字母/数字/连字符）<input name="id" maxlength="40" pattern="[a-z][a-z0-9-]{1,39}"></label><label><span><input name="showInReviews" type="checkbox"> 进入评价目录</span></label><button>新增机构</button><p class="hint">机构身份与规则包分开：规则包升级、换版本不影响机构身份和评价数据。改名后旧名称仍映射到同一机构，原有评价不变。</p></form>`+
      table(['ID','名称','状态','评价目录','曾用名 / 别名','规则包（已发布 / 全部）','操作'],d.rows.map(r=>row([escape(r.id),escape(r.name),r.status==='active'?'<span class="badge">启用</span>':'<span class="badge bad">已停用</span>',r.showInReviews?'是':'否',escape(r.aliases.join('、')),`${r.published} / ${r.packages}`,
        `<button data-rule-rename="${escape(r.id)}" data-name="${escape(r.name)}">改名</button><button class="secondary" data-rule-reviews="${escape(r.id)}" data-value="${r.showInReviews?'false':'true'}">${r.showInReviews?'移出评价目录':'进入评价目录'}</button><button class="danger" data-rule-status="${escape(r.id)}" data-value="${r.status==='active'?'retired':'active'}">${r.status==='active'?'停用':'启用'}</button>`])));
    $('rule-institution-form').onsubmit=e=>{e.preventDefault();const form=e.currentTarget;run(async()=>{await api('rules/institutions',{name:form.elements.name.value,id:form.elements.id.value||undefined,showInReviews:form.elements.showInReviews.checked});await render();message('官方机构已新增并记录日志');});};
    const update=async(input,done)=>{const note=reasonPrompt('请填写操作原因（必填）');if(note===null)return;await api('rules/institutions/update',{...input,note});await render();message(done);};
    for(const b of $('content').querySelectorAll('[data-rule-rename]'))b.onclick=()=>run(async()=>{const name=prompt('新名称',b.dataset.name);if(!name?.trim())return;await update({id:b.dataset.ruleRename,name},'已改名并记录日志');});
    for(const b of $('content').querySelectorAll('[data-rule-reviews]'))b.onclick=()=>run(()=>update({id:b.dataset.ruleReviews,showInReviews:b.dataset.value==='true'},'评价目录设置已保存'));
    for(const b of $('content').querySelectorAll('[data-rule-status]'))b.onclick=()=>run(async()=>{if(b.dataset.value==='retired'&&!confirm('停用后新用户不能再加入该机构，已加入的用户不受影响。继续？'))return;await update({id:b.dataset.ruleStatus,status:b.dataset.value},'机构状态已保存');});
  }else if(current==='rule-packages'){
    const [d,institutions,signing]=await Promise.all([api('rules/packages'),api('rules/institutions'),api('rules/signing')]);if(stale())return;
    const keyCard=signing.configured?`<p>当前签名密钥：<code>${escape(signing.keyId)}</code>${signing.revoked?' <span class="badge bad">已作废，请更换密钥</span>':''}</p><details><summary>公钥（写入客户端受信任列表）</summary>${pre(signing.publicKey)}</details>`:`<p class="error-text">${escape(signing.error??'服务器尚未配置规则签名密钥（TTM_RULE_SIGNING_KEY_FILE）。未配置前不能发布或补签官方规则包，客户端也不会接受任何官方规则包。生产密钥由部署人员离线生成，见 README-admin.md。')}</p>`;
    $('content').innerHTML=`<div class="rule-grid"><div class="card"><h2>签名密钥</h2>${keyCard}<form id="rule-revoke-form" class="toolbar"><input name="keyId" placeholder="ed25519:0123456789abcdef" maxlength="24" required><input name="reason" placeholder="作废原因" maxlength="200" required><button class="danger">作废密钥</button></form><button id="rule-resign-all" class="secondary">为失去有效签名的版本补签</button>${signing.revocations.length?table(['已作废密钥','原因','时间','操作人'],signing.revocations.map(r=>row([escape(r.keyId),escape(r.reason),date(r.revokedAt),escape(r.revokedBy)]))):''}</div>
      <form id="rule-editor" class="card"><h2>${ruleState.editing?`编辑草稿 ${escape(ruleState.editing.id)} ${escape(ruleState.editing.version)}`:'上传或在线编辑规则包'}</h2><label>官方机构<select name="officialInstitutionId" required>${institutions.rows.filter(i=>i.status==='active').map(i=>`<option value="${escape(i.id)}">${escape(i.name)}</option>`).join('')}</select></label><label>上传 .ttmrule<input id="rule-file" type="file" accept=".ttmrule,.json,application/json"></label><label>规则包 JSON<textarea name="text" class="json" spellcheck="false" required></textarea></label><label>版本说明<input name="notes" maxlength="2000"></label><button>保存草稿并检查</button> <button id="rule-editor-reset" type="button" class="secondary">新建</button><div id="rule-editor-report"></div></form></div>`+
      table(['机构','规则包','版本','状态','更新策略','检查','签名','正在使用 / 旧算法或回退 / 曾引用','已分配','发布 / 下架','操作'],d.rows.map(r=>row([escape(r.institution??'—'),`${escape(r.name)}<br><code>${escape(r.id)}</code>`,escape(r.version),escape(ruleStatus[r.status]),r.status==='draft'?'—':escape(rulePolicy[r.updatePolicy]),r.checked?(r.checked.accepted?'<span class="badge">通过</span>':'<span class="badge bad">未通过</span>'):'—',r.signatures,`${r.usage.active} / ${r.usage.inactive} / ${r.usage.total}`,r.assignments,`${r.publishedAt?date(r.publishedAt):'—'}${r.retiredAt?`<br>${date(r.retiredAt)}`:''}`,
        `<button class="secondary" data-rule-view="${escape(r.id)}" data-version="${escape(r.version)}">详情</button>`+(r.status==='draft'?`<button data-rule-edit="${escape(r.id)}" data-version="${escape(r.version)}">编辑</button><button data-rule-publish="${escape(r.id)}" data-version="${escape(r.version)}">发布</button><button class="danger" data-rule-delete="${escape(r.id)}" data-version="${escape(r.version)}">删除草稿</button>`:
        `${r.status==='published'?`<button class="danger" data-rule-retire="${escape(r.id)}" data-version="${escape(r.version)}">下架</button>`:''}${r.status==='published'&&r.updatePolicy==='required'?`<button class="secondary" data-rule-assign="${escape(r.id)}" data-version="${escape(r.version)}">立即手动分配</button>`:''}<button class="secondary" data-rule-resign="${escape(r.id)}" data-version="${escape(r.version)}">用当前密钥补签</button>`)])))+'<div id="rule-detail"></div>';
    const editor=$('rule-editor');
    if(ruleState.editing){editor.elements.text.value=ruleState.editing.content;editor.elements.notes.value=ruleState.editing.notes??'';editor.elements.officialInstitutionId.value=ruleState.editing.officialInstitutionId;}
    $('rule-file').onchange=e=>run(async()=>{const file=e.target.files[0];if(!file)return;if(file.size>256*1024)throw Error('规则包不能超过 256 KB');editor.elements.text.value=await file.text();});
    $('rule-editor-reset').onclick=()=>{ruleState.editing=null;run(render);};
    editor.onsubmit=e=>{e.preventDefault();run(async()=>{
      const button=editor.querySelector('button');button.disabled=true;
      try{
        const result=await api('rules/packages/save',{text:editor.elements.text.value,officialInstitutionId:editor.elements.officialInstitutionId.value,notes:editor.elements.notes.value,...(ruleState.editing?{replace:{id:ruleState.editing.id,version:ruleState.editing.version}}:{})});
        if(!result.saved){$('rule-editor-report').innerHTML=`<p class="error-text">${escape(result.message)}</p>`+problemsHtml(result.report);return;}
        ruleState.editing={id:result.id,version:result.version,content:editor.elements.text.value,notes:editor.elements.notes.value,officialInstitutionId:editor.elements.officialInstitutionId.value};
        await render();$('rule-editor-report').innerHTML=problemsHtml(result.report);message(result.accepted?'草稿已保存，三道检查通过':'草稿已保存，但检查未通过，不能发布');
      }finally{if(button.isConnected)button.disabled=false;}
    });};
    $('rule-revoke-form').onsubmit=e=>{e.preventDefault();const form=e.currentTarget;run(async()=>{if(!confirm('作废后，该密钥签过的规则包在客户端一律不认，需要用新密钥补签。作废不能撤回。继续？'))return;const r=await api('rules/signing/revoke',{keyId:form.elements.keyId.value.trim(),reason:form.elements.reason.value});await render();message(`密钥已作废；${r.unsigned} 个版本需要补签`);});};
    $('rule-resign-all').onclick=()=>run(async()=>{if(!confirm('用当前密钥为所有已失去有效签名的已发布、已下架版本追加签名？内容与原签名不变。'))return;const r=await api('rules/packages/resign-all',{});await render();message(`已补签 ${r.resigned.length} 个版本`);});
    const key=b=>({id:b.dataset.ruleView??b.dataset.ruleEdit??b.dataset.rulePublish??b.dataset.ruleDelete??b.dataset.ruleRetire??b.dataset.ruleAssign??b.dataset.ruleResign,version:b.dataset.version});
    const detailPath=k=>`rules/package?id=${encodeURIComponent(k.id)}&version=${encodeURIComponent(k.version)}`;
    for(const b of $('content').querySelectorAll('[data-rule-view]'))b.onclick=()=>run(async()=>{const p=await api(detailPath(key(b)));$('rule-detail').innerHTML=`<div class="card"><h2>${escape(p.name)} ${escape(p.version)}（${escape(ruleStatus[p.status])}）</h2><p class="hint">ID ${escape(p.id)} · 摘要 <code>${escape(p.contentHash)}</code> · 规则语言 ${escape(p.language)}${p.status==='draft'?'':` · ${escape(rulePolicy[p.updatePolicy])}`}<br>账号：正在使用 ${p.usage.active} · 旧算法或已回退 ${p.usage.inactive} · 曾引用 ${p.usage.total}（按账号已同步的机构计算方式与迁移状态统计）</p>${p.notes?`<p>${escape(p.notes)}</p>`:''}${p.check?problemsHtml(p.check.report):''}${p.signatures.length?table(['密钥','签名','状态'],p.signatures.map(s=>row([escape(s.keyId),`<code class="note">${escape(s.signature.slice(0,24))}…</code>`,s.revoked?'<span class="badge bad">已作废</span>':'有效']))):''}${p.events.length?table(['时间','操作','说明','操作人'],p.events.map(e=>row([date(e.created),escape(e.action),escape(e.reason),escape(e.actor)]))):''}${p.assignments.length?table(['账号','生效月','分配时间'],p.assignments.map(a=>row([escape(a.realName??a.userId),escape(a.effectiveMonth),date(a.assignedAt)]))):''}<details><summary>规则包内容${p.status==='draft'?'（草稿原文）':'（已签名的规范化文本，不可修改）'}</summary>${pre(p.content)}</details></div>`;$('rule-detail').scrollIntoView();});
    for(const b of $('content').querySelectorAll('[data-rule-edit]'))b.onclick=()=>run(async()=>{const p=await api(detailPath(key(b)));ruleState.editing={id:p.id,version:p.version,content:p.content,notes:p.notes,officialInstitutionId:p.officialInstitutionId};await render();$('rule-editor').scrollIntoView();});
    for(const b of $('content').querySelectorAll('[data-rule-publish]'))b.onclick=()=>run(async()=>{
      const policy=prompt('更新策略：输入 optional（可选更新）或 required（必须更新）。发布后内容、版本号、摘要和更新策略都不能再修改。','optional');if(policy===null)return;
      if(!['optional','required'].includes(policy.trim()))throw Error('请输入 optional 或 required');
      if(policy.trim()==='required'&&!confirm('必须更新：用户不能拒绝。引用该规则包的账号在发布后第一次读取官方目录、规则包或分配时，服务器自动分配当月为生效月，之后不变。继续？'))return;
      const note=prompt('发布说明（可选）')??'';b.disabled=true;message('正在重新检查并签名，请稍候…');
      try{await api('rules/packages/publish',{...key(b),updatePolicy:policy.trim(),note});await render();message('已发布并记录日志');}finally{if(b.isConnected)b.disabled=false;}
    });
    for(const b of $('content').querySelectorAll('[data-rule-delete]'))b.onclick=()=>run(async()=>{if(!confirm('删除该草稿？'))return;await api('rules/packages/delete-draft',key(b));if(ruleState.editing?.id===key(b).id&&ruleState.editing.version===key(b).version)ruleState.editing=null;await render();message('草稿已删除');});
    for(const b of $('content').querySelectorAll('[data-rule-retire]'))b.onclick=()=>run(async()=>{const reason=reasonPrompt('下架原因（必填）。下架后新用户不能再选用；已在用的老师仍可按版本号下载。');if(reason===null)return;await api('rules/packages/retire',{...key(b),reason});await render();message('已下架并记录日志');});
    for(const b of $('content').querySelectorAll('[data-rule-assign]'))b.onclick=()=>run(async()=>{if(!confirm('通常不需要手动分配：账号首次读取时会自动分配。立即为所有已引用、尚未分配的账号写入本月为生效月？已有分配不变。'))return;const r=await api('rules/packages/assign',key(b));await render();message(`手动分配 ${r.assigned} 个账号，生效月 ${r.effectiveMonth}；已有分配不变`);});
    for(const b of $('content').querySelectorAll('[data-rule-resign]'))b.onclick=()=>run(async()=>{if(!confirm('用当前签名密钥为该版本追加一个签名？内容与原签名不变。'))return;const r=await api('rules/packages/resign',key(b));await render();message(`已追加密钥 ${r.keyId} 的签名`);});
  }else if(current==='rule-trial'){
    const d=await api('rules/packages');if(stale())return;
    $('content').innerHTML=`<form id="rule-trial-form" class="card"><h2>试算</h2><p class="hint">填入课次数据，查看每个阶段的明细。试算只调用服务器引擎，不写入任何账号资料。</p><label>规则包<select name="package">${d.rows.map(r=>`<option value="${escape(r.id)}|${escape(r.version)}">${escape(r.name)} ${escape(r.version)}（${escape(ruleStatus[r.status])}）</option>`).join('')}</select></label><label>阶段<select name="stage"><option value="month">month（某期间的真实课次：单节 + 期间 + 合计）</option><option value="session">session（单节课）</option><option value="sessions">sessions（批量单节课）</option><option value="period">period（期间）</option><option value="periodFor">periodFor</option><option value="obligations">obligations（延迟权益）</option></select></label><label>输入 JSON<textarea name="input" class="json" spellcheck="false">${escape(JSON.stringify(trialTemplates.month,null,2))}</textarea></label><label>参数 JSON（可选，留空用规则包默认值）<textarea name="params" class="json short" spellcheck="false"></textarea></label><button>试算</button></form><div id="rule-trial-result"></div>`;
    const form=$('rule-trial-form');
    form.elements.stage.onchange=()=>{const t=trialTemplates[form.elements.stage.value];if(t)form.elements.input.value=JSON.stringify(t,null,2);};
    form.onsubmit=e=>{e.preventDefault();run(async()=>{
      const [id,version]=form.elements.package.value.split('|');
      const response=await api('rules/trial',{id,version,stage:form.elements.stage.value,input:parseJson(form.elements.input.value,'输入')??{},params:parseJson(form.elements.params.value,'参数')});
      $('rule-trial-result').innerHTML=response.ok?trialHtml(response.result):`<div class="card"><p class="error-text">${escape(response.error.code)}：${escape(response.error.aiText??response.error.message)}</p></div>`;
    });};
  }else{
    const ledger=current==='rule-ledger';
    $('content').innerHTML=`<form id="rule-account-form" class="toolbar"><input name="account" placeholder="账号 ID、手机号或邮箱" value="${escape(ruleState.account)}" required>${ledger?`<input name="q" placeholder="来源 ID / 规则修订 / 结果哈希 / 明细 ID" value="${escape(ruleState.query)}">`:''}<button>查看</button></form><p class="hint">只读：数据来自该账号已同步到服务器的资料，不能在后台编辑金额。</p><div id="rule-account-result"></div>`;
    $('rule-account-form').onsubmit=e=>{e.preventDefault();const form=e.currentTarget;ruleState.account=form.elements.account.value.trim();ruleState.query=form.elements.q?.value.trim()??'';run(()=>showAccount(ledger));};
    if(ruleState.account)await showAccount(ledger);
  }
}
function trialHtml(result){
  const lines=lines=>table(['明细','lineId','类型','金额','结算'],(lines??[]).map(l=>row([escape(l.line),escape(l.lineId),escape(l.kind),escape(l.amount),escape(l.settlement??'')])));
  if(result.stage==='month'){
    const s=result.summary;
    return `<div class="card"><h2>合计 ${escape(s.total)} 元</h2><p class="hint">课次 ${s.lessonCount} 节 · 单节合计 ${escape(s.perLessonTotal)} · 被期间替代 ${escape(s.replacedTotal)} · 期间明细 ${escape(s.periodTotal)}</p><h3>单节课</h3>${table(['课次','分支','明细','金额'],result.sessions.lessons.map(l=>row([escape(l.lessonId),escape(l.branch),(l.lines??[]).map(x=>`${escape(x.line)}（${escape(x.lineId)}）`).join('<br>'),escape(l.total)])))}<h3>期间 ${escape(result.period.period?.key??'')}</h3>${lines(result.period.lines)}<details><summary>原始结果（含计算哈希与使用的数据）</summary>${pre(result)}</details></div>`;
  }
  const inner=result.result??result;
  return `<div class="card"><h2>${escape(result.stage)} 阶段</h2>${inner.lines?lines(inner.lines):''}<details open><summary>原始结果</summary>${pre(result)}</details></div>`;
}
async function showAccount(ledger){
  const box=$('rule-account-result');if(!box)return;
  if(!ledger){
    const d=await api(`rules/account-groups?account=${encodeURIComponent(ruleState.account)}`);
    box.innerHTML=`<p class="hint">${escape(d.account.realName??d.account.id)} · 数据来源 ${escape(d.source)}</p>`+(d.groups.length?d.groups.map(g=>`<div class="card"><h2>${escape(g.name)}${g.archived?'（已停用）':''}</h2><p class="hint">ID ${escape(g.id)}${g.official_institution_id?` · 官方机构 ${escape(g.official_institution_id)}`:''}</p><h3>当前机构条目</h3>${table(['机构','计算方式'],g.currentInstitutions.map(i=>row([escape(i.name),escape(i.calcMode)])))}<h3>加入 / 移出历史</h3>${table(['机构','动作','生效日','取代事件','原因'],g.members.map(m=>row([escape(m.institution_id),escape(m.action),escape(m.effective_from),escape(m.supersedes_event_id??''),escape(m.reason)])))}<h3>组级规则修订与生效事件</h3>${table(['修订','规则包','版本','摘要'],g.revisions.map(r=>row([escape(r.id),escape(r.package_id),escape(r.version),`<code>${escape(String(r.content_hash).slice(0,12))}</code>`])))}${table(['阶段','动作','修订','生效日','取代事件'],g.events.map(e=>row([escape(e.stage),escape(e.kind),escape(e.revision_id??''),escape(e.effective_from),escape(e.supersedes_event_id??'')])))}</div>`).join(''):'<div class="card"><p class="muted">该账号尚未同步任何计薪组</p></div>');
    return;
  }
  const d=await api(`rules/account-ledger?account=${encodeURIComponent(ruleState.account)}&q=${encodeURIComponent(ruleState.query)}`);
  const revision=id=>{const r=d.revisions[id];return r?`${escape(r.packageId)} ${escape(r.version)}`:escape(id??'');};
  box.innerHTML=`<p class="hint">${escape(d.account.realName??d.account.id)} · 数据来源 ${escape(d.source)} · 来源 ${d.total.chains} 个 · 期间记录 ${d.total.periodRecords} 条${d.truncated?'（只显示前 200 项，请输入检索条件）':''}</p>`+
    (d.chains.length?d.chains.map(c=>`<div class="card"><h3>${escape(c.sourceType)} · ${escape(c.sourceId)} · 净额 ${fen(c.netFen)}</h3>${table(['记录','类型','明细','金额','状态','规则修订','冲销 / 被冲销','原因','结果哈希','确认时间'],c.entries.map(e=>row([escape(e.id),escape(e.entry_kind),escape(e.line_id),fen(e.amount_fen),escape(e.status),revision(e.revision_id),`${e.reverses_entry_id?`冲销 ${escape(e.reverses_entry_id)}`:''}${e.reversed_by?`被 ${escape(e.reversed_by)} 冲销`:''}`,`<span class="note">${escape(e.reason)}</span>`,`<code>${escape(String(e.output_hash??'').slice(0,12))}</code>`,escape(e.confirmed_at)])))}</div>`).join(''):'<div class="card"><p class="muted">没有匹配的账本记录</p></div>')+
    `<h2>期间记录（锁定链）</h2>`+table(['作用域','期间','明细','金额','状态','结算方式','规则修订','锁定 / 结算','计算哈希'],d.periodRecords.map(p=>row([`${escape(p.calculation_scope)}:${escape(p.scope_id)}`,`${escape(p.period_key)}<br>${escape(p.period_start)}～${escape(p.period_end)}`,`${escape(p.line_label)}（${escape(p.line_id)}）`,fen(p.amount_fen),escape(p.status),escape(p.settlement),revision(p.revision_id),`${escape(p.locked_at??'')}<br>${escape(p.settled_at??'')}`,`<code>${escape(String(p.calculation_hash??'').slice(0,12))}</code>`])));
}
