// 投稿审核（与 admin-app.js、admin-rules.js 共用 api / table / row / escape / date / pager / message / run / pre / problemsHtml / trialHtml / trialTemplates / parseJson / reasonPrompt / rulePolicy）。
const submissionStatusLabels={submitted:'待审核',in_review:'审核中',rejected:'已驳回',accepted:'已采纳',withdrawn:'投稿者已撤回'};
const submissionActionLabels={submit:'投稿',review:'开始审核',recheck:'重新检查',prepare:'生成官方草稿',accept:'采纳并发布',reject:'驳回',withdraw:'投稿者撤回'};
const submissionState={q:'',status:'open',detail:null};
const submissionTarget=s=>s.institution?`${escape(s.institution.name)}（${escape(s.institution.id)}）`:`建议新增「${escape(s.proposedInstitution)}」`;
const submissionBadge=status=>`<span class="badge ${status==='rejected'?'bad':''}">${escape(submissionStatusLabels[status]??status)}</span>`;
async function renderRuleSubmissions(current,version){
  $('title').textContent='投稿审核';
  const d=await api(`rules/submissions?q=${encodeURIComponent(submissionState.q)}&status=${encodeURIComponent(submissionState.status)}&page=${page}`);
  if(view!==current||version!==renderVersion)return;
  $('content').innerHTML=`<form id="submission-search-form" class="toolbar"><input name="q" placeholder="投稿 ID、规则包 ID / 名称、投稿者手机号 / 姓名 / 账号 ID、官方 ID" value="${escape(submissionState.q)}" maxlength="100"><select name="status"><option value="open" ${submissionState.status==='open'?'selected':''}>待处理（待审核、审核中）</option><option value="" ${submissionState.status===''?'selected':''}>全部状态</option>${Object.entries(submissionStatusLabels).map(([k,v])=>`<option value="${k}" ${submissionState.status===k?'selected':''}>${v}</option>`).join('')}</select><button>查询</button></form><p class="hint">投稿只含规则包本身（已通过投稿模式检查：格式、测试与覆盖、中文回译、平台语义测试集），不含投稿者的参数、课时和学生资料。采纳时用新的官方 ID 生成官方草稿，再按官方规则包流程检查、签名并发布；投稿者自己的规则包不变。每一步都写入操作日志。</p>`+
    table(['投稿','规则包','版本','投稿者','对应机构','状态','提交 / 更新','操作'],d.rows.map(s=>row([`<code>${escape(s.id.slice(0,8))}</code>`,`${escape(s.name)}<br><code>${escape(s.packageId)}</code>`,escape(s.version),`${escape(s.submitterName||s.userId)}<br><span class="muted">${escape(s.submitterPhone)}</span>`,submissionTarget(s),`${submissionBadge(s.status)}${s.officialPackage?`<br><code>${escape(s.officialPackage.id)}@${escape(s.officialPackage.version)}</code>`:s.officialDraft?`<br><span class="note">草稿 ${escape(s.officialDraft.id)}@${escape(s.officialDraft.version)}</span>`:''}${s.rejectReason?`<br><span class="note">${escape(s.rejectReason)}</span>`:''}`,`${date(s.created)}<br>${date(s.updated)}`,
      `<button class="secondary" data-submission-view="${escape(s.id)}">审核详情</button>`])))+pager(d.total)+'<div id="submission-detail"></div>';
  $('submission-search-form').onsubmit=e=>{e.preventDefault();const form=e.currentTarget;submissionState.q=form.elements.q.value.trim();submissionState.status=form.elements.status.value;submissionState.detail=null;page=1;run(render);};
  for(const b of $('content').querySelectorAll('[data-submission-view]'))b.onclick=()=>run(()=>showSubmission(b.dataset.submissionView));
  if(submissionState.detail)await showSubmission(submissionState.detail);
}
async function showSubmission(id){
  const [s,institutions]=await Promise.all([api(`rules/submissions/detail?id=${encodeURIComponent(id)}`),api('rules/institutions')]);
  if(!$('submission-detail'))return;
  submissionState.detail=id;
  const open=s.status==='submitted'||s.status==='in_review';
  const official=s.official;
  const officialDigest=official?.check?.report?.package?.computationDigest;
  const digestHtml=!officialDigest?'':officialDigest===s.computationDigest?'<p><span class="badge">金额算法与投稿一致</span></p>':'<p><span class="badge bad">金额算法与投稿不同</span> 官方版本在生成后被修改过，请核对差异再发布。</p>';
  const officialHtml=!official?'<p class="hint">尚未生成官方草稿。</p>':official.missing?`<p class="error-text">挂在投稿上的官方版本 ${escape(official.id)}@${escape(official.version)} 已不存在（可能在「规则包」页删除或改了版本号），请重新生成。</p>`:
    `<p>官方版本 <code>${escape(official.id)}@${escape(official.version)}</code>（${escape(ruleStatus[official.status]??official.status)}）· 机构 ${official.officialInstitutionId==null?`待采纳时新建「${escape(s.proposedInstitution)}」`:escape(official.officialInstitutionId)} · 摘要 <code>${escape(official.contentHash.slice(0,12))}</code>${official.updatePolicy&&official.status!=='draft'?` · ${escape(rulePolicy[official.updatePolicy])}`:''}</p>${digestHtml}${official.check?problemsHtml(official.check.report):''}`;
  const activeInstitutions=institutions.rows.filter(i=>i.status==='active');
  const preparing=s.status==='in_review'?`<form id="submission-prepare-form" class="card"><h3>生成官方草稿（新的官方 ID）</h3><p class="hint">服务器把投稿内容的 id 换成下面的官方 ID、source 改为 official（可改版本号与名称），其余内容逐字保留，然后按「规则包」页的流程保存草稿并执行官方模式检查。官方 ID 必须是新的，不能与已有官方规则包相同。投稿建议新增机构时，可选「建议新增的机构（采纳时新建）」：草稿暂不挂机构，采纳时勾选新建，机构与发布在同一事务完成；也可以选已有机构。</p><label>官方机构<select name="officialInstitutionId">${s.proposedInstitution?`<option value="" ${s.institution?'':'selected'}>建议新增的机构「${escape(s.proposedInstitution)}」（采纳时新建）</option>`:''}${activeInstitutions.map(i=>`<option value="${escape(i.id)}" ${(s.institution?.id??'')===i.id?'selected':''}>${escape(i.name)}（${escape(i.id)}）</option>`).join('')}</select></label><label>官方规则包 ID<input name="packageId" required maxlength="128" value="${escape(s.officialDraft?.id??'official.')}" placeholder="official.机构.规则名"></label><label>版本号<input name="version" maxlength="32" value="${escape(s.officialDraft?.version??s.version)}"></label><label>规则包名称（可选，留空沿用投稿名称）<input name="name" maxlength="100"></label><label>版本说明（可选）<input name="notes" maxlength="2000"></label><button>生成官方草稿并检查</button></form>`:'';
  const accepting=s.status==='in_review'&&official&&!official.missing&&official.status!=='retired'?`<form id="submission-accept-form" class="card"><h3>采纳并发布</h3><p class="hint">${official.status==='published'?'该版本已在「规则包」页发布，这里只记录采纳。':'按官方规则包流程重新检查、规范化、签名后发布；发布与采纳在同一事务写入操作日志。服务器未配置规则签名密钥时会拒绝发布。'}</p>${official.status==='draft'&&official.officialInstitutionId==null?`<label><span><input name="createInstitution" type="checkbox"> 同时新建建议的官方机构（不勾选将拒绝采纳）</span></label><label>机构名称<input name="institutionName" maxlength="80" value="${escape(s.proposedInstitution??'')}"></label><label>机构 ID（可选，小写字母/数字/连字符）<input name="institutionId" maxlength="40"></label><label><span><input name="showInReviews" type="checkbox"> 进入评价目录</span></label>`:''}${official.status==='draft'?`<label>更新策略<select name="updatePolicy"><option value="optional">可选更新</option><option value="required">必须更新</option></select></label><label>发布说明（可选）<input name="note" maxlength="200"></label>`:''}<button>${official.status==='published'?'记录采纳':'采纳并发布'}</button></form>`:'';
  const trial=open?`<form id="submission-trial-form" class="card"><h3>试算（投稿内容，不写库）</h3><label>阶段<select name="stage"><option value="month">month（某期间的真实课次：单节 + 期间 + 合计）</option><option value="session">session（单节课）</option><option value="sessions">sessions（批量单节课）</option><option value="period">period（期间）</option><option value="periodFor">periodFor</option><option value="obligations">obligations（延迟权益）</option></select></label><label>输入 JSON<textarea name="input" class="json" spellcheck="false">${escape(JSON.stringify(trialTemplates.month,null,2))}</textarea></label><label>参数 JSON（可选，留空用规则包默认值）<textarea name="params" class="json short" spellcheck="false"></textarea></label><button>试算</button></form><div id="submission-trial-result"></div>`:'';
  $('submission-detail').innerHTML=`<div class="card"><h2>${escape(s.name)} ${escape(s.version)} ${submissionBadge(s.status)}</h2><p class="hint">投稿 <code>${escape(s.id)}</code> · 规则包 <code>${escape(s.packageId)}</code> · 摘要 <code>${escape(s.contentHash.slice(0,12))}</code> · 金额算法摘要 <code>${escape((s.computationDigest||'').slice(0,12))}</code><br>投稿者 ${escape(s.submitterName||s.userId)} ${escape(s.submitterPhone)} · 对应机构 ${submissionTarget(s)} · 审核人 ${escape(s.reviewer??'—')}</p><h3>投稿说明</h3>${pre(s.description)}${s.rejectReason?`<p class="error-text">驳回原因：${escape(s.rejectReason)}</p>`:''}${s.officialPackage?`<p>已采纳为官方规则包 <code>${escape(s.officialPackage.id)}@${escape(s.officialPackage.version)}</code></p>`:''}
    <div class="toolbar">${s.status==='submitted'?'<button id="submission-review">开始审核</button>':''}${open?'<button class="secondary" id="submission-recheck">重新检查</button><button class="danger" id="submission-reject">驳回</button>':''}</div>
    <h3>投稿模式检查（${date(s.checkedAt)}）</h3>${problemsHtml(s.report)}<details><summary>规则包内容（投稿者的规则包，不会被修改）</summary>${pre(s.content)}</details>
    <h3>官方版本</h3>${officialHtml}${preparing}${accepting}${trial}
    <h3>操作记录</h3>${table(['时间','操作','操作人','说明'],s.events.map(e=>row([date(e.created),escape(submissionActionLabels[e.action]??e.action),escape(e.actor==='submitter'?'投稿者':e.actor),`<span class="note">${escape(e.note)}</span>`])))}</div>`;
  const refresh=async done=>{await render();message(done);};
  if($('submission-review'))$('submission-review').onclick=()=>run(async()=>{$('submission-review').disabled=true;await api('rules/submissions/review',{id});await refresh('已开始审核，投稿模式检查已重新执行并记录日志');});
  if($('submission-recheck'))$('submission-recheck').onclick=()=>run(async()=>{const r=await api('rules/submissions/recheck',{id});await refresh(r.report.accepted?'重新检查通过':'重新检查未通过，详见检查结果');});
  if($('submission-reject'))$('submission-reject').onclick=()=>run(async()=>{const reason=reasonPrompt('驳回原因（必填，投稿者可见）。已生成的官方草稿会一并删除。');if(reason===null)return;await api('rules/submissions/reject',{id,reason});await refresh('已驳回并记录日志');});
  const prepare=$('submission-prepare-form');
  if(prepare)prepare.onsubmit=e=>{e.preventDefault();run(async()=>{const f=prepare.elements;const button=prepare.querySelector('button');button.disabled=true;
    try{const r=await api('rules/submissions/prepare',{id,officialInstitutionId:f.officialInstitutionId.value,packageId:f.packageId.value.trim(),version:f.version.value.trim(),name:f.name.value.trim(),notes:f.notes.value.trim()});
      await render();message(!r.saved?r.message:r.accepted?'官方草稿已保存，官方模式检查通过':'官方草稿已保存，但检查未通过，不能发布');}finally{if(button.isConnected)button.disabled=false;}});};
  const accept=$('submission-accept-form');
  if(accept)accept.onsubmit=e=>{e.preventDefault();run(async()=>{const f=accept.elements;
    const create=f.createInstitution?.checked===true;
    if(f.updatePolicy&&!confirm(`以「${rulePolicy[f.updatePolicy.value]}」发布 ${official.id}@${official.version} 并采纳该投稿？${create?`同时新建官方机构「${f.institutionName.value.trim()}」。`:''}发布后内容、版本号和更新策略都不能修改。`))return;
    const button=accept.querySelector('button');button.disabled=true;
    try{await api('rules/submissions/accept',{id,...(f.updatePolicy?{updatePolicy:f.updatePolicy.value,note:f.note.value.trim()}:{}),...(create?{createInstitution:true,institutionName:f.institutionName.value.trim(),institutionId:f.institutionId.value.trim(),showInReviews:f.showInReviews.checked}:{})});await refresh('已采纳：官方规则包已发布，投稿者可在软件中看到结果');}finally{if(button.isConnected)button.disabled=false;}});};
  const trialForm=$('submission-trial-form');
  if(trialForm){
    trialForm.elements.stage.onchange=()=>{const t=trialTemplates[trialForm.elements.stage.value];if(t)trialForm.elements.input.value=JSON.stringify(t,null,2);};
    trialForm.onsubmit=e=>{e.preventDefault();run(async()=>{
      const response=await api('rules/submissions/trial',{id,stage:trialForm.elements.stage.value,input:parseJson(trialForm.elements.input.value,'输入')??{},params:parseJson(trialForm.elements.params.value,'参数')});
      $('submission-trial-result').innerHTML=response.ok?trialHtml(response.result):`<div class="card"><p class="error-text">${escape(response.error.code)}：${escape(response.error.aiText??response.error.message)}</p></div>`;
    });};
  }
  $('submission-detail').scrollIntoView();
}
