// The congregation admin's side of a territory request: check every card (comment, then send comments or approve all),
// follow the milestones, then download every card (one PDF, or JPEG/PNG images in a ZIP file) and the full map.
// While the cards are in review the workspace opens on this screen; once approved it is used as normal.
import React from 'react';
import {useQuery,useQueryClient} from '@tanstack/react-query';
import {Check,CheckCheck,ChevronLeft,ChevronRight,Download,FileText,FolderOpen,Map as MapIcon,MapPin,Send} from 'lucide-react';
import {Button,Chip,Combobox,Field} from '../../../../packages/ui/components';
import {Dialog} from '../../../../packages/ui/Dialog';
import {HoldButton} from '../../../../packages/ui/HoldButton';
import * as api from './territory-api';
import {byNumber,MILESTONES,type Territory,type WorkspaceData} from './territory-model';
import {download} from './territory-card';
import {CardPlaceholder} from './CardSketch';
import {demo} from './client';
import {SuggestDialog,useReviewNaming} from './ReviewNaming';
import {canApprove,changedSinceComment,checkedCard,FINAL_CHECKS,mergeOf,milestoneState,neighboursOf,ownerCheckIntro,plural,progressNote,reviewIntro,reviewMode,safeFileName,withMerge} from './territory-review-model';

type Ctx={d:WorkspaceData;ws:string;refresh:()=>Promise<unknown>|void;notify:(m:string)=>void};
const JPEG_Q=0.92,PDF_DPI=200,PT_PER_IN=72,NAME_MAX=60;
const LAST_STAGE=MILESTONES.length-1;
// Card bodies left-align their items; the comment box takes the full width (set here: the stylesheet is at its size budget).
const stretch=(el:HTMLElement|null)=>{el?.style.setProperty('justify-self','stretch');el?.style.setProperty('inline-size','100%');};

/** The request's milestones, as on the public tracking page. */
function Progress({d}:{d:WorkspaceData}){
 const stage=d.workspace.stage;
 if(stage===null)return null;
 const state=(i:number)=>milestoneState(i,stage);
 return <section className="tm-raised stack" aria-labelledby="tm-progress">
  <h2 id="tm-progress">{'Progress'}</h2>
  <ol className="tm-track" aria-label={'Milestones'}>{MILESTONES.map((m,i)=><li key={m} className={state(i)} aria-current={state(i)==='now'?'step':undefined}>
   <span className="tm-track-dot" aria-hidden="true">{state(i)==='done'?<Check/>:i+1}</span><span>{m}</span></li>)}</ol>
  <p className="muted">{progressNote(stage,d.workspace.review_state)}</p>
 </section>;
}

