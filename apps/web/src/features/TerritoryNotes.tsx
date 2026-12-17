// Field notes a publisher sent from a shared card, as the admin sees them (2026-12-17): approve, edit, resolve, delete.
import React from 'react';
import {Check,MapPin,Trash2} from 'lucide-react';
import {Button,Chip,Field} from '../../../../packages/ui/components';
import {HoldButton} from '../../../../packages/ui/HoldButton';
import * as api from './territory-api';
import {fmt,mapsLink,reportTitle,waiting,type Issue} from './territory-model';

type Run=(fn:()=>Promise<unknown>,done:string)=>Promise<void>;
const HOUSEHOLD_MAX=150,DETAILS_MIN=3,DETAILS_MAX=2000;

export function IssueRow({r,run,territory,admin}:{r:Issue;run:Run;territory?:string;admin:boolean}){
 const [editing,setEditing]=React.useState(false);
 if(editing)return <NoteEdit r={r} run={run} onDone={()=>setEditing(false)}/>;
 return <article className={'tm-issue'+(r.resolved_at?' tm-resolved':'')}>
  <div>{waiting(r)&&<Chip tone="warn">{'Waiting for approval'}</Chip>}{r.kind==='language'&&<Chip tone="ok">{'Language: '+r.language}</Chip>}<strong>{reportTitle(r)}</strong>{territory&&<small>{territory}</small>}<p className="v4-preserve-lines">{r.details}</p>
   <small>{fmt(r.created_at)}{r.reporter?' · '+r.reporter:''}{r.resolved_at?' · Resolved':''}</small>
   {r.lat!==null&&r.lng!==null&&<a href={mapsLink(r.lat,r.lng)} target="_blank" rel="noreferrer"><MapPin/>{'Open location'}{r.accuracy?` (±${Math.round(r.accuracy)} m)`:''}</a>}</div>
  {admin&&<NoteActions r={r} run={run} edit={()=>setEditing(true)}/>}
 </article>;
}

/** Admin buttons: a waiting note is approved (or edited first); an approved one is resolved or reopened. */
function NoteActions({r,run,edit}:{r:Issue;run:Run;edit:()=>void}){
 return <div className="actions">{waiting(r)?<Button className="primary" onClick={()=>void run(()=>api.reviewIssue(r.id,true,{household:r.household,details:r.details,language:r.language}),'Approved: it shows on the card.')}><Check/>{'Approve'}</Button>
  :<Button onClick={()=>void run(()=>api.resolveIssue(r.id,!r.resolved_at),r.resolved_at?'Reopened.':'Resolved.')}>{r.resolved_at?'Reopen':'Resolve'}</Button>}
  <Button onClick={edit}>{'Edit'}</Button>
  <HoldButton aria-label={'Delete note'} onConfirm={()=>void run(()=>api.deleteIssue(r.id),'Deleted.')}><Trash2/></HoldButton></div>;
}

/** The admin's edit of a publisher's note: fix the wording, then keep it waiting or approve it for the card. */
function NoteEdit({r,run,onDone}:{r:Issue;run:Run;onDone:()=>void}){
 const [f,setF]=React.useState({household:r.household,details:r.details});
 const save=(approve:boolean)=>void run(()=>api.reviewIssue(r.id,approve,{...f,language:r.language}),approve?'Approved: it shows on the card.':'Saved.').then(onDone);
 return <form className="tm-issue stack" onSubmit={e=>{e.preventDefault();save(!waiting(r));}}>
  <strong>{reportTitle(r)}</strong>
  <Field label={'House or household'}>{p=><input {...p} className="tm-inset" maxLength={HOUSEHOLD_MAX} value={f.household} onChange={e=>setF({...f,household:e.target.value})}/>}</Field>
  <Field label={'Note'}>{p=><textarea {...p} className="tm-inset" required minLength={DETAILS_MIN} maxLength={DETAILS_MAX} rows={3} value={f.details} onChange={e=>setF({...f,details:e.target.value})}/>}</Field>
  <div className="actions">{waiting(r)&&<Button className="primary" onClick={()=>save(true)}><Check/>{'Save and approve'}</Button>}
   <Button type="submit">{waiting(r)?'Save, keep waiting':'Save'}</Button>
   {!waiting(r)&&<Button onClick={()=>save(false)}>{'Take off the card'}</Button>}
   <Button onClick={onDone}>{'Cancel'}</Button></div>
 </form>;
}
