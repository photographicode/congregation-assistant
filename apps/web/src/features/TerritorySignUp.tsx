// Self-serve sign-up (2026-12-17): a Google account with no workspace makes one in three steps, with a preview
// before the hold-to-confirm Create. The signed-in account and the congregation email become the two admins.
import React from 'react';
import {ArrowLeft,ArrowRight,Check,LogOut,Map as MapIcon} from 'lucide-react';
import {Button,Field} from '../../../../packages/ui/components';
import {HoldButton} from '../../../../packages/ui/HoldButton';
import {client,demo} from './client';
import * as api from './territory-api';
import {Donate,GUIDE_URL} from './TerritorySupport';

const STEPS=['You','Congregation','Check and create'] as const;
const PHONE_DIGITS_MIN=10,PHONE_DIGITS_MAX=15;
type Form={name:string;phone:string;congregation:string;congregationEmail:string};
const stepClass=(i:number,step:number)=>{if(i<step)return 'done';return i===step?'on':'';};
const digits=(s:string)=>s.replace(/\D/g,'').length;
const validEmail=(s:string)=>/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(s.trim());
/** What still blocks a step, or '' when it can continue. */
function missing(step:number,f:Form){
 if(step===0){
  if(f.name.trim().length<2)return 'Enter your name.';
  if(digits(f.phone)<PHONE_DIGITS_MIN||digits(f.phone)>PHONE_DIGITS_MAX)return 'Enter your phone number (10 to 15 digits).';
 }
 if(step===1){
  if(f.congregation.trim().length<2)return 'Enter the congregation name.';
  if(!validEmail(f.congregationEmail))return 'Enter the congregation’s email address.';
 }
 return '';
}

export function TerritorySignUp({onCreated,onSignOut}:{onCreated:(ws:string)=>void;onSignOut:()=>void}){
 const [me,setMe]=React.useState(demo?'you@example.invalid':'');
 const [step,setStep]=React.useState(0),[f,setF]=React.useState<Form>({name:'',phone:'',congregation:'',congregationEmail:''});
 const [busy,setBusy]=React.useState(false),[error,setError]=React.useState('');
 React.useEffect(()=>{if(!demo)void client.auth.getUser().then(({data})=>{setMe(data.user?.email||'');setF(v=>({...v,name:v.name||String(data.user?.user_metadata?.full_name||'')}));});},[]);
 const set=(k:keyof Form)=>(e:React.ChangeEvent<HTMLInputElement>)=>setF({...f,[k]:e.target.value});
 const next=()=>{const why=missing(step,f);setError(why);if(!why)setStep(step+1);};
 const create=async()=>{setBusy(true);setError('');try{onCreated(await api.signUp(f));}catch(err){setError((err as Error).message);}finally{setBusy(false);}};
 return <main className="tm tm-center"><section className="tm-raised tm-login tm-signup stack" aria-labelledby="tm-signup-title">
  <span className="tm-mark"><MapIcon/></span>
  <h1 id="tm-signup-title">{'Create your territory workspace'}</h1>
  <p className="muted">{'Free. Ready in a minute. Keep your territory cards, assign and return them, and keep the S-13 record.'}</p>
  <ol className="tm-steps" aria-label={'Steps'}>{STEPS.map((s,i)=><li key={s} aria-current={i===step?'step':undefined} className={stepClass(i,step)}>{i<step?<Check aria-hidden="true"/>:<span>{i+1}</span>}{s}</li>)}</ol>
  <form className="stack" onSubmit={e=>{e.preventDefault();if(step<2)next();}} aria-busy={busy}>
   {step===0&&<fieldset className="stack">
    <Field label={'Signed in with Google'} hint="You handle the workspace with this account. It is an admin.">{p=><input {...p} className="tm-inset" value={me} readOnly/>}</Field>
    <Field label={'Your name'}>{p=><input {...p} className="tm-inset" required minLength={2} maxLength={100} autoComplete="name" value={f.name} onChange={set('name')}/>}</Field>
    <Field label={'Your phone number'} hint="Required. Used only to reach you about the workspace.">{p=><input {...p} className="tm-inset" type="tel" required maxLength={30} autoComplete="tel" inputMode="tel" value={f.phone} onChange={set('phone')}/>}</Field>
   </fieldset>}
   {step===1&&<fieldset className="stack">
    <Field label={'Congregation name'}>{p=><input {...p} className="tm-inset" required minLength={2} maxLength={150} value={f.congregation} onChange={set('congregation')}/>}</Field>
    <Field label={'Congregation’s email address'} hint="The main admin. Use the congregation’s own Google account, so the workspace stays with the congregation if helpers change.">{p=><input {...p} className="tm-inset" type="email" required maxLength={150} value={f.congregationEmail} onChange={set('congregationEmail')}/>}</Field>
   </fieldset>}
   {step===2&&<div className="stack">
    <dl className="tm-preview">
     <dt>{'Congregation'}</dt><dd>{f.congregation}</dd>
     <dt>{'Main admin'}</dt><dd>{f.congregationEmail}</dd>
     <dt>{'Handled by'}</dt><dd>{`${f.name} · ${me}`}</dd>
     <dt>{'Phone'}</dt><dd>{f.phone}</dd>
    </dl>
    <p>{'Next you add your territories: upload your own map image for each card, or send us your boundary KML and we draw the territories and cards for you. '}<a href={GUIDE_URL} target="_blank" rel="noreferrer">{'How it works'}</a></p>
    <Donate/>
   </div>}
   {error&&<p role="alert" className="error">{error}</p>}
   <div className="actions tm-signup-actions">
    {step>0&&<Button onClick={()=>{setError('');setStep(step-1);}} disabled={busy}><ArrowLeft/>{'Back'}</Button>}
    {step<2?<Button className="primary" type="submit">{'Continue'}<ArrowRight/></Button>
     :<HoldButton className="primary" busy={busy} onConfirm={()=>void create()}><Check/>{'Hold to create workspace'}</HoldButton>}
   </div>
  </form>
  <p className="muted">{'Were you added to a workspace by your admin? Ask them to check the email address, then sign in again.'}</p>
  <Button onClick={onSignOut}><LogOut/>{'Sign out'}</Button>
 </section></main>;
}
