import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import vm from 'node:vm';
import {webcrypto} from 'node:crypto';
const script=await readFile(new URL('../assets/hosted_source.js',import.meta.url),'utf8');
function run({kind='superflix',host='superflixapi.boats',path='/serie/246992',principal='https://xn--80adalaab0boiodbce7addhh.delivery/video/'+'a'.repeat(32),media='https://media.example/own.m3u8',checkbox=false,byseGate=false,movie=false,title,readFetch,workerSupported=true,workerControlled=true,sourceStatus,retryAfter,setup}={}){
 const messages=[],opens=[],requests=[],clicks=[],handlers=new Map();let played=false, poll;
 const target={kind,movie,epoch:'own-test-epoch',root:movie?'https://superflixapi.boats/filme/246992':'https://superflixapi.boats/serie/246992',url:kind==='byse'?'https://bysebuho.com/e/pftg79z46k7x':kind==='c7'?'https://abyssplayer.com/iwBlab3Rj':movie?'https://superflixapi.boats/filme/246992':'https://superflixapi.boats/serie/246992/1/1',expectedTitle:'Sereias',season:1,episode:1};
 const document={title:title??(kind==='c7'?'Berlim T01_EP-01_Dublado_1080p.mp4':'Sereias'),querySelector(selector){if(byseGate&&selector==='.captcha-gate__intro')return{getClientRects:()=>[{}],click:()=>clicks.push(true)};if(selector==='.jwplayer[id]'&&!byseGate&&(kind==='c7'||host!=='superflixapi.boats'))return{id:'video'};if(checkbox&&selector.includes('checkbox'))return{getClientRects:()=>[{}],click:()=>clicks.push(true)};return null;},querySelectorAll:()=>[],addEventListener:()=>{}};
 const window={__bechiHostedTarget:target,webkit:{messageHandlers:{bechiHosted:{postMessage:m=>messages.push(m)}}},ALL_EPISODES:{1:[{ID:123,epi_num:1}]},fetchBootstrapOptions:(id,done)=>done([{ID:90,type:'1',is_fake:true},{ID:91,type:'2'},{ID:92,type:'1'}]),requirePageTokenClient:()=> 'normal-page-fixture',sfEdgeHeaders:()=>({'X-Own-Page':'fixture'}),API_URL_SOURCE:'/player/source',CSRF_TOKEN:'page-csrf-fixture',renderEpisodes:()=>{},closePlayer:()=>{},openIframe:(...args)=>opens.push(args),jwplayer:()=>({getConfig:()=>({title:'Sereias 1x1'}),getPlaylistItem:()=>({sources:[{file:media,label:'1080p',type:kind==='c7'?'mp4':'hls'}]}),pause:()=>{},setMute:()=>{}})};
 const playerFactory=window.jwplayer;
 window.jwplayer=()=>({...playerFactory(),play:()=>{played=true;}});
 window.addEventListener=(name,callback)=>handlers.set(name,callback);
 if(movie)window.CURRENT_EPISODE={ID:456};
 const navigator=workerSupported?{serviceWorker:{controller:workerControlled?{}:null}}:{};
 const context={window,document,navigator,location:{hostname:host,origin:'https://'+host,pathname:path},crypto:webcrypto,URL,URLSearchParams,AbortSignal,AbortController,Uint8Array,btoa,clearTimeout,setInterval:fn=>{poll=fn;return 1;},setTimeout:(fn,ms)=>ms===0?setTimeout(fn,0):setTimeout(fn,Math.min(ms,100)),fetch:async(url,options)=>{requests.push({url,options});if(readFetch&&url!=='/player/source')return readFetch(url,options,{played});if(url==='/player/source'&&sourceStatus)return new Response(null,{status:sourceStatus,headers:retryAfter?{'Retry-After':'90'}:{}});return Response.json({data:{video_url:principal,fireplayer_ad_control:{normal:true}}});}};
 setup?.(window, document);
 vm.runInNewContext(script,context);return{messages,opens,requests,clicks,window,navigator,poll:()=>poll(),message:value=>handlers.get('message')?.(value)};
}
test('SuperFlix selects principal with the real page APIs without opening a chooser',async()=>{
 const r=run();await new Promise(resolve=>setTimeout(resolve,20));
 assert.equal(r.requests.length,1);assert.equal(r.requests[0].url,'/player/source');assert.equal(r.requests[0].options.body.get('video_id'),'92');assert.equal(r.opens.length,1);assert(r.messages.some(m=>m.type==='validated'));assert.equal(r.window.open(),null);
});
test('SuperFlix movie uses its content identifier without a season or episode chooser',async()=>{
 const r=run({movie:true,path:'/filme/246992'});await new Promise(resolve=>setTimeout(resolve,20));assert.equal(r.requests.length,1);assert.equal(r.opens.length,1);assert(r.messages.some(v=>v.type==='validated'));
});
for(const [status,retryAfter,code] of [[500,false,'SOURCE_SERVER'],[503,true,'SOURCE_WAIT'],[429,false,'SOURCE_WAIT'],[403,false,'SOURCE_AUTHORIZATION']]){
 test('SuperFlix source response '+status+' reports '+code,async()=>{
  const r=run({sourceStatus:status,retryAfter});
  await new Promise(resolve=>setTimeout(resolve,20));
  assert.equal(r.requests.length,1);
  assert.equal(r.opens.length,0);
  assert.deepEqual(r.messages.filter(m=>m.type==='failure').map(m=>m.code),[code]);
  if(code==='SOURCE_WAIT'){
    const wait=r.messages.find(m=>m.type==='failure');
    assert.equal(wait.http_status,status);
    assert.equal(wait.retry_after,retryAfter?'90':'');
  }
 });
}
test('source rejection preserves failure instead of opening an unapproved player',async()=>{
 const r=run({principal:'https://foreign.example/player'});await new Promise(resolve=>setTimeout(resolve,20));assert.equal(r.opens.length,0);assert(r.messages.some(m=>m.type==='failure'));
});
test('C7 exports media metadata for native playback',async()=>{
 const r=run({kind:'c7',host:'abyssplayer.com',path:'/iwBlab3Rj'});await new Promise(resolve=>setTimeout(resolve,20));const ready=r.messages.find(m=>m.type==='ready');assert.equal(ready.format,'mp4');assert.equal(ready.variants[0].height,1080);
});

