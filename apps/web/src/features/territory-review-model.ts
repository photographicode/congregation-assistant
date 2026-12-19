// Decisions behind the card review screen and the request's progress, kept apart from the screen so they are tested.
import {MILESTONES,type Territory} from './territory-model';

const LAST=MILESTONES.length-1;
export type MilestoneState='done'|'now'|'next';
/** Where a milestone stands for a request at `stage`; the last stage marks every milestone done. */
export function milestoneState(i:number,stage:number):MilestoneState{
 if(i<stage||stage===LAST)return 'done';
 return i===stage?'now':'next';
}
/** The line under the milestones. */
export function progressNote(stage:number,review:string){
 if(stage===LAST)return 'Everything is ready. Download the cards and the full map below.';
 if(review==='approved')return 'You approved the cards. We are making the full map, and will email you when it is ready.';
 return 'We email you at each step.';
}
/** Who is looking at cards in review: the congregation's admin decides; owners and viewers only look. */
export function reviewer(role:string,owner:boolean):'admin'|'owner'|'viewer'{
 if(owner)return 'owner';
 return role==='admin'?'admin':'viewer';
}
export function reviewIntro(who:'admin'|'owner'|'viewer',cards:number){
 if(who==='admin')return `Check each of the ${cards} cards: tap it to see it full size. If it is right, press "Mark as right". If not, write what should change, or fix its name and landmarks on the map. Then press the button above.`;
 if(who==='owner')return 'Waiting for the congregation’s admin to check these cards. You see their comments here as they write them.';
 return 'The admin is checking these cards. You can look at them; only an admin can comment or approve.';
}
/** Who may do what on the review screen. During the owner's own check (state owner) the owner ticks and writes
 * edits; during the congregation's review (state review) only its admin does: owners and viewers just look. */
export function reviewMode(state:string,role:string,owner:boolean){
 // The owner's own screen also after the congregation asked for changes: the owner makes them, then checks again.
 const self=owner&&(state==='owner'||state==='fixing'||state==='changes'),who=reviewer(role,owner);
 const open=state==='review'||(self&&state==='owner');
 return {self,who,open,admin:who==='admin'||(self&&state==='owner')};
}
/** The workspace opens on the review screen: during the congregation's review, and for owners during their own check. */
export const showsReview=(state:string,owner:boolean)=>['review','changes'].includes(state)||(owner&&['owner','fixing'].includes(state));
/** The owner's own check before the congregation sees the cards: what the screen says. */
export function ownerCheckIntro(state:string,cards:number,edits:number){
 if(state==='changes')return `The congregation asked for ${plural(edits,'change')}: see the comments under the cards. The names and landmarks the admin fixed are already on them. Make the changes in the generator ("Edit in generator" above), then press "Check the corrected cards".`;
 if(state==='fixing')return 'Your edits are being applied in the generator: "Edit in generator" above lists your notes on its Review step, and changed cards come back here by themselves. When every edit is done, press "Check the corrected cards".';
 return `Check each of the ${cards} cards and their landmarks: tap a card to see it full size. Press "Mark as right", or write the edit under it. `+
  (edits?`Then press "Apply ${plural(edits,'edit')}".`:'When every card is right, send them to the congregation.');
}
/** What the admin must confirm before approving: approval is final, so every box must be ticked. */
export const FINAL_CHECKS=[
 'I checked every card thoroughly: each border, territory name and landmark.',
 'I went through the cards with the territory overseer, and they agree.',
 'I understand that once I approve, the cards are final: no further edits can be made.',
] as const;
/** Approve only with every final check ticked. */
export const canApprove=(ticked:readonly boolean[])=>ticked.length===FINAL_CHECKS.length&&ticked.every(Boolean);
export const plural=(n:number,word:string)=>`${n} ${word}${n===1?'':'s'}`;
/** The card was saved again after the admin commented on it. */
export const changedSinceComment=(t:Pick<Territory,'review_comment_at'|'updated_at'>)=>Boolean(t.review_comment_at&&t.updated_at>t.review_comment_at);
/** The admin ticked the card as right, and it was not saved again since. */
export const checkedCard=(t:Pick<Territory,'review_ok_at'|'updated_at'>)=>Boolean(t.review_ok_at&&t.updated_at<=t.review_ok_at);
/** A file name from free text: letters, digits and dashes only, never empty. */
export function safeFileName(text:string,max:number,fallback='territories'){
 return text.replace(/[^\w-]+/g,'-').replace(/^-+|-+$/g,'').slice(0,max)||fallback;
}
/** A workspace or request label that names the generator's congregation ("Vadassery" matches "Vadassery Congregation (new …)"). */
export function sameCongregation(label:string,congregation:string){
 const core=(x:string)=>x.toLowerCase().replace(/\(.*\)/g,'').replace(/congregation/g,'').replace(/\s+/g,' ').trim();
 const a=core(label),b=core(congregation);
 return Boolean(a&&b)&&(a===b||a.startsWith(b+' ')||b.startsWith(a+' '));
}

/** A suggested merge rides at the start of a card's comment, so it needs no column of its own. */
const MERGE=/^Merge with territory (\S+)\.\s*/;
/** The neighbour a comment asks to merge with ('' for none) and the rest of the comment. */
export function mergeOf(comment:string){const m=MERGE.exec(comment);return {with:m?.[1]??'',text:m?comment.slice(m[0].length):comment};}
/** The comment saved for a merge choice and the reviewer's own words. */
export const withMerge=(to:string,text:string)=>(to?`Merge with territory ${to}. `:'')+text.trim();

/** Corner points are compared to 6 decimals of a degree, about 10 cm. */
const DIGITS=6;
/** Which territories touch: outlines that share two or more corner points (the generator cuts both along one road). */
export function neighboursOf(outlines:{number:string;boundary:unknown}[]){
 const points=(g:unknown,out:Set<string>)=>{
  if(Array.isArray(g)&&typeof g[0]==='number'&&typeof g[1]==='number')out.add(`${g[0].toFixed(DIGITS)},${g[1].toFixed(DIGITS)}`);
  else if(Array.isArray(g))for(const x of g)points(x,out);
  else if(g&&typeof g==='object'&&'coordinates' in g)points((g as {coordinates:unknown}).coordinates,out);
  return out;
 };
 const sets=outlines.map(o=>points(o.boundary,new Set()));
 const near=new Map<string,string[]>(outlines.map(o=>[o.number,[]]));
 outlines.forEach((a,i)=>outlines.slice(i+1).forEach((b,k)=>{
  let shared=0;
  for(const p of sets[i]!)if(sets[i+1+k]!.has(p)&&++shared>=2)break;
  if(shared>=2){near.get(a.number)!.push(b.number);near.get(b.number)!.push(a.number);}
 }));
 for(const list of near.values())list.sort((x,y)=>x.localeCompare(y,undefined,{numeric:true}));
 return near;
}
