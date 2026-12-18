// The owner's Today board: every request placed on its step of the workflow, with the one next action.
// Pure, so it is tested without a browser.
import type {HelpRequest,RequestWorkspace} from './territory-api';

export type Step='drawing'|'check'|'congregation'|'done';
export const STEPS:{id:Step;label:string;hint:string}[]=[
 {id:'drawing',label:'Being drawn',hint:'Requests are accepted on arrival. The automatic draft splits the boundary and makes the cards.'},
 {id:'check',label:'Your check',hint:'Check every card and its landmarks, then send them to the congregation.'},
 {id:'congregation',label:'With the congregation',hint:'The admin checks the cards with the territory overseer, then approves.'},
 {id:'done',label:'Approved',hint:'Final cards. Add the Drive folder and the full map.'},
];
export type PipelineItem={id:string;congregation:string;contact:string;created:string;step:Step;state:string;ws:string|null;cards:number;comments:number;startCheck:boolean};

const STATE:Record<RequestWorkspace['review_state'],[Step,string]>={
 none:['check','Cards ready. Start your check.'],
 owner:['check','Waiting for your check'],
 fixing:['check','Your edits are being applied'],
 changes:['check','The admin asked for changes'],
 review:['congregation','Waiting for the admin'],
 approved:['done','Approved'],
};
const place=(w:RequestWorkspace|undefined):[Step,string]=>{
 if(!w||!w.cards)return ['drawing',w?'Waiting for the automatic draft':'No workspace yet'];
 const [step,state]=STATE[w.review_state];
 return [step,step==='done'&&!(w.drive_url&&w.full_map_url)?'Approved. Add the Drive folder and the full map.':state];
};
/** Declined requests leave the board; a request whose workspace has no cards yet is still being drawn. */
export function pipeline(requests:HelpRequest[],workspaces:RequestWorkspace[]):PipelineItem[]{
 return requests.filter(r=>r.status!=='declined').map(r=>{
  const w=workspaces.find(x=>x.request_id===r.id),[step,state]=place(w);
  return {id:r.id,congregation:r.congregation_name,contact:r.contact_name,created:r.created_at,step,state,ws:w?.id??null,cards:w?.cards??0,comments:w?.comments??0,startCheck:w?.review_state==='none'&&w.cards>0};
 }).sort((a,b)=>b.created.localeCompare(a.created));
}
