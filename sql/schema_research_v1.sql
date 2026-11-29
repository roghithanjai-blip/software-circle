-- schema_research_v1.sql  (run AFTER schema_v4.sql; safe to re-run)
-- Research: member-started or admin-assigned projects with teams, milestones, evidence, a final paper, peer review and sign-off.
-- All writes go through functions below. Tables have no member INSERT/UPDATE policies.
-- Not in this slice: evidence FILES (links only), join requests, per-question reordering, the 30-day inactivity job (r_inactive() lists them).

do $$ begin create type research_status as enum ('draft','pending','active','final_submitted','in_review','completed','rejected','on_hold','withdrawn');
exception when duplicate_object then null; end $$;

create table if not exists researches (
  id uuid primary key default gen_random_uuid(),
  title text not null, tags text[] not null default '{}',
  rtype text check (rtype is null or rtype in ('experiment','build','comparison','review','case')),
  description text not null default '', status research_status not null default 'draft',
  assigned boolean not null default false,
  lead_id uuid references profiles on delete set null, created_by uuid references profiles on delete set null,
  deadline timestamptz, instructions text, reject_reason text, prev_status research_status,
  final_description text not null default '', summary jsonb,
  signals jsonb not null default '{}',                      -- {"description":{typing_secs,paste_attempts,words},"final_description":{...}}
  library_visible boolean not null default true, deleted_at timestamptz,
  created_at timestamptz default now(), updated_at timestamptz default now(), last_activity_at timestamptz default now()
);
create table if not exists research_members (
  research_id uuid references researches on delete cascade, user_id uuid references profiles on delete cascade,
  state text not null default 'invited' check (state in ('invited','accepted','declined','left','removed')),
  invited_at timestamptz default now(), expires_at timestamptz, primary key (research_id, user_id));
create table if not exists research_questions (
  id uuid primary key default gen_random_uuid(), research_id uuid not null references researches on delete cascade,
  body text not null, status text not null default 'open' check (status in ('open','answered','dropped')), answer text,
  position int not null default 0, created_by uuid references profiles on delete set null, created_at timestamptz default now());
create table if not exists research_milestones (
  id uuid primary key default gen_random_uuid(), research_id uuid not null references researches on delete cascade,
  title text not null, description text, due date, position int not null default 0,
  status text not null default 'not_started' check (status in ('not_started','in_progress','submitted','changes_requested','approved')),
  created_by uuid references profiles on delete set null, deleted_at timestamptz, created_at timestamptz default now());
create table if not exists milestone_submissions (
  id uuid primary key default gen_random_uuid(), milestone_id uuid not null references research_milestones on delete cascade,
  research_id uuid not null references researches on delete cascade, submitted_by uuid references profiles on delete set null,
  explanation text not null, links text[] not null default '{}',
  status text not null default 'submitted' check (status in ('submitted','approved','changes_requested')),
  admin_comment text, reviewed_by uuid references profiles on delete set null, reviewed_at timestamptz, created_at timestamptz default now());
create table if not exists research_papers (
  id uuid primary key default gen_random_uuid(), research_id uuid not null references researches on delete cascade,
  version int not null, path text not null, uploaded_by uuid references profiles on delete set null, created_at timestamptz default now(),
  unique (research_id, version));
create table if not exists research_reviews (
  id uuid primary key default gen_random_uuid(), research_id uuid not null references researches on delete cascade,
  reviewer_id uuid not null references profiles on delete cascade,
  state text not null default 'invited' check (state in ('invited','accepted','declined','submitted','removed')),
  invited_by uuid references profiles on delete set null, due_at timestamptz, rubric jsonb, must_fix text, nice_to_have text,
  verdict text check (verdict is null or verdict in ('approve','changes')), reply text, submitted_at timestamptz,
  created_at timestamptz default now(), unique (research_id, reviewer_id));
create table if not exists research_events (
  id bigint generated always as identity primary key, research_id uuid not null references researches on delete cascade,
  actor uuid references profiles on delete set null, kind text not null, detail text, at timestamptz default now());
create table if not exists research_versions (
  id uuid primary key default gen_random_uuid(), research_id uuid not null references researches on delete cascade,
  field text not null, content text not null, saved_by uuid references profiles on delete set null, at timestamptz default now());
create index if not exists research_members_user on research_members (user_id, state);
create index if not exists research_events_r on research_events (research_id, at desc);
create index if not exists research_q_r on research_questions (research_id, position);
create index if not exists research_m_r on research_milestones (research_id, position);

-- ---------- settings and points ----------
insert into platform_settings (key, value) values ('research_max_team','5'),('research_max_active','3'),('research_min_words','100'),
  ('research_min_chars','100'),('research_reviewers','2'),('research_review_days','7'),('research_invite_days','7'),('research_max_paper_mb','20')
on conflict (key) do nothing;
insert into point_rules (key, label, points) values ('milestone_approved','Research milestone approved',10),
  ('research_completed','Research completed',50),('review_submitted','Peer review submitted',15) on conflict (key) do nothing;
