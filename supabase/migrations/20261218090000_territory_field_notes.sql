-- Field notes, 2026-12-17 (owner request): publishers suggest, the admin decides what stays on the card.
-- 1. A new note kind, 'do_not_call', beside 'issue' (free text) and 'language'.
-- 2. approved_at: a new note waits for an admin. Only approved notes show on a shared card.
--    Every note that exists before this migration is marked approved, so live cards keep what they show now.
-- 3. tm_review_report: an admin edits a note and approves it (or takes the approval back).
-- Function bodies start from the live definitions read with pg_get_functiondef on 2026-12-17.
-- Down path: 20261218090000_territory_field_notes.down.sql. Safe to re-run: the backfill runs only before
-- tm_review_report exists, so a re-run never approves notes that are waiting.

do $$ begin
 if not exists(select 1 from information_schema.columns where table_schema='public' and table_name='tm_reports' and column_name='approved_at') then
  alter table public.tm_reports add column approved_at timestamptz;
  update public.tm_reports set approved_at=created_at;
 end if;
end $$;
alter table public.tm_reports drop constraint if exists tm_reports_kind_check;
alter table public.tm_reports add constraint tm_reports_kind_check check(kind in('issue','language','do_not_call'));

create or replace function public.tm_public_territory(p_token text) returns jsonb language plpgsql security definer set search_path='' as $$
declare t public.tm_territories;w public.tm_workspaces;
begin
 perform ca_private.rate_guard('tm_public_territory',p_token,120,300,60);
 select * into t from public.tm_territories where share_token=p_token;
 if t.id is null then raise exception 'This territory link is not valid any more. Ask the territory servant for a new one.'; end if;
 select * into w from public.tm_workspaces where id=t.workspace_id;
 return jsonb_build_object('id',t.id,'number',t.number,'name',t.name,'notes',t.notes,'image',t.image,'map_url',t.map_url,
  'workspace',w.name,'report_mode',w.report_mode,'languages',to_jsonb(w.languages),
  'reports',(select coalesce(jsonb_agg(jsonb_build_object('kind',kind,'language',language,'household',household,'details',details,'lat',lat,'lng',lng,'created_at',created_at) order by created_at desc),'[]'::jsonb)
   from public.tm_reports where territory_id=t.id and approved_at is not null and (resolved_at is null or kind in('language','do_not_call'))));
end $$;

create or replace function public.tm_submit_report_v2(p_token text,p_territory uuid,p_kind text,p_language text,p_household text,p_details text,p_reporter text,p_lat double precision,p_lng double precision,p_accuracy real,p_website text default '') returns jsonb language plpgsql security definer set search_path='' as $$
declare home uuid;ws public.tm_workspaces;t uuid;d text=trim(coalesce(p_details,''));lang text=nullif(trim(coalesce(p_language,'')),'');k text=coalesce(p_kind,'issue');
begin
 if coalesce(p_website,'')<>'' then raise exception 'Report could not be sent'; end if;
 perform ca_private.rate_guard('tm_submit_report',p_token,30,20,3600);
 select id into home from public.tm_territories where share_token=p_token;
 if home is not null then select w.* into ws from public.tm_workspaces w join public.tm_territories tt on tt.workspace_id=w.id where tt.id=home;
 else
  select * into ws from public.tm_workspaces where report_token=p_token;
  if ws.id is not null and p_territory is not null then select id into home from public.tm_territories where id=p_territory and workspace_id=ws.id; end if;
 end if;
 if ws.id is null then raise exception 'This link is not valid any more. Ask the territory servant for a new one.'; end if;
 if (p_lat is null)<>(p_lng is null) then raise exception 'Location is incomplete. Get the location again.'; end if;
 if p_lat is not null then select id into t from public.tm_territories where workspace_id=ws.id and boundary is not null and ca_private.tm_contains(boundary,p_lng,p_lat) order by id=home desc limit 1; end if;
 t=coalesce(t,home);
 if t is null then raise exception 'Choose the territory, or get your location while you are inside it.'; end if;
 if k='language' then
  if ws.report_mode<>'issues_language' then raise exception 'Language search is not turned on for this congregation.'; end if;
  if lang is null or not lang=any(ws.languages) then raise exception 'Choose a language from the list.'; end if;
  if d='' then d='Speaks '||lang; end if;
 elsif k='do_not_call' then lang=null; if d='' then d='Asked not to be visited'; end if;
 elsif k<>'issue' then raise exception 'Choose an issue, do not call or a language';
 else lang=null; end if;
 if length(d) not between 3 and 2000 or length(coalesce(p_household,''))>150 or length(coalesce(p_reporter,''))>120 then raise exception 'Describe it in 3 to 2000 characters'; end if;
 if (select count(*) from public.tm_reports where territory_id=t and resolved_at is null)>=300 then raise exception 'This territory has many open reports. Ask the territory servant to review them first.'; end if;
 insert into public.tm_reports(territory_id,kind,language,household,details,reporter,lat,lng,accuracy)
 values(t,k,lang,trim(coalesce(p_household,'')),d,trim(coalesce(p_reporter,'')),p_lat,p_lng,p_accuracy);
 return (select jsonb_build_object('received',true,'number',number,'name',name,'moved',t is distinct from home) from public.tm_territories where id=t);
