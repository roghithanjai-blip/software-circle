# Research and Members: testing guide

## Load the synthetic data
1. Run `sql/schema_research_v1.sql`, then `sql/seed_research_synthetic.sql` in the Supabase SQL Editor.
2. Sign in (password `Synthetic#123`) as any of these, one browser window or incognito each:

| Email | Role | Good for |
|---|---|---|
| synth.aarav@synthetic.test | lead | lead of "Final: SQLite vs Postgres" (invite reviewers), reviewer on one |
| synth.meera@synthetic.test | member | lead of "Pending", reviewer on "container cold starts" |
| synth.karthik@synthetic.test | member | lead of "Active: Rust vs Go" (milestones in every state) |
| synth.ananya@synthetic.test | manager | invited to "Pending" (Accept or Decline) |
| synth.rohan@synthetic.test | member | team member, reviewer on "static analysis" |
| synth.vikram@synthetic.test | member | lead of the rejected one (edit and resubmit) |
| synth.neha@synthetic.test | probationer | invited to the assigned research (Accept it) |
| synth.old@synthetic.test | former member | should see no research, no Members, no library |

Your own admin account handles approvals, milestone reviews, sign-off, hold, restore, delete and assign.

## Things to try
- Admin, Research, Approvals: approve or reject "Pending" (rejecting needs a reason). Review the submitted milestone on "Rust vs Go".
- "Static analysis false positives" already has two approving reviews: sign it off (Completed, points to the team, appears in the Library).
- Karthik: resubmit the changes-requested milestone, then Final submission (the paper upload needs a real PDF).
- Type in the description box and try to paste: it is refused. The admin page then shows "typed over N min, M paste attempts".
- Members: search, filter by role. Phone, roll number and email never appear.
- Admin, Research, Assign: assign a topic to two people; both must accept before it turns active.

## Removing the synthetic data
Run `sql/cleanup_research_synthetic.sql`. It deletes only rows whose title starts with `[SYNTH]` or whose email ends with `@synthetic.test`. Find every marker in the code with: `git grep -n SYNTHETIC-DATA`. The JavaScript contains no synthetic data; it reads everything from the database.

## What was tested
**Database (84 checks on PostgreSQL 16 with simulated sign-ins, plus follow-up checks as the owner):** role gating, former members seeing nothing, active-research limit and team cap, invitations (accept, decline, expiry), submit validations (word count, questions, two milestones), approve and reject with a required reason, typing and paste signals accumulating, question and milestone edit rights and the locked approved milestone, evidence rules (length, 1 to 5 links, http only), milestone review and points awarded once per member, the final submission checks (paper, summary, confidence, all milestones approved), paper path and size checks, peer review (own team cannot review, rubric, verdict, re-review after a revised paper), sign-off and completion points, hold, restore, withdraw, soft delete, library hide, assigned research flow, private storage access for members and reviewers, and the admin queue being invisible to members. Points: no duplicates.
**Screens (simulated browser, fake data):** Members list, search and safe links; Research tabs; create, accept and decline; the seven workspace sections in order; paste and drop blocked with a message; autosave with paste count; starter chips; questions; paper upload then register; the structured summary payload; reviewer picker; evidence submit; reviewer form; admin queue, approve, reject with reason, all-research filter, assign, sign-off, send back, hold.

## Not tested
- Against a real Supabase project (PostgREST, real Storage, real Auth).
- In a real browser, on a phone, or with real PDFs and real dictation or autofill.
- Load, and the final Stitch look (screens use plain styling for now).