/** Cards in review: every card with its comment; the admin sends comments or approves all. */
const NO_NEIGHBOURS=new Map<string,string[]>();
const useNeighbours=(ws:string,on:boolean)=>useQuery({queryKey:['tm','outlines',ws],enabled:on,staleTime:Infinity,queryFn:async()=>neighboursOf(await api.reviewOutlines(ws))}).data??NO_NEIGHBOURS;
export function ReviewScreen({d,ws,refresh,notify,owner}:Ctx&{owner:boolean}){
 const {self,admin,open,who}=reviewMode(d.workspace.review_state,d.role,owner);
 const editing=open&&admin;
 // The demo's sample cards have no images; their sketches stand in.
 const cards=[...d.territories].filter(t=>t.has_image||demo).sort(byNumber);
 // In the owner's own check, a comment on a card changed since then is done: it no longer holds back sending.
 const comments=cards.filter(t=>t.review_comment&&!(self&&changedSinceComment(t))).length,checked=cards.filter(checkedCard).length;
 const intro=self?ownerCheckIntro(d.workspace.review_state,cards.length,comments):reviewIntro(who,cards.length);
 const [busy,setBusy]=React.useState(''),[confirm,setConfirm]=React.useState(false),[view,setView]=React.useState<number|null>(null),[naming,setNaming]=React.useState('');
 // Names and landmarks, when the cards were sent with their outlines: only the admin, only while in review.
 const named=useReviewNaming(ws,editing&&!self).data;
 // Who touches whom, so "merge with" offers only neighbours.
 const near=useNeighbours(ws,editing);
 // A comment typed just before "Approve all cards" is saved as the box loses focus: then close the dialog,
 // so the button turns into "Send 1 change" instead of approving the card with a change still asked for.
 React.useEffect(()=>{if(comments)setConfirm(false);},[comments]);
 const act=async(kind:string,fn:()=>Promise<void>,done:string)=>{setBusy(kind);try{await fn();notify(done);await refresh();}catch(e){notify((e as Error).message);}finally{setBusy('');setConfirm(false);}};
 return <div className="stack">
  <div className="tm-heading"><h1>{self?'Your check before the congregation':'Check your territory cards'}</h1></div>
  {!self&&<Progress d={d}/>}
  <section className="tm-raised stack">
   <Status open={open} self={self} cards={cards.length} checked={checked} comments={comments} intro={intro}/>
   <Recheck self={self} state={d.workspace.review_state} busy={busy} onGo={()=>void act('check',()=>api.ownerCheckStart(ws),'Ready for your check again.')}/>
   {editing&&<Finish self={self} comments={comments} busy={busy} onConfirm={()=>setConfirm(true)}
    act={(kind,fn,done)=>void act(kind,()=>fn(ws),done)}/>}
  </section>
  <div className="tm-grid">{cards.map((t,i)=><ReviewCard key={t.id+(t.review_ok_at??'')+t.review_comment} t={t} editable={editing} onView={()=>setView(i)} notify={notify} refresh={refresh} neighbours={near.get(t.number)}
   named={named?.naming.entries.find(e=>e.number===t.number)} onName={named?()=>setNaming(t.number):undefined}/>)}</div>
  {confirm&&<ApproveDialog unchecked={cards.length-checked} cards={cards.length} busy={busy==='approve'} onCancel={()=>setConfirm(false)} onApprove={()=>void act('approve',()=>api.reviewApprove(ws),'All cards approved. Thank you!')}/>}
  {view!==null&&<CardViewer cards={cards} at={view} onAt={setView} onClose={()=>setView(null)} editable={editing} notify={notify} refresh={refresh} near={near}/>}
  {naming&&<SuggestDialog ws={ws} number={naming} onClose={()=>setNaming('')}/>}
 </div>;
}

/** How far the check has got, and what to do next (or, after the admin sent changes, that they are being made). */
function Status({open,self,cards,checked,comments,intro}:{open:boolean;self:boolean;cards:number;checked:number;comments:number;intro:string}){
 if(!open&&!self)return <p role="status">{`Thank you. We have your ${plural(comments,'comment')} and are correcting the cards. We will email you when they are ready to check again.`}</p>;
 return <>{open&&cards>0&&<><p><strong>{`${checked} of ${plural(cards,'card')} checked`}{comments?` · ${plural(comments,'card')} to change`:''}</strong></p>
  <progress max={cards} value={checked+comments} aria-label={'Cards checked'}/></>}
  <p role={open?undefined:'status'}>{intro}</p></>;
}
/** The owner's edits are being made in the generator, whose pushes do not end that state: the owner says when they are done. */
function Recheck({self,state,busy,onGo}:{self:boolean;state:string;busy:string;onGo:()=>void}){
 if(!self||(state!=='fixing'&&state!=='changes'))return null;
 return <div className="actions"><Button className="primary" busy={busy==='check'} disabled={Boolean(busy)} onClick={onGo}><Check/>{'Check the corrected cards'}</Button></div>;
}
type Act=(kind:string,fn:(ws:string)=>Promise<void>,done:string)=>void;
/** One way to finish. The owner's check: apply the edits and check again, or with none send the cards to the congregation.
 * The admin's review: send the changes, or with none approve every card. */
