// Owner Today board: where every request stands in the workflow, and the one next action for each.
import React from 'react';
import {useQuery,useQueryClient} from '@tanstack/react-query';
import {ArrowRight,Building2,Copy,ExternalLink,Send} from 'lucide-react';
import {Button} from '../../../../packages/ui/components';
import * as api from './territory-api';
import {pipeline,STEPS,type PipelineItem,type Step} from './owner-pipeline';

type Go=(tab:'requests'|'workspaces')=>void;

const headline=(mine:number)=>mine?`${mine} ${mine===1?'congregation needs':'congregations need'} your check`:'Nothing waits for you';
function Hero({mine,ws,go}:{mine:number;ws:{territories:number}[];go:Go}){
 return <div className="tm-ov-hero tm-raised">
  <div><p className="tm-eyebrow">{'Today'}</p><h2>{headline(mine)}</h2>
   <p className="muted">{`${ws.length} workspaces · ${ws.reduce((n,w)=>n+w.territories,0).toLocaleString()} territories kept`}</p></div>
  <div className="actions"><button type="button" className="button" onClick={()=>go('requests')}>{'All requests'}<ArrowRight/></button></div>
 </div>;
}

export function TerritoryOwnerOverview({go,notify}:{go:Go;notify:(m:string)=>void}){
 const help=useQuery({queryKey:['tm','help'],queryFn:api.helpRequests});
 const reviews=useQuery({queryKey:['tm','request-ws'],queryFn:api.requestWorkspaces,retry:false});
 const owner=useQuery({queryKey:['tm','owner'],queryFn:api.ownerOverview});
 const items=pipeline(help.data??[],reviews.data??[]);
 const pendingWs=(owner.data?.applications??[]).filter(a=>a.status==='pending').length;
 const mine=items.filter(i=>i.step==='check').length;
 return <section className="stack tm-overview">
  <Hero mine={mine} ws={owner.data?.workspaces??[]} go={go}/>
  <div className="tm-ov-kpis">{STEPS.map(s=><div key={s.id} className={'tm-raised tm-ov-tile'+(s.id==='check'&&mine?' warn':'')}><span className="muted">{s.label}</span><strong>{items.filter(i=>i.step===s.id).length}</strong></div>)}</div>
  <Status error={Boolean(help.error||owner.error||reviews.error)} loading={help.isLoading} empty={!items.length}/>
  {STEPS.map(s=><StepList key={s.id} step={s.id} items={items.filter(i=>i.step===s.id)} go={go} notify={notify}/>)}
  {pendingWs>0&&<button type="button" className="tm-raised tm-ov-alert" onClick={()=>go('workspaces')}><Building2/>{`${pendingWs} workspace ${pendingWs===1?'request is':'requests are'} waiting for approval`}<ArrowRight/></button>}
 </section>;
}

function Status({error,loading,empty}:{error:boolean;loading:boolean;empty:boolean}){
 if(error)return <p role="alert">{'Some figures could not load. Open Requests or Workspaces to retry.'}</p>;
 if(loading)return <p className="muted">{'Loading…'}</p>;
 return empty?<p className="muted">{'No requests yet. They arrive from the territory request form.'}</p>:null;
}

function StepList({step,items,go,notify}:{step:Step;items:PipelineItem[];go:Go;notify:(m:string)=>void}){
 const s=STEPS.find(x=>x.id===step);
 if(!items.length||!s)return null;
 return <div className="tm-raised stack">
  <div><h3>{s.label}</h3><p className="muted">{s.hint}</p></div>
  <ul className="tm-ov-list">{items.map(i=><li key={i.id}>
   <span className="tm-ov-main"><strong>{i.congregation}</strong><small className="muted">{[i.state,i.cards?`${i.cards} cards`:'',i.comments?`${i.comments} comments`:''].filter(Boolean).join(' · ')}</small></span>
   <Actions item={i} go={go} notify={notify}/>
  </li>)}</ul>
 </div>;
}

function Actions({item,go,notify}:{item:PipelineItem;go:Go;notify:(m:string)=>void}){
 const qc=useQueryClient(),[busy,setBusy]=React.useState(false);
 const start=async()=>{if(!item.ws)return;setBusy(true);try{await api.ownerCheckStart(item.ws);await qc.invalidateQueries({queryKey:['tm','request-ws']});notify('Ready for your check.');}catch(e){notify((e as Error).message);}finally{setBusy(false);}};
 if(!item.ws)return <div className="actions"><Button onClick={()=>go('requests')}>{'Open request'}</Button></div>;
 const open=`?territory&ws=${encodeURIComponent(item.ws)}`;
 return <div className="actions">
  {item.startCheck&&<Button className="primary" busy={busy} onClick={()=>void start()}><Send/>{'Start your check'}</Button>}
  {item.step==='congregation'&&<Button onClick={()=>void api.copyReviewLink(item.ws as string,notify)}><Copy/>{'Copy review link'}</Button>}
  {item.step!=='drawing'&&<a className={item.state==='Waiting for your check'?'button primary':'button'} href={open}><ExternalLink/>{item.state==='Waiting for your check'?'Check the cards now':'Open workspace'}</a>}
  {item.step==='drawing'&&<Button onClick={()=>go('requests')}>{'Open request'}</Button>}
 </div>;
}
