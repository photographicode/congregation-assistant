// Free to use, kept going by voluntary donations (2026-12-17): the UPI donation box, the feedback form and the guide link.
import React from 'react';
import {Heart,ImagePlus,Plus,Send,Wand2} from 'lucide-react';
import {Button,Field} from '../../../../packages/ui/components';
import * as api from './territory-api';
import {territoryUrl} from './territory-site';

// The owner's UPI ID, given in chat on 17 Dec 2026 for donations.
const UPI_ID='8075411602@yescred';
const UPI_LINK=`upi://pay?pa=${UPI_ID}&pn=Congregation%20Assistant&cu=INR&tn=Donation%20for%20Congregation%20Assistant`;
const QR_SIZE=220,FEEDBACK_MIN=3,FEEDBACK_MAX=4000;
export const GUIDE_URL=territoryUrl('territory-guide');

/** Free software, run on voluntary donations: a UPI QR code to scan, and the UPI app link on phones. Never required. */
export function Donate(){
 const [qr,setQr]=React.useState('');
 React.useEffect(()=>{let live=true;void import('qrcode').then(({toDataURL})=>toDataURL(UPI_LINK,{width:QR_SIZE,margin:1})).then(u=>{if(live)setQr(u);});return()=>{live=false;};},[]);
 return <section className="tm-inset-box stack tm-donate" aria-labelledby="tm-donate-title">
  <h2 id="tm-donate-title"><Heart aria-hidden="true"/>{'Free to use, kept going by donations'}</h2>
  <p>{'Congregation Assistant is free software, run entirely on voluntary donations. If you wish to help, scan the code with any UPI app (Google Pay, PhonePe, Paytm, BHIM). Any amount helps; nothing is required.'}</p>
  <div className="tm-donate-row">
   {qr?<img className="tm-donate-qr" src={qr} width={QR_SIZE} height={QR_SIZE} alt={`UPI QR code to donate to ${UPI_ID}`}/>:<span className="tm-donate-qr" aria-hidden="true"/>}
   <div className="stack">
    <p><strong>{'UPI ID: '}</strong><code>{UPI_ID}</code></p>
    <a className="button primary" href={UPI_LINK}>{'Pay with a UPI app'}</a>
    <p className="muted">{'Your UPI app shows the payment receipt. For a written receipt, write to support@congregationassistant.com with the UPI reference number.'}</p>
   </div>
  </div>
 </section>;
}

/** Feedback from a workspace member: kept and emailed to support. */
function Feedback({ws,notify}:{ws:string;notify:(m:string)=>void}){
 const [text,setText]=React.useState(''),[busy,setBusy]=React.useState(false),[error,setError]=React.useState('');
 const send=async(e:React.FormEvent)=>{e.preventDefault();setBusy(true);setError('');
  try{await api.sendFeedback(ws,text);setText('');notify('Thank you. Your feedback was sent.');}catch(err){setError((err as Error).message);}finally{setBusy(false);}};
 return <form className="tm-raised stack" onSubmit={e=>void send(e)} aria-busy={busy}>
  <h2>{'Guide and feedback'}</h2>
  <p>{'New here? '}<a href={GUIDE_URL} target="_blank" rel="noreferrer">{'Read the guide: how to use the territory workspace'}</a></p>
  <Field label={'Your feedback or a problem you found'}>{p=><textarea {...p} className="tm-inset" rows={3} required minLength={FEEDBACK_MIN} maxLength={FEEDBACK_MAX} value={text} onChange={e=>setText(e.target.value)}/>}</Field>
  {error&&<p role="alert" className="error">{error}</p>}
  <div className="actions"><Button type="submit" busy={busy}><Send/>{'Send feedback'}</Button></div>
 </form>;
}

/** Settings: the guide and feedback form, then the donation box. */
export function SupportPanels({ws,notify}:{ws:string;notify:(m:string)=>void}){
 return <><Feedback ws={ws} notify={notify}/><section className="tm-raised stack"><Donate/></section></>;
}

/** A new, empty workspace: two ways to get the territory cards in. */
export function StartHere({admin,onAdd}:{admin:boolean;onAdd:()=>void}){
 if(!admin)return <p className="tm-raised muted">{'No territories yet. An admin adds them.'}</p>;
 return <section className="tm-raised stack tm-start" aria-labelledby="tm-start-title">
  <h2 id="tm-start-title">{'Add your territories'}</h2>
  <div className="tm-two">
   <div className="tm-inset-box stack"><h3><ImagePlus aria-hidden="true"/>{'Use your own map images'}</h3>
    <p>{'Already have territory maps? Add each territory with its number, name and a photo or scan of its map.'}</p>
    <div className="actions"><Button className="primary" onClick={onAdd}><Plus/>{'Add territory'}</Button></div></div>
   <div className="tm-inset-box stack"><h3><Wand2 aria-hidden="true"/>{'We draw them for you'}</h3>
    <p>{'Only have the congregation boundary? Send it as a KML file. We split it along roads, make the cards and the full map, and you check them before use. Free.'}</p>
    <div className="actions"><a className="button" href={territoryUrl('request=territory')}>{'Send your boundary'}</a></div></div>
  </div>
  <p className="muted">{'Step by step: '}<a href={GUIDE_URL} target="_blank" rel="noreferrer">{'the guide'}</a></p>
 </section>;
}
