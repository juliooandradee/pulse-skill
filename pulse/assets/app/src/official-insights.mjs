const missing='Dado ausente';
const n=x=>x===null||x===undefined?missing:new Intl.NumberFormat('pt-BR').format(x);
const esc=s=>String(s??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));

export function instagramShortcode(value){
 const text=String(value||'').trim();
 const fromUrl=text.match(/instagram\.com\/(?:[^/?#]+\/)?(?:p|reel|tv)\/([A-Za-z0-9_-]+)/i);
 if(fromUrl)return fromUrl[1];
 return /^[A-Za-z0-9_-]{5,40}$/.test(text)?text:null;
}

export function indexOfficialInsights(rows=[]){
 const byShortcode=new Map(),byMedia=new Map();
 for(const row of rows){
  if(row?.media_id)byMedia.set(String(row.media_id),row);
  const code=instagramShortcode(row?.permalink)||instagramShortcode(row?.media_id);
  if(code)byShortcode.set(code,row);
 }
 return {byShortcode,byMedia,rows:[...rows]};
}

export function matchOfficialInsight(post,index){
 if(!post||!index)return null;
 if(post.media_id&&index.byMedia.has(String(post.media_id)))return index.byMedia.get(String(post.media_id));
 const code=instagramShortcode(post.url)||instagramShortcode(post.content_id)||instagramShortcode(post.permalink);
 return code?index.byShortcode.get(code)||null:null;
}

export function enrichPostsWithInsights(posts,rows){
 const index=indexOfficialInsights(rows);
 return posts.map(post=>{
  const insight=matchOfficialInsight(post,index);
  return insight?{...post,official:insight}:post;
 });
}

export function officialMetric(value){return n(value);}

export function collectedLabel(value){
 if(!value)return 'Coleta ainda não registrada';
 const date=new Date(value);
 return Number.isNaN(date.getTime())?'Coleta ainda não registrada':'Coletado em '+date.toLocaleString('pt-BR',{timeZone:'America/Sao_Paulo'});
}

export function renderOfficialInsightsSection({insights=[],posts=[],admin=false}={}){
 if(!admin&&!insights.length)return '';
 const latest=insights.map(row=>row.collected_at).filter(Boolean).sort().at(-1);
 const cards=[
  ['Alcance',sum(insights,'reach'),'reach'],
  ['Reproduções',sum(insights,'plays'),'plays'],
  ['Curtidas',sum(insights,'likes'),'likes'],
  ['Comentários',sum(insights,'comments'),'comments'],
  ['Compartilhamentos',sum(insights,'shares'),'shares'],
  ['Salvamentos',sum(insights,'saves'),'saves']
 ].map(([label,value,key])=>{const measured=insights.filter(row=>Number.isFinite(row[key])).length;return `<article class="metric-tile"><span>${esc(label)}</span><strong>${esc(n(value))}</strong><small>${measured} ${measured===1?'publicação':'publicações'} com este dado</small></article>`;}).join('');
 const rows=insights.map(row=>{
  const post=posts.find(p=>matchOfficialInsight(p,{byShortcode:indexOfficialInsights([row]).byShortcode,byMedia:indexOfficialInsights([row]).byMedia}));
  const title=post?.title||row.permalink||row.media_id;
  return `<tr><td class="post-title">${post?.url||row.permalink?`<a href="${esc(safeHttps(post?.url||row.permalink))}" target="_blank" rel="noopener noreferrer">${esc(title)}</a>`:esc(title)}<span class="meta">${esc(row.media_type==='reel'?'Reel':row.media_type==='carousel'?'Carrossel':'Imagem')}</span></td><td>${esc(n(row.reach))}</td><td>${esc(n(row.plays))}</td><td>${esc(n(row.likes))}</td><td>${esc(n(row.comments))}</td><td>${esc(n(row.shares))}</td><td>${esc(n(row.saves))}</td><td>${esc(collectedLabel(row.collected_at))}</td></tr>`;
 }).join('');
 return `<div class="section-heading section-space"><div><h2>Métricas oficiais da Meta (diárias)</h2><p>Alcance, reproduções e interações lidos na API oficial. O inventário semanal continua abaixo, sem ser substituído.</p></div></div>${insights.length?`<div class="metric-grid official-insights-grid">${cards}</div><p class="fineprint">${esc(collectedLabel(latest))}. Totais somam só as publicações já coletadas. Dado ausente permanece ausente e não vira zero.</p><div class="table-wrap panel official-insights-table"><table><thead><tr><th>Publicação</th><th>Alcance</th><th>Reproduções</th><th>Curtidas</th><th>Comentários</th><th>Compart.</th><th>Salvamentos</th><th>Coleta</th></tr></thead><tbody>${rows}</tbody></table></div>`:`<article class="panel"><p>Ainda não há métricas oficiais da Meta nesta conta. A coleta diária entra aqui quando a API devolver os números.</p></article>`}`;
}

export function renderOfficialPostMetrics(insight){
 if(!insight)return '';
 return `<div class="official-post-metrics"><span>Métricas oficiais da Meta</span><div class="detail-metrics"><div><span>Alcance</span><b>${esc(n(insight.reach))}</b></div><div><span>Reproduções</span><b>${esc(n(insight.plays))}</b></div><div><span>Curtidas</span><b>${esc(n(insight.likes))}</b></div><div><span>Comentários</span><b>${esc(n(insight.comments))}</b></div><div><span>Compartilhamentos</span><b>${esc(n(insight.shares))}</b></div><div><span>Salvamentos</span><b>${esc(n(insight.saves))}</b></div></div><p class="fineprint">${esc(collectedLabel(insight.collected_at))}. Estes números vêm da API oficial e não substituem a coleta semanal.</p></div>`;
}

function sum(rows,key){
 const measured=rows.filter(row=>Number.isFinite(row[key]));
 return measured.length?measured.reduce((total,row)=>total+row[key],0):null;
}
function safeHttps(url){try{const parsed=new URL(url);return parsed.protocol==='https:'?parsed.href:'#';}catch{return '#';}}
