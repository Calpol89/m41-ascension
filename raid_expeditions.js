/* M41: Ascension — original party raid encounters, account-local preview.
 * All rewards here are narrative records; never write fitness XP, inventory or currency. */
const M41Raids=(()=>{
 const base=[
  ['gatekeeper','The Gatekeeper','Station Rift','I','A shattered sentinel guarding the first breach.',265,15,['mark','sweep','charge','ward'],'Fractured Gate Sigil',null,0],
  ['ironheart','Ironheart Colossus','Iron Vault','II','A living fortress forged from stolen district Aether.',340,17,['ward','sweep','mark','charge'],'Ironheart Core','gatekeeper',1],
  ['lantern','Lantern Wraith','Lantern Depths','III','A relic that feeds on the party’s Aether.',400,19,['drain','charge','ward','sweep'],'Hollow Flame','ironheart',2],
  ['meadow','The Briar Sovereign','Meadows Hollow','IV','A forgotten guardian whose thorns bind the realm.',460,21,['sweep','mark','charge','drain'],'Briar Crown Record','lantern',3],
  ['convergence','The Severed Regent','Convergence Chamber','V','The first arc’s fractured sovereign returns in its true form.',525,23,['charge','ward','drain','sweep','mark'],'Regent’s Seal','meadow',4],
 ];
 const bosses=base.map(([id,name,location,tier,desc,hp,attack,rotation,reward,requires,chapters])=>({id,name,location,tier,desc,hp,attack,rotation,reward,requires,chapters}));
 const ultimate=[
  {id:'void',name:'The Sovereign Below',location:'The Sunless Dominion',desc:'An ancient presence beneath the entire Aether District.',reward:'Sovereign aura · legendary appearance',days:1095},
  {id:'crown',name:'The Last Crown',location:'Beyond the Fracture',desc:'An adversary beyond the known ranks of Ascension.',reward:'Crown of the Fracture · unique combat form',days:1095}
 ];
 const actions={
  strike:{label:'Strike',cost:5,mana:0,desc:'Reliable single-target damage.'},
  heavy:{label:'Heavy strike',cost:12,mana:0,desc:'More damage at a higher stamina cost.'},
  bolt:{label:'Aether burst',cost:0,mana:12,desc:'Aether damage; ignores part of a ward.'},
  guard:{label:'Guard party',cost:4,mana:0,desc:'Reduce incoming damage across the party.'},
  disrupt:{label:'Disrupt',cost:10,mana:0,desc:'Interrupt a charging boss.'},
  heal:{label:'Rally',cost:0,mana:10,desc:'Restore health to the weakest surviving ally.'},
  recover:{label:'Recover',cost:0,mana:0,desc:'Restore stamina and Aether.'}
 };
 const byId=id=>bosses.find(b=>b.id===id);
 const roles={Vanguard:'Striker',Phantom:'Striker',Mystic:'Caster',Warden:'Guardian',Berserker:'Striker',Oracle:'Support'};
 const role=r=>roles[r?.style]||'Striker';
 const fresh=()=>({version:1,records:{},active:null,attempts:0});
 const unlocked=(state,b,chapters)=>chapters>=b.chapters&&(!b.requires||state.records[b.requires]?.clears>0);
 function gate(state,b,chapters){if(state.records[b.id]?.clears)return 'Cleared';if(chapters<b.chapters)return 'Complete '+b.chapters+' campaign chapter'+(b.chapters===1?'':'s');if(b.requires&&!state.records[b.requires]?.clears)return 'Defeat '+byId(b.requires).name;return 'Available'}
 const clamp=(n,a,b)=>Math.max(a,Math.min(b,n));
 function normalize(stats){const keys=['Strength','Speed','Endurance','Defence','Agility','Vitality','Focus','Aether'];const vals=keys.map(k=>Math.max(1,Number(stats?.[k])||1));const sum=vals.reduce((a,b)=>a+b,0);return Object.fromEntries(keys.map((k,i)=>[k,80*vals[i]/sum]))}
 function member(id,name,role,attrs){const a=normalize(attrs),max=Math.round(102+a.Vitality*2.2);return {id,name,role,attrs:a,max,hp:max,st:45,ae:30,guard:false}}
 function intent(run){const b=byId(run.bossId);const ability=b.rotation[(run.turn+run.phase-1)%b.rotation.length];return ability}
 function describe(run){const ability=intent(run),names={mark:'Marked strike',sweep:'Room-wide sweep',charge:'Cataclysm charge',ward:'Aether ward',drain:'Aether siphon'},tips={mark:'The boss targets '+(run.party.find(p=>p.id===target(run)?.id)?.name||'an ally')+'. Guard to mitigate.',sweep:'The whole party is targeted. Guard the party.',charge:'Use Disrupt to interrupt the charge this turn.',ward:'The boss will raise a protective ward. Aether burst pierces it.',drain:'The boss siphons party Aether. Plan energy carefully.'};return {ability,name:names[ability],tip:tips[ability]}}
 function target(run){const alive=run.party.filter(p=>p.hp>0);return alive.find(p=>p.role==='Guardian')||alive.slice().sort((a,b)=>a.hp/a.max-b.hp/b.max)[0]}
 function start(state,bossId,chapters,player,allies){
  const b=byId(bossId);if(!b||!unlocked(state,b,chapters)||state.active?.status==='active'||allies.length!==3||new Set(allies.map(a=>a.id)).size!==3)return false;
  state.attempts++;
  state.active={bossId:b.id,attempt:state.attempts,turn:0,phase:1,hp:b.hp,max:b.hp,ward:0,status:'active',party:[member('player',player.name,'Leader',player.attrs),...allies.map(a=>member(a.id,a.name,a.role,a.attrs))],logs:['The party enters '+b.location+'.'],interrupts:0,guardTurns:0,damage:0};
  return true;
 }
 const alive=run=>run.party.filter(p=>p.hp>0);
 const log=(run,t)=>{run.logs.push(t);run.logs=run.logs.slice(-40)};
 function damage(run,n,pierce=false){const d=Math.max(1,Math.round(n*(run.ward&&!pierce?.55:1)));run.hp=Math.max(0,run.hp-d);run.damage+=d;return d}
 function hit(p,n,partyGuard){const d=Math.max(1,Math.round(n*(partyGuard?.58:p.guard?.48:1)/(1+p.attrs.Defence*.02)));p.hp=Math.max(0,p.hp-d);return d}
 function weakest(run){return alive(run).slice().sort((a,b)=>a.hp/a.max-b.hp/b.max)[0]}
 function heal(p,amount){const n=Math.min(p.max-p.hp,Math.round(amount));p.hp+=n;return n}
 function finish(state,outcome){
  const run=state.active,b=byId(run.bossId);if(run.status!=='active')return;
  run.status=outcome;let record=state.records[b.id]||{clears:0,attempts:0,bestTurns:null,reward:null};record.attempts++;
  if(outcome==='victory'){record.clears++;record.bestTurns=record.bestTurns===null?run.turn:Math.min(record.bestTurns,run.turn);record.reward=b.reward;log(run,'Victory! Codex record recovered: '+b.reward+'.')}
  else log(run,outcome==='abandoned'?'The party withdrew.':'The expedition ended. No progress or resources lost.');
  state.records[b.id]=record;
 }
 function can(run,move){const p=run?.party?.[0],a=actions[move];return run?.status==='active'&&p.hp>0&&a&&p.st>=a.cost&&p.ae>=a.mana}
 function turn(state,move){
  const run=state.active;if(!can(run,move))return false;const b=byId(run.bossId),p=run.party[0],ability=intent(run),a=actions[move];let guard=false,interrupted=false;
  run.turn++;p.st-=a.cost;p.ae-=a.mana;run.party.forEach(m=>m.guard=false);log(run,'Round '+run.turn);
  if(move==='strike'||move==='heavy'||move==='bolt'){const n=move==='strike'?11+p.attrs.Strength*.85:move==='heavy'?17+p.attrs.Strength*1.15:15+p.attrs.Aether*1.1;log(run,'You deal '+damage(run,n,move==='bolt')+' damage.')}
  if(move==='guard'){guard=true;run.guardTurns++;log(run,'You shield the party.')}
  if(move==='disrupt'){interrupted=ability==='charge';let n=damage(run,8+p.attrs.Focus*.45);if(interrupted){run.interrupts++;log(run,'Charge interrupted · '+n+' damage.')}else log(run,'Disrupt deals '+n+' damage.')}
  if(move==='heal'){let t=weakest(run);log(run,'Rally restores '+heal(t,17+p.attrs.Focus*.75)+' health to '+t.name+'.')}
  if(move==='recover'){p.st=clamp(p.st+17,0,45);p.ae=clamp(p.ae+9,0,30);log(run,'You recover stamina and Aether.')}
  // Companions use distinct roles, predictable priorities and their own energy pools.
  for(const m of run.party.slice(1)){
   if(m.hp<=0||run.hp<=0)continue;
   const t=weakest(run),low=t.hp/t.max<.65;
   if(m.role==='Support'&&low&&m.ae>=8){m.ae-=8;log(run,m.name+' restores '+heal(t,14+m.attrs.Focus*.6)+' HP to '+t.name+'.')}
   else if(m.role==='Guardian'&&(ability==='mark'||ability==='sweep')&&m.st>=4){m.st-=4;m.guard=true;log(run,m.name+' braces for impact.');damage(run,5+m.attrs.Defence*.45)}
   else if(m.role==='Caster'&&m.ae>=9){m.ae-=9;log(run,m.name+' casts for '+damage(run,11+m.attrs.Aether*.72,true)+'.')}
   else if(m.st>=5){m.st-=5;log(run,m.name+' strikes for '+damage(run,8+m.attrs.Strength*.66)+'.')}
   else{m.st=clamp(m.st+13,0,45);m.ae=clamp(m.ae+7,0,30);log(run,m.name+' recovers.')}
  }
  if(run.hp<=0){finish(state,'victory');return true}
  const atk=b.attack*(1+(run.phase-1)*.18);
  if(ability==='charge'){if(!interrupted){for(const m of alive(run))hit(m,atk*1.6,guard);log(run,'Cataclysm hits the party.')}else log(run,'The interrupted boss loses its attack.')}
  if(ability==='sweep'){for(const m of alive(run))hit(m,atk*.95,guard);log(run,'Sweep hits all surviving fighters.')}
  if(ability==='mark'){const t=target(run);if(t)log(run,b.name+' deals '+hit(t,atk*1.8,guard)+' damage to '+t.name+'.')}
  if(ability==='ward'){run.ward=2;log(run,'The boss raises an Aether ward.')}
  if(ability==='drain'){for(const m of alive(run)){m.ae=clamp(m.ae-6,0,30);hit(m,atk*.55,guard)}log(run,'The boss siphons Aether from the party.')}
  if(ability!=='ward'&&run.ward>0)run.ward--;
  for(const m of alive(run)){m.st=clamp(m.st+3,0,45);m.ae=clamp(m.ae+2,0,30)}
  const phase=run.hp<=run.max*.32?3:run.hp<=run.max*.65?2:1;if(phase>run.phase){run.phase=phase;log(run,'Phase '+phase+' — the boss grows more dangerous.')}
  if(p.hp<=0||run.turn>=40){finish(state,'defeat');return true}
  return true;
 }
 function restore(raw){
  if(!raw||raw.version!==1||!Number.isSafeInteger(raw.attempts)||raw.attempts<0||!raw.records||typeof raw.records!=='object')return fresh();
  const r=raw.active;if(r&&(!byId(r.bossId)||!['active','victory','defeat','abandoned'].includes(r.status)||!Number.isFinite(r.hp)||!Number.isInteger(r.turn)||r.turn<0||r.turn>40||!Array.isArray(r.party)||r.party.length!==4||r.party[0]?.id!=='player'||!r.party.every(p=>p&&Number.isFinite(p.hp)&&Number.isFinite(p.max)&&Number.isFinite(p.st)&&Number.isFinite(p.ae)&&p.attrs&&typeof p.name==='string')||!Array.isArray(r.logs)))raw.active=null;
  return raw;
 }
 return {bosses,ultimate,actions,byId,role,fresh,restore,unlocked,gate,start,can,turn,describe,finish};
})();