function Finish({self,comments,busy,act,onConfirm}:{self:boolean;comments:number;busy:string;act:Act;onConfirm:()=>void}){
 // Sending reaches other people, so it is held to confirm; applying edits only comes back to the owner.
 const go=(kind:string,fn:(ws:string)=>Promise<void>,done:string,label:string)=>kind==='send'
  ?<HoldButton className="primary" busy={busy===kind} disabled={Boolean(busy)} onConfirm={()=>act(kind,fn,done)}><Send/>{label}</HoldButton>
  :<Button className="primary" busy={busy===kind} disabled={Boolean(busy)} onClick={()=>act(kind,fn,done)}><Send/>{label}</Button>;
 if(self)return <div className="actions">{comments
  ?go('apply',api.ownerCheckFinish,'Edits saved. Fix the cards in the generator, then press "Check the corrected cards".',`Apply ${plural(comments,'edit')}`)
  :go('send',api.reviewSend,'Cards sent. The admin is emailed to check them.','Send to the congregation for review')}</div>;
 return <div className="actions">{comments
  ?go('send',api.reviewSubmit,'Changes sent. We will email you when the cards are corrected.',`Send ${plural(comments,'change')}`)
  :<Button className="primary" disabled={Boolean(busy)} onClick={onConfirm}><CheckCheck/>{'Approve all cards'}</Button>}</div>;
}

function ApproveDialog({unchecked,cards,busy,onCancel,onApprove}:{unchecked:number;cards:number;busy:boolean;onCancel:()=>void;onApprove:()=>void}){
 const [ticked,setTicked]=React.useState<boolean[]>(()=>FINAL_CHECKS.map(()=>false));
 return <Dialog open onClose={onCancel} title={'Approve all cards?'}><div className="tm-dialog stack">
  <p role="alert"><strong>{'Please check very carefully. Once you approve, the cards are final and cannot be changed.'}</strong></p>
  <p>{(unchecked?`${plural(unchecked,'card')} not marked as right yet. `:'')+`This finalises all ${cards} cards. Next, we make the cards for printing and the full map.`}</p>
  {FINAL_CHECKS.map((text,i)=><label className="check" key={text}><input type="checkbox" checked={ticked[i]} disabled={busy}
   onChange={e=>setTicked(all=>all.map((v,j)=>j===i?e.target.checked:v))}/>{text}</label>)}
  <div className="actions"><Button onClick={onCancel}>{'Cancel'}</Button>
   <HoldButton className="primary" busy={busy} disabled={!canApprove(ticked)} onConfirm={onApprove}><CheckCheck/>{'Approve all cards'}</HoldButton></div>
 </div></Dialog>;
}

type CardProps={t:Territory;editable:boolean;onView:()=>void;notify:(m:string)=>void;refresh:Ctx['refresh'];named?:api.NamingEntry;onName?:()=>void;neighbours?:string[]};
function ReviewCard({t,editable,onView,notify,refresh,named,onName,neighbours}:CardProps){
 const changed=changedSinceComment(t);
 // The card itself: its thumbnail, or the full card when no thumbnail was saved.
 const full=useQuery({queryKey:['tm','image',t.id,t.updated_at],enabled:!t.thumb&&t.has_image,queryFn:()=>api.territoryImage(t.id)});
 const src=t.thumb||full.data;
 return <article className="tm-raised tm-card">
  <button type="button" className="tm-thumb" onClick={onView} aria-label={`See card ${t.number} full size`}>
   {src?<img src={src} alt={`Territory card ${t.number}`} width={480} height={320} loading="lazy" decoding="async"/>:<CardPlaceholder number={t.number}/>}<span className="tm-number">{t.number}</span></button>
  <span className="tm-card-body stack"><strong>{t.name}</strong>
   {changed&&<Chip tone="ok">{'Changed since your comment'}</Chip>}
   <Tick t={t} editable={editable} notify={notify} refresh={refresh}/>
   {editable?<Comment t={t} notify={notify} refresh={refresh} neighbours={neighbours}/>
    :t.review_comment&&<p><small className="muted">{'Comment: '}</small>{t.review_comment}</p>}
   {onName&&<Naming named={named} onName={onName}/>}
  </span>
 </article>;
}

