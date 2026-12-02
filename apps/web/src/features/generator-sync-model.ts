// Pure choices for the generator import page and the owner's map jobs, kept apart so they can be tested.
import {sameCongregation} from './territory-review-model';

type Target={value:string;label:string};
type Sent={request?:string|undefined;congregation:string};

/** The request the generator opened from comes first; else one whose name matches. */
export const firstRequest=(open:{id:string;congregation_name:string}[],data:Sent)=>
 open.find(r=>r.id===data.request)?.id??open.find(r=>data.congregation&&r.congregation_name.toLowerCase().includes(data.congregation.toLowerCase()))?.id??'';
// No silent fallback: saving overwrites territories by number, so a wrong default would overwrite another congregation.
const pick=(targets:Target[],congregation:string)=>targets.find(t=>sameCongregation(t.label,congregation))?.value??(targets.length===1?targets[0]?.value??'':'');
/** The workspace (or new-workspace request) of the request the generator opened from, if it is a target. */
const ofRequest=(targets:Target[],made:{id:string;request_id:string|null}[],data:Sent)=>!data.request?undefined:
 ['w:'+(made.find(w=>w.request_id===data.request)?.id??''),'r:'+data.request].find(v=>targets.some(t=>t.value===v));
/** Where to save by default: the request's workspace, else the one named like the congregation, else the only one. */
export const defaultTarget=(targets:Target[],made:{id:string;request_id:string|null}[],data:Sent)=>ofRequest(targets,made,data)??pick(targets,data.congregation);

type Job={state:string;progress:string;made:number;stale:boolean}|null|undefined;
/** A job still being worked on by the computer (a silent one no longer counts, so it can be started again). */
export const mapJobOpen=(j:Job)=>Boolean(j&&['queued','running'].includes(j.state)&&!j.stale);
export const mapJobText=(j:NonNullable<Job>)=>j.stale?'Your computer has not reported for 10 minutes. Check that it is on and the map runner is running, then press Make missing maps again.'
 :`${j.progress}${j.made?` · ${j.made} with map links`:''}`;
