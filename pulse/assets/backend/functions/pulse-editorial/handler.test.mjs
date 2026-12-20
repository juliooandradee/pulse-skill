import test from 'node:test';import assert from 'node:assert/strict';
import {makeEditorialHandler,metricValues,editorialPostId} from './handler.mjs';

const post='98aab703-237d-42b0-85b0-21b30f39c63f',account='c23da91e-8033-4384-a00b-0269fe811630',owner='11111111-1111-4111-8111-111111111111';
const handler=makeEditorialHandler({url:'https://test.supabase.co',key:'test-secret',version:'v26.0',fetcher:async()=>new Response('{}',{status:401})});

function json(data,status=200){return new Response(JSON.stringify(data),{status,headers:{'Content-Type':'application/json'}});}

function editorialRig({jobs=[]}={}){
 const calls=[];
 const fetcher=async(input,options={})=>{
  const url=new URL(String(input));calls.push({url:url.href,method:options.method||'GET',body:options.body?JSON.parse(options.body):null});
  if(url.pathname==='/rest/v1/rpc/pulse_publisher_cron_ok')return json(true);
  if(url.pathname==='/rest/v1/rpc/pulse_editorial_account_context')return json({id:account,owner_id:owner,username:'perfil.exemplo'});
  if(url.pathname==='/rest/v1/rpc/pulse_publisher_test_context')return json({token:'ig-token'});
  if(url.pathname.startsWith('/rest/v1/pulse_publication_jobs'))return json(jobs);
  if(url.pathname.startsWith('/rest/v1/pulse_post_outcomes')&&(options.method||'GET')==='GET')return json([]);
  if(url.pathname.startsWith('/rest/v1/pulse_editorial_posts'))return json([{id:post,content:{title:'Post editorial'},origin:{}}]);
  if(url.pathname.startsWith('/rest/v1/pulse_post_outcomes'))return json([{post_id:post}]);
  if(url.hostname==='graph.facebook.com')return json({data:[{name:url.searchParams.get('metric'),values:[{value:4}]}]});
  return json({},404);
 };
 const handle=makeEditorialHandler({url:'https://test.supabase.co',key:'test-secret',version:'v26.0',fetcher});
 const tick=()=>handle(new Request('https://test',{method:'POST',headers:{'x-pulse-cron':'c'.repeat(64)},body:JSON.stringify({action:'tick'})}));
 return {calls,tick};
}

test('metrics preserve missing values and genuine zero',()=>{assert.deepEqual(metricValues({data:[{name:'reach',values:[{value:0}]},{name:'saved',values:[]},{name:'shares',total_value:{value:3}}]}),{reach:0,shares:3});});
test('editorialPostId accepts only UUID drafts',()=>{
 assert.equal(editorialPostId({post_id:post}),post);
 assert.equal(editorialPostId({post_id:null}),null);
 assert.equal(editorialPostId({post_id:'null'}),null);
 assert.equal(editorialPostId({}),null);
});
test('anonymous callers cannot list templates or fetch results',async()=>{const r=await handler(new Request('https://test',{method:'POST',body:JSON.stringify({action:'results',account_id:'44444444-4444-4444-8444-444444444444'})}));assert.equal(r.status,401);});
test('rejects cross-origin request before authenticating',async()=>{const r=await handler(new Request('https://test',{method:'POST',headers:{origin:'https://evil.test'},body:'{}'}));assert.equal(r.status,403);});
test('service caller must identify owner for account actions',async()=>{const r=await handler(new Request('https://test',{method:'POST',headers:{authorization:'Bearer test-secret'},body:JSON.stringify({action:'templates',account_id:'44444444-4444-4444-8444-444444444444'})}));assert.equal(r.status,401);});
test('tick ignora publicação sem rascunho editorial e não consulta UUID nulo',async()=>{
 const r=editorialRig({jobs:[
  {id:'d46a80a3-d7a6-4509-a7ab-d0ae25558c03',post_id:null,account_id:account,media_id:'18131832821310264',permalink:'https://www.instagram.com/p/Dg8akG4CbDX/'},
  {id:'3ce6ac00-90bb-46a7-aa1a-8185c1b7e39b',post_id:post,account_id:account,media_id:'18105253466536068',permalink:'https://www.instagram.com/p/DhAmM8-DjBW/'}
 ]});
 const res=await r.tick(),out=await res.json();
 assert.equal(res.status,200);assert.equal(out.ok,true);assert.equal(out.processed.length,1);assert.equal(out.processed[0].post_id,post);
 assert.ok(r.calls.some(c=>c.url.includes('post_id=not.is.null')));
 assert.ok(!r.calls.some(c=>c.url.includes('eq.null')));
});
test('tick só com jobs sem post_id devolve sucesso sem processar',async()=>{
 const r=editorialRig({jobs:[{id:'d46a80a3-d7a6-4509-a7ab-d0ae25558c03',post_id:null,account_id:account,media_id:'18131832821310264',permalink:'https://www.instagram.com/p/x/'}]});
 const res=await r.tick(),out=await res.json();
 assert.equal(res.status,200);assert.deepEqual(out.processed,[]);
 assert.ok(!r.calls.some(c=>c.url.includes('pulse_post_outcomes')));
});