function videoJsFrame({file='https://media.example/active.mp4#360',type='video/mp4',menu=true,...options}={}) {
  let expanded=false, selected='360p';
  const changes=[];
  const levels=['360p','1080p','720p','1.5x'].map(textContent=>({
    textContent, classList:{contains:name=>name==='is-selected' && selected===textContent},
    click(){changes.push(textContent);selected=textContent;}
  }));
  const settings={getAttribute:()=>String(expanded),click(){expanded=!expanded;}};
  const root={
    id:'videojs',
    querySelector:selector=>menu&&selector==='button.vjs-settings-button'?settings:null,
    querySelectorAll:selector=>expanded&&selector.includes('button.vjs-settings-chip')?levels:[]
  };
  const source={src:file,type};
  const video={
    muted:false,paused:false,pause(){this.paused=true;},closest:()=>root,
    videoHeight:360,currentSrc:file
  };
  const r=run({kind:'c7',host:'abyssplayer.com',path:'/iwBlab3Rj',...options,setup(window,document){
    delete window.jwplayer;
    document.querySelector=s=>s==='.video-js[id] video.vjs-tech'?video:null;
    window.videojs={getPlayer:id=>id===root.id?{currentSource:()=>source}:null};
  }});
  return {...r,changes,source,video,ready:()=>r.messages.filter(m=>m.type==='ready')};
}

test('C7 Video.js waits for the active Full HD tech, keeping the original fragment in its own frame',async()=>{
  const r=videoJsFrame({workerControlled:false});
  assert.deepEqual(r.changes,[]);
  r.navigator.serviceWorker.controller={};
  r.poll();r.poll();
  assert.deepEqual(r.changes,['1080p']);
  assert.equal(r.ready().length,0);
  // The provider may change only the fragment. A selected option is not yet a loaded tech.
  r.source.src='https://media.example/active.mp4#1080';
  r.poll();assert.equal(r.ready().length,0);
  r.video.currentSrc=r.source.src;r.video.videoHeight=1080;
  r.poll();r.poll();
  assert.equal(r.ready().length,1);
  const [ready]=r.ready();
  assert.equal(ready.format,'mp4');assert.equal(ready.variants[0].height,1080);
  assert.equal(ready.url,'https://media.example/active.mp4');
  assert.equal(r.video.muted,true);assert.equal(r.video.paused,true);
  assert.equal(r.opens.length,0);assert.equal(r.requests.length,0);
  await r.window.__bechiReadHosted(ready.url,'bytes=0-4095',false,ready.variants[0].resource);
  assert.equal(r.requests[0].url,r.source.src);
  assert.equal(r.requests[0].options.headers.Range,'bytes=0-4095');
});

test('C7 Video.js uses actual resolution if the menu or quality change never becomes available',()=>{
  for(const menu of [false,true]){
    const r=videoJsFrame({menu});
    for(let i=0;i<15;i++)r.poll();
    assert.equal(r.ready().length,1);
    assert.equal(r.ready()[0].variants[0].height,360);
    assert.deepEqual(r.changes,menu?['1080p']:[]);
  }
});

