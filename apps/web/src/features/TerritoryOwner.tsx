// Command centre panel: approve territory workspace requests, or create a workspace directly for a congregation.
import React from 'react';
import {useQuery,useQueryClient} from '@tanstack/react-query';
import {Button,Field} from '../../../../packages/ui/components';
import * as api from './territory-api';
import {demo} from './client';
import {territoryUrl} from './territory-site';
import {openLinksInGenerator} from './generator-handoff';

export function TerritoryOwner({notify}:{notify:(m:string)=>void}){
 const qc=useQueryClient();
 const data=useQuery({queryKey:['tm','owner'],queryFn:api.ownerOverview});
 const [f,setF]=React.useState({name:'',email:''}),[busy,setBusy]=React.useState(false),[error,setError]=React.useState('');
 const run=async(fn:()=>Promise<unknown>,done:string)=>{setBusy(true);setError('');try{await fn();if(demo)qc.setQueryData(['tm','owner'],await api.ownerOverview());else await qc.invalidateQueries({queryKey:['tm','owner']});notify(done);}catch(e){setError((e as Error).message);}finally{setBusy(false);}};
 const pending=(data.data?.applications||[]).filter(a=>a.status==='pending');
 return <section className="card stack">
  <h2>{'Territory workspaces'}</h2>
  <p>{'Territory-only workspaces. Requests come from '}<a href={territoryUrl('territory-request')} target="_blank" rel="noreferrer">{'the territory request form'}</a>{'. Approving creates the workspace and emails the admin.'}</p>
  {data.error&&<p role="alert">{/PGRST202|could not find/i.test((data.error as Error).message)?'Territory workspaces turn on after the 2026-11-11 database update is run.':'Territory workspaces could not load. '}<Button onClick={()=>void data.refetch()}>{'Retry'}</Button></p>}
  {error&&<p role="alert" className="error">{error}</p>}
  <h3>{pending.length===1?'1 request':`${pending.length} requests`}</h3>
  {pending.map(a=><article className="list-row" key={a.id}><div><strong>{a.congregation_name}</strong><p>{a.contact_name}{' · '}<a href={'mailto:'+encodeURIComponent(a.contact_email)}>{a.contact_email}</a>{' · admin '}{a.admin_email}{a.phone?' · '+a.phone:''}</p></div>
   <div className="actions"><Button className="primary" busy={busy} onClick={()=>void run(()=>api.reviewApplication(a.id,true),'Workspace created. The admin can sign in now.')}>{'Approve'}</Button><Button busy={busy} onClick={()=>void run(()=>api.reviewApplication(a.id,false),'Request declined.')}>{'Decline'}</Button></div></article>)}
  <form className="stack" onSubmit={e=>{e.preventDefault();void run(async()=>{await api.createWorkspace(f.name,f.email);setF({name:'',email:''});},'Workspace created. The admin can sign in now.');}}>
   <h3>{'Create a workspace'}</h3>
   <Field label={"Congregation name"}>{p=><input {...p} required minLength={2} maxLength={150} value={f.name} onChange={e=>setF({...f,name:e.target.value})}/>}</Field>
   <Field label={"Admin's Google account"}>{p=><input {...p} type="email" required maxLength={150} value={f.email} onChange={e=>setF({...f,email:e.target.value})}/>}</Field>
   <Button type="submit" busy={busy}>{'Create workspace'}</Button>
  </form>
  <h3>{'Workspaces'}</h3>
  {(data.data?.workspaces||[]).map(w=><article className="list-row" key={w.id}><div><strong>{w.name}</strong><p>{w.admins.join(', ')||'No admin'}{' · '}{w.territories===1?'1 territory':`${w.territories} territories`}</p>{!demo&&<MapMaker ws={w.id} notify={notify}/>}</div><a className="button" href={territoryUrl(`territory${demo?'&demo':''}&ws=${w.id}`)}>{'Open'}</a></article>)}
 </section>;
}

const POLL_MS=10_000;
/** Google My Maps for the territories without a map link, made by map_runner.py on the owner's computer (works from a phone). */
function MapMaker({ws,notify}:{ws:string;notify:(m:string)=>void}){
 const qc=useQueryClient(),key=['tm','map-job',ws];
 const job=useQuery({queryKey:key,queryFn:()=>api.mapJobStatus(ws),refetchInterval:q=>['queued','running'].includes(q.state.data?.state??'')?POLL_MS:false});
 const [busy,setBusy]=React.useState(''),[error,setError]=React.useState('');
 const act=async(name:string,fn:()=>Promise<void>)=>{setBusy(name);setError('');try{await fn();}catch(e){setError((e as Error).message);}finally{setBusy('');}};
 const j=job.data,open=Boolean(j&&['queued','running'].includes(j.state)&&!j.stale);
 return <div className="stack">
  {j&&<p className="muted" aria-live="polite">{j.stale?'Your computer has not reported for 10 minutes. Check that it is on and the map runner is running, then press Make missing maps again.':`${j.progress}${j.made?` · ${j.made} with map links`:''}`}</p>}
  <div className="actions">
   <Button busy={busy==='start'} disabled={open||Boolean(busy)} onClick={()=>void act('start',async()=>{qc.setQueryData(key,await api.mapJobStart(ws));})}>{open?'Making maps…':'Make missing maps'}</Button>
   {j?.made?<Button busy={busy==='links'} disabled={Boolean(busy)} onClick={()=>void act('links',async()=>{await openLinksInGenerator(()=>api.mapLinks(ws));notify('Map links sent to the generator.');})}>{'Send map links to the generator'}</Button>:null}
  </div>
  {error&&<p role="alert" className="error">{error}</p>}
 </div>;
}