create or replace function rset(k text, d int) returns int language sql stable security definer set search_path = public as $$
  select coalesce((select (value #>> '{}')::int from platform_settings where key = k), d); $$;

-- ---------- helpers ----------
create or replace function r_words(t text) returns int language sql immutable as $$
  select case when coalesce(trim(t), '') = '' then 0 else array_length(regexp_split_to_array(trim(t), '\s+'), 1) end; $$;
create or replace function r_member(p uuid) returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from research_members where research_id = p and user_id = auth.uid() and state = 'accepted'); $$;
create or replace function r_lead(p uuid) returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from researches where id = p and lead_id = auth.uid()); $$;
create or replace function r_can_read(p uuid) returns boolean language sql stable security definer set search_path = public as $$
  select is_admin() or (is_active_user() and exists (select 1 from researches r where r.id = p and r.deleted_at is null and (
    exists (select 1 from research_members m where m.research_id = p and m.user_id = auth.uid() and m.state in ('invited','accepted'))
    or exists (select 1 from research_reviews v where v.research_id = p and v.reviewer_id = auth.uid() and v.state in ('invited','accepted','submitted'))
    or (r.status = 'completed' and r.library_visible)))); $$;
create or replace function r_active_count(u uuid) returns int language sql stable security definer set search_path = public as $$
  select count(*)::int from researches r join research_members m on m.research_id = r.id and m.user_id = u and m.state = 'accepted'
  where r.deleted_at is null and r.status in ('draft','pending','active','final_submitted','in_review','on_hold'); $$;
create or replace function r_log(p uuid, k text, d text default null) returns void language sql security definer set search_path = public as $$
  insert into research_events (research_id, actor, kind, detail) values (p, auth.uid(), k, d);
  update researches set last_activity_at = now(), updated_at = now() where id = p; $$;
create or replace function r_notify_team(p uuid, k text, b text, skip uuid default null) returns void language sql security definer set search_path = public as $$
  insert into notifications (user_id, kind, body) select user_id, k, b from research_members where research_id = p and state = 'accepted' and (skip is null or user_id <> skip); $$;
create or replace function r_notify_admins(k text, b text) returns void language sql security definer set search_path = public as $$
  insert into notifications (user_id, kind, body) select id, k, b from profiles where role = 'admin'; $$;
create or replace function r_award(u uuid, k text, ref uuid) returns void language sql security definer set search_path = public as $$
  insert into point_events (user_id, rule_key, ref_id, points) select u, r.key, ref, r.points from point_rules r where r.key = k and r.enabled on conflict do nothing; $$;
create or replace function r_need_user() returns void language plpgsql stable as $$ begin
  if auth.uid() is null or not (is_active_user() or is_admin()) then raise exception 'not allowed'; end if; end $$;
create or replace function r_title(p uuid) returns text language sql stable security definer set search_path = public as $$ select title from researches where id = p; $$;

-- ---------- RLS: read through r_can_read, all writes through the functions ----------
do $$ declare t text; begin
  foreach t in array array['researches','research_members','research_questions','research_milestones','milestone_submissions','research_papers','research_reviews','research_events','research_versions'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists %I on %I', t || '_admin', t);
    execute format('create policy %I on %I for all using (is_admin()) with check (is_admin())', t || '_admin', t);
    execute format('drop policy if exists %I on %I', t || '_read', t);
    execute format('create policy %I on %I for select using (r_can_read(%s))', t || '_read', t, case when t = 'researches' then 'id' else 'research_id' end);
  end loop; end $$;
drop policy if exists research_members_me on research_members;
create policy research_members_me on research_members for select using (user_id = auth.uid());

-- ---------- storage: private bucket, one folder per research ----------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values ('research','research',false,20971520,array['application/pdf'])
on conflict (id) do update set file_size_limit = 20971520, allowed_mime_types = array['application/pdf'];
create or replace function r_folder_ok(p_name text, p_write boolean) returns boolean language plpgsql stable security definer set search_path = public as $$
declare f text := (storage.foldername(p_name))[1];
begin
  if f is null or f !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then return false; end if;
  return case when p_write then r_member(f::uuid) else r_can_read(f::uuid) end;
end $$;
drop policy if exists research_files_insert on storage.objects; drop policy if exists research_files_read on storage.objects;
create policy research_files_insert on storage.objects for insert to authenticated with check (bucket_id = 'research' and r_folder_ok(name, true));
create policy research_files_read on storage.objects for select to authenticated using (bucket_id = 'research' and r_folder_ok(name, false));

-- =====================================================================
-- Lifecycle functions
-- =====================================================================
create or replace function r_create(p_title text, p_tags text[] default '{}', p_type text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare rid uuid;
begin
  perform r_need_user();
  if my_role_key() not in ('probationer','member','lead','manager') and not is_admin() then raise exception 'Your role cannot start research'; end if;
  if length(trim(coalesce(p_title, ''))) < 4 then raise exception 'Give the research a title'; end if;
  if r_active_count(auth.uid()) >= rset('research_max_active', 3) then raise exception 'You already have the maximum number of active researches'; end if;
  insert into researches (title, tags, rtype, lead_id, created_by) values (trim(p_title), coalesce(p_tags, '{}'), nullif(p_type, ''), auth.uid(), auth.uid()) returning id into rid;
  insert into research_members (research_id, user_id, state) values (rid, auth.uid(), 'accepted');
  perform r_log(rid, 'created', trim(p_title));
  return rid;
end $$;

create or replace function r_set_topic(p_rid uuid, p_title text, p_tags text[], p_type text) returns void
language plpgsql security definer set search_path = public as $$
declare r researches;
begin
  perform r_need_user(); select * into r from researches where id = p_rid and deleted_at is null;
  if not found then raise exception 'research not found'; end if;
  if not is_admin() and not (r_lead(p_rid) and r.status in ('draft','rejected','pending')) then raise exception 'Only the lead can edit the topic, and only before approval'; end if;
  if length(trim(coalesce(p_title, ''))) < 4 then raise exception 'Give the research a title'; end if;
  update researches set title = trim(p_title), tags = coalesce(p_tags, '{}'), rtype = nullif(p_type, '') where id = p_rid;
  perform r_log(p_rid, case when is_admin() then 'admin_edit_topic' else 'topic_edited' end, trim(p_title));
end $$;

create or replace function r_invite(p_rid uuid, p_user uuid) returns void language plpgsql security definer set search_path = public as $$
declare r researches; cur text;
begin
  perform r_need_user(); select * into r from researches where id = p_rid and deleted_at is null;
  if not found then raise exception 'research not found'; end if;
  if not (r_lead(p_rid) or is_admin()) then raise exception 'Only the lead can invite teammates'; end if;
  if r.status not in ('draft','pending','active','rejected') then raise exception 'Teams are closed in this status'; end if;
  if not exists (select 1 from profiles where id = p_user and active and role_key in ('probationer','member','lead','manager')) then raise exception 'That person cannot join research'; end if;
  select state into cur from research_members where research_id = p_rid and user_id = p_user;
  if cur in ('invited','accepted') then raise exception 'Already on the team or invited'; end if;
  if (select count(*) from research_members where research_id = p_rid and state in ('invited','accepted')) >= rset('research_max_team', 5) then raise exception 'The team is full'; end if;
  insert into research_members (research_id, user_id, state, invited_at, expires_at) values (p_rid, p_user, 'invited', now(), now() + make_interval(days => rset('research_invite_days', 7)))
  on conflict (research_id, user_id) do update set state = 'invited', invited_at = now(), expires_at = excluded.expires_at;
  insert into notifications (user_id, kind, body) values (p_user, 'research_invite', 'You were invited to research: ' || r.title);
  perform r_log(p_rid, 'invited', (select full_name from profiles where id = p_user));
end $$;

create or replace function r_respond(p_rid uuid, p_accept boolean) returns void language plpgsql security definer set search_path = public as $$
declare m research_members; r researches;
begin
  perform r_need_user(); select * into m from research_members where research_id = p_rid and user_id = auth.uid() and state = 'invited' for update;
  if not found then raise exception 'No pending invitation'; end if;
  select * into r from researches where id = p_rid;
  if m.expires_at < now() then update research_members set state = 'declined' where research_id = p_rid and user_id = auth.uid(); raise exception 'This invitation has expired'; end if;
  if not p_accept then
    update research_members set state = 'declined' where research_id = p_rid and user_id = auth.uid();
    insert into notifications (user_id, kind, body) values (r.lead_id, 'research_invite_declined', (select full_name from profiles where id = auth.uid()) || ' declined: ' || r.title);
    perform r_log(p_rid, 'declined'); return;
  end if;
  if r_active_count(auth.uid()) >= rset('research_max_active', 3) then raise exception 'You already have the maximum number of active researches'; end if;
  update research_members set state = 'accepted' where research_id = p_rid and user_id = auth.uid();
  insert into notifications (user_id, kind, body) values (r.lead_id, 'research_invite_accepted', (select full_name from profiles where id = auth.uid()) || ' joined: ' || r.title);
  perform r_log(p_rid, 'accepted');
  if r.assigned and r.status = 'draft' and not exists (select 1 from research_members where research_id = p_rid and state = 'invited') then
    update researches set status = 'active' where id = p_rid;
    perform r_notify_team(p_rid, 'research_active', 'Research is now active: ' || r.title);
    perform r_log(p_rid, 'activated', 'all assigned members accepted');
  end if;
end $$;

create or replace function r_assign(p_title text, p_users uuid[], p_lead uuid, p_deadline timestamptz default null, p_instr text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare rid uuid; u uuid;
begin
  if not is_admin() then raise exception 'admin only'; end if;
  if length(trim(coalesce(p_title, ''))) < 4 then raise exception 'Give the research a topic'; end if;
  if coalesce(array_length(p_users, 1), 0) < 1 or array_length(p_users, 1) > rset('research_max_team', 5) then raise exception 'Choose 1 to % members', rset('research_max_team', 5); end if;
  if p_lead is null or not (p_lead = any (p_users)) then raise exception 'The lead must be one of the members'; end if;
  insert into researches (title, assigned, lead_id, created_by, deadline, instructions) values (trim(p_title), true, p_lead, auth.uid(), p_deadline, p_instr) returning id into rid;
  foreach u in array p_users loop
    insert into research_members (research_id, user_id, state, invited_at, expires_at) values (rid, u, 'invited', now(), now() + make_interval(days => rset('research_invite_days', 7)));
    insert into notifications (user_id, kind, body) values (u, 'research_assigned', 'Research assigned to you: ' || trim(p_title));
  end loop;
  perform r_log(rid, 'assigned', trim(p_title));
  return rid;
end $$;

create or replace function r_submit_for_approval(p_rid uuid) returns void language plpgsql security definer set search_path = public as $$
declare r researches;
begin
  perform r_need_user(); select * into r from researches where id = p_rid and deleted_at is null;
  if not found or not r_lead(p_rid) then raise exception 'Only the lead can submit for approval'; end if;
  if r.assigned then raise exception 'Assigned research needs no approval'; end if;
  if r.status not in ('draft','rejected') then raise exception 'Not in a state that can be submitted'; end if;
  if r_words(r.description) < rset('research_min_words', 100) then raise exception 'The description needs at least % words', rset('research_min_words', 100); end if;
  if not exists (select 1 from research_questions where research_id = p_rid and status <> 'dropped') then raise exception 'Add at least one question'; end if;
  if (select count(*) from research_milestones where research_id = p_rid and deleted_at is null) < 2 then raise exception 'Add at least two milestones'; end if;
  insert into research_versions (research_id, field, content, saved_by) values (p_rid, 'description', r.description, auth.uid());
  update researches set status = 'pending', reject_reason = null where id = p_rid;
  perform r_notify_admins('research_approval', 'Approval requested: ' || r.title);
  perform r_log(p_rid, 'submitted_for_approval');
end $$;

create or replace function r_admin_decide(p_rid uuid, p_approve boolean, p_reason text default null) returns void
language plpgsql security definer set search_path = public as $$
declare r researches;
begin
  if not is_admin() then raise exception 'admin only'; end if;
  select * into r from researches where id = p_rid and status = 'pending';
  if not found then raise exception 'Not waiting for approval'; end if;
  if not p_approve and length(trim(coalesce(p_reason, ''))) < 3 then raise exception 'Give a reason for rejecting'; end if;
  update researches set status = case when p_approve then 'active'::research_status else 'rejected'::research_status end,
         reject_reason = case when p_approve then null else trim(p_reason) end where id = p_rid;
  perform r_notify_team(p_rid, case when p_approve then 'research_approved' else 'research_rejected' end,
    case when p_approve then 'Approved: ' || r.title else 'Not approved: ' || r.title || ' (' || trim(p_reason) || ')' end);
  perform r_log(p_rid, case when p_approve then 'approved' else 'rejected' end, p_reason);
end $$;

-- Autosave for the two typed boxes. The client sends typing seconds and paste attempts since the last save.
create or replace function r_save_text(p_rid uuid, p_field text, p_text text, p_typing int default 0, p_paste int default 0) returns void
language plpgsql security definer set search_path = public as $$
declare r researches; cur jsonb;
begin
  perform r_need_user(); select * into r from researches where id = p_rid and deleted_at is null;
  if not found or not r_member(p_rid) then raise exception 'not on this research'; end if;
  if p_field not in ('description','final_description') then raise exception 'unknown field'; end if;
  if (p_field = 'description' and r.status not in ('draft','active','rejected')) or (p_field = 'final_description' and r.status <> 'active') then raise exception 'This text is locked in the current status'; end if;
  cur := coalesce(r.signals -> p_field, '{}'::jsonb);
  update researches set
    description = case when p_field = 'description' then p_text else description end,
    final_description = case when p_field = 'final_description' then p_text else final_description end,
    signals = jsonb_set(coalesce(signals, '{}'::jsonb), array[p_field], jsonb_build_object(
      'typing_secs', coalesce((cur ->> 'typing_secs')::int, 0) + greatest(coalesce(p_typing, 0), 0),
      'paste_attempts', coalesce((cur ->> 'paste_attempts')::int, 0) + greatest(coalesce(p_paste, 0), 0), 'words', r_words(p_text))),
    last_activity_at = now(), updated_at = now() where id = p_rid;
end $$;

-- ---------- questions ----------
create or replace function r_q_save(p_rid uuid, p_qid uuid, p_body text, p_status text default 'open', p_answer text default null, p_delete boolean default false) returns uuid
language plpgsql security definer set search_path = public as $$
declare r researches; qid uuid := p_qid;
begin
  perform r_need_user(); select * into r from researches where id = p_rid and deleted_at is null;
  if not found then raise exception 'research not found'; end if;
  if not is_admin() and not (r_member(p_rid) and r.status in ('draft','active','rejected')) then raise exception 'You cannot edit questions now'; end if;
  if p_delete then
    if not is_admin() then raise exception 'Only an admin can delete a question; mark it Dropped instead'; end if;
    delete from research_questions where id = p_qid and research_id = p_rid;
  else
    if length(trim(coalesce(p_body, ''))) < 3 then raise exception 'Write the question'; end if;
    if p_status not in ('open','answered','dropped') then raise exception 'bad status'; end if;
    if p_status = 'answered' and length(trim(coalesce(p_answer, ''))) < 3 then raise exception 'Type a short answer'; end if;
    if p_qid is null then
      insert into research_questions (research_id, body, status, answer, position, created_by) values (p_rid, trim(p_body), p_status, p_answer,
        (select coalesce(max(position), 0) + 1 from research_questions where research_id = p_rid), auth.uid()) returning id into qid;
    else
      update research_questions set body = trim(p_body), status = p_status, answer = p_answer where id = p_qid and research_id = p_rid;
      if not found then raise exception 'question not found'; end if;
    end if;
  end if;
  if is_admin() and not r_member(p_rid) then
    perform r_notify_team(p_rid, 'research_admin_edit', 'An admin edited the questions of: ' || r.title);
    perform r_log(p_rid, 'admin_edit_question', left(coalesce(p_body, ''), 80));
  else perform r_log(p_rid, case when p_delete then 'question_deleted' else 'question_saved' end, left(coalesce(p_body, ''), 80)); end if;
  return qid;
end $$;

-- ---------- milestones ----------
create or replace function r_m_save(p_rid uuid, p_mid uuid, p_title text, p_desc text default null, p_due date default null, p_delete boolean default false) returns uuid
language plpgsql security definer set search_path = public as $$
declare r researches; mid uuid := p_mid; locked boolean;
begin
  perform r_need_user(); select * into r from researches where id = p_rid and deleted_at is null;
  if not found then raise exception 'research not found'; end if;
  if not is_admin() and not (r_member(p_rid) and r.status in ('draft','active','rejected')) then raise exception 'You cannot edit milestones now'; end if;
  if p_mid is not null then
    select exists (select 1 from milestone_submissions where milestone_id = p_mid and status = 'approved') into locked;
    if locked and not is_admin() then raise exception 'An approved milestone is locked'; end if;
  end if;
  if p_delete then
    if not is_admin() then raise exception 'Only an admin can delete a milestone'; end if;
    update research_milestones set deleted_at = now() where id = p_mid and research_id = p_rid;    -- evidence is archived, not destroyed
  else
    if length(trim(coalesce(p_title, ''))) < 3 then raise exception 'Give the milestone a title'; end if;
    if p_mid is null then
      insert into research_milestones (research_id, title, description, due, position, created_by) values (p_rid, trim(p_title), p_desc, p_due,
        (select coalesce(max(position), 0) + 1 from research_milestones where research_id = p_rid), auth.uid()) returning id into mid;
    else
      update research_milestones set title = trim(p_title), description = p_desc, due = p_due where id = p_mid and research_id = p_rid and deleted_at is null;
      if not found then raise exception 'milestone not found'; end if;
    end if;
  end if;
  if is_admin() and not r_member(p_rid) then
    perform r_notify_team(p_rid, 'research_admin_edit', 'An admin edited the milestones of: ' || r.title);
    perform r_log(p_rid, 'admin_edit_milestone', left(coalesce(p_title, ''), 80));
  else perform r_log(p_rid, 'milestone_saved', left(coalesce(p_title, ''), 80)); end if;
  return mid;
end $$;

create or replace function r_m_start(p_mid uuid) returns void language plpgsql security definer set search_path = public as $$
declare m research_milestones;
begin
  perform r_need_user(); select * into m from research_milestones where id = p_mid and deleted_at is null;
  if not found or not r_member(m.research_id) then raise exception 'not on this research'; end if;
  if m.status <> 'not_started' then return; end if;
  update research_milestones set status = 'in_progress' where id = p_mid; perform r_log(m.research_id, 'milestone_started', m.title);
end $$;

create or replace function r_m_submit(p_mid uuid, p_explanation text, p_links text[]) returns void language plpgsql security definer set search_path = public as $$
declare m research_milestones; r researches; l text;
begin
  perform r_need_user(); select * into m from research_milestones where id = p_mid and deleted_at is null;
  if not found or not r_member(m.research_id) then raise exception 'not on this research'; end if;
  select * into r from researches where id = m.research_id;
  if r.status <> 'active' then raise exception 'Evidence can only be submitted while the research is active'; end if;
  if (select count(*) from research_milestones where research_id = m.research_id and deleted_at is null) < 2 then raise exception 'Create at least two milestones before submitting evidence'; end if;
  if m.status not in ('not_started','in_progress','changes_requested') then raise exception 'This milestone is already submitted or approved'; end if;
  if length(trim(coalesce(p_explanation, ''))) < rset('research_min_chars', 100) then raise exception 'The explanation needs at least % characters', rset('research_min_chars', 100); end if;
  if coalesce(array_length(p_links, 1), 0) < 1 or array_length(p_links, 1) > 5 then raise exception 'Add 1 to 5 evidence links'; end if;
  foreach l in array p_links loop if l !~* '^https?://[^[:space:]]+$' then raise exception 'Links must start with http:// or https://'; end if; end loop;
  insert into milestone_submissions (milestone_id, research_id, submitted_by, explanation, links) values (p_mid, m.research_id, auth.uid(), trim(p_explanation), p_links);
  update research_milestones set status = 'submitted' where id = p_mid;
  perform r_notify_admins('research_milestone_submitted', 'Milestone submitted: ' || m.title || ' (' || r.title || ')');
  perform r_log(m.research_id, 'milestone_submitted', m.title);
end $$;

create or replace function r_m_review(p_sid uuid, p_approve boolean, p_comment text default null) returns void
language plpgsql security definer set search_path = public as $$
declare s milestone_submissions; m research_milestones; u uuid;
begin
  if not is_admin() then raise exception 'admin only'; end if;
  select * into s from milestone_submissions where id = p_sid and status = 'submitted' for update;
  if not found then raise exception 'Not waiting for review'; end if;
  select * into m from research_milestones where id = s.milestone_id;
  if not p_approve and length(trim(coalesce(p_comment, ''))) < 3 then raise exception 'Say what needs to change'; end if;
  update milestone_submissions set status = case when p_approve then 'approved' else 'changes_requested' end, admin_comment = nullif(trim(coalesce(p_comment, '')), ''),
    reviewed_by = auth.uid(), reviewed_at = now() where id = p_sid;
  update research_milestones set status = case when p_approve then 'approved' else 'changes_requested' end where id = m.id;
  if p_approve then for u in select user_id from research_members where research_id = s.research_id and state = 'accepted' loop perform r_award(u, 'milestone_approved', m.id); end loop; end if;
  perform r_notify_team(s.research_id, case when p_approve then 'research_milestone_approved' else 'research_changes_requested' end,
    case when p_approve then 'Milestone approved: ' || m.title else 'Changes requested on: ' || m.title end);
  perform r_log(s.research_id, case when p_approve then 'milestone_approved' else 'milestone_changes_requested' end, m.title);
end $$;

-- ---------- final submission ----------
create or replace function r_paper_register(p_rid uuid, p_path text) returns void language plpgsql security definer set search_path = public as $$
declare r researches; sz bigint; v int;
begin
  perform r_need_user(); select * into r from researches where id = p_rid and deleted_at is null;
  if not found or not r_member(p_rid) then raise exception 'not on this research'; end if;
  if r.status not in ('active','in_review','final_submitted') then raise exception 'Papers can be uploaded while active or in review'; end if;
  if p_path !~ ('^' || p_rid::text || '/[A-Za-z0-9][A-Za-z0-9._-]*\.pdf$') or p_path like '%..%' then raise exception 'Invalid paper path'; end if;
  select (metadata ->> 'size')::bigint into sz from storage.objects where bucket_id = 'research' and name = p_path;
  if not found then raise exception 'Upload the PDF first'; end if;
  if sz > rset('research_max_paper_mb', 20) * 1048576 then raise exception 'The paper is over % MB', rset('research_max_paper_mb', 20); end if;
  select coalesce(max(version), 0) + 1 into v from research_papers where research_id = p_rid;
  insert into research_papers (research_id, version, path, uploaded_by) values (p_rid, v, p_path, auth.uid());
  if r.status = 'in_review' and exists (select 1 from research_reviews where research_id = p_rid and verdict = 'changes' and state = 'submitted') then
    insert into notifications (user_id, kind, body) select reviewer_id, 'research_rereview', 'A revised paper is ready for re-review: ' || r.title from research_reviews where research_id = p_rid and verdict = 'changes' and state = 'submitted';
    update research_reviews set state = 'accepted', verdict = null, due_at = now() + make_interval(days => rset('research_review_days', 7)) where research_id = p_rid and verdict = 'changes' and state = 'submitted';
  end if;
  perform r_log(p_rid, 'paper_uploaded', 'version ' || v);
end $$;

create or replace function r_final_submit(p_rid uuid, p_summary jsonb) returns void language plpgsql security definer set search_path = public as $$
declare r researches; k text;
begin
  perform r_need_user(); select * into r from researches where id = p_rid and deleted_at is null;
  if not found or not r_lead(p_rid) then raise exception 'Only the lead can submit the research'; end if;
  if r.status <> 'active' then raise exception 'The research must be active'; end if;
  if (select count(*) from research_milestones where research_id = p_rid and deleted_at is null) < 2
     or exists (select 1 from research_milestones where research_id = p_rid and deleted_at is null and status <> 'approved') then raise exception 'Every milestone must be approved first'; end if;
  if r_words(r.final_description) < rset('research_min_words', 100) then raise exception 'The final description needs at least % words', rset('research_min_words', 100); end if;
  if not exists (select 1 from research_papers where research_id = p_rid) then raise exception 'Upload the research paper (PDF)'; end if;
  foreach k in array array['question','method','confidence','confidence_why','would_change','limitations'] loop
    if length(trim(coalesce(p_summary ->> k, ''))) < 3 then raise exception 'Summary: fill in %', k; end if; end loop;
  if (p_summary ->> 'confidence') not in ('High','Medium','Low') then raise exception 'Confidence must be High, Medium or Low'; end if;
  foreach k in array array['findings','next_steps'] loop
    if jsonb_typeof(p_summary -> k) <> 'array' or jsonb_array_length(p_summary -> k) not between 1 and 3 or exists (select 1 from jsonb_array_elements_text(p_summary -> k) x where length(trim(x)) < 3)
    then raise exception 'Summary: give 1 to 3 entries for %', k; end if; end loop;
  insert into research_versions (research_id, field, content, saved_by) values (p_rid, 'final_description', r.final_description, auth.uid());
  update researches set status = 'final_submitted', summary = p_summary where id = p_rid;
  perform r_notify_team(p_rid, 'research_final_submitted', 'Final research submitted: ' || r.title, auth.uid());
  perform r_log(p_rid, 'final_submitted');
end $$;

-- ---------- peer review ----------
create or replace function r_review_invite(p_rid uuid, p_user uuid) returns void language plpgsql security definer set search_path = public as $$
declare r researches; cur text;
begin
  perform r_need_user(); select * into r from researches where id = p_rid and deleted_at is null;
  if not found or not (r_lead(p_rid) or is_admin()) then raise exception 'Only the lead or an admin can invite reviewers'; end if;
  if r.status not in ('final_submitted','in_review') then raise exception 'Reviewers can be invited after the final submission'; end if;
  if exists (select 1 from research_members where research_id = p_rid and user_id = p_user and state in ('invited','accepted')) then raise exception 'A team member cannot review their own research'; end if;
  if not exists (select 1 from profiles where id = p_user and active and role_key in ('probationer','member','lead','manager')) then raise exception 'That person cannot review'; end if;
  select state into cur from research_reviews where research_id = p_rid and reviewer_id = p_user;
  if cur in ('invited','accepted','submitted') then raise exception 'Already invited'; end if;
  insert into research_reviews (research_id, reviewer_id, state, invited_by, due_at) values (p_rid, p_user, 'invited', auth.uid(), now() + make_interval(days => rset('research_review_days', 7)))
  on conflict (research_id, reviewer_id) do update set state = 'invited', invited_by = auth.uid(), due_at = excluded.due_at, verdict = null;
  update researches set status = 'in_review' where id = p_rid and status = 'final_submitted';
  insert into notifications (user_id, kind, body) values (p_user, 'research_review_invite', 'You were asked to review: ' || r.title);
  perform r_log(p_rid, 'reviewer_invited', (select full_name from profiles where id = p_user));
end $$;

create or replace function r_review_respond(p_rid uuid, p_accept boolean) returns void language plpgsql security definer set search_path = public as $$
begin
  perform r_need_user();
  update research_reviews set state = case when p_accept then 'accepted' else 'declined' end where research_id = p_rid and reviewer_id = auth.uid() and state = 'invited';
  if not found then raise exception 'No pending review invitation'; end if;
  perform r_log(p_rid, case when p_accept then 'reviewer_accepted' else 'reviewer_declined' end);
end $$;

create or replace function r_review_submit(p_rid uuid, p_rubric jsonb, p_must text, p_nice text, p_verdict text) returns void
language plpgsql security definer set search_path = public as $$
declare r researches; rv research_reviews; k text; n int;
begin
  perform r_need_user(); select * into r from researches where id = p_rid and deleted_at is null;
  select * into rv from research_reviews where research_id = p_rid and reviewer_id = auth.uid() and state = 'accepted' for update;
  if not found or r.status <> 'in_review' then raise exception 'You have no open review for this research'; end if;
  foreach k in array array['scope','method','findings','confidence','clarity'] loop
    if coalesce(p_rubric ->> k, '') not in ('weak','okay','strong') then raise exception 'Rate every rubric item (Weak, Okay or Strong)'; end if; end loop;
  if p_verdict not in ('approve','changes') then raise exception 'Choose a verdict'; end if;
  if p_verdict = 'changes' and length(trim(coalesce(p_must, ''))) < 3 then raise exception 'List what must be fixed'; end if;
  update research_reviews set state = 'submitted', rubric = p_rubric, must_fix = nullif(trim(coalesce(p_must, '')), ''), nice_to_have = nullif(trim(coalesce(p_nice, '')), ''),
    verdict = p_verdict, submitted_at = now() where id = rv.id;
  perform r_award(auth.uid(), 'review_submitted', rv.id);
  perform r_notify_team(p_rid, 'research_review_received', 'A review arrived for: ' || r.title);
  select count(*) into n from research_reviews where research_id = p_rid and state = 'submitted' and verdict = 'approve';
  if p_verdict = 'approve' and n >= rset('research_reviewers', 2) then perform r_notify_admins('research_signoff', 'Sign-off requested: ' || r.title); end if;
  perform r_log(p_rid, 'review_submitted', p_verdict);
end $$;

create or replace function r_review_reply(p_rid uuid, p_review uuid, p_text text) returns void language plpgsql security definer set search_path = public as $$
begin
  perform r_need_user(); if not r_member(p_rid) then raise exception 'not on this research'; end if;
  update research_reviews set reply = nullif(trim(coalesce(p_text, '')), '') where id = p_review and research_id = p_rid;
  perform r_log(p_rid, 'review_reply');
end $$;

create or replace function r_review_remove(p_rid uuid, p_review uuid, p_reason text default null) returns void language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'admin only'; end if;
  update research_reviews set state = 'removed' where id = p_review and research_id = p_rid;
  perform r_log(p_rid, 'review_removed', p_reason);
end $$;

create or replace function r_signoff(p_rid uuid, p_action text, p_note text default null) returns void language plpgsql security definer set search_path = public as $$
declare r researches; u uuid;
begin
  if not is_admin() then raise exception 'admin only'; end if;
  select * into r from researches where id = p_rid and status in ('in_review','final_submitted');
  if not found then raise exception 'Not waiting for sign-off'; end if;
  if p_action = 'sign_off' then
    if (select count(*) from research_reviews where research_id = p_rid and state = 'submitted' and verdict = 'approve') < rset('research_reviewers', 2) then raise exception 'Not enough approving reviews yet'; end if;
    update researches set status = 'completed' where id = p_rid;
    for u in select user_id from research_members where research_id = p_rid and state = 'accepted' loop perform r_award(u, 'research_completed', p_rid); end loop;
    perform r_notify_team(p_rid, 'research_completed', 'Research completed: ' || r.title); perform r_log(p_rid, 'completed');
  elsif p_action = 'send_back' then
    update researches set status = 'active' where id = p_rid;
    perform r_notify_team(p_rid, 'research_sent_back', 'Sent back for more work: ' || r.title || coalesce(' (' || p_note || ')', '')); perform r_log(p_rid, 'sent_back', p_note);
  else raise exception 'unknown action'; end if;
end $$;

-- ---------- status actions and team changes ----------
create or replace function r_action(p_rid uuid, p_action text, p_note text default null) returns void language plpgsql security definer set search_path = public as $$
declare r researches;
begin
  perform r_need_user(); select * into r from researches where id = p_rid;
  if not found then raise exception 'research not found'; end if;
  if p_action = 'withdraw' then
    if not (r_lead(p_rid) or is_admin()) then raise exception 'Only the lead can withdraw'; end if;
    if r.status in ('completed','withdrawn') then raise exception 'Cannot withdraw now'; end if;
    update researches set prev_status = status, status = 'withdrawn' where id = p_rid;
  elsif not is_admin() then raise exception 'admin only';
  elsif p_action = 'hold' then
    if r.status in ('completed','withdrawn','on_hold') then raise exception 'Cannot hold now'; end if;
    update researches set prev_status = status, status = 'on_hold' where id = p_rid;
  elsif p_action = 'restore' then
    if r.status not in ('on_hold','withdrawn') then raise exception 'Nothing to restore'; end if;
    update researches set status = coalesce(prev_status, 'active'), prev_status = null where id = p_rid;
  elsif p_action = 'delete' then update researches set deleted_at = now() where id = p_rid;
  elsif p_action = 'undelete' then update researches set deleted_at = null where id = p_rid;
  elsif p_action = 'hide' then update researches set library_visible = false where id = p_rid;
  elsif p_action = 'show' then update researches set library_visible = true where id = p_rid;
  else raise exception 'unknown action'; end if;
  if p_action in ('hold','restore','withdraw') then perform r_notify_team(p_rid, 'research_' || p_action, 'Research ' || p_action || ': ' || r.title); end if;
  perform r_log(p_rid, p_action, p_note);
end $$;

create or replace function r_leave(p_rid uuid) returns void language plpgsql security definer set search_path = public as $$
begin
  perform r_need_user();
  if r_lead(p_rid) then raise exception 'The lead cannot leave; withdraw the research or ask an admin to reassign'; end if;
  update research_members set state = 'left' where research_id = p_rid and user_id = auth.uid() and state = 'accepted';
  if not found then raise exception 'You are not on this team'; end if;
  perform r_log(p_rid, 'left');
end $$;

create or replace function r_remove_member(p_rid uuid, p_user uuid) returns void language plpgsql security definer set search_path = public as $$
begin
  perform r_need_user();
  if not (r_lead(p_rid) or is_admin()) then raise exception 'Only the lead or an admin can remove a member'; end if;
  if exists (select 1 from researches where id = p_rid and lead_id = p_user) then raise exception 'The lead cannot be removed'; end if;
  update research_members set state = 'removed' where research_id = p_rid and user_id = p_user and state in ('invited','accepted');   -- earned points are kept
  if not found then raise exception 'not on this team'; end if;
  perform r_log(p_rid, 'member_removed', (select full_name from profiles where id = p_user));
end $$;

-- ---------- lists for the screens ----------
create or replace function r_list() returns table (id uuid, title text, status research_status, my_state text, is_lead boolean, assigned boolean,
  ms_total int, ms_done int, team int, updated_at timestamptz, deadline timestamptz)
language sql stable security definer set search_path = public as $$
  select r.id, r.title, r.status, m.state, r.lead_id = auth.uid(), r.assigned,
    (select count(*)::int from research_milestones x where x.research_id = r.id and x.deleted_at is null),
    (select count(*)::int from research_milestones x where x.research_id = r.id and x.deleted_at is null and x.status = 'approved'),
    (select count(*)::int from research_members t where t.research_id = r.id and t.state = 'accepted'), r.updated_at, r.deadline
  from researches r join research_members m on m.research_id = r.id and m.user_id = auth.uid() and m.state in ('invited','accepted')
  where r.deleted_at is null and is_active_user() order by r.updated_at desc; $$;

create or replace function r_my_reviews() returns table (research_id uuid, title text, state text, due_at timestamptz, verdict text, status research_status)
language sql stable security definer set search_path = public as $$
  select v.research_id, r.title, v.state, v.due_at, v.verdict, r.status from research_reviews v join researches r on r.id = v.research_id
  where v.reviewer_id = auth.uid() and v.state in ('invited','accepted','submitted') and r.deleted_at is null and is_active_user() order by v.created_at desc; $$;

create or replace function r_library() returns table (id uuid, title text, tags text[], rtype text, lead_name text, team_names text, summary jsonb, approved_reviews int, completed_at timestamptz)
language sql stable security definer set search_path = public as $$
  select r.id, r.title, r.tags, r.rtype, (select full_name from profiles where id = r.lead_id),
    (select string_agg(p.full_name, ', ' order by p.full_name) from research_members m join profiles p on p.id = m.user_id where m.research_id = r.id and m.state = 'accepted'),
    r.summary, (select count(*)::int from research_reviews v where v.research_id = r.id and v.state = 'submitted' and v.verdict = 'approve'),
    (select max(at) from research_events e where e.research_id = r.id and e.kind = 'completed')
  from researches r where r.status = 'completed' and r.library_visible and r.deleted_at is null and (is_active_user() or is_admin()) order by 9 desc nulls last; $$;

create or replace function members_directory()
returns table (user_id uuid, full_name text, avatar_path text, role_key text, role_label text, role_rank int, year_of_study int, github_url text, linkedin_url text, completed int)
language sql stable security definer set search_path = public as $$
  select p.id, p.full_name, p.avatar_url, p.role_key, r.label, r.rank, p.year_of_study, p.github_url, p.linkedin_url,
    (select count(*)::int from researches x join research_members m on m.research_id = x.id and m.user_id = p.id and m.state = 'accepted' where x.status = 'completed' and x.deleted_at is null)
  from profiles p join roles r on r.key = p.role_key
  where p.active and p.onboarded_at is not null and p.role_key <> 'former_member' and (is_active_user() or is_admin()) order by r.rank, p.full_name; $$;

create or replace function r_queue() returns table (kind text, research_id uuid, ref_id uuid, title text, who text, at timestamptz)
language sql stable security definer set search_path = public as $$
  select * from (
    select 'approval', r.id, r.id, r.title, (select full_name from profiles where id = r.lead_id), r.updated_at from researches r where r.status = 'pending' and r.deleted_at is null
    union all select 'milestone', s.research_id, s.id, m.title || ' (' || r.title || ')', (select full_name from profiles where id = s.submitted_by), s.created_at
      from milestone_submissions s join research_milestones m on m.id = s.milestone_id join researches r on r.id = s.research_id where s.status = 'submitted' and r.deleted_at is null
    union all select 'signoff', r.id, r.id, r.title, (select full_name from profiles where id = r.lead_id), r.updated_at from researches r
      where r.status = 'in_review' and r.deleted_at is null and (select count(*) from research_reviews v where v.research_id = r.id and v.state = 'submitted' and v.verdict = 'approve') >= rset('research_reviewers', 2)
  ) q(kind, research_id, ref_id, title, who, at) where is_admin() order by at; $$;

create or replace function r_inactive() returns table (id uuid, title text, last_activity_at timestamptz) language sql stable security definer set search_path = public as $$
  select r.id, r.title, r.last_activity_at from researches r where is_admin() and r.deleted_at is null and r.status in ('active','pending','final_submitted','in_review') and r.last_activity_at < now() - interval '30 days'; $$;

-- ---------- names for the research page (members cannot read other profiles directly) ----------
create or replace function r_people(p_rid uuid) returns table (user_id uuid, full_name text, avatar_path text, kind text, state text, is_lead boolean)
language sql stable security definer set search_path = public as $$
  select p.id, p.full_name, p.avatar_url, 'member', m.state, p.id = r.lead_id from research_members m join profiles p on p.id = m.user_id join researches r on r.id = m.research_id
    where m.research_id = p_rid and r_can_read(p_rid) and m.state in ('invited','accepted')
  union all
  select p.id, p.full_name, p.avatar_url, 'reviewer', v.state, false from research_reviews v join profiles p on p.id = v.reviewer_id
    where v.research_id = p_rid and r_can_read(p_rid) and v.state <> 'removed'; $$;
create or replace function r_timeline(p_rid uuid) returns table (kind text, detail text, at timestamptz, actor_name text)
language sql stable security definer set search_path = public as $$
  select e.kind, e.detail, e.at, (select full_name from profiles where id = e.actor) from research_events e where e.research_id = p_rid and r_can_read(p_rid) order by e.id desc limit 100; $$;
