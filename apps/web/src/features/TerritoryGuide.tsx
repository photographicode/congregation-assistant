// ?territory-guide : how a congregation uses its territory workspace (2026-12-17). Public, no sign-in needed.
import React from 'react';
import {Map as MapIcon} from 'lucide-react';
import {useTerritoryTheme} from './territory-prefs';
import {territoryUrl} from './territory-site';
import {Donate} from './TerritorySupport';
import './territory.css';

const SECTIONS:{title:string;steps:string[]}[]=[
 {title:'1. Create your workspace',steps:[
  'Open the territory site and choose Create a free workspace. Sign in with Google.',
  'Enter your name and phone number, then the congregation’s name and email address. The congregation’s account is the main admin; your account handles the workspace with it.',
  'Check the summary, then press and hold Create workspace until the bar fills.']},
 {title:'2. Add your territories',steps:[
  'Own maps: on Territories, choose Add territory. Enter the number and name, and upload a photo or scan of the map.',
  'No maps yet: choose Send your boundary and attach the congregation boundary as a KML file. We split it along roads and make the cards. You check every card, with the territory overseer, before they are final.']},
 {title:'3. Give out and take back territories',steps:[
  'Open a territory and choose Assign: enter the publisher and the date. The due date is set for you.',
  'Share the card: Share link sends the map and notes to the publisher for reference. The card stays assigned in the workspace.',
  'When the territory is worked, choose Return. The S-13 record fills itself; export it from Territories.']},
 {title:'4. Field notes from publishers',steps:[
  'On a shared card, a publisher can add a note about a house: do not call, a language spoken, or another note.',
  'Notes wait for an admin. Approve or edit them under Issues; only approved notes show on the card for the next publisher.']},
 {title:'5. Dashboard and people',steps:[
  'Admins see the dashboard: where each territory is, coverage this service year, field notes and each publisher’s record.',
  'Under Settings, add other admins and viewers by their Google account email. Viewers can only look.',
  'Deleting anything asks you to press and hold, so nothing is lost by a slip.']},
 {title:'6. Help and feedback',steps:[
  'Under Settings, write feedback or a problem you found; it reaches us by email.',
  'Questions: support@congregationassistant.com.']},
];

export function TerritoryGuide(){
 useTerritoryTheme();
 React.useEffect(()=>{document.title='Guide · Territories · Congregation Assistant';},[]);
 return <main className="tm tm-center"><article className="tm-raised tm-guide stack">
  <span className="tm-mark"><MapIcon/></span>
  <h1>{'How to use the territory workspace'}</h1>
  <p>{'A free place to keep territory cards, give them out and take them back, keep the S-13 record and share each map with the publisher who has it.'}</p>
  {SECTIONS.map(s=><section key={s.title} className="stack"><h2>{s.title}</h2><ol>{s.steps.map(t=><li key={t}>{t}</li>)}</ol></section>)}
  <div className="actions"><a className="button primary" href={territoryUrl()}>{'Open the territory site'}</a><a className="button" href={territoryUrl('territory&demo')}>{'Try the demo'}</a></div>
  <Donate/>
 </article></main>;
}
