import {describe,expect,it} from 'vitest';
import {mergeOf,neighboursOf,withMerge} from '../../apps/web/src/features/territory-review-model';

const square=(x:number,y:number)=>({type:'Polygon',coordinates:[[[x,y],[x+1,y],[x+1,y+1],[x,y+1],[x,y]]]});
describe('merge with a neighbour',()=>{
 it('finds the territories that share a border, not those touching at one corner',()=>{
  const near=neighboursOf([{number:'1',boundary:square(0,0)},{number:'2',boundary:square(1,0)},{number:'10',boundary:square(1,1)},{number:'3',boundary:square(5,5)}]);
  expect(near.get('1')).toEqual(['2']);
  expect(near.get('2')).toEqual(['1','10']);
  expect(near.get('3')).toEqual([]);
 });
 it('keeps the merge at the start of the comment and reads it back',()=>{
  expect(withMerge('12','  too small ')).toBe('Merge with territory 12. too small');
  expect(withMerge('','fix the corner')).toBe('fix the corner');
  expect(mergeOf('Merge with territory 12. too small')).toEqual({with:'12',text:'too small'});
  expect(mergeOf('fix the corner')).toEqual({with:'',text:'fix the corner'});
 });
});
