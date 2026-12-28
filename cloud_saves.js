/* M41 personal cloud saves. Client-controlled preview data, NOT a competitive reward authority. */
const M41CloudSave=(()=>{
 const slots=['campaign','world','raids'], prefixes={campaign:'m41-campaign-v1:',world:'m41-living-v1:',raids:'m41-raids-v1:'};
 let db=null,account='',states={},notify=()=>{},session=0;
 const copy=x=>x==null?null:JSON.parse(JSON.stringify(x));
 const canonical=x=>x===null?'null':Array.isArray(x)?'['+x.map(canonical).join(',')+']':typeof x==='object'?'{'+Object.keys(x).sort().map(k=>JSON.stringify(k)+':'+canonical(x[k])).join(',')+'}':JSON.stringify(x);
 const valid=x=>x&&typeof x==='object'&&!Array.isArray(x)&&x.version===1;
 function readStored(key){try{return JSON.parse(localStorage.getItem(key)||'null')}catch(e){return null}}
 function writeStored(key,value){try{localStorage.setItem(key,JSON.stringify(value));return true}catch(e){return false}}
 const key=slot=>prefixes[slot]+account;
 const metaKey=slot=>'m41-cloud-meta-v1:'+account+':'+slot;
 const backupKey=slot=>'m41-cloud-backup-v1:'+account+':'+slot;
 function dirty(s){return !!s.local&&(!s.remote||canonical(s.local)!==s.baseline)}
 function ping(){try{notify()}catch(e){}}
 function timed(p,ms=8000){let timer;return Promise.race([Promise.resolve(p),new Promise((_,reject)=>{timer=setTimeout(()=>reject(new Error('Cloud request timed out')),ms)})]).finally(()=>clearTimeout(timer))}
 async function query(q){const r=await timed(q);if(r.error)throw Object.assign(new Error(r.error.message||'Cloud request failed'),{code:r.error.code});return r.data}
 const rowFields='slot,payload,revision,updated_at';
 function adopt(s,row,replaceLocal=true){
   s.known=true;s.remote=row?copy(row):null;s.revision=row?.revision??null;s.baseline=row?canonical(row.payload):null;s.conflict=false;s.error='';
   if(row){if(replaceLocal){s.local=copy(row.payload);s.localOK=writeStored(key(s.slot),s.local)}s.meta={revision:row.revision,baseline:s.baseline,updated_at:row.updated_at};writeStored(metaKey(s.slot),s.meta)}
 }
 function reconcile(s,row,startup){
   s.known=true;s.remote=row?copy(row):null;s.error='';
   if(!row){adopt(s,null,false);return}
   if(!valid(row.payload)||!Number.isInteger(row.revision)){s.error='Cloud save has an unsupported format.';s.known=false;return}
   const latest=canonical(row.payload),local=s.local?canonical(s.local):null;
   if(!s.local||local===latest){adopt(s,row,true);return}
   if(startup&&s.meta&&local===s.meta.baseline){adopt(s,row,true);return}
   if(s.meta?.revision===row.revision&&s.meta.baseline===latest){adopt(s,row,false);return}
   // Preserve both diverging versions. Never silently choose a winner.
   s.conflict=true;s.revision=row.revision;s.baseline=latest;
 }
 async function prepare(client,id,onChange){
   session++;db=client;account=String(id);notify=onChange||(()=>{});
   states=Object.fromEntries(slots.map(slot=>{const local=readStored(key(slot)),meta=readStored(metaKey(slot));return [slot,{slot,local:valid(local)?local:null,meta,remote:null,revision:null,baseline:null,known:false,conflict:false,error:'',localOK:true,busy:false,timer:null}]}));
   const run=session;
   try{const rows=await query(db.from('player_game_saves').select(rowFields).eq('player_id',account));if(run!==session)return;for(const slot of slots)reconcile(states[slot],(rows||[]).find(x=>x.slot===slot)||null,true)}
   catch(e){if(run!==session)return;for(const s of Object.values(states)){s.error='Cloud temporarily unavailable';s.known=false}}
   for(const s of Object.values(states))if(dirty(s)&&!s.conflict&&s.known)schedule(s);
   ping();
 }
 function isReady(id){return !!db&&account===String(id)&&Object.keys(states).length===slots.length}
 function read(slot){return copy(states[slot]?.local)}
 function put(slot,payload){
   const s=states[slot];if(!s||!valid(payload))return false;
   const next=copy(payload),changed=canonical(s.local)!==canonical(next);
   if(changed||!s.localOK){s.local=next;s.localOK=writeStored(key(slot),next)}
   // On the first render, also upload newly created personal save slots.
   if(dirty(s)&&!s.conflict&&!s.error)schedule(s);
   ping();return s.localOK;
 }
 function schedule(s){if(s.timer||s.busy||s.conflict)return;s.timer=setTimeout(()=>{s.timer=null;flushSlot(s.slot)},350)}
 async function fetchRow(s){return await query(db.from('player_game_saves').select(rowFields).eq('player_id',account).eq('slot',s.slot).maybeSingle())||null}
 async function flushSlot(slot,force=false){
   const s=states[slot];if(!s||s.busy||s.conflict||!s.local||(!force&&!dirty(s)))return false;
   if(s.timer){clearTimeout(s.timer);s.timer=null}
   const run=session,owner=account;
   s.busy=true;s.error='';ping();
   try{
     if(!s.known){const row=await fetchRow(s);if(run!==session)return false;reconcile(s,row,false);if(s.conflict||!dirty(s)||!s.known)return !s.conflict&&s.known}
     if(!dirty(s))return true;
     const snapshot=copy(s.local),version=s.revision;
     let row=null;
     try{
       if(s.remote)row=await query(db.from('player_game_saves').update({payload:snapshot}).eq('player_id',owner).eq('slot',slot).eq('revision',version).select(rowFields).maybeSingle());
       else row=await query(db.from('player_game_saves').insert({player_id:owner,slot,payload:snapshot}).select(rowFields).single());
     }catch(e){if(e.code!=='23505')throw e}
     if(run!==session)return false;
     if(!row){const latest=await fetchRow(s);if(run!==session)return false;reconcile(s,latest,false);if(latest&&!s.conflict&&dirty(s)){s.conflict=true;s.remote=latest;s.revision=latest.revision}return false}
     // Only confirm the exact uploaded snapshot; changes made while in flight remain queued.
     adopt(s,row,false);s.meta={revision:row.revision,baseline:s.baseline,updated_at:row.updated_at};
     return true;
   }catch(e){if(run===session){s.known=false;s.error='Cloud temporarily unavailable'}return false}
   finally{if(run===session){s.busy=false;if(dirty(s)&&!s.conflict&&!s.error)schedule(s);ping()}}
 }
 async function flushAll(){await Promise.all(slots.map(slot=>flushSlot(slot,true)));return slots.every(slot=>states[slot]&&!dirty(states[slot])&&!states[slot].conflict&&!states[slot].error)}
 function status(slot){const s=states[slot];if(!s)return {label:'Device only',kind:'offline',updated:null};
   const updated=s.remote?.updated_at||s.meta?.updated_at||null;
   if(s.conflict)return {label:'Save conflict',kind:'conflict',updated};
   if(s.error)return {label:s.localOK?'Saved on device':'Save unavailable',kind:'offline',updated};
   if(s.busy||s.timer||dirty(s))return {label:'Saving…',kind:'pending',updated};
   if(s.remote)return {label:'Synced',kind:'synced',updated};
   return {label:'Ready',kind:'pending',updated};
 }
 function overall(){const values=slots.map(status);if(values.some(x=>x.kind==='conflict'))return {label:'Resolve save conflict',kind:'conflict'};if(values.some(x=>x.kind==='offline'))return {label:'Device backup · sync pending',kind:'offline'};if(values.every(x=>x.kind==='synced'))return {label:'Cloud saves synced',kind:'synced'};return {label:'Saving to cloud…',kind:'pending'}}
 async function resolve(slot,choice){
   const s=states[slot];if(!s?.conflict||s.busy||!['cloud','device'].includes(choice))return false;
   s.busy=true;ping();
   try{
     const latest=await fetchRow(s);if(!latest||latest.revision!==s.remote?.revision){reconcile(s,latest,false);return false}
     if(choice==='cloud'){
       if(!writeStored(backupKey(slot),{saved_at:new Date().toISOString(),payload:s.local}))return false;
       adopt(s,latest,true);s.meta={revision:latest.revision,baseline:s.baseline,updated_at:latest.updated_at};return s.localOK;
     }
     if(!writeStored(backupKey(slot),{saved_at:new Date().toISOString(),payload:latest.payload}))return false;
     const local=copy(s.local),row=await query(db.from('player_game_saves').update({payload:local}).eq('player_id',account).eq('slot',slot).eq('revision',latest.revision).select(rowFields).maybeSingle());
     if(!row){reconcile(s,await fetchRow(s),false);return false}
     adopt(s,row,false);s.meta={revision:row.revision,baseline:s.baseline,updated_at:row.updated_at};return true;
   }catch(e){s.error='Cloud temporarily unavailable';return false}finally{s.busy=false;ping()}
 }
 function backup(slot){return readStored(backupKey(slot))}
 return {slots,isReady,prepare,read,put,status,overall,flushAll,resolve,backup};
})();
