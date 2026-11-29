-- ============================================================================================
-- SYNTHETIC-DATA   SYNTHETIC-DATA   SYNTHETIC-DATA   SYNTHETIC-DATA   SYNTHETIC-DATA
-- Test data for the Research and Members features. NOTHING HERE IS REAL.
-- Everything is identifiable: users end with @synthetic.test, research titles start with "[SYNTH] ".
-- Remove it all with sql/cleanup_research_synthetic.sql (run that before real use).
-- Run in the Supabase SQL Editor AFTER schema_research_v1.sql. Safe to re-run (it wipes its own data first).
-- Sign in as any synthetic user with password:  Synthetic#123
--   synth.aarav@synthetic.test (lead)   synth.meera@synthetic.test (member)   synth.karthik@synthetic.test (member)
--   synth.ananya@synthetic.test (manager)   synth.rohan@synthetic.test (member)   synth.vikram@synthetic.test (member)
--   synth.neha@synthetic.test (probationer)   synth.old@synthetic.test (former member: sees nothing)
-- ============================================================================================

-- SYNTHETIC-DATA: wipe any earlier synthetic rows so this file can be re-run
delete from researches where title like '[SYNTH]%';
delete from auth.users where email like '%@synthetic.test';

do $$
declare
  names text[] := array['aarav','meera','karthik','ananya','rohan','vikram','neha','old'];
  roles_ text[] := array['lead','member','member','manager','member','member','probationer','former_member'];
  full_ text[] := array['Aarav Sharma','Meera Nambiar','Karthik Subramanian','Ananya Roy','Rohan Deshmukh','Vikram Nair','Neha Iyer','Old Member'];
  u uuid[] := '{}'; i int; id_ uuid; words text := repeat('typed-by-hand ', 120);
  r1 uuid; r2 uuid; r3 uuid; r4 uuid; r5 uuid; r6 uuid; r7 uuid; r8 uuid; r9 uuid; r10 uuid; r11 uuid; r12 uuid; m uuid; s uuid;
  summ jsonb := '{"question":"Does X beat Y?","method":"We ran both on the same data and compared.","findings":["X is faster","Y uses less memory"],"confidence":"Medium","confidence_why":"Small sample","would_change":"A larger dataset","limitations":"One machine only","next_steps":["Repeat on more data"],"data_code":"https://github.com/synthetic/repo"}';
  rub jsonb := '{"scope":"strong","method":"okay","findings":"strong","confidence":"okay","clarity":"strong"}';