test('C7 Video.js rejects a different episode frame, untrusted schemes and non-MP4 elements',()=>{
  for(const options of [{path:'/otherEpisode'},{host:'other.example'},{title:'Not found'},{file:'blob:https://media.example/own'},{file:'http://media.example/own.mp4'},{type:'text/html'},{workerSupported:false}]){
    const r=videoJsFrame(options);
    for(let i=0;i<15;i++)r.poll();
    assert.equal(r.ready().length,0);assert.deepEqual(r.changes,[]);
    assert.equal(r.requests.length,0);
  }
});

test('Byse exports the official player media only for the selected file, including its current embed domain',async()=>{
 for(const [host,path] of [['bxpway.org','/own/pftg79z46k7x'],['bysebuho.com','/e/pftg79z46k7x'],['n1mwq.org','/own/pftg79z46k7x'],['fpgvjbo5k8c8rd.org','/c93nx/pftg79z46k7x']]){
  const r=run({kind:'byse',host,path,title:'Beast Games S01E01 | Byse'});
  const ready=r.messages.find(m=>m.type==='ready');
  assert.equal(ready?.url,'https://media.example/own.m3u8');assert.equal(ready.format,'hls');
  assert(!r.messages.some(m=>m.type==='failure'));assert.equal(r.requests.length,0);
 }
 for(const [host,path] of [['bxpway.org','/own/anotherfile1'],['bxpway.org.bad.invalid','/own/pftg79z46k7x'],['bxpway.org','/bad/path/pftg79z46k7x'],['fpgvjbo5k8c8rd.org','/own/anotherfile1'],['foreign.example','/own/pftg79z46k7x'],['fpgvjbo5k8c8rd.org','/own/more/pftg79z46k7x']]){
  const r=run({kind:'byse',host,path});assert(!r.messages.some(m=>m.type==='ready'));
 }
});

test('Byse presents its actual verification gate without clicking it or sending HTML to the decoder',()=>{
 for(const host of ['fpgvjbo5k8c8rd.org','bxpway.org']){
  const r=run({kind:'byse',host,path:'/own/pftg79z46k7x',byseGate:true});
  assert.equal(r.messages.filter(m=>m.type==='human').length,1);
  r.poll();assert.equal(r.messages.filter(m=>m.type==='human').length,1);
  assert(!r.messages.some(m=>m.type==='ready'));assert.equal(r.requests.length,0);assert.equal(r.clicks.length,0);
 }
});
test('Abyss accepts catalog filenames and normalizes protocol-relative media in the actual provider document',async()=>{
 for(const title of ['Extreme.Cheapskates.S01E02.1080p.[EMBEDPLAY].mp4','103235.mp4']){
  const r=run({kind:'c7',host:'abyssplayer.com',path:'/iwBlab3Rj',title,media:'//media.example/own.mp4'});
  await new Promise(resolve=>setTimeout(resolve,20));const ready=r.messages.find(m=>m.type==='ready');
  assert.equal(ready?.url,'https://media.example/own.mp4');assert.equal(ready.format,'mp4');
 }
 const absent=run({kind:'c7',host:'abyssplayer.com',path:'/iwBlab3Rj',title:'Video not found'});
 await new Promise(resolve=>setTimeout(resolve,20));assert(!absent.messages.some(m=>m.type==='ready'));
});

test('provider fragment metadata stays in its origin and the native transport receives only the network URL',async()=>{
 const r=run({kind:'c7',host:'abyssplayer.com',path:'/iwBlab3Rj',media:'https://media.example/own.mp4#own-provider-metadata'});await new Promise(resolve=>setTimeout(resolve,20));const ready=r.messages.find(m=>m.type==='ready');assert.equal(ready.url,'https://media.example/own.mp4');assert.equal(ready.variants[0].url,ready.url);await r.window.__bechiReadHosted(ready.url,'bytes=0-9');assert.equal(r.requests.at(-1).url,'https://media.example/own.mp4#own-provider-metadata');
});