/** What should change on a card; saved as the box loses focus. */
/** A neighbour to merge with (owner, 2026-12-17: "if they feel it's small"), then what else should change. */
function Comment({t,notify,refresh,neighbours=[]}:Pick<CardProps,'t'|'notify'|'refresh'|'neighbours'>){
 const first=mergeOf(t.review_comment);
 const [text,setText]=React.useState(first.text),[merge,setMerge]=React.useState(first.with),[saved,setSaved]=React.useState(t.review_comment.trim());
 const save=async(to:string,words:string)=>{const next=withMerge(to,words);if(next===saved)return;try{await api.reviewComment(t.id,next);setSaved(next);await refresh();}catch(e){notify((e as Error).message);}};
 const options=[{value:'',label:'No merge'},...neighbours.map(n=>({value:n,label:`Territory ${n}`}))];
 return <div ref={stretch} className="stack">{neighbours.length>0&&<Combobox label={'Merge with a neighbour (optional)'} value={merge} options={options}
  onChange={v=>{setMerge(v);void save(v,text);}}/>}<Field label={'Comment (optional)'}>{p=><textarea {...p} ref={stretch} className="tm-inset" rows={2} maxLength={1000} placeholder={'What should change on this card?'}
  value={text} onChange={e=>setText(e.target.value)} onBlur={()=>void save(merge,text)}/>}</Field></div>;
}

/** The admin's tick: this card is right. A tick clears the card's comment; a comment clears the tick. */
function Tick({t,editable,notify,refresh,onMarked}:Pick<CardProps,'t'|'editable'|'notify'|'refresh'>&{onMarked?:()=>void}){
 const ok=checkedCard(t),[busy,setBusy]=React.useState(false);
 if(!editable)return ok?<Chip tone="ok">{'Checked'}</Chip>:null;
 const toggle=async()=>{setBusy(true);try{await api.reviewMark(t.id,!ok);await refresh();if(!ok)onMarked?.();}catch(e){notify((e as Error).message);}finally{setBusy(false);}};
 return <Button className={ok?'primary':undefined} busy={busy} aria-pressed={ok} onClick={()=>void toggle()}><Check/>{ok?'Checked':'Mark as right'}</Button>;
}
/** What the admin suggested for the territory's name, and the button to the map. */
function Naming({named,onName}:{named?:api.NamingEntry;onName:()=>void}){
 return <>{named?.submitted&&<p><small className="muted">{'Name you gave: '}</small>{named.locality}{named.points.length>0&&<small className="muted">{` · ${plural(named.points.length,'landmark')}`}</small>}</p>}
  <Button onClick={onName}><MapPin/>{named?.submitted?'Change name and landmarks':'Check name and landmarks'}</Button></>;
}

// The viewer fills the window and its card fits inside it (set here: the stylesheet is at its size budget).
const styled=(css:Partial<CSSStyleDeclaration>)=>(el:HTMLElement|null)=>{if(el)Object.assign(el.style,css);};
const fill=(el:HTMLElement|null)=>{
 const box=el?.closest<HTMLElement>('.dialog'),body=el?.parentElement;
 if(!el||!box||!body)return;
 Object.assign(box.style,{inset:'8px',width:'auto',maxWidth:'none',height:'auto',maxHeight:'none',transform:'none',display:'flex',flexDirection:'column'});
 Object.assign(body.style,{flex:'1',minHeight:'0',overflow:'auto'});
 Object.assign(el.style,{display:'grid',gridTemplateRows:'minmax(0,1fr) auto',gap:'var(--tm-u-12)',height:'100%'});
};
const stage=styled({minHeight:'0',position:'relative',touchAction:'pan-y'});
const fitted=styled({position:'absolute',inset:'0',width:'100%',height:'100%',objectFit:'contain'});
const centred=styled({alignItems:'center'}),topped=styled({alignItems:'flex-start'});
const SWIPE_PX=60;
/** A card's line in the viewer's list: its number, name and how far it is checked. */
const cardOption=(c:Territory,i:number)=>{
 const mark=checkedCard(c)?' · checked':'';
 return {value:String(i),label:`${c.number} · ${c.name}${c.review_comment?' · edit asked':mark}`};
};
type ViewerProps={cards:Territory[];at:number;onAt:(i:number)=>void;onClose:()=>void;editable:boolean;notify:Ctx['notify'];refresh:Ctx['refresh'];near?:Map<string,string[]>};
/** One card at a time, fitted to the window. The arrows, the arrow keys, a swipe or the list move between cards;
 * the check and the comment sit under the card, and "Mark as right" moves on to the next one. */
