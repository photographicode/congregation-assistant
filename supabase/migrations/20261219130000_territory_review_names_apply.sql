-- The admin's own names and landmarks reach the cards (2026-12-19, found while testing a guest request end to end).
-- On the review link the admin can rename a territory and move, rename or delete its landmarks ("Check name and landmarks").
-- Those edits stayed in territory_naming_entries: "Edit in generator" did not get them, and after approval the generator
-- could not even push the new name. Now, when the admin sends changes or approves, each card they submitted takes its
-- locality as the card name and its landmarks as the card's landmarks; the generator redraws those cards on its next open.
-- The emails to the owner name the real buttons. Down: 20261219130000_territory_review_names_apply.down.sql.

create or replace function ca_private.tm_apply_review_naming() returns trigger language plpgsql security definer set search_path='' as $$
declare nid uuid;
begin
 if old.review_state<>'review' or new.review_state not in('changes','approved') then return new; end if;
 select id into nid from ca_private.territory_naming where workspace_id=new.id order by created_at desc limit 1;
 if nid is null then return new; end if;
 update public.tm_territories t set name=left(trim(e.locality),150),updated_at=now()
  from ca_private.territory_naming_entries e
  where e.naming_id=nid and e.number=t.number and t.workspace_id=new.id and e.submitted_at is not null
   and trim(e.locality)<>'' and t.name is distinct from left(trim(e.locality),150);
 insert into ca_private.tm_map_points(workspace_id,number,points)
  select new.id,e.number,e.points from ca_private.territory_naming_entries e
  where e.naming_id=nid and e.submitted_at is not null and jsonb_array_length(e.points)>0
   and exists(select 1 from public.tm_territories t where t.workspace_id=new.id and t.number=e.number)
  on conflict(workspace_id,number) do update set points=excluded.points,updated_at=now()
   where ca_private.tm_map_points.points is distinct from excluded.points;
 return new;
end $$;
revoke all on function ca_private.tm_apply_review_naming() from public,anon,authenticated;
drop trigger if exists apply_review_naming on public.tm_workspaces;
create trigger apply_review_naming after update of review_state on public.tm_workspaces for each row execute function ca_private.tm_apply_review_naming();

create or replace function ca_private.tm_review_submit_do(p_ws uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare w public.tm_workspaces;n integer;list text;
begin
 select count(*),string_agg(number||': '||review_comment,chr(10) order by number) into n,list from public.tm_territories where workspace_id=p_ws and review_comment<>'';
 if n=0 then raise exception 'Write a comment on the cards that need a change, or approve all cards'; end if;
 update public.tm_workspaces set review_state='changes' where id=p_ws and review_state='review' returning * into w;
 if w.id is null then raise exception 'These cards are not open for review right now'; end if;
 perform ca_private.tm_owner_mail('tm-review-changes:'||p_ws||':'||w.review_round,'Card changes asked · '||w.name,
  w.name||' asked for changes on '||n||' card(s), round '||w.review_round||':'||chr(10)||chr(10)||left(list,6000)||chr(10)||chr(10)||
  'Open the workspace and press "Edit in generator": the comments are on its Review step, and the names and landmarks the admin fixed are already on the cards. When the cards are fixed, press "Check the corrected cards", then send them again. The admin keeps the same review link.'||chr(10)||ca_private.tm_ws_link(p_ws));
 return jsonb_build_object('review_state',w.review_state,'comments',n);
end $$;

create or replace function ca_private.tm_review_approve_do(p_ws uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare w public.tm_workspaces;
begin
 if exists(select 1 from public.tm_territories where workspace_id=p_ws and review_comment<>'') then
  raise exception 'Some cards still have a change written on them. Send the changes, or clear those comments first.';
 end if;
 update public.tm_workspaces set review_state='approved',approved_at=now() where id=p_ws and review_state='review' returning * into w;
 if w.id is null then raise exception 'These cards are not open for review right now'; end if;
 if w.request_id is not null then update ca_private.territory_requests set stage=greatest(stage,3),status=status,updated_at=now() where id=w.request_id and status<>'declined'; end if;
 perform ca_private.tm_owner_mail('tm-review-approved:'||p_ws,'Cards approved · '||w.name,
  w.name||' approved all their territory cards. The names and landmarks the admin fixed are now on the cards: press "Edit in generator" in the workspace once, so their pictures are redrawn and sent. Next: the full map. Upload it in Requests when it is ready; that marks the request ready for use and emails them.'||chr(10)||ca_private.tm_ws_link(p_ws));
 return jsonb_build_object('review_state',w.review_state);
end $$;