begin
  -- SYNTHETIC-DATA: users (can sign in with Synthetic#123)
  for i in 1..array_length(names, 1) loop
    id_ := gen_random_uuid(); u := u || id_;
    insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at, confirmation_token, recovery_token, email_change_token_new, email_change)
    values ('00000000-0000-0000-0000-000000000000', id_, 'authenticated', 'authenticated', 'synth.' || names[i] || '@synthetic.test', crypt('Synthetic#123', gen_salt('bf')), now(),
            '{"provider":"email","providers":["email"]}', jsonb_build_object('full_name', full_[i]), now(), now(), '', '', '', '');
    insert into auth.identities (id, user_id, provider_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
    values (gen_random_uuid(), id_, id_::text, jsonb_build_object('sub', id_::text, 'email', 'synth.' || names[i] || '@synthetic.test', 'email_verified', true), 'email', now(), now(), now());
    update profiles set full_name = full_[i], role_key = roles_[i], onboarded_at = now(), roll_no = '22SYN' || lpad(i::text, 3, '0'), mobile = '90000000' || lpad(i::text, 2, '0'),
      college_email = names[i] || '@synthetic.test', year_of_study = 1 + (i % 4), github_url = 'https://github.com/synthetic-' || names[i] where id = id_;
  end loop;

  -- SYNTHETIC-DATA 1: draft (not yet submittable: short description)
  insert into researches (title, description, lead_id, created_by) values ('[SYNTH] Draft: cache eviction strategies', 'Too short on purpose.', u[1], u[1]) returning id into r1;
  insert into research_members values (r1, u[1], 'accepted', now(), null);
  insert into research_questions (research_id, body, position) values (r1, 'Which eviction policy wins on skewed traffic?', 1);
  insert into research_milestones (research_id, title, position) values (r1, 'Define the question', 1);

  -- SYNTHETIC-DATA 2: pending approval (appears in the admin approvals queue), one invitee still undecided
  insert into researches (title, description, status, lead_id, created_by, tags, rtype) values ('[SYNTH] Pending: LLM evaluation harness', words, 'pending', u[2], u[2], '{llm,evaluation}', 'build') returning id into r2;
  insert into research_members values (r2, u[2], 'accepted', now(), null), (r2, u[3], 'accepted', now(), null), (r2, u[4], 'invited', now(), now() + interval '7 days');
  insert into research_questions (research_id, body, position) values (r2, 'How do we score free-text answers fairly?', 1);
  insert into research_milestones (research_id, title, position) values (r2, 'Scan existing work', 1), (r2, 'Design the method', 2);

  -- SYNTHETIC-DATA 3: rejected with a reason
  insert into researches (title, description, status, lead_id, created_by, reject_reason) values ('[SYNTH] Rejected: crypto price oracle', words, 'rejected', u[6], u[6], 'Scope is too broad. Pick one exchange and one asset.') returning id into r3;
  insert into research_members values (r3, u[6], 'accepted', now(), null);
  insert into research_questions (research_id, body, position) values (r3, 'Can we predict prices?', 1);
  insert into research_milestones (research_id, title, position) values (r3, 'Collect data', 1), (r3, 'Model it', 2);

  -- SYNTHETIC-DATA 4: active team research with milestones in every state
  insert into researches (title, description, status, lead_id, created_by, tags, rtype, signals) values ('[SYNTH] Active: Rust vs Go HTTP benchmark', words, 'active', u[3], u[3], '{rust,go,benchmark}', 'experiment',
    '{"description":{"typing_secs":840,"paste_attempts":2,"words":120}}') returning id into r4;
  insert into research_members values (r4, u[3], 'accepted', now(), null), (r4, u[5], 'accepted', now(), null);
  insert into research_questions (research_id, body, status, answer, position) values (r4, 'Which handles 10k connections better?', 'answered', 'Go, by a small margin at p99.', 1), (r4, 'Does the GC matter here?', 'open', null, 2);
  insert into research_milestones (research_id, title, description, status, position) values (r4, 'Design the method', 'Pick workloads', 'approved', 1) returning id into m;
  insert into milestone_submissions (milestone_id, research_id, submitted_by, explanation, links, status, reviewed_at) values (m, r4, u[3], repeat('We settled on three workloads. ', 5), '{https://github.com/synthetic/bench}', 'approved', now());
  insert into research_milestones (research_id, title, status, position) values (r4, 'Run and collect', 'submitted', 2) returning id into m;
  insert into milestone_submissions (milestone_id, research_id, submitted_by, explanation, links) values (m, r4, u[5], repeat('We ran every workload three times. ', 5), '{https://github.com/synthetic/results,https://example.com/chart.png}');
  insert into research_milestones (research_id, title, status, position) values (r4, 'Analyse', 'changes_requested', 3) returning id into m;
  insert into milestone_submissions (milestone_id, research_id, submitted_by, explanation, links, status, admin_comment, reviewed_at) values (m, r4, u[3], repeat('Charts are attached. ', 8), '{https://example.com/a}', 'changes_requested', 'Add error bars and say how many runs.', now());
  insert into research_milestones (research_id, title, status, position) values (r4, 'Draft the paper', 'not_started', 4);
  perform r_award(u[3], 'milestone_approved', m); perform r_award(u[5], 'milestone_approved', m);
  update researches set last_activity_at = now() - interval '40 days' where title = '[SYNTH] Active: Rust vs Go HTTP benchmark';   -- also shows in the 30-day inactivity list

  -- SYNTHETIC-DATA 5: admin-assigned, waiting for acceptances
  insert into researches (title, assigned, status, lead_id, created_by, instructions, deadline) values ('[SYNTH] Assigned: reproducibility audit', true, 'draft', u[4], u[4], 'Reproduce one published result.', now() + interval '21 days') returning id into r5;
  insert into research_members values (r5, u[4], 'accepted', now(), null), (r5, u[7], 'invited', now(), now() + interval '7 days');

  -- SYNTHETIC-DATA 6: final submitted, no reviewers yet (lead can invite reviewers)
  insert into researches (title, description, final_description, status, lead_id, created_by, summary) values ('[SYNTH] Final: SQLite vs Postgres for small apps', words, words, 'final_submitted', u[1], u[1], summ) returning id into r6;
  insert into research_members values (r6, u[1], 'accepted', now(), null), (r6, u[2], 'accepted', now(), null);
  insert into research_milestones (research_id, title, status, position) values (r6, 'Run and collect', 'approved', 1), (r6, 'Analyse', 'approved', 2);
  insert into research_papers (research_id, version, path, uploaded_by) values (r6, 1, r6 || '/synthetic-paper.pdf', u[1]);

  -- SYNTHETIC-DATA 7: in review, two approvals already = READY FOR ADMIN SIGN-OFF, plus one open invitation
  insert into researches (title, description, final_description, status, lead_id, created_by, summary) values ('[SYNTH] Review: static analysis false positives', words, words, 'in_review', u[2], u[2], summ) returning id into r7;
  insert into research_members values (r7, u[2], 'accepted', now(), null), (r7, u[3], 'accepted', now(), null);
  insert into research_milestones (research_id, title, status, position) values (r7, 'Run and collect', 'approved', 1), (r7, 'Analyse', 'approved', 2);
  insert into research_papers (research_id, version, path, uploaded_by) values (r7, 1, r7 || '/synthetic-paper.pdf', u[2]);
  insert into research_reviews (research_id, reviewer_id, state, rubric, verdict, nice_to_have, submitted_at, due_at) values (r7, u[1], 'submitted', rub, 'approve', 'Add a table of tools.', now(), now() + interval '7 days'), (r7, u[5], 'submitted', rub, 'approve', null, now(), now() + interval '7 days');
  insert into research_reviews (research_id, reviewer_id, state, due_at) values (r7, u[6], 'invited', now() + interval '7 days');

  -- SYNTHETIC-DATA 8: in review, one reviewer asked for changes (author can reply and upload a revised paper)
  insert into researches (title, description, final_description, status, lead_id, created_by, summary) values ('[SYNTH] Review: container cold starts', words, words, 'in_review', u[5], u[5], summ) returning id into r8;
  insert into research_members values (r8, u[5], 'accepted', now(), null);
  insert into research_milestones (research_id, title, status, position) values (r8, 'Run and collect', 'approved', 1), (r8, 'Analyse', 'approved', 2);
  insert into research_papers (research_id, version, path, uploaded_by) values (r8, 1, r8 || '/synthetic-paper.pdf', u[5]);
  insert into research_reviews (research_id, reviewer_id, state, rubric, verdict, must_fix, submitted_at, due_at) values (r8, u[3], 'accepted', null, null, null, null, now() + interval '7 days');
  insert into research_reviews (research_id, reviewer_id, state, rubric, verdict, must_fix, nice_to_have, submitted_at, due_at) values (r8, u[2], 'submitted', '{"scope":"okay","method":"weak","findings":"okay","confidence":"weak","clarity":"okay"}', 'changes', 'State how many runs per image.', 'Plot the tail latency.', now(), now() + interval '7 days');

  -- SYNTHETIC-DATA 9 and 10: completed, visible in the library (second one hidden from the library)
  insert into researches (title, description, final_description, status, lead_id, created_by, summary, tags, rtype) values ('[SYNTH] Done: WebAssembly vs JS for image resize', words, words, 'completed', u[3], u[3], summ, '{wasm,performance}', 'comparison') returning id into r9;
  insert into research_members values (r9, u[3], 'accepted', now(), null), (r9, u[5], 'accepted', now(), null);
  insert into research_milestones (research_id, title, status, position) values (r9, 'Run and collect', 'approved', 1), (r9, 'Analyse', 'approved', 2);
  insert into research_papers (research_id, version, path, uploaded_by) values (r9, 1, r9 || '/synthetic-paper.pdf', u[3]);
  insert into research_reviews (research_id, reviewer_id, state, rubric, verdict, submitted_at) values (r9, u[1], 'submitted', rub, 'approve', now()), (r9, u[2], 'submitted', rub, 'approve', now());
  insert into research_events (research_id, kind, detail) values (r9, 'completed', null);
  perform r_award(u[3], 'research_completed', r9); perform r_award(u[5], 'research_completed', r9);
  insert into researches (title, description, final_description, status, lead_id, created_by, summary, library_visible) values ('[SYNTH] Done but hidden from library', words, words, 'completed', u[2], u[2], summ, false) returning id into r10;
  insert into research_members values (r10, u[2], 'accepted', now(), null);
  insert into research_events (research_id, kind, detail) values (r10, 'completed', null);

  -- SYNTHETIC-DATA 11 and 12: on hold, withdrawn
  insert into researches (title, description, status, prev_status, lead_id, created_by) values ('[SYNTH] On hold: edge caching', words, 'on_hold', 'active', u[1], u[1]) returning id into r11;
  insert into research_members values (r11, u[1], 'accepted', now(), null);
  insert into researches (title, description, status, prev_status, lead_id, created_by) values ('[SYNTH] Withdrawn: tabs vs spaces', words, 'withdrawn', 'draft', u[7], u[7]) returning id into r12;
  insert into research_members values (r12, u[7], 'accepted', now(), null);
end $$;
