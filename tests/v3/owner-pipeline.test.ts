import {describe,expect,it} from 'vitest';
import {pipeline} from '../../apps/web/src/features/owner-pipeline';
import type {HelpRequest,RequestWorkspace} from '../../apps/web/src/features/territory-api';

const req=(id:string,status:HelpRequest['status'],day:number):HelpRequest=>({id,contact_name:'A',contact_email:'a@example.invalid',congregation_name:'C'+id,phone:null,
 details:'details here',status,owner_note:null,created_at:`2026-12-${String(day).padStart(2,'0')}T10:00:00Z`,stage:1,track_token:null,files:[]});
const ws=(request_id:string,review_state:RequestWorkspace['review_state'],cards=40,links=false):RequestWorkspace=>({id:'ws'+request_id,request_id,review_state,review_round:1,cards,comments:2,
 drive_url:links?'https://drive.example.invalid':null,full_map_url:links?'https://map.example.invalid':null,full_map_name:null,full_map_at:null});

describe('owner pipeline',()=>{
 it('places each request on its step, newest first, and drops declined ones',()=>{
  const items=pipeline([req('1','in_progress',1),req('2','in_progress',2),req('3','in_progress',3),req('4','done',4),req('5','declined',5),req('6','in_progress',6)],
   [ws('2','owner'),ws('3','review'),ws('4','approved',40,true),ws('6','none',0)]);
  expect(items.map(i=>[i.id,i.step])).toEqual([['6','drawing'],['4','done'],['3','congregation'],['2','check'],['1','drawing']]);
  expect(items.find(i=>i.id==='1')?.state).toBe('No workspace yet');
  expect(items.find(i=>i.id==='6')?.state).toBe('Waiting for the automatic draft');
  expect(items.find(i=>i.id==='4')?.state).toBe('Approved');
 });
 it('offers Start your check only for unchecked cards, and asks for links after approval',()=>{
  const [none,changes,approved]=pipeline([req('1','in_progress',3),req('2','in_progress',2),req('3','done',1)],[ws('1','none'),ws('2','changes'),ws('3','approved')]);
  expect([none.startCheck,changes.startCheck,approved.startCheck]).toEqual([true,false,false]);
  expect(changes.step).toBe('check');
  expect(approved.state).toBe('Approved. Add the Drive folder and the full map.');
 });
});
