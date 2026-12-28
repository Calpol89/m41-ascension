// M41 Garmin OAuth foundation. No raw provider data, secrets, or tokens are returned or logged.
const ORIGIN="https://calpol89.github.io";
const RETURN_URL=ORIGIN+"/m41-ascension/game_online.html";
const CALLBACK="https://xfxupkycnaozdmgcatta.supabase.co/functions/v1/garmin-oauth-callback";
const AUTH_URL="https://connect.garmin.com/oauth2Confirm";
const TOKEN_URL="https://diauth.garmin.com/di-oauth2-service/oauth/token";
const GARMIN_API="https://apis.garmin.com/wellness-api/rest/user/";
const env=(name:string)=>Deno.env.get(name)||"";
const headers={"Cache-Control":"no-store","Referrer-Policy":"no-referrer","X-Content-Type-Options":"nosniff","Vary":"Origin","Access-Control-Allow-Origin":ORIGIN,"Access-Control-Allow-Methods":"POST, OPTIONS","Access-Control-Allow-Headers":"authorization, apikey, content-type, x-client-info"};
const json=(body:unknown,status=200)=>new Response(JSON.stringify(body),{status,headers:{...headers,"Content-Type":"application/json"}});
const back=(result:string)=>new Response(null,{status:303,headers:{...headers,Location:RETURN_URL+"?garmin="+encodeURIComponent(result)}});
const configured=()=>!!env("GARMIN_CLIENT_ID")&&!!env("GARMIN_CLIENT_SECRET");
const enabled=()=>configured()&&env("GARMIN_CONNECT_ENABLED")==="true";
const random=()=>Array.from(crypto.getRandomValues(new Uint8Array(32)),x=>String.fromCharCode(x)).join("");
function b64url(s:string){return btoa(s).replace(/\+/g,"-").replace(/\//g,"_").replace(/=+$/,"")}
const token=()=>b64url(random());
async function sha(s:string){return new Uint8Array(await crypto.subtle.digest("SHA-256",new TextEncoder().encode(s)))}
async function hash(s:string){return Array.from(await sha(s),x=>x.toString(16).padStart(2,"0")).join("")}
async function challenge(s:string){return b64url(Array.from(await sha(s),x=>String.fromCharCode(x)).join(""))}
const timeout=()=>AbortSignal.timeout(15000);
async function rpc(action:string,uid:string|null,payload:Record<string,unknown>={}){
 const key=env("SUPABASE_SERVICE_ROLE_KEY");
 if(!key)throw Error("Server authorization unavailable");
 const r=await fetch(env("SUPABASE_URL")+"/rest/v1/rpc/m41_garmin_edge",{method:"POST",headers:{apikey:key,Authorization:"Bearer "+key,"Content-Type":"application/json"},body:JSON.stringify({p_action:action,p_uid:uid,p_payload:payload}),signal:timeout(),redirect:"error"});
 if(!r.ok)throw Error("Database operation rejected");
 return await r.json();
}
async function user(req:Request){
 const authorization=req.headers.get("Authorization")||"";
 if(!/^Bearer [A-Za-z0-9._-]+$/.test(authorization))return null;
 const r=await fetch(env("SUPABASE_URL")+"/auth/v1/user",{headers:{apikey:env("SUPABASE_ANON_KEY"),Authorization:authorization},signal:timeout(),redirect:"error"});
 if(!r.ok)return null;
 const u=await r.json();return typeof u?.id==="string"?u.id:null;
}
async function tokenExchange(params:Record<string,string>){
 const r=await fetch(TOKEN_URL,{method:"POST",headers:{"Content-Type":"application/x-www-form-urlencoded","Accept":"application/json"},body:new URLSearchParams({...params,client_id:env("GARMIN_CLIENT_ID"),client_secret:env("GARMIN_CLIENT_SECRET")}),signal:timeout(),redirect:"error"});
 if(!r.ok)throw Error("Garmin token exchange rejected");
 const data=await r.json(),expires=Number(data.expires_in),refreshExpires=Number(data.refresh_token_expires_in);
 if(typeof data.access_token!=="string"||!data.access_token||data.access_token.length>16000||typeof data.refresh_token!=="string"||!data.refresh_token||data.refresh_token.length>16000||!Number.isFinite(expires)||expires<1||expires>31536000)throw Error("Invalid token response");
 return {access:data.access_token,refresh:data.refresh_token,access_expires_at:new Date(Date.now()+expires*1000).toISOString(),refresh_expires_at:Number.isFinite(refreshExpires)&&refreshExpires>0&&refreshExpires<=315360000?new Date(Date.now()+refreshExpires*1000).toISOString():null};
}
async function api(path:string,access:string,method="GET"){
 return await fetch(GARMIN_API+path,{method,headers:{Authorization:"Bearer "+access,Accept:"application/json"},signal:timeout(),redirect:"error"});
}
async function callback(req:Request){
 const url=new URL(req.url),state=url.searchParams.get("state"),code=url.searchParams.get("code"),err=url.searchParams.get("error");
 if(!state&&!code&&!err)return new Response("M41 Garmin OAuth callback. Authorization must be initiated in M41 Ascension.",{headers:{...headers,"Content-Type":"text/plain; charset=utf-8"}});
 if(!enabled()||!state||!/^[A-Za-z0-9_-]{43}$/.test(state))return back("unavailable");
 const state_hash=await hash(state);let claimed=false;
 try{
  const pending=await rpc("claim",null,{state_hash});claimed=true;
  if(err||!code||code.length>2048){await rpc("clear",null,{state_hash});return back("cancelled")}
  const tok=await tokenExchange({grant_type:"authorization_code",code,code_verifier:pending.verifier,redirect_uri:CALLBACK});
  const idR=await api("id",tok.access),perR=await api("permissions",tok.access);
  if(!idR.ok||!perR.ok)throw Error("Garmin authorization incomplete");
  const identity=await idR.json(),raw=await perR.json();
  const values=Array.isArray(raw)?raw:Array.isArray(raw?.permissions)?raw.permissions:[];
  const permissions=values.filter((v:unknown)=>v==="ACTIVITY_EXPORT"||v==="HEALTH_EXPORT");
  if(typeof identity?.userId!=="string"||!identity.userId||identity.userId.length>200||!permissions.length)throw Error("Required Garmin authorization missing");
  await rpc("finish",null,{state_hash,provider_id:identity.userId,permissions,...tok});
  return back("connected");
 }catch{
  if(claimed)try{await rpc("clear",null,{state_hash})}catch{ /* State expires automatically. */ }
  return back("incomplete");
 }
}
async function disconnect(uid:string){
 let lease:string|null=null;
 try{
  const current=await rpc("revoke_begin",uid);
  if(current.already_disconnected)return json({ok:true});
  lease=current.lease;
  let access=current.access;
  let r:Response|null=null;
  if(new Date(current.access_expires_at).getTime()>Date.now()+60000)r=await api("registration",access,"DELETE");
  if(!r||r.status===401){
   if(!configured())throw Error("Garmin settings missing");
   const tok=await tokenExchange({grant_type:"refresh_token",refresh_token:current.refresh});
   await rpc("revoke_rotate",uid,{lease,...tok});
   access=tok.access;r=await api("registration",access,"DELETE");
  }
  if(!r.ok)throw Error("Garmin disconnect not confirmed");
  await rpc("revoke_done",uid,{lease});return json({ok:true});
 }catch{
  if(lease)try{await rpc("revoke_retry",uid,{lease})}catch{ /* Retry after lease expiration. */ }
  return json({error:"Garmin has not confirmed disconnection. Data import remains paused; retry or remove M41 from your Garmin connected apps."},409);
 }
}
Deno.serve(async(req:Request)=>{
 try{
  if(req.method==="GET")return await callback(req);
  if(req.headers.get("Origin")!==ORIGIN)return json({error:"Origin unavailable"},403);
  if(req.method==="OPTIONS")return new Response(null,{status:204,headers});
  if(req.method!=="POST")return json({error:"Method unavailable"},405);
  const uid=await user(req);if(!uid)return json({error:"Sign in to M41"},401);
  const raw=await req.text();if(raw.length>4096)return json({error:"Request too large"},413);
  let body;try{body=JSON.parse(raw)}catch{return json({error:"Invalid request"},400)}
  if(body?.action==="status"){
   const status=await rpc("status",uid);
   return json({...status,configured:configured(),enabled:enabled(),imports_enabled:false});
  }
  if(body?.action==="start"){
   if(!enabled())return json({error:"Garmin account linking is not enabled yet"},503);
   if(body.consent!==true)return json({error:"Confirm the data-use notice first"},400);
   const state=token(),verifier=token(),state_hash=await hash(state);
   await rpc("start",uid,{state_hash,verifier});
   const url=new URL(AUTH_URL);
   url.search=new URLSearchParams({client_id:env("GARMIN_CLIENT_ID"),response_type:"code",state,redirect_uri:CALLBACK,code_challenge:await challenge(verifier),code_challenge_method:"S256"}).toString();
   return json({authorization_url:url.toString()});
  }
  if(body?.action==="cancel"){await rpc("cancel",uid);return json({ok:true})}
  if(body?.action==="disconnect")return await disconnect(uid);
  return json({error:"Unknown Garmin action"},400);
 }catch{return json({error:"The Garmin connection is temporarily unavailable. Refresh and try again."},503)}
});
