let csrf = '', view = 'overview', page = 1, generation;
const $ = id => document.getElementById(id);
const escape = value => String(value ?? '').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const date = n => n == null ? '未知' : new Date(n).toLocaleString('zh-CN',{timeZone:'Asia/Shanghai',hour12:false});
const size = n => `${((n??0)/1048576).toFixed(2)} MB`;
function message(text,error=false){ $('message').textContent=text; $('message').className=error?'error':''; $('message').hidden=false; }
async function api(path,body){const res=await fetch(`/admin/api/${path}`,{method:body?'POST':'GET',headers:body?{'Content-Type':'application/json','X-CSRF-Token':csrf}:{},body:body?JSON.stringify(body):undefined});const data=await res.json();if(!res.ok){if(res.status===401)showLogin();throw Error(data.message);}return data;}
function showLogin(){$('login').hidden=false;$('shell').hidden=true;csrf='';generation=undefined;clearPasswordReset();}
function showShell(data){csrf=data.csrf;$('account').textContent=data.username;$('login').hidden=true;$('shell').hidden=false;}
function table(headers,rows){return `<div class="table-wrap"><table><thead><tr>${headers.map(h=>`<th>${escape(h)}</th>`).join('')}</tr></thead><tbody>${rows.length?rows.join(''):`<tr><td colspan="${headers.length}" class="muted">暂无记录</td></tr>`}</tbody></table></div>`;}
const row = cells => `<tr>${cells.map(c=>`<td>${c}</td>`).join('')}</tr>`;
function pager(total){return `<div class="pager"><button class="secondary" data-page="-1" ${page===1?'disabled':''}>上一页</button><span>第 ${page} 页${total==null?'':` · 共 ${total} 条`}</span><button class="secondary" data-page="1" ${total!=null&&page*50>=total?'disabled':''}>下一页</button></div>`;}
let search='',status='',usersSort='registered_asc',renderVersion=0;
async function render(){
  const current=view;
  const version=++renderVersion;
  $('message').hidden=true;
  document.querySelectorAll('nav button').forEach(b=>b.classList.toggle('active',b.dataset.view===view));
  $('title').textContent={updates:'软件更新','data-requests':'数据申请与下载',overview:'服务总览',users:'用户与会员',codes:'授权码管理','review-comments':'评论管理',reviews:'评价审核','review-staff':'人员审核','data-cleanups':'资料清理记录',wallpapers:'背景图片',audit:'操作日志',settings:'账号设置','migration-reports':'迁移报告'}[view];
  if(view==='updates'){ await renderUpdates(); }else if(view==='migration-reports'){ await renderMigrationReports(current,version); }else if(view==='rule-submissions'){ await renderRuleSubmissions(current,version); }else if(view.startsWith('rule-')){ await renderRules(current,version); }else if(view==='overview'){
    const d=await api('overview');if(view!==current||version!==renderVersion)return;
    $('content').innerHTML=`<div class="metrics">${[['用户总数',d.users],['有效会员',d.active],['7天内到期',d.expiring],['可用授权码',d.codes],['云端资料大小',size(d.bytes)]].map(([k,v])=>`<div class="card metric"><span class="muted">${k}</span><strong>${escape(v)}</strong></div>`).join('')}</div><div class="card"><h2>管理工作台</h2><p class="hint">在左侧管理用户会员、生成授权码，并查看管理操作记录。<br>所有时间按北京时间显示。云端资料大小包含当前及历史快照，不含数据库索引和日志文件。<br>会员停用会阻止上传和兑换；现有登录和下载规则保持有效。</p></div>`;
  }else if(view==='users'){
    const d=await api(`users?page=${page}&q=${encodeURIComponent(search)}&status=${status}&sort=${usersSort}`);if(view!==current||version!==renderVersion)return;
    $('content').innerHTML=`<form id="search-form" class="toolbar"><input name="q" placeholder="搜索姓名、手机号或邮箱" value="${escape(search)}"><select name="status"><option value="">全部状态</option><option value="active">有效会员</option><option value="expired">到期 / 未开通</option><option value="suspended">已停用</option></select><select name="sort" aria-label="用户排序"><option value="registered_asc">注册先后（最早优先）</option><option value="registered_desc">新注册优先</option><option value="activity">最近活跃优先</option></select><button>查询</button></form><p class="hint">最近活跃取最近登录或资料同步时间；未知时间排在末尾。序号为当前筛选及排序结果中的位置。</p>`+table(['序号','姓名 / 手机号 / 邮箱','会员状态','到期时间','注册 / 最近登录','最近活跃','云端资料','操作'],d.rows.map((u,index)=>row([(page-1)*50+index+1,`${escape(u.realName??'待补充姓名')}<br>${escape(u.phone??'待绑定手机号')}<br>${u.email.endsWith('@phone.invalid')?'未绑定邮箱':escape(u.email)}`,`<span class="badge ${u.suspended?'bad':''}">${u.suspended?'已停用':u.expires>d.serverTime?'有效':'到期 / 未开通'}</span>`,u.expires?date(u.expires):'未开通',`${date(u.registered)}<br>${date(u.last_login)}`,date(u.last_active),u.revision?`版本 ${u.revision} · ${size(u.bytes)}<br>${date(u.snapshot_updated)}`:'暂无',`<a href="/admin/api/download-user?id=${encodeURIComponent(u.id)}" download>下载资料</a><button data-reset="${escape(u.email)}" data-label="${escape(u.realName??'旧账号')} / ${escape(u.phone??u.email)}">重置密码</button><button data-history="${escape(u.id)}">记录</button><button class="secondary" data-action="${u.suspended?'resume':'suspend'}" data-email="${escape(u.email)}">${u.suspended?'恢复会员':'停用会员'}</button><button class="danger" data-action="revoke-sessions" data-email="${escape(u.email)}">撤销登录</button><button class="danger" data-delete-user="${escape(u.id)}" data-confirmation="${escape(u.phone??u.email)}" data-label="${escape(u.realName??u.email)}">删除账号</button>`])))+pager(d.total);
    $('search-form').elements.status.value=status;
    $('search-form').elements.sort.value=usersSort;
    $('search-form').elements.sort.addEventListener('change',e=>{usersSort=e.target.value;page=1;render().catch(e=>message(e.message,true));});
  }else if(view==='data-requests'){
    const d=await api(`data-requests?page=${page}`);if(view!==current||version!==renderVersion)return;
    $('content').innerHTML='<div class="toolbar"><a href="/admin/api/download-all" download>下载所有用户资料</a></div><p class="hint">导出批准后固定当前版本供用户下载。导入由管理员选择该用户的数据包，批准后写入云端；用户重新登录读取。导入会保留上一版历史快照。</p>'+table(['账号','类型','状态','申请原因','申请时间','审核说明','操作'],d.rows.map(r=>row([`${escape(r.realName??'待补充姓名')} / ${escape(r.phone??'')}<br>${r.email.endsWith('@phone.invalid')?'未绑定邮箱':escape(r.email)}`,r.kind==='import'?'导入':'导出',escape(r.status),escape(r.reason),date(r.created),escape(r.note),`<a href="/admin/api/download-user?id=${encodeURIComponent(r.user_id)}" download>下载当前资料</a> `+(r.status==='pending'?`<button data-transfer="${escape(r.id)}" data-kind="${r.kind}" data-revision="${r.currentRevision??0}" data-approve="true">批准</button><button data-transfer="${escape(r.id)}" data-approve="false" class="danger">驳回</button>`:'')])) )+pager(d.total);
  }else if(view==='codes'){
    const d=await api(`codes?page=${page}`);if(view!==current||version!==renderVersion)return;
    $('content').innerHTML=`<form id="issue-form" class="card issue"><h2>生成授权码</h2><label>会员时长<select name="days"><option value="30">30天</option><option value="180">180天</option><option value="365">365天</option></select></label><label>数量<input name="count" type="number" min="1" max="1000" value="1" required></label><label>批次备注<input name="note" maxlength="200" required placeholder="例如：10月客户续费"></label><button>生成授权码</button><p class="hint">原码仅在本次生成后显示，请及时下载保存。数据库无法找回原码。</p></form><div id="generated" class="card" hidden><h3>本次生成结果</h3><textarea readonly aria-label="生成的授权码"></textarea><button id="download">下载 JSON</button><button id="discard" class="secondary">清除本次结果</button></div>`+table(['授权码ID','天数','批次备注','状态','生成时间','兑换账号 / 时间','操作'],d.rows.map(c=>row([escape(c.id),c.days,`<span class="note">${escape(c.note)}</span>`,c.revoked?'已停用':c.redeemed_by?'已兑换':'未使用',date(c.created),c.redeemed_by?`${escape(c.redeemed_by)}<br>${date(c.redeemed_at)}`:'—',!c.revoked&&!c.redeemed_by?`<button class="danger" data-action="revoke-code" data-id="${escape(c.id)}">停用</button>`:'—'])))+pager(d.total);
    showGeneration();
  }else if(view==='review-comments'){
    const d=await api(`review-comments?page=${page}`);if(view!==current||version!==renderVersion)return;
    $('content').innerHTML=table(['机构','人员','评论内容','时间','操作'],d.rows.map(r=>row([escape(r.institution),escape(r.name),escape(r.content),date(r.created),`<button class="danger" data-delete="comment" data-id="${escape(r.id)}">删除评论</button>`])))+pager(d.total);
  }else if(view==='reviews'){
    const status=document.getElementById('review-status')?.value??'all';
    const d=await api(`reviews?status=${status}&page=${page}`);if(view!==current||version!==renderVersion)return;
    $('content').innerHTML=`<div class="toolbar"><select id="review-status"><option value="all">全部</option><option value="pending">待审核</option><option value="approved">已公开</option><option value="rejected">已驳回</option></select></div><p class="hint">先在“人员审核”确认任职关系，再审核评价内容。仅双重审核通过的评价公开并计入评分；用户修改后重新审核。可驳回已公开评价。</p>`+table(['机构','人员 / 角色','评分','评价内容','人员审核','评价状态','审核备注','操作'],d.rows.map(r=>row([escape(r.institution),escape(r.name)+' / '+(r.role==='consultant'?'课程顾问':'班主任'),r.rating+'/10',`<span class="note">${escape(r.comment)}</span>${(r.images??[]).map(id=>`<a href="/admin/api/review-image?id=${encodeURIComponent(id)}" target="_blank"><img src="/admin/api/review-image?id=${encodeURIComponent(id)}" width="70" height="70" alt="评价图片"></a>`).join('')}`,escape(r.staffStatus),escape(r.status),escape(r.note),`<button data-review="${escape(r.id)}" data-revision="${r.revision}" data-approve="true" ${r.staffStatus!=='approved'?'disabled':''}>通过评价</button><button class="danger" data-review="${escape(r.id)}" data-revision="${r.revision}" data-approve="false">驳回评价</button><button class="danger" data-delete="review" data-id="${escape(r.id)}">删除评价</button>`])));
    $('content').innerHTML+=pager(d.total);$('review-status').value=status;$('review-status').onchange=()=>{page=1;run(render);};
  }else if(view==='review-staff'){
    const status=document.getElementById('staff-status')?.value??'all';
    const d=await api(`review-staff?status=${status}&page=${page}`);if(view!==current||version!==renderVersion)return;
    $('content').innerHTML=`<div class="toolbar"><select id="staff-status"><option value="all">全部</option><option value="pending">待审核</option><option value="approved">已通过</option><option value="rejected">已驳回</option></select></div><p class="hint">请核实人员是否存在且属于该机构。通过后人员出现在客户端资料卡列表，用户才可以提交评价；评价内容仍须审核后公开计分。支持翻页查看所有人员。</p>`+table(['机构','人员','角色','评价数','状态','审核备注','操作'],d.rows.map(r=>row([escape(r.institution),escape(r.name),r.role==='consultant'?'课程顾问':'班主任',r.reviews,escape(r.status),escape(r.note),(r.status==='pending'?`<button data-staff="${escape(r.id)}" data-approve="true">核实并通过</button><button class="danger" data-staff="${escape(r.id)}" data-approve="false">驳回</button>`:'')+`<button class="danger" data-delete="staff" data-id="${escape(r.id)}">删除人员及其评价</button>`])));
    $('content').innerHTML+=pager(d.total);$('staff-status').value=status;$('staff-status').onchange=()=>{page=1;run(render);};
  }else if(view==='wallpapers'){
    const d=await api('wallpapers');if(view!==current||version!==renderVersion)return;
    $('content').innerHTML='<form id="wallpaper-form" class="card"><h2>上传背景图片</h2><label>名称<input name="name" maxlength="80" required></label><label>图片（PNG/JPEG，最多5MB）<input name="image" type="file" accept="image/png,image/jpeg" required></label><button>上传</button></form>'+table(['图片','名称','上传时间','操作'],d.rows.map(r=>row([`<img src="/admin/api/wallpaper-image?id=${r.id}" width="160" loading="lazy" decoding="async" alt="壁纸缩略图">`,escape(r.name),date(r.created),`<button class="danger" data-wallpaper-delete="${r.id}">删除</button>`])));
    $('wallpaper-form').onsubmit=e=>{e.preventDefault();const form=e.currentTarget;run(async()=>{const file=form.elements.image.files[0];if(!file||file.size>5*1024*1024)throw Error('请选择不超过5MB的图片');const data=await new Promise((resolve,reject)=>{const reader=new FileReader();reader.onload=()=>resolve(reader.result.split(',')[1]);reader.onerror=reject;reader.readAsDataURL(file);});await api('wallpapers',{name:form.elements.name.value,data});await render();});};
    for(const button of $('content').querySelectorAll('[data-wallpaper-delete]'))button.onclick=()=>run(async()=>{if(!confirm('删除此背景图片？'))return;await api('delete-wallpaper',{id:button.dataset.wallpaperDelete});await render();});
  }else if(view==='data-cleanups'){
    const d=await api('data-cleanups');if(view!==current||version!==renderVersion)return;
    $('content').innerHTML='<p class="hint">孤立记录自动清理；可保留的历史记录仅解除失效的可选引用。数量包含客户端随上传报告的清理记录。</p>'+table(['账号','资料版本','删除孤立记录','解除失效引用','时间'],d.rows.map(r=>row([escape(r.real_name??r.user_id),r.revision,escape(JSON.stringify(r.report.removed??{})),escape(JSON.stringify(r.report.detached??{})),date(r.created)])));
  }else if(view==='audit'){
    const d=await api(`audit?page=${page}`);if(view!==current||version!==renderVersion)return;
    const labels={'login':'登录','login-failed':'登录失败','logout':'退出','delete-review-review':'删除评价','delete-review-staff':'删除人员及评价','delete-review-comment':'删除评论','approve-review':'通过评价审核','reject-review':'驳回评价审核','approve-review-staff':'通过人员审核','reject-review-staff':'驳回人员审核','reset-user-password':'重置会员密码','password-change':'修改密码','issue':'生成授权码','suspend':'停用会员','resume':'恢复会员','revoke-sessions':'撤销登录','revoke-code':'停用授权码','create-official-institution':'新增官方机构','update-official-institution':'修改官方机构','save-rule-draft':'保存规则包草稿','delete-rule-draft':'删除规则包草稿','publish-rule-package':'发布规则包','assign-rule-package':'分配必须更新','retire-rule-package':'下架规则包','resign-rule-package':'补签规则包','revoke-rule-signing-key':'作废签名密钥','take-down-rule-share':'下架规则包分享','review-rule-submission':'开始审核投稿','recheck-rule-submission':'重新检查投稿','prepare-rule-submission':'投稿生成官方草稿','accept-rule-submission':'采纳投稿','reject-rule-submission':'驳回投稿','set-compatibility-end':'设定兼容期结束日期','/admin/api/updates/policy':'修改更新策略'};
    $('content').innerHTML=table(['时间','管理员','操作','对象','备注'],d.rows.map(r=>row([date(r.created),escape(r.actor),escape(labels[r.action]??r.action),escape(r.target),`<span class="note">${escape(r.note)}</span>`])))+pager(d.total);
  }else $('content').innerHTML=`<form id="password-form" class="card settings"><h2>修改管理员密码</h2><label>当前密码<input name="current" type="password" autocomplete="current-password" maxlength="128" required></label><label>新密码<input name="password" type="password" autocomplete="new-password" minlength="12" maxlength="128" required></label><label>确认新密码<input name="confirm" type="password" autocomplete="new-password" minlength="12" maxlength="128" required></label><button>修改并退出所有会话</button></form>`;
}
const migrationResults={consistent:'一致（成功摘要）',different:'有差异',error:'转换或计算出错',switched:'已切换',rolled_back:'已回退',partial_rollback:'部分回退'};
async function renderMigrationReports(current,version){
  const filter=document.getElementById('migration-result')?.value??'';
  const [d,legacy]=await Promise.all([api(`migration-reports?page=${page}&result=${encodeURIComponent(filter)}`),api('legacy-accounts')]);
  if(view!==current||version!==renderVersion)return;
  const summaryText=s=>escape([s.lessonCount!=null?`课次 ${s.lessonCount} 节`:'',s.totalYuan!=null?`合计 ¥${s.totalYuan}`:'',s.counts?`应一致 ${s.counts.must??0} / 有意改变 ${s.counts.intended??0} / 旧代码缺陷 ${s.counts.defect??0}`:'',(s.institutions??[]).map(i=>`${i.institutionId}：${i.package?`${i.package.id}@${i.package.version}`:i.action}`).join('；')].filter(Boolean).join('；'));
  const states={not_migrated:'尚未迁移',in_progress:'迁移中',legacy_retained:'旧规则 · 待制作规则包',active:'已切换',rolled_back:'已回退到旧算法',partial_rollback:'部分回退'};
  const c=legacy.compatibility??{},suggested=legacy.launch?.suggestedCompatibilityEndsOn;
  const phase=!c.endsOn?'尚未设定结束日期，软件不提醒、不强制切换。':c.ended?`已于 ${c.endsOn} 结束：回退入口已关闭，仍用旧算法的机构须绑定规则包（从强制切换当月 1 日起，D24），没有可用规则包的只能查看。`:c.reminding?`提醒期：软件内正在提醒（${c.remindFrom} 起），${c.endsOn} 结束。`:`兼容期内，${c.remindFrom} 起软件内提醒。`;
  $('content').innerHTML=`<form id="compat-form" class="card"><h2>旧算法兼容期</h2><p class="hint">兼容期为框架上线后 3 个月（D19），结束日期由这里设定；软件在结束前 30 天提醒，结束日期当天仍可使用旧算法，次日起结束。留空表示尚未设定。</p><p>${escape(phase)}</p>${suggested?`<p class="hint">框架上线日 ${escape(legacy.launch.launchedOn)}（第一次确认切换），上线后 3 个月为 ${escape(suggested)}。</p>`:''}<label>结束日期<input name="compatibilityEndsOn" type="date" value="${escape(legacy.settings.compatibilityEndsOn??'')}"></label><button>保存结束日期</button>${suggested&&!legacy.settings.compatibilityEndsOn?' <button type="button" id="compat-suggested">按上线后 3 个月填入</button>':''}</form>`
    +`<div class="card"><h2>仍使用旧算法的账号（${legacy.rows.length}）</h2>${table(['账号','账号迁移状态','旧算法机构'],legacy.rows.map(r=>row([`${escape(r.realName??'未填写姓名')}<br><span class="muted">${escape(r.userId)}</span>`,escape(states[r.account]??r.account),escape(r.institutions.map(i=>`${i.name||i.id}（${i.id}）：${states[i.status]??i.status}`).join('；'))])))}</div>`
    +`<div class="toolbar"><select id="migration-result"><option value="">全部结果</option>${Object.entries(migrationResults).map(([k,v])=>`<option value="${k}">${v}</option>`).join('')}</select></div><p class="hint">报告只含内部编号与金额，不含学生姓名、手机号。成功摘要不含明细；有差异、出错或回退时上传完整报告。</p>`
    +table(['时间','账号','结果','软件 / 规则语言','摘要','操作'],d.rows.map(r=>row([date(r.created),`${escape(r.real_name??'已删除或未填写')}<br><span class="muted">${escape(r.user_id??'账号已删除')}</span>`,escape(migrationResults[r.result]??r.result),`${escape(r.app_version)} / ${escape(r.rule_language)}`,summaryText(r.summary),`<button data-migration-report="${escape(r.id)}">${r.has_details?'查看完整报告':'查看摘要'}</button>`])))+pager(d.total)+'<pre id="migration-detail" class="card" hidden></pre>';
  $('migration-result').value=filter;$('migration-result').onchange=()=>{page=1;run(render);};
  $('compat-form').onsubmit=e=>{e.preventDefault();run(async()=>{const value=e.currentTarget.elements.compatibilityEndsOn.value;await api('rule-framework-settings',{compatibilityEndsOn:value||null});await render();message('兼容期结束日期已保存');});};
  if($('compat-suggested'))$('compat-suggested').onclick=()=>{$('compat-form').elements.compatibilityEndsOn.value=suggested;};
}
function showGeneration(){if(!generation||!$('generated'))return;$('generated').hidden=false;$('generated').querySelector('textarea').value=generation.codes.map(c=>`${c.code}  ${c.days}天`).join('\n');}
let resetEmail='';
function clearPasswordReset(){resetEmail='';$('reset-error').textContent='';$('reset-password-form').reset();$('reset-password-form').elements.password.type='password';$('reset-password-form').elements.confirm.type='password';$('reset-password').close();}
function openPasswordReset(email,label=email){clearPasswordReset();resetEmail=email;$('reset-email').textContent=label;$('reset-password').showModal();}
$('cancel-reset-password').onclick=clearPasswordReset;
$('reset-password').addEventListener('cancel',e=>{e.preventDefault();clearPasswordReset();});
$('show-reset-password').onchange=e=>{for(const name of ['password','confirm'])$('reset-password-form').elements[name].type=e.target.checked?'text':'password';};
$('reset-password-form').addEventListener('submit',e=>{e.preventDefault();run(async()=>{
  const data=Object.fromEntries(new FormData(e.target));
  if(data.password!==data.confirm){$('reset-error').textContent='两次新密码不一致';return;}
  const button=e.target.querySelector('button');button.disabled=true;
  try{await api('reset-user-password',{email:resetEmail,password:data.password,note:data.note});clearPasswordReset();message('会员密码已重置，所有旧登录会话已撤销');}catch(e){$('reset-error').textContent=e.message;}finally{button.disabled=false;}
});});
async function run(task){try{await task();}catch(e){message(e.message,true);}}
$('login-form').addEventListener('submit',e=>{e.preventDefault();run(async()=>{const button=e.target.querySelector('button');button.disabled=true;try{showShell(await api('login',Object.fromEntries(new FormData(e.target))));e.target.reset();await render();}finally{button.disabled=false;}});});
document.querySelector('nav').addEventListener('click',e=>{if(e.target.dataset.view){view=e.target.dataset.view;page=1;run(render);}});
$('refresh').onclick=()=>run(render);
$('logout').onclick=()=>run(async()=>{await api('logout',{});showLogin();});
$('content').addEventListener('submit',e=>{e.preventDefault();run(async()=>{
  const data=Object.fromEntries(new FormData(e.target));
  if(e.target.id==='search-form'){search=data.q;status=data.status;usersSort=data.sort;page=1;await render();}
  if(e.target.id==='issue-form'){
    if(generation&&!confirm('上一批原码已下载保存？继续生成会替换页面中的上一批结果。'))return;
    const button=e.target.querySelector('button');button.disabled=true;
    try{generation=await api('issue',{days:Number(data.days),count:Number(data.count),note:data.note});showGeneration();await render();message('授权码已生成，请立即下载保存');}finally{if(button.isConnected)button.disabled=false;}
  }
  if(e.target.id==='password-form'){if(data.password!==data.confirm)throw Error('两次新密码不一致');await api('password',{current:data.current,password:data.password});showLogin();message('密码已修改，请重新登录');}
});});
$('content').addEventListener('click',e=>run(async()=>{
  const b=e.target.closest('button');if(!b)return;
  if(b.dataset.transfer){
    const approve=b.dataset.approve==='true';const note=prompt('填写审核说明');if(!note?.trim())return;
    const input={id:b.dataset.transfer,approve,note,revision:Number(b.dataset.revision)};
    if(approve&&b.dataset.kind==='import'){
      const picker=document.createElement('input');picker.type='file';picker.accept='.json';
      const file=await new Promise(resolve=>{picker.onchange=()=>resolve(picker.files[0]);picker.oncancel=()=>resolve(null);picker.click();});
      if(!file)return;if(file.size>19*1024*1024)throw Error('数据包过大');input.pack=JSON.parse(await file.text());
      if(!confirm('确认将所选数据包写入该账号并替换当前云端资料？'))return;
    }
    b.disabled=true;try{await api('data-requests',input);await render();message('审核完成');}finally{if(b.isConnected)b.disabled=false;}return;
  }
  if(b.dataset.delete){
    if(!confirm(b.dataset.delete==='staff'?'删除人员及其所有评价、图片、点赞、评论？':'确认永久删除此记录及关联数据？'))return;
    const note=prompt('请输入删除原因');if(note===null)return;if(!note.trim())throw Error('请填写原因');
    await api(`delete-${b.dataset.delete}`,{id:b.dataset.id,note});await render();message('已删除并记录日志');return;
  }
  if(b.dataset.review){
    const approve=b.dataset.approve==='true';
    const note=prompt(approve?'填写评价审核通过原因':'填写驳回原因（提交者可见）');if(note===null)return;if(!note.trim())throw Error('请填写审核原因');
    await api('reviews',{id:b.dataset.review,revision:Number(b.dataset.revision),approve,note});await render();message('评价审核完成');return;
  }
  if(b.dataset.staff){
    const approve=b.dataset.approve==='true';
    if(approve&&!confirm('已核实该人员真实存在且属于此机构？通过后评价将公开。'))return;
    const note=prompt(approve?'请输入核实依据（必填）':'请输入驳回原因（必填）');if(!note?.trim())return;
    await api('review-staff',{id:b.dataset.staff,approve,verified:approve,note});await render();message('审核已完成并记录');
  }
  if(b.dataset.page){page=Math.max(1,page+Number(b.dataset.page));await render();}
  if(b.dataset.migrationReport){const r=await api(`migration-report?id=${encodeURIComponent(b.dataset.migrationReport)}`);const pre=$('migration-detail');pre.textContent=JSON.stringify({id:r.id,operation:r.migration_operation_id,result:r.result,summary:r.summary,details:r.details},null,2);pre.hidden=false;pre.scrollIntoView();}
  if(b.dataset.deleteUser){
    const confirmation=prompt(`删除账号：${b.dataset.label}（${b.dataset.confirmation}）\n将删除云端资料、历史快照、会员和该账号的评价评论，撤销所有登录。其他用户对其评价的回复也会随评价删除。\n如需保留资料，请先取消并下载资料。此操作不可撤销；请输入完整手机号或登录邮箱确认：`);
    if(confirmation===null)return;
    if(confirmation!==b.dataset.confirmation)throw Error('输入不匹配，未删除账号');
    b.disabled=true;try{await api('delete-user',{id:b.dataset.deleteUser,confirmation});await render();message('账号已删除并记录审计');}finally{if(b.isConnected)b.disabled=false;}
  }
  if(b.dataset.reset){openPasswordReset(b.dataset.reset,b.dataset.label);}
  if(b.dataset.history){const d=await api(`history?id=${encodeURIComponent(b.dataset.history)}`);$('history-content').innerHTML=table(['时间','类型','原到期','新到期','备注'],d.rows.map(r=>row([date(r.created),escape(r.kind),date(r.old_expires),date(r.new_expires),escape(r.note)])))+'<p class="hint">显示最近50条会员记录</p>';$('history').showModal();}
  if(b.dataset.action){const note=prompt('请填写操作原因（必填，最多200字）：');if(!note?.trim())return;b.disabled=true;try{await api(b.dataset.action,{email:b.dataset.email,id:b.dataset.id,note});await render();message('操作已完成并记录');}finally{if(b.isConnected)b.disabled=false;}}
  if(b.id==='download'&&generation){const blob=new Blob([JSON.stringify(generation.codes,null,2)],{type:'application/json'});const url=URL.createObjectURL(blob);const a=document.createElement('a');a.href=url;a.download=`ttm-codes-${Date.now()}.json`;a.click();setTimeout(()=>URL.revokeObjectURL(url),1000);}
  if(b.id==='discard'&&confirm('确认已保存原码？清除后无法从服务器找回。')){generation=undefined;$('generated').hidden=true;}
}));
run(async()=>{try{showShell(await api('me'));await render();}catch(e){showLogin();if(!e.message.includes('请登录'))throw e;}});