end $$;

create or replace function public.tm_workspace_data(p_ws uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 perform ca_private.tm_need_read(p_ws);
 return jsonb_build_object(
  'workspace',(select jsonb_build_object('id',w.id,'name',w.name,'due_days',w.due_days,'recent_days',w.recent_days,'report_token',w.report_token,'report_mode',w.report_mode,'languages',to_jsonb(w.languages),
   'review_state',w.review_state,'review_round',w.review_round,'review_sent_at',w.review_sent_at,'approved_at',w.approved_at,
   'drive_url',w.drive_url,'full_map_url',w.full_map_url,'full_map_name',w.full_map_name,'full_map_at',w.full_map_at,
   'stage',(select r.stage from ca_private.territory_requests r where r.id=w.request_id)) from public.tm_workspaces w where w.id=p_ws),
  'role',ca_private.tm_role(p_ws),
  'members',(select coalesce(jsonb_agg(jsonb_build_object('email',email,'role',role) order by role,email),'[]'::jsonb) from public.tm_members where workspace_id=p_ws),
  'territories',(select coalesce(jsonb_agg(jsonb_build_object('id',id,'number',number,'name',name,'notes',notes,'thumb',thumb,'has_image',image is not null,'has_boundary',boundary is not null,'map_url',map_url,'share_token',share_token,'updated_at',updated_at,
   'review_comment',review_comment,'review_comment_at',review_comment_at,'review_ok_at',review_ok_at)),'[]'::jsonb) from public.tm_territories where workspace_id=p_ws),
  'assignments',(select coalesce(jsonb_agg(jsonb_build_object('id',a.id,'territory_id',a.territory_id,'publisher',a.publisher,'taken_on',a.taken_on,'due_on',a.due_on,'returned_on',a.returned_on) order by a.taken_on desc),'[]'::jsonb) from public.tm_assignments a join public.tm_territories t on t.id=a.territory_id where t.workspace_id=p_ws),
  'reports',(select coalesce(jsonb_agg(jsonb_build_object('id',r.id,'territory_id',r.territory_id,'kind',r.kind,'language',r.language,'household',r.household,'details',r.details,'reporter',r.reporter,'lat',r.lat,'lng',r.lng,'accuracy',r.accuracy,'created_at',r.created_at,'resolved_at',r.resolved_at,'approved_at',r.approved_at) order by r.created_at desc),'[]'::jsonb) from public.tm_reports r join public.tm_territories t on t.id=r.territory_id where t.workspace_id=p_ws)
 );
end $$;

-- Admins only (tm_need, as for resolving a report). Edited text keeps the table's own length checks.
create or replace function public.tm_review_report(p_id uuid,p_approve boolean,p_household text,p_details text,p_language text) returns void language plpgsql security definer set search_path='' as $$
declare t uuid=(select territory_id from public.tm_reports where id=p_id);
begin
 if t is null then raise exception 'This note is gone. Refresh the page.'; end if;
 perform ca_private.tm_need(ca_private.tm_workspace_of(t));
 update public.tm_reports set
  household=trim(coalesce(p_household,household)),
  details=trim(coalesce(p_details,details)),
  language=case when kind='language' then coalesce(nullif(trim(coalesce(p_language,'')),''),language) else null end,
  approved_at=case when p_approve then coalesce(approved_at,now()) end
 where id=p_id;
end $$;
revoke all on function public.tm_review_report(uuid,boolean,text,text,text) from public,anon;
grant execute on function public.tm_review_report(uuid,boolean,text,text,text) to authenticated;
