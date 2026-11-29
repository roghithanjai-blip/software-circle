-- SYNTHETIC-DATA CLEANUP: removes everything created by seed_research_synthetic.sql and nothing else.
-- Research rows cascade to their members, questions, milestones, submissions, papers, reviews, events and versions.
-- Deleting the synthetic users also removes their profiles, points, notifications and login history.
delete from researches where title like '[SYNTH]%';
delete from auth.users where email like '%@synthetic.test';
select (select count(*) from researches where title like '[SYNTH]%') as research_left, (select count(*) from auth.users where email like '%@synthetic.test') as users_left;