test('a provider resource keeps its original media metadata across URL normalization in the native bridge',async()=>{
 const original='https://media.example/own%2fvideo.mp4#original-provider-metadata';
 const r=run({kind:'c7',host:'abyssplayer.com',path:'/iwBlab3Rj',media:original});
 await new Promise(resolve=>setTimeout(resolve,20));const ready=r.messages.find(m=>m.type==='ready');
 assert.equal(ready.variants[0].resource,'media-0');
 await r.window.__bechiReadHosted(ready.url.replace('%2f','%2F'),'bytes=0-4095',false,ready.variants[0].resource);
 assert.equal(r.requests.at(-1).url,original);
 const count=r.requests.length;
 await assert.rejects(r.window.__bechiReadHosted(ready.url,'bytes=0-4095',false,'media-99'),/SOURCE_READ_CONTEXT/);
 assert.equal(r.requests.length,count);
});
test('Android native reads transfer binary buffers while retaining provider metadata in its document',async()=>{
 const r=run({kind:'c7',host:'abyssplayer.com',path:'/iwBlab3Rj',media:'https://media.example/own.mp4#own-provider-metadata'});
 await new Promise(resolve=>setTimeout(resolve,20));
 const ready=r.messages.find(m=>m.type==='ready');
 const sample=await r.window.__bechiReadHosted(ready.url,'bytes=0-9',true);
 assert(sample.data instanceof ArrayBuffer);assert(sample.data.byteLength>0);
 assert.equal(r.requests.at(-1).url,'https://media.example/own.mp4#own-provider-metadata');
});

test('range reads bypass the HTTP cache and keep the provider network failure distinct',async()=>{
 const r=run({kind:'c7',host:'abyssplayer.com',path:'/iwBlab3Rj',media:'https://media.example/own.mp4',readFetch:async()=>{throw new TypeError('Load failed');}});
 await new Promise(resolve=>setTimeout(resolve,20));const ready=r.messages.find(m=>m.type==='ready');
 await assert.rejects(r.window.__bechiReadHosted(ready.url,'bytes=0-4095'),/SOURCE_READ_NETWORK/);
 assert.equal(r.requests.at(-1).options.cache,'no-store');
 assert.equal(r.requests.at(-1).options.redirect,'error');
});

test('expired documents and HTTP denial remain distinct from temporary read failures',async()=>{
 const r=run({kind:'c7',host:'abyssplayer.com',path:'/iwBlab3Rj',media:'https://media.example/own.mp4',readFetch:async()=>new Response(null,{status:403})});
 await new Promise(resolve=>setTimeout(resolve,20));const ready=r.messages.find(m=>m.type==='ready');
 assert.equal((await r.window.__bechiReadHosted(ready.url,'bytes=0-4095')).status,403);
 r.window.__bechiConfigureHosted({...r.window.__bechiHostedTarget,kind:'superflix',epoch:'next'});
 await assert.rejects(r.window.__bechiReadHosted(ready.url,'bytes=0-4095'),/SOURCE_READ_CONTEXT/);
});

test('C7 waits for the official service worker before exposing a video to native reads',async()=>{
 const r=run({kind:'c7',host:'abyssplayer.com',path:'/iwBlab3Rj',workerControlled:false});
 await new Promise(resolve=>setTimeout(resolve,20));
 assert(!r.messages.some(m=>m.type==='ready'));assert.equal(r.requests.length,0);
 const loader=r.messages.find(m=>m.type==='loader');assert.equal(loader.supported,true);assert.equal(loader.controlled,false);
 r.navigator.serviceWorker.controller={};r.poll();
 await new Promise(resolve=>setTimeout(resolve,20));
 assert.equal(r.messages.filter(m=>m.type==='ready').length,1);assert.equal(r.clicks.length,0);
});

test('C7 reports a missing provider loader instead of attempting an invalid media read',async()=>{
 const r=run({kind:'c7',host:'abyssplayer.com',path:'/iwBlab3Rj',workerSupported:false});
 await new Promise(resolve=>setTimeout(resolve,20));
 assert(!r.messages.some(m=>m.type==='ready'));
 assert(r.messages.some(m=>m.type==='failure'&&m.code==='SOURCE_LOADER'));assert.equal(r.requests.length,0);
});

test('a synthetic human checkbox is observed and never clicked by the adapter',async()=>{
 const r=run({host:'challenges.cloudflare.com',path:'/own-fixture',checkbox:true});await new Promise(resolve=>setTimeout(resolve,20));assert(r.messages.some(m=>m.type==='human'));assert.equal(r.clicks.length,0);assert.equal(r.requests.length,0);
});
test('only a trusted widget request for interaction exposes human confirmation',()=>{
 const r=run(),data={source:'cloudflare-challenge',event:'interactiveBegin'},source={};
 r.message({origin:'https://foreign.example',source,data});assert(!r.messages.some(v=>v.type==='human'));
 r.message({origin:'https://challenges.cloudflare.com',source,data:{...data,event:'complete'}});assert(!r.messages.some(v=>v.type==='human'));
 r.message({origin:'https://challenges.cloudflare.com',source,data});assert.equal(r.messages.filter(v=>v.type==='human').length,1);assert.equal(r.clicks.length,0);
});
