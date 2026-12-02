/* VALOWISH Store Decision Engine.
   Pure functions only: no DOM, no storage. app.js builds a context from your data and renders the result,
   so the rules can be reasoned about (and tested) on their own. Every verdict carries the reasons behind it. */
(function(root){'use strict';

const VERDICTS={
  buy:{label:'BUY NOW',color:'#3fa34d',level:0},
  high:{label:'HIGH PRIORITY',color:'#7ec84a',level:1},
  consider:{label:'CONSIDER',color:'#7ec8e3',level:2},
  save:{label:'SAVE VP',color:'#e6a817',level:3},
  skip:{label:'SKIP',color:'#8899a6',level:4},
  owned:{label:'ALREADY OWNED',color:'#508a87',level:5},
  notwish:{label:'NOT ON WISHLIST',color:'#5d6873',level:6}
};
const POSITIVE=new Set(['buy','high','consider']);
const STEP=['buy','high','consider'];

const FIELDS={
  rank:{label:'Wishlist rank (overall)',type:'num'},
  weaponRank:{label:'Rank within its weapon',type:'num'},
  weapon:{label:'Weapon',type:'text'},
  weaponType:{label:'Weapon category',type:'text'},
  weaponPriority:{label:'Weapon priority level (1 = top group)',type:'num'},
  price:{label:'Skin price (VP)',type:'num'},
  vp:{label:'Current VP',type:'num'},
  owned:{label:'Owned',type:'bool'},
  wishlisted:{label:'On wishlist / priority',type:'bool'},
  phase:{label:'Active phase name',type:'text'},
  inPhase:{label:'Part of active phase',type:'bool'},
  skinPriority:{label:'Skin priority level (must/high/medium/low)',type:'text'},
  edition:{label:'Edition',type:'text'}
};
const OPS={
  num:[['lt','<'],['lte','≤'],['eq','='],['neq','≠'],['gte','≥'],['gt','>']],
  text:[['is','is'],['isnot','is not'],['in','is one of (comma list)'],['contains','contains']],
  bool:[['true','is yes'],['false','is no']]
};
const ACTIONS=[['buy','Recommend BUY NOW'],['high','Recommend HIGH PRIORITY'],['consider','Recommend CONSIDER'],['save','Recommend SAVE VP'],['skip','Recommend SKIP'],['exclude','Exclude from recommendations'],['boost','Raise priority by N ranks'],['lower','Lower priority by N ranks']];

const fmt=v=>Number(v).toLocaleString('en-US');
const uid=()=>Math.random().toString(36).slice(2,10)+Date.now().toString(36).slice(-4);

function wishlistFirst(){return{
  id:uid(),name:'Wishlist First',template:'wishlist-first',
  wishlistOnly:true,skipOwned:true,useTierLevels:true,
  weapons:{enabled:true,mode:'relative',step:3,groups:[{id:uid(),name:'Core',weapons:['Vandal','Sheriff']}]},
  thresholds:{scope:'weapon',buy:3,high:6,consider:0},
  budget:{reserve:0,maxPerPurchase:0,maxPerPeriod:0,periodDays:30,saveForHigher:true,allowLowerPriority:true,allowDelay:false},
  phases:{enabled:true,autoAdvance:true,activeId:'',list:[
    {id:uid(),name:'Phase 1 · Vandal & Sheriff',enabled:true,weapons:['Vandal','Sheriff'],skins:[],condition:'all',count:1,outside:'skip'},
    {id:uid(),name:'Phase 2 · Every weapon',enabled:true,weapons:[],skins:[],condition:'manual',count:1,outside:'allow'}]},
  rules:[],conflict:'first'
}}
function blankPreset(name){const p=wishlistFirst();return{...p,id:uid(),name:name||'Custom Strategy',template:'blank',weapons:{enabled:false,mode:'relative',step:3,groups:[]},phases:{enabled:false,autoAdvance:true,activeId:'',list:[]},rules:[]}}

const num=(v,d=0)=>{const n=Number(v);return Number.isFinite(n)?n:d};
const bool=v=>v===true||v==='true';
const str=(v,d='')=>typeof v==='string'?v:d;
const list=v=>Array.isArray(v)?v.filter(x=>typeof x==='string'):[];

// Repair anything malformed so a bad import can never break the engine.
function cleanPreset(p){const d=wishlistFirst();p=p&&typeof p==='object'?p:{};
  const w=p.weapons||{},t=p.thresholds||{},b=p.budget||{},ph=p.phases||{};
  const out={id:str(p.id)||uid(),name:str(p.name,'Strategy').slice(0,60)||'Strategy',template:str(p.template,'blank'),
    wishlistOnly:p.wishlistOnly!==undefined?bool(p.wishlistOnly):true,skipOwned:p.skipOwned!==undefined?bool(p.skipOwned):true,useTierLevels:p.useTierLevels!==undefined?bool(p.useTierLevels):true,
    weapons:{enabled:bool(w.enabled),mode:w.mode==='absolute'?'absolute':'relative',step:Math.max(0,Math.min(50,num(w.step,3))),groups:(Array.isArray(w.groups)?w.groups:[]).filter(g=>g&&typeof g==='object').map(g=>({id:str(g.id)||uid(),name:str(g.name,'Group').slice(0,40),weapons:list(g.weapons)}))},
    thresholds:{scope:t.scope==='overall'?'overall':'weapon',buy:Math.max(0,Math.round(num(t.buy,d.thresholds.buy))),high:Math.max(0,Math.round(num(t.high,d.thresholds.high))),consider:Math.max(0,Math.round(num(t.consider,0)))},
    budget:{reserve:Math.max(0,num(b.reserve)),maxPerPurchase:Math.max(0,num(b.maxPerPurchase)),maxPerPeriod:Math.max(0,num(b.maxPerPeriod)),periodDays:Math.max(1,Math.min(365,Math.round(num(b.periodDays,30)))),
      saveForHigher:b.saveForHigher!==undefined?bool(b.saveForHigher):true,allowLowerPriority:b.allowLowerPriority!==undefined?bool(b.allowLowerPriority):true,allowDelay:bool(b.allowDelay)},
    phases:{enabled:bool(ph.enabled),autoAdvance:ph.autoAdvance!==undefined?bool(ph.autoAdvance):true,activeId:str(ph.activeId),list:(Array.isArray(ph.list)?ph.list:[]).filter(x=>x&&typeof x==='object').map(x=>({id:str(x.id)||uid(),name:str(x.name,'Phase').slice(0,60),enabled:x.enabled!==undefined?bool(x.enabled):true,weapons:list(x.weapons),skins:list(x.skins),condition:['all','count','manual'].includes(x.condition)?x.condition:'all',count:Math.max(1,Math.round(num(x.count,1))),outside:['skip','consider','allow'].includes(x.outside)?x.outside:'skip'}))},
    rules:(Array.isArray(p.rules)?p.rules:[]).filter(r=>r&&typeof r==='object').map(r=>({id:str(r.id)||uid(),name:str(r.name,'Rule').slice(0,60),enabled:r.enabled!==undefined?bool(r.enabled):true,match:r.match==='any'?'any':'all',
      conditions:(Array.isArray(r.conditions)?r.conditions:[]).filter(c=>c&&typeof c==='object').map(c=>({field:FIELDS[c.field]?c.field:'rank',op:str(c.op,'lte'),value:c.value===undefined||c.value===null?'':String(c.value).slice(0,120)})),
      action:{type:ACTIONS.some(a=>a[0]===r.action?.type)?r.action.type:'consider',amount:Math.max(0,Math.min(500,Math.round(num(r.action?.amount,1))))}})),
    conflict:p.conflict==='strictest'?'strictest':'first'};
  return out}

// Problems the user should see; the engine already ignores or corrects them.
function validate(p,vp){const out=[],t=p.thresholds;
  if(t.buy&&t.high&&t.high<t.buy)out.push('HIGH PRIORITY rank limit is lower than BUY NOW, so nothing can be HIGH PRIORITY.');
  if(t.consider&&t.high&&t.consider<t.high)out.push('CONSIDER rank limit is lower than HIGH PRIORITY, so CONSIDER is never used.');
  if(!t.buy&&!t.high&&!t.consider)out.push('All rank limits are 0 (no limit): every wanted skin qualifies as BUY NOW.');
  if(vp>0&&p.budget.reserve>=vp)out.push(`Your VP reserve (${fmt(p.budget.reserve)} VP) is at or above your balance (${fmt(vp)} VP), so nothing is affordable.`);
  if(p.budget.maxPerPeriod&&p.budget.maxPerPurchase&&p.budget.maxPerPurchase>p.budget.maxPerPeriod)out.push('Per-purchase limit is higher than the period limit.');
  const seen={};for(const g of p.weapons.groups)for(const w of g.weapons){if(seen[w])out.push(`${w} is in two weapon groups (“${seen[w]}” and “${g.name}”); the first one counts.`);else seen[w]=g.name}
  if(p.phases.enabled&&!p.phases.list.some(x=>x.enabled))out.push('Phases are on but no phase is enabled.');
  p.rules.forEach((r,i)=>{const e=ruleProblem(r);if(e)out.push(`Rule ${i+1} “${r.name}”: ${e} It is ignored.`)});
  return out}
function ruleProblem(r){if(!r.enabled)return '';if(!r.conditions.length)return 'it has no conditions.';
  for(const c of r.conditions){const f=FIELDS[c.field];if(!f)return 'unknown field.';if(!OPS[f.type].some(o=>o[0]===c.op))return `“${c.op}” doesn't apply to ${f.label}.`;
    if(f.type==='num'&&(c.value===''||!Number.isFinite(Number(c.value))))return `${f.label} needs a number.`;if(f.type==='text'&&!String(c.value).trim())return `${f.label} needs a value.`}
  if((r.action.type==='boost'||r.action.type==='lower')&&!r.action.amount)return 'it moves rank by 0.';return ''}

function testCond(c,facts){const f=FIELDS[c.field],v=facts[c.field];
  if(f.type==='bool')return c.op==='true'?!!v:!v;
  if(f.type==='num'){const a=Number(v),b=Number(c.value);if(!Number.isFinite(a))return c.op==='neq'||(c.op==='gt'||c.op==='gte')&&a===Infinity;
    return {lt:a<b,lte:a<=b,eq:a===b,neq:a!==b,gte:a>=b,gt:a>b}[c.op]??false}
  const a=String(v??'').toLowerCase(),b=String(c.value).toLowerCase().trim();
  return {is:a===b,isnot:a!==b,contains:!!b&&a.includes(b),in:b.split(',').map(s=>s.trim()).filter(Boolean).includes(a)}[c.op]??false}
function ruleMatches(r,facts){const res=r.conditions.map(c=>testCond(c,facts));return r.match==='any'?res.some(Boolean):res.every(Boolean)}

function groupLevel(p,weapon){if(!p.weapons.enabled)return 99;const i=p.weapons.groups.findIndex(g=>g.weapons.some(w=>w.toLowerCase()===String(weapon||'').toLowerCase()));return i<0?99:i+1}

function phaseInfo(p,ctx){const ph=p.phases;if(!ph.enabled)return{active:null,list:[]};
  const info=ph.list.map(x=>{const scoped=x.weapons.length||x.skins.length,inScope=id=>{const it=ctx.item(id);return !scoped||x.skins.includes(id)||x.weapons.some(w=>w.toLowerCase()===String(it.weapon||'').toLowerCase())};
    const remaining=ctx.wanted.filter(id=>!ctx.owned.has(id)&&inScope(id));for(const s of x.skins)if(!ctx.owned.has(s)&&!remaining.includes(s))remaining.push(s);
    const ownedIn=ctx.ownedSkins.filter(inScope).length;
    const complete=x.condition==='manual'?false:x.condition==='count'?ownedIn>=x.count:remaining.length===0;
    return{...x,remaining,ownedIn,complete,inScope,scoped}});
  let active=null;const enabled=info.filter(x=>x.enabled);
  if(ph.autoAdvance)active=enabled.find(x=>!x.complete)||null;else active=enabled.find(x=>x.id===ph.activeId)||enabled[0]||null;
  return{active,list:info}}

// Rank every wanted, unowned skin. Lower key = more important.
function rankAll(p,ctx,boosts){const pool=ctx.wanted.filter(id=>!ctx.owned.has(id)),G=p.weapons.groups.length;
  const rows=pool.map((id,i)=>{const it=ctx.item(id),gl=groupLevel(p,it.weapon);let key=i+1-(boosts[id]||0);
    if(p.weapons.enabled&&gl!==99){if(p.weapons.mode==='absolute')key+=(gl-1)*1e6;else key-=(G-gl+1)*p.weapons.step}else if(p.weapons.enabled&&p.weapons.mode==='absolute')key+=G*1e6;
    return{id,base:i+1,key,weapon:it.weapon||'',gl}});
  rows.sort((a,b)=>a.key-b.key||a.base-b.base);
  const rank={},wrank={},per={};rows.forEach((r,i)=>{rank[r.id]=i+1});
  for(const r of rows){const w=r.weapon.toLowerCase();per[w]=per[w]||[];per[w].push(r)}
  for(const [w,arr] of Object.entries(per)){const order=ctx.weaponOrder(arr[0].weapon).filter(id=>!ctx.owned.has(id));arr.sort((a,b)=>{const ia=order.indexOf(a.id),ib=order.indexOf(b.id);return (ia<0?1e9:ia)-(boosts[a.id]||0)-((ib<0?1e9:ib)-(boosts[b.id]||0))||a.key-b.key});arr.forEach((r,i)=>{wrank[r.id]=i+1})}
  return{rows,rank,wrank}}

function levelFor(p,r){const t=p.thresholds;if(!Number.isFinite(r))return 'skip';if(!t.buy||r<=t.buy)return 'buy';if(!t.high||r<=t.high)return 'high';if(!t.consider||r<=t.consider)return 'consider';return 'skip'}
const stepUp=v=>STEP[Math.max(0,STEP.indexOf(v)-1)]||v,stepDown=v=>v==='consider'?'consider':STEP[STEP.indexOf(v)+1]||v;

function spentInPeriod(p,ctx){const since=ctx.now-p.budget.periodDays*864e5;return ctx.purchases.filter(x=>Date.parse(x.date)>=since).reduce((s,x)=>s+num(x.price),0)}

function evaluate(preset,ctx){const p=cleanPreset(preset),phase=phaseInfo(p,ctx),act=phase.active;
  const rules=p.rules.filter(r=>r.enabled&&!ruleProblem(r));
  const factsFor=(id,rk)=>{const it=ctx.item(id);return{rank:rk.rank[id]??Infinity,weaponRank:rk.wrank[id]??Infinity,weapon:it.weapon||'',weaponType:ctx.weaponType(it.weapon)||'',weaponPriority:groupLevel(p,it.weapon),price:it.price.known?it.price.value:NaN,vp:ctx.vp,owned:ctx.owned.has(id),wishlisted:ctx.wantedSet.has(id),phase:act?.name||'',inPhase:!act||!act.scoped||act.inScope(id),skinPriority:ctx.tiers[id]||'none',edition:it.edition||''}};
  // Rank adjustments come first: they decide the ranks every other rule and threshold sees.
  const plain=rankAll(p,ctx,{}),boosts={},boostBy={};
  for(const id of ctx.wanted){const f=factsFor(id,plain);for(const r of rules)if((r.action.type==='boost'||r.action.type==='lower')&&ruleMatches(r,f)){boosts[id]=(boosts[id]||0)+(r.action.type==='boost'?1:-1)*r.action.amount;(boostBy[id]=boostBy[id]||[]).push(r)}}
  for(const id of ctx.store)if(!ctx.wanted.includes(id)){const f=factsFor(id,plain);for(const r of rules)if((r.action.type==='boost'||r.action.type==='lower')&&ruleMatches(r,f))(boostBy[id]=boostBy[id]||[]).push(r)}
  const rk=Object.keys(boosts).length?rankAll(p,ctx,boosts):plain;
  const scopeRank=id=>p.thresholds.scope==='weapon'?rk.wrank[id]:rk.rank[id];
  const avail=ctx.vp-p.budget.reserve,vpKnown=ctx.vp>0,spent=spentInPeriod(p,ctx),storeSet=new Set(ctx.store);
  const results=ctx.store.filter(Boolean).map(id=>{const it=ctx.item(id),reasons=[],f=factsFor(id,rk),price=it.price.known?it.price.value:null;let v,locked=false;
    if(!it.known)reasons.push('Catalog details for this skin are not loaded, so weapon and price may be missing.');
    if(ctx.owned.has(id)&&p.skipOwned)return done('owned',['You already own this skin.'],true);
    const wanted=ctx.wantedSet.has(id);
    if(!wanted){const sib=ctx.wanted.filter(w=>!ctx.owned.has(w)&&ctx.item(w).collection&&ctx.item(w).collection===it.collection&&w!==id).map(w=>ctx.item(w).name);
      if(p.wishlistOnly){const r=['Not on your wishlist or priority list.'];if(sib.length)r.push(`Only ${sib.slice(0,3).join(', ')} from this collection ${sib.length===1?'is':'are'} on your lists — a different weapon.`);
        const forced=applyRules('verdict');if(forced&&forced.r.action.type!=='exclude'&&!['skip','save'].includes(forced.r.action.type))r.push(`Rule “${forced.r.name}” matched, but your strategy only recommends wishlisted skins.`);return done('notwish',r,true)}
      reasons.push('Not on your lists — only your custom rules can recommend it.');if(sib.length)reasons.push(`Your lists have ${sib.slice(0,3).join(', ')} from this collection, not this weapon.`);v='skip'}
    else{const sr=scopeRank(id);v=levelFor(p,sr);
      const scopeTxt=p.thresholds.scope==='weapon'?`#${sr} for ${it.weapon||'its weapon'}`:`#${sr} overall`;
      reasons.push(`Ranked ${scopeTxt} among skins you still want${p.thresholds.scope==='weapon'?` (#${rk.rank[id]} overall)`:''}.`);
      if(v==='skip')reasons.push(`Below your CONSIDER limit (top ${p.thresholds.consider}).`);
      else reasons.push(v==='buy'?`Inside your BUY NOW limit (top ${p.thresholds.buy||'any'}).`:v==='high'?`Inside your HIGH PRIORITY limit (top ${p.thresholds.high}), outside BUY NOW (top ${p.thresholds.buy}).`:`Inside your CONSIDER range, outside HIGH PRIORITY (top ${p.thresholds.high}).`);
      if(p.weapons.enabled&&f.weaponPriority!==99){const g=p.weapons.groups[f.weaponPriority-1];reasons.push(`${it.weapon} is in your weapon group “${g.name}” (level ${f.weaponPriority}, ${p.weapons.mode}).`)}
      if(boosts[id])reasons.push(`Moved ${boosts[id]>0?'up':'down'} ${Math.abs(boosts[id])} rank${Math.abs(boosts[id])===1?'':'s'} by ${boostBy[id].map(r=>`“${r.name}”`).join(', ')}.`);
      if(p.useTierLevels&&v!=='skip'){const t=ctx.tiers[id];if(t==='must'&&v!=='buy'){v=stepUp(v);reasons.push('Raised one level: you marked it MUST in Priority.')}else if(t==='low'&&v!=='consider'){v=stepDown(v);reasons.push('Lowered one level: you marked it LOW in Priority.')}}
      if(act&&act.scoped){if(act.inScope(id))reasons.push(`Part of your active phase “${act.name}”.`);
        else if(act.outside==='skip'){v='skip';reasons.push(`Outside your active phase “${act.name}” (${act.remaining.length} target${act.remaining.length===1?'':'s'} left there).`)}
        else if(act.outside==='consider'&&POSITIVE.has(v)&&v!=='consider'){v='consider';reasons.push(`Capped at CONSIDER: outside your active phase “${act.name}”.`)}}}
    const forced=applyRules('verdict');
    if(forced){if(forced.r.action.type==='exclude')return done('skip',[...reasons,`Excluded by rule “${forced.r.name}”.`],true,forced.all);
      v=forced.r.action.type;reasons.push(`Rule “${forced.r.name}” sets ${VERDICTS[v].label}.${forced.all.length>1?` (${forced.all.length} rules matched; ${p.conflict==='first'?'the highest rule in your list wins':'the strictest result wins'}.)`:''}`)}
    if(POSITIVE.has(v)){
      if(price===null)reasons.push('Price unknown — set it on the skin to include budget checks.');
      else{
        if(p.budget.maxPerPurchase&&price>p.budget.maxPerPurchase){v='skip';reasons.push(`${fmt(price)} VP is over your per-purchase limit of ${fmt(p.budget.maxPerPurchase)} VP.`)}
        else if(p.budget.maxPerPeriod&&spent+price>p.budget.maxPerPeriod){v='save';reasons.push(`You've spent ${fmt(spent)} VP in the last ${p.budget.periodDays} days; this would pass your ${fmt(p.budget.maxPerPeriod)} VP limit.`)}
        else if(vpKnown&&price>avail){v='save';reasons.push(`You need ${fmt(price-Math.max(0,avail))} more VP${p.budget.reserve?` (keeping your ${fmt(p.budget.reserve)} VP reserve)`:''}.`)}
        else{
          const myLevel=wanted?levelFor(p,scopeRank(id)):'skip',better=rk.rows.filter(r=>r.id!==id&&!storeSet.has(r.id)&&STEP.indexOf(levelFor(p,scopeRank(r.id)))>-1&&STEP.indexOf(levelFor(p,scopeRank(r.id)))<Math.max(0,STEP.indexOf(myLevel)===-1?3:STEP.indexOf(myLevel))&&(!act||!act.scoped||act.inScope(r.id)||act.outside==='allow'));
          if(!p.budget.allowLowerPriority&&v!=='buy'&&better.length){v='save';reasons.push(`Lower-priority purchases are off and ${ctx.item(better[0].id).name} ranks higher.`)}
          else if(vpKnown&&better.length){const h=better.find(r=>{const pr=ctx.item(r.id).price;return pr.known&&avail>=pr.value});
            if(h){const hp=ctx.item(h.id).price.value,hn=ctx.item(h.id).name;if(avail-price<hp){if(!p.budget.allowDelay&&p.budget.saveForHigher){v='save';reasons.push(`Buying this leaves ${fmt(avail-price)} VP; you couldn't afford ${hn} (${fmt(hp)} VP), which ranks higher.`)}else reasons.push(`Heads-up: this delays ${hn} (${fmt(hp)} VP), which ranks higher.`)}}
            else if(p.budget.saveForHigher&&better[0]){const b=better[0],pr=ctx.item(b.id).price;if(pr.known)reasons.push(`Also pushes ${ctx.item(b.id).name} (${fmt(pr.value)} VP, ranks higher) ${fmt(price)} VP further away.`)}}
          if(!vpKnown)reasons.push('Your VP balance is 0 / not set, so affordability isn\'t checked.');
          else if(POSITIVE.has(v))reasons.push(`Affordable: ${fmt(ctx.vp)} VP → ${fmt(ctx.vp-price)} VP after buying.`)}}}
    return done(v,reasons,false,forced?.all);
    function applyRules(kind){const hits=rules.filter(r=>!['boost','lower'].includes(r.action.type)&&ruleMatches(r,f));if(!hits.length)return null;
      if(p.conflict==='first')return{r:hits[0],all:hits};const sev=r=>r.action.type==='exclude'?99:VERDICTS[r.action.type].level;return{r:[...hits].sort((a,b)=>sev(b)-sev(a))[0],all:hits}}
    function done(verdict,rs,lock,ruleHits){return{id,verdict,label:VERDICTS[verdict].label,color:VERDICTS[verdict].color,reasons:rs,rank:rk.rank[id]??null,weaponRank:rk.wrank[id]??null,price,locked:lock,rules:(ruleHits||[]).map(r=>r.name)}}
  });
  // Several good offers can each be affordable but not together: keep the best ones and say what's left.
  if(vpKnown){let left=avail;const order=results.filter(r=>r.verdict==='buy'||r.verdict==='high').sort((a,b)=>VERDICTS[a.verdict].level-VERDICTS[b.verdict].level||(a.rank??1e9)-(b.rank??1e9));
    for(const r of order){if(r.price===null)continue;if(r.price<=left)left-=r.price;else{const first=order.filter(x=>x!==r&&x.verdict!=='consider'&&x.price!==null&&order.indexOf(x)<order.indexOf(r)).map(x=>results.find(y=>y.id===x.id));r.verdict='consider';r.label=VERDICTS.consider.label;r.color=VERDICTS.consider.color;r.reasons.push(`Not enough VP for this and ${first.map(x=>ctx.item(x.id).name).join(' + ')} together — those rank higher, so this drops to CONSIDER.`)}}}
  const buys=results.filter(r=>r.verdict==='buy'||r.verdict==='high'),total=buys.reduce((s,r)=>s+(r.price||0),0);
  const day=buys.length?{key:'buy',label:'BUY DAY',color:VERDICTS.buy.color}:results.some(r=>r.verdict==='consider')?{key:'consider',label:'YOUR CALL',color:VERDICTS.consider.color}:results.some(r=>r.verdict==='save')?{key:'save',label:'SAVE VP',color:VERDICTS.save.color}:{key:'skip',label:'SKIP DAY',color:VERDICTS.skip.color};
  return{results,day,buys,total,phase,preset:p,ranks:rk,warnings:validate(p,ctx.vp),spent}}

// What changes if you buy one offer, compared with skipping it.
function simulate(preset,ctx,id){const before=evaluate(preset,ctx),it=ctx.item(id),price=it.price.known?it.price.value:0;
  const owned=new Set(ctx.owned);owned.add(id);
  const after={...ctx,vp:Math.max(0,ctx.vp-price),owned,ownedSkins:[...ctx.ownedSkins,id],wanted:ctx.wanted.filter(x=>x!==id),purchases:[...ctx.purchases,{price,date:new Date(ctx.now).toISOString()}]};after.wantedSet=new Set(after.wanted);
  const res=evaluate(preset,after),p=res.preset,avail0=ctx.vp-p.budget.reserve,avail1=after.vp-p.budget.reserve;
  const targets=before.ranks.rows.filter(r=>r.id!==id).slice(0,8).map(r=>{const t=ctx.item(r.id),pr=t.price;return{id:r.id,name:t.name,rank:before.ranks.rank[r.id],price:pr.known?pr.value:null,now:pr.known?avail0>=pr.value:null,after:pr.known?avail1>=pr.value:null}});
  const lost=targets.filter(t=>t.now&&!t.after),higherLost=lost.filter(t=>t.rank<(before.ranks.rank[id]??Infinity));
  const wantedLeft0=ctx.wanted.filter(x=>!ctx.owned.has(x)).length,wantedLeft1=after.wanted.filter(x=>!owned.has(x)).length;
  const others=res.results.filter(r=>r.id!==id).map(r=>{const b=before.results.find(x=>x.id===r.id);return{id:r.id,name:ctx.item(r.id).name,before:b?.label,after:r.label,changed:b?.verdict!==r.verdict}});
  return{item:it,price,vpBefore:ctx.vp,vpAfter:after.vp,wantedLeft0,wantedLeft1,phaseBefore:before.phase.active,phaseAfter:res.phase.active,phaseList0:before.phase.list,phaseList1:res.phase.list,targets,lost,higherLost,others,verdict:before.results.find(r=>r.id===id)}}

const api={VERDICTS,FIELDS,OPS,ACTIONS,wishlistFirst,blankPreset,cleanPreset,validate,ruleProblem,evaluate,simulate,phaseInfo,uid};
if(typeof module!=='undefined'&&module.exports)module.exports=api;else root.ValowishEngine=api;
})(typeof window!=='undefined'?window:globalThis);
