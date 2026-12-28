/* M41: Ascension — autonomous, account-local CPU world. No fitness XP or online mutations. */
const M41World = (() => {
  const DAY=86400000, keys=['Strength','Speed','Endurance','Defence','Agility','Vitality','Focus','Aether'];
  const factions=['Golden Order','Phantom Syndicate','Iron Collective','Meadows Covenant','Forgotten'];
  const paths={
    Vanguard:[1.45,.85,1.10,1.35,.75,1.2,.7,.6],
    Phantom:[.8,1.45,1,.7,1.45,.75,1.15,.7],
    Mystic:[.7,.8,1,.85,.8,.8,1.3,1.75],
    Warden:[1.05,.7,1.3,1.6,.7,1.45,.65,.55],
    Berserker:[1.75,1,.9,.85,.9,1.2,.6,.8],
    Oracle:[.7,.95,.95,.85,1.1,.8,1.55,1.1]
  };
  const rows=[
    ['Flixton Phantom','Flixton',1,'Phantom','run',105,.79,.75,'Strikes fast, then disappears.'],
    ['Davyhulme Titan','Davyhulme',2,'Berserker','gym',115,.83,.90,'A direct fighter who never backs down.'],
    ['Meadows Wanderer','Urmston',3,'Warden','walk',95,.65,.32,'Patient and surprisingly resilient.'],
    ['Golden Hill Guardian','Urmston',0,'Vanguard','cycle',120,.74,.64,'Protects the old district.'],
    ['Lost Conductor','Urmston',4,'Mystic','swim',106,.86,.62,'Reads disturbances in the Aether.'],
    ['M41 Outcast','Flixton',4,'Oracle','golf',101,.91,.82,'A tactician with few allegiances.'],
    ['Rainmarket Sentinel','Urmston',0,'Warden','gym',91,.52,.28,'Holds ground against stronger foes.'],
    ['The Red Switch','Davyhulme',2,'Vanguard','cycle',103,.71,.76,'Thrives under pressure.'],
    ['Ashen Fox','Flixton',1,'Phantom','run',98,.80,.85,'Ambush specialist.'],
    ['Canal Watcher','Davyhulme',3,'Oracle','walk',88,.55,.34,'Studies the rhythm of battle.'],
    ['Violet Echo','Urmston',4,'Mystic','swim',111,.77,.59,'Wields unstable Aether.'],
    ['Irongate','Davyhulme',2,'Warden','gym',109,.66,.63,'Disciplined defensive fighter.'],
    ['Sable Runner','Flixton',1,'Phantom','run',92,.82,.58,'Competitive but elusive.'],
    ['Mosslight','Urmston',3,'Mystic','walk',85,.60,.22,'Draws strength from quiet places.'],
    ['Northline Knight','Urmston',0,'Vanguard','gym',100,.69,.56,'Fights for the district, not glory.'],
    ['The Circuit','Davyhulme',2,'Oracle','cycle',97,.88,.79,'Adapts rapidly to new opponents.'],
    ['Silver Thread','Flixton',1,'Oracle','golf',89,.73,.48,'Master of feints and timing.'],
    ['Hollow Lantern','Flixton',4,'Mystic','swim',116,.89,.86,'Searching for a forgotten relic.'],
    ['Greenbank Shield','Davyhulme',3,'Warden','walk',94,.59,.36,'A loyal defender.'],
    ['Amber Crown','Urmston',0,'Berserker','gym',113,.90,.71,'Ambitious challenger to the Order.']
  ];
  const roster=rows.map((r,i)=>({id:'cpu_'+String(i+1).padStart(2,'0'),name:r[0],district:r[1],faction:factions[r[2]],style:r[3],training:r[4],base:r[5],ambition:r[6],aggression:r[7],desc:r[8]}));
  const territoryDefs=[
    ['station','Station Gate','Urmston','cpu_05'],['market','Market Crossing','Urmston','cpu_07'],['hill','Golden Hill','Urmston','cpu_04'],
    ['meadows','Meadows Verge','Urmston','cpu_03'],['flixton','Flixton Watch','Flixton','cpu_01'],['lantern','Lantern Vault','Flixton','cpu_18'],
    ['iron','Iron Gate','Davyhulme','cpu_12'],['canal','Canal Bastion','Davyhulme','cpu_10'],['greenbank','Greenbank Ward','Davyhulme','cpu_19']
  ].map(([id,name,district,holder])=>({id,name,district,holder}));
  const byId=id=>roster.find(r=>r.id===id);
  const label=id=>id==='player'?'You':byId(id)?.name||'Unknown';
  const day=now=>Math.floor(now/DAY);
  const date=d=>new Date(d*DAY).toISOString().slice(0,10);
  const month=d=>date(d).slice(0,7);
  function hash(str){let h=2166136261;for(const c of String(str)){h^=c.charCodeAt(0);h=Math.imul(h,16777619)}return h>>>0}
  function random(seed){let a=seed>>>0;return ()=>{a=(a+0x6D2B79F5)>>>0;let t=Math.imul(a^a>>>15,a|1);t^=t+Math.imul(t^t>>>7,t|61);return ((t^t>>>14)>>>0)/4294967296}}
  function stats(r,power,balanced=false){const weights=paths[r.style],amount=balanced?80:Math.max(40,power-20),sum=weights.reduce((a,b)=>a+b,0);return Object.fromEntries(keys.map((k,i)=>[k,Math.round(amount*weights[i]/sum*100)/100]))}
  function event(w,d,type,text){w.events.unshift({day:d,type,text});w.events=w.events.slice(0,90)}
  function fresh(account,now=Date.now()){
    const start=day(now)-13,w={version:1,seed:hash(account),start,last:start,rivals:Object.fromEntries(roster.map(r=>[r.id,{power:r.base,wins:0,losses:0,trainingDays:0,lastActivity:'Rest',titles:0}])),territories:Object.fromEntries(territoryDefs.map(t=>[t.id,{holder:t.holder,since:start,contests:0}])),events:[],cups:[],rivalries:{},practice:{wins:0,losses:0,draws:0},claims:0,claimDay:null,scouts:[]};
    event(w,start,'world','The Aether District awakens. Twenty rivals enter the realm.');
    return advance(w,now)
  }
  const score=(w,id,rng,balanced=false)=>{const r=byId(id),p=w.rivals[id].power;return (balanced?100:p)*(0.78+rng()*.44)*(1+r.ambition*.035)};
  function match(w,a,b,rng,balanced=false){const winner=score(w,a,rng,balanced)>=score(w,b,rng,balanced)?a:b,loser=winner===a?b:a;w.rivals[winner].wins++;w.rivals[loser].losses++;const pair=[a,b].sort().join(':');w.rivalries[pair]=(w.rivalries[pair]||0)+1;return winner}
  function cup(w,d,rng){
    const field=roster.slice().sort((a,b)=>(w.rivals[b.id].wins-w.rivals[b.id].losses)-(w.rivals[a.id].wins-w.rivals[a.id].losses)||a.id.localeCompare(b.id)).slice(0,16).map(r=>r.id);
    let round=field.slice(0,8).flatMap((x,i)=>[x,field[15-i]]),matches=[],runner=null;
    while(round.length>1){const next=[];for(let i=0;i<round.length;i+=2){const a=round[i],b=round[i+1],winner=match(w,a,b,rng,true);matches.push({a,b,winner});next.push(winner);if(round.length===2)runner=winner===a?b:a}round=next}
    w.rivals[round[0]].titles++;w.cups.unshift({month:month(d-1),winner:round[0],runner,matches});w.cups=w.cups.slice(0,12);event(w,d,'cup',label(round[0])+' wins the '+month(d-1)+' District Cup.');
  }
  function advance(w,now=Date.now()){
    const end=Math.min(day(now),w.last+3660);if(end<=w.last)return w;
    for(let d=w.last+1;d<=end;d++){
      const rng=random(hash(w.seed+':'+d));
      for(const r of roster){
        const a=w.rivals[r.id];
        if(rng()<.44+r.ambition*.30){
          const gain=(.12+rng()*.36)*(1+r.ambition*.65)/(1+Math.max(0,a.power-160)/300);
          a.power=Math.round((a.power+gain)*100)/100;a.trainingDays++;a.lastActivity=r.training;
        }else a.lastActivity='Rest';
      }
      // Matchmaking is driven by ambition and rivalries. No player attendance required.
      if(d%2===0){const a=roster[Math.floor(rng()*roster.length)],choices=roster.filter(r=>r.id!==a.id&&r.faction!==a.faction);const b=choices[Math.floor(rng()*choices.length)],winner=match(w,a.id,b.id,rng);event(w,d,'duel',label(winner)+' defeated '+label(winner===a.id?b.id:a.id)+' in a rival duel.')}
      if(d%7===0){
        const t=territoryDefs[Math.floor(rng()*territoryDefs.length)],hold=w.territories[t.id],pool=roster.filter(r=>r.district===t.district&&r.id!==hold.holder),challenger=pool[Math.floor(rng()*pool.length)];
        // Player-held territory lasts at least a week. NPCs may reclaim it after that; no real-world travel.
        if(hold.holder!=='player'||d-hold.since>=7){
          const win=hold.holder==='player'?rng()<.52:score(w,challenger.id,rng)>score(w,hold.holder,rng)*1.08;
          hold.contests++;
          if(win){const previous=hold.holder;hold.holder=challenger.id;hold.since=d;event(w,d,'territory',challenger.name+' seized '+t.name+' from '+label(previous)+'.')}
          else event(w,d,'territory',label(hold.holder)+' retained '+t.name+'.')
        }
      }
      if(month(d)!==month(d-1))cup(w,d,rng);
      w.last=d;
    }
    w.scouts=w.scouts.filter(x=>x.day>=w.last-30).slice(-90);return w;
  }
  function restore(raw,account,now=Date.now()){
    const valid=raw&&raw.version===1&&raw.seed===hash(account)&&Number.isInteger(raw.start)&&Number.isInteger(raw.last)&&raw.last>=raw.start&&raw.last-raw.start<=40000&&raw.rivals&&raw.territories&&roster.every(r=>{const a=raw.rivals[r.id];return a&&Number.isFinite(a.power)&&a.power>=60&&a.power<=100000&&['wins','losses','trainingDays','titles'].every(k=>Number.isSafeInteger(a[k])&&a[k]>=0)})&&territoryDefs.every(t=>{const a=raw.territories[t.id];return a&&(a.holder==='player'||byId(a.holder))&&Number.isInteger(a.since)&&Number.isSafeInteger(a.contests)})&&Array.isArray(raw.events)&&Array.isArray(raw.cups)&&Array.isArray(raw.scouts)&&raw.practice&&['wins','losses','draws'].every(k=>Number.isSafeInteger(raw.practice[k]))&&raw.rivalries&&Number.isSafeInteger(raw.claims);
    return valid?advance(raw,now):fresh(account,now);
  }
  function scout(w,id){if(!byId(id))return {error:'Unknown rival.'};if(w.scouts.some(r=>r.id===id&&r.day===w.last))return {error:'Report already current.'};if(w.scouts.filter(r=>r.day===w.last).length>=3)return {error:'Daily scouting limit reached.'};const p=w.rivals[id].power,report={id,day:w.last,low:Math.floor(p*.9/5)*5,high:Math.ceil(p*1.1/5)*5};w.scouts.push(report);return {report}}
  function record(w,id,result,territory){
    if(!byId(id)||!['wins','losses','draws'].includes(result))return '';
    w.practice[result]++;
    if(result!=='wins'||!territory)return '';
    const t=territoryDefs.find(x=>x.id===territory),hold=w.territories[territory];
    if(!t||!hold||hold.holder!==id||w.claimDay===w.last)return 'Territory claim unavailable; the duel result was recorded.';
    hold.holder='player';hold.since=w.last;hold.contests++;w.claimDay=w.last;w.claims++;event(w,w.last,'territory','You claimed '+t.name+' from '+label(id)+'.');return 'Territory claimed: '+t.name+'!';
  }
  function standings(w){return roster.map(r=>({...r,...w.rivals[r.id],points:3*w.rivals[r.id].wins,net:w.rivals[r.id].wins-w.rivals[r.id].losses})).sort((a,b)=>b.points-a.points||b.net-a.net||a.id.localeCompare(b.id))}
  // A separate local player-entry bracket; CPU monthly results remain independent.
  function exhibition(w){
    const m=month(w.last);
    if(w.exhibition?.month===m)return w.exhibition;
    const seeded=standings(w).slice(0,7).map(r=>r.id);
    const field=['player',seeded[6],seeded[2],seeded[3],seeded[0],seeded[5],seeded[1],seeded[4]];
    w.exhibition={month:m,round:0,field,results:[],status:'active'};
    return w.exhibition;
  }
  function exhibitionOpponent(w){const x=w.exhibition;if(!x||x.month!==month(w.last)||x.status!=='active')return null;const i=x.field.indexOf('player');return i<0?null:x.field[i^1]}
  function exhibitionResult(w,id,won){
    const x=w.exhibition;if(exhibitionOpponent(w)!==id)return '';
    if(!won){x.status='eliminated';x.results.push({round:x.round,a:'player',b:id,winner:id});return 'Knockout ended. Next entry opens next month.'}
    const rng=random(hash(w.seed+':exhibition:'+x.month+':'+x.round)),next=[];
    for(let i=0;i<x.field.length;i+=2){const a=x.field[i],b=x.field[i+1],winner=a==='player'||b==='player'?'player':score(w,a,rng,true)>=score(w,b,rng,true)?a:b;x.results.push({round:x.round,a,b,winner});next.push(winner)}
    x.field=next;x.round++;
    if(next.length===1){x.status='champion';event(w,w.last,'cup','You won the monthly practice knockout.');return 'Practice champion! Your title is recorded locally.'}
    return 'Round won. Next opponent: '+label(exhibitionOpponent(w))+'.'
  }
  return {roster,territoryDefs,factions,keys,byId,label,day,date,month,stats,fresh,advance,restore,scout,record,standings,exhibition,exhibitionOpponent,exhibitionResult};
})();