function CardViewer({cards,at,onAt,onClose,editable,notify,refresh,near}:ViewerProps){
 const t=cards[Math.min(at,cards.length-1)]!,qc=useQueryClient(),swipe=React.useRef<number|null>(null);
 const go=React.useCallback((step:number)=>onAt(Math.min(cards.length-1,Math.max(0,at+step))),[at,cards.length,onAt]);
 const image=useQuery({queryKey:['tm','image',t.id,t.updated_at],queryFn:()=>api.territoryImage(t.id)});
 // The next card loads while this one is checked.
 React.useEffect(()=>{const n=cards[at+1];if(n)void qc.prefetchQuery({queryKey:['tm','image',n.id,n.updated_at],queryFn:()=>api.territoryImage(n.id)});},[at,cards,qc]);
 React.useEffect(()=>{
  const key=(e:KeyboardEvent)=>{if(e.target instanceof Element&&e.target.closest('input,select,textarea,[role=combobox],[role=listbox]'))return;if(e.key==='ArrowRight')go(1);if(e.key==='ArrowLeft')go(-1);};
  window.addEventListener('keydown',key);return()=>window.removeEventListener('keydown',key);
 },[go]);
 const swiped=(x:number)=>{const start=swipe.current;swipe.current=null;if(start!==null&&Math.abs(x-start)>SWIPE_PX)go(x<start?1:-1);};
 return <Dialog open onClose={onClose} title={`Card ${t.number} · ${t.name} (${at+1} of ${cards.length})`}>
  <div className="tm-dialog" ref={fill}>
   <div ref={stage} onPointerDown={e=>{swipe.current=e.clientX;}} onPointerUp={e=>swiped(e.clientX)} onPointerCancel={()=>{swipe.current=null;}}>
    {image.data?<img ref={fitted} src={image.data} alt={`Territory card ${t.number}, ${t.name}`} width={1600} height={1067} draggable={false}/>
     :<p className="muted">{image.isLoading?'Loading the card…':'This card has no image.'}</p>}
   </div>
   <div className="stack">
    <div className="actions" ref={centred}>
     <Button disabled={at===0} onClick={()=>go(-1)} aria-label={'Previous card'}><ChevronLeft/></Button>
     <Combobox label={'Go to card'} value={String(at)} options={cards.map(cardOption)} onChange={v=>onAt(Number(v))}/>
     <Button disabled={at===cards.length-1} onClick={()=>go(1)} aria-label={'Next card'}><ChevronRight/></Button>
    </div>
    {editable&&<div className="actions" ref={topped}><Tick t={t} editable notify={notify} refresh={refresh} onMarked={()=>go(1)}/><Comment key={t.id} t={t} notify={notify} refresh={refresh} neighbours={near?.get(t.number)}/></div>}
   </div>
  </div>
 </Dialog>;
}

/** A card image (data URL) as JPEG or PNG bytes, with its size in pixels. */
async function encode(src:string,type:'image/jpeg'|'image/png'){
 const img=new Image();img.src=src;await img.decode();
 const c=document.createElement('canvas');c.width=img.naturalWidth;c.height=img.naturalHeight;
 const g=c.getContext('2d')!;if(type==='image/jpeg'){g.fillStyle='white';g.fillRect(0,0,c.width,c.height);}g.drawImage(img,0,0);
 const blob=await new Promise<Blob|null>(done=>c.toBlob(done,type,JPEG_Q));
 if(!blob)throw Error('This browser could not convert the card image.');
 return {bytes:new Uint8Array(await blob.arrayBuffer()),w:c.width,h:c.height};
}
const fileName=(text:string)=>safeFileName(text,NAME_MAX);

