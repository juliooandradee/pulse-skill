import test from 'node:test';
import assert from 'node:assert/strict';
import {instagramShortcode,matchOfficialInsight,indexOfficialInsights,enrichPostsWithInsights,renderOfficialInsightsSection,renderOfficialPostMetrics} from './official-insights.mjs';

const insight={media_id:'18105253466536068',permalink:'https://www.instagram.com/p/DhAmM8-DjBW/',media_type:'carousel',reach:10,plays:null,likes:0,comments:2,shares:1,saves:3,collected_at:'2026-12-20T12:40:05.000Z'};

test('shortcode matches weekly dashboard URLs and official permalinks',()=>{
 assert.equal(instagramShortcode('https://www.instagram.com/julioandrade.ia/p/DhAmM8-DjBW/'),'DhAmM8-DjBW');
 assert.equal(instagramShortcode('https://www.instagram.com/reel/DgkiT9RA14l/'),'DgkiT9RA14l');
 assert.equal(instagramShortcode('DhAmM8-DjBW'),'DhAmM8-DjBW');
});
test('enrichment keeps weekly metrics and attaches official insights',()=>{
 const posts=[{content_id:'DhAmM8-DjBW',url:'https://www.instagram.com/julioandrade.ia/p/DhAmM8-DjBW/',likes:99,views:500}];
 const [row]=enrichPostsWithInsights(posts,[insight]);
 assert.equal(row.likes,99);assert.equal(row.views,500);assert.equal(row.official.reach,10);assert.equal(row.official.likes,0);
 assert.equal(matchOfficialInsight({media_id:'18105253466536068'},indexOfficialInsights([insight])).reach,10);
});
test('official section keeps missing values absent and uses Brazilian Portuguese copy',()=>{
 const html=renderOfficialInsightsSection({insights:[insight],posts:[{content_id:'DhAmM8-DjBW',title:'Post oficial',url:'https://www.instagram.com/p/DhAmM8-DjBW/'}],admin:true});
 assert.match(html,/Métricas oficiais da Meta \(diárias\)/);
 assert.match(html,/Dado ausente/);
 assert.doesNotMatch(html,/—|–/);
 assert.match(renderOfficialPostMetrics(insight),/não substituem a coleta semanal/);
 assert.equal(renderOfficialInsightsSection({insights:[],admin:false}),'');
});
