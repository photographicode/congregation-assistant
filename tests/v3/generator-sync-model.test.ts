import {describe,expect,it} from 'vitest';
import {defaultTarget,firstRequest,mapJobOpen,mapJobText} from '../../apps/web/src/features/generator-sync-model';

const open=[{id:'r1',congregation_name:'Fictional Hillside'},{id:'r2',congregation_name:'Fictional Riverside'}];
const targets=[{value:'w:ws1',label:'Fictional Hillside'},{value:'w:ws2',label:'Fictional Riverside'},{value:'r:r3',label:'Fictional Lakeside (new workspace for this request)'}];
const made=[{id:'ws2',request_id:'r2'}];

describe('generator import choices',()=>{
 it('picks the request the generator opened from, then a matching name',()=>{
  expect(firstRequest(open,{request:'r2',congregation:'Fictional Hillside'})).toBe('r2');
  expect(firstRequest(open,{congregation:'hillside'})).toBe('r1');
  expect(firstRequest(open,{request:'gone',congregation:''})).toBe('');
 });
 it('saves into the request workspace, else a same-named one, never a guess',()=>{
  expect(defaultTarget(targets,made,{request:'r2',congregation:'Fictional Hillside'})).toBe('w:ws2');
  expect(defaultTarget(targets,made,{request:'r3',congregation:''})).toBe('r:r3');
  expect(defaultTarget(targets,made,{congregation:'Fictional Hillside'})).toBe('w:ws1');
  expect(defaultTarget(targets,made,{request:'unknown',congregation:'Nowhere'})).toBe('');
  expect(defaultTarget([targets[0]!],[],{congregation:'Nowhere'})).toBe('w:ws1');
 });
});

describe('map job status',()=>{
 const job={state:'running',progress:'3 of 5 made.',made:3,stale:false};
 it('is open while queued or running and reporting',()=>{
  expect(mapJobOpen(job)).toBe(true);
  expect(mapJobOpen({...job,state:'queued'})).toBe(true);
  expect(mapJobOpen({...job,stale:true})).toBe(false);
  expect(mapJobOpen({...job,state:'done'})).toBe(false);
  expect(mapJobOpen(null)).toBe(false);
 });
 it('says what the computer reported, or that it went quiet',()=>{
  expect(mapJobText(job)).toBe('3 of 5 made. · 3 with map links');
  expect(mapJobText({...job,made:0})).toBe('3 of 5 made.');
  expect(mapJobText({...job,stale:true})).toMatch(/not reported for 10 minutes/);
 });
});