/** Every card at once: one PDF (one card per page) or the images in a ZIP file. */
function CardDownloads({d,notify}:{d:WorkspaceData;notify:(m:string)=>void}){
 // The demo's sample cards have no images; their sketches stand in.
 const cards=[...d.territories].filter(t=>t.has_image||demo).sort(byNumber);
 const [progress,setProgress]=React.useState('');
 if(!cards.length)return null;
 const base=fileName(d.workspace.name);
 const each=async(type:'image/jpeg'|'image/png')=>{
  const out:{t:Territory;bytes:Uint8Array;w:number;h:number}[]=[];
  for(const [i,t] of cards.entries()){
   setProgress(`Preparing card ${i+1} of ${cards.length}…`);
   const src=await api.territoryImage(t.id);
   if(src)out.push({t,...await encode(src,type)});
  }
  return out;
 };
 const run=async(kind:'pdf'|'jpg'|'png')=>{try{let saved=0;
  if(kind==='pdf'){
   const [{PDFDocument},items]=await Promise.all([import('pdf-lib'),each('image/jpeg')]);saved=items.length;
   if(!saved)throw Error('No card images were found.');
   setProgress('Making the PDF…');
   const pdf=await PDFDocument.create();pdf.setTitle(`${d.workspace.name} territory cards`);
   for(const x of items){const img=await pdf.embedJpg(x.bytes),w=x.w/PDF_DPI*PT_PER_IN,h=x.h/PDF_DPI*PT_PER_IN;pdf.addPage([w,h]).drawImage(img,{x:0,y:0,width:w,height:h});}
   download(new Blob([(await pdf.save()).slice()],{type:'application/pdf'}),`${base}-territory-cards.pdf`);
  }else{
   const type=kind==='jpg'?'image/jpeg':'image/png';
   const [{zipSync},items]=await Promise.all([import('fflate'),each(type)]);saved=items.length;
   if(!saved)throw Error('No card images were found.');
   setProgress('Making the ZIP file…');
   const files=Object.fromEntries(items.map(x=>[`${fileName(`territory-${x.t.number}-${x.t.name}`)}.${kind}`,x.bytes]));
   download(new Blob([new Uint8Array(zipSync(files,{level:0}))],{type:'application/zip'}),`${base}-territory-cards-${kind}.zip`);
  }
  notify(`${plural(saved,'card')} downloaded.`);
 }catch(e){notify((e as Error).message);}finally{setProgress('');}};
 return <section className="tm-raised stack" aria-labelledby="tm-all-cards">
  <h2 id="tm-all-cards">{'Download all cards'}</h2>
  <p className="muted">{`All ${cards.length} Territory Map Cards, ready to print or share.`}</p>
  <div className="actions">
   <Button className="primary" disabled={Boolean(progress)} onClick={()=>void run('pdf')}><FileText/>{'One PDF'}</Button>
   <Button disabled={Boolean(progress)} onClick={()=>void run('jpg')}><Download/>{'JPEG images (ZIP)'}</Button>
   <Button disabled={Boolean(progress)} onClick={()=>void run('png')}><Download/>{'PNG images (ZIP)'}</Button>
  </div>
  {progress&&<p className="muted" aria-live="polite">{progress}</p>}
 </section>;
}

/** Dashboard panels for a request's workspace: milestones until ready, the full map, and every card at once. */
export function ReadyPanels({d,notify}:{d:WorkspaceData;notify:(m:string)=>void}){
 const stage=d.workspace.stage;
 return <>{stage!==null&&stage<LAST_STAGE&&<Progress d={d}/>}<FullMap d={d}/><CardDownloads d={d} notify={notify}/></>;
}

/** The full map and the congregation's Google Drive folder (cards, boundary, guide), once we share them. */
function FullMap({d}:{d:WorkspaceData}){
 const {full_map_url:map,drive_url:folder,full_map_at:at,review_state:state}=d.workspace;
 if(!map&&!folder&&state!=='approved')return null;
 return <section className="tm-raised stack" aria-labelledby="tm-full-map">
  <h2 id="tm-full-map">{'Full map and files'}</h2>
  <p className="muted">{map&&at?`The full map is ready since ${new Date(at).toLocaleDateString(undefined,{day:'numeric',month:'short',year:'numeric'})}.`:'We are making the full map of every territory. We will email you when it is ready.'}</p>
  <div className="actions">
   {map&&<a className="button primary" href={map} target="_blank" rel="noopener noreferrer"><MapIcon/>{'Open the full map'}</a>}
   {folder&&<a className="button" href={folder} target="_blank" rel="noopener noreferrer"><FolderOpen/>{'Open all files in Google Drive'}</a>}
  </div>
 </section>;
}
