// research.js: member Research screens. Every rule (limits, who may do what, points) is enforced in the database
// (schema_research_v1.sql); this file only calls it and shows the result.
import { el, sb, rpc, toast, empty, timeAgo, fmtDate } from './core.js';
import { memberPicker, avatar } from './members.js';

const CHIP = { draft: '', pending: 'info', active: 'ok', final_submitted: 'info', in_review: 'info', completed: 'ok', rejected: 'bad', on_hold: 'warn', withdrawn: 'warn', approved: 'ok', submitted: 'info', changes_requested: 'warn', in_progress: 'info' };
const label = s => String(s).replace(/_/g, ' ');
export const statusChip = s => el('span', { class: 'chip ' + (CHIP[s] || '') }, label(s));
const TYPES = [['', 'Not set'], ['experiment', 'Experiment or benchmark'], ['build', 'Build and evaluate'], ['comparison', 'Tool or technology comparison'], ['review', 'Reading or literature review'], ['case', 'Case study or exploration']];
const STARTERS = ['Define the question', 'Scan existing work', 'Design the method', 'Run and collect', 'Analyse', 'Draft the paper'];
const RUBRIC = [['scope', 'Question and scope'], ['method', 'Method and reproducibility'], ['findings', 'Findings backed by evidence'], ['confidence', 'Honest confidence and limitations'], ['clarity', 'Clarity']];
const RLABEL = [['weak', 'Weak'], ['okay', 'Okay'], ['strong', 'Strong']];
const safe = u => /^https?:\/\/[^/@\s]+(\/\S*)?$/.test(u || '') ? u : null;
export const link = (u, t) => safe(u) ? el('a', { href: u, target: '_blank', rel: 'noopener noreferrer' }, t || u) : el('span', {}, t || u);
const words = t => (t || '').trim() ? (t.trim().split(/\s+/).length) : 0;
export const field = (t, c) => el('label', {}, t, c);
export const opt = (rows, sel) => rows.map(([v, l]) => el('option', { value: v, selected: v === sel }, l));
export async function signedLink(bucket, path, text) {
  const { data } = await sb.storage.from(bucket).createSignedUrl(path, 300);
  return data?.signedUrl ? el('a', { href: data.signedUrl, target: '_blank', rel: 'noopener noreferrer' }, text) : el('span', { class: 'muted' }, 'File unavailable');
}

// A text box for the two description fields: paste is blocked, typing time is measured, and it autosaves.
// The paste block is a nudge, not a lock (dictation, autofill or retyping can get around it), and the screen says so.
export function typedBox({ rid, fieldName, value, locked, minWords }) {
  const ta = el('textarea', { rows: 8, 'aria-label': fieldName === 'description' ? 'Description' : 'Final description' }, value || '');
  const count = el('span', { class: 'mono muted' }), note = el('span', { class: 'mono muted' });
  let typing = 0, paste = 0, last = 0, dirty = false, timer = null;
  const upd = () => { const n = words(ta.value); count.textContent = `${n} / ${minWords} words`; count.style.color = n >= minWords ? 'var(--ok)' : ''; };
  const save = async () => {
    clearTimeout(timer); if (!dirty && !paste) return;
    const t = typing, p = paste, text = ta.value; typing = 0; paste = 0; dirty = false;
    const { error } = await sb.rpc('r_save_text', { p_rid: rid, p_field: fieldName, p_text: text, p_typing: t, p_paste: p });
    if (error) { typing += t; paste += p; dirty = true; note.textContent = 'Could not save: ' + error.message; } else note.textContent = 'Saved';
  };
  if (locked) ta.readOnly = true;
  else {
    const stop = e => { e.preventDefault(); paste++; note.textContent = 'Pasting is switched off here. Type it in your own words.'; clearTimeout(timer); timer = setTimeout(save, 3000); };
    ta.addEventListener('paste', stop); ta.addEventListener('drop', stop);
    ta.addEventListener('beforeinput', e => { if (/^insertFrom(Paste|Drop|PasteAsQuotation)$/.test(e.inputType || '')) stop(e); });
    ta.addEventListener('input', () => { const now = Date.now(); if (last && now - last < 5000) typing += Math.round((now - last) / 1000); last = now; dirty = true; upd(); clearTimeout(timer); timer = setTimeout(save, 3000); note.textContent = ''; });
    ta.addEventListener('blur', save);
  }
  upd();
  return { node: el('div', { class: 'stack' }, ta, el('div', { class: 'row spread' }, count, note)), save };
}

// ---------------------------------------------------------------- list screens
export async function researchHome(main, me) {
  let tab = 'mine';
  const body = el('div', { class: 'stack' }), tabs = el('div', { class: 'row' });
  const go = id => '#/research/' + id;
  const respond = (fn, id, yes) => async () => { try { await rpc(fn, fn === 'r_respond' ? { p_rid: id, p_accept: yes } : { p_rid: id, p_accept: yes }); draw(); } catch {} };

  async function mine() {
    const rows = await rpc('r_list');
    const title = el('input', { placeholder: 'Title of a new research', 'aria-label': 'New research title' }), type = el('select', { 'aria-label': 'Research type' }, opt(TYPES, '')), tags = el('input', { placeholder: 'tags, comma separated' });
    const create = async () => { try { const id = await rpc('r_create', { p_title: title.value, p_tags: tags.value.split(',').map(t => t.trim()).filter(Boolean), p_type: type.value || null }); location.hash = go(id); } catch {} };
    return [el('div', { class: 'panel stack' }, el('h3', {}, 'Start a research'), el('div', { class: 'row' }, el('div', { style: { flex: 2, minWidth: '220px' } }, title), type, el('div', { style: { flex: 1, minWidth: '140px' } }, tags), el('button', { class: 'btn primary', onclick: create }, 'Create draft'))),
      ...(rows.length ? rows.map(r => el('div', { class: 'panel row' }, el('div', { class: 'grow' }, el('a', { href: go(r.id) }, el('b', {}, r.title)),
          el('div', { class: 'mono muted' }, `${r.is_lead ? 'Lead' : r.my_state === 'invited' ? 'Invited' : 'Member'} · ${r.ms_done}/${r.ms_total} milestones · team of ${r.team}${r.assigned ? ' · assigned' : ''}${r.deadline ? ' · due ' + fmtDate(r.deadline) : ''}`)),
        statusChip(r.status), r.my_state === 'invited' ? [el('button', { class: 'btn primary', onclick: respond('r_respond', r.id, true) }, 'Accept'), el('button', { class: 'btn', onclick: respond('r_respond', r.id, false) }, 'Decline')] : null))
        : [empty('No research yet', 'Start one above, or wait for an invitation or an assignment.')])];
  }
  async function reviews() {
    const rows = await rpc('r_my_reviews');
    return rows.length ? rows.map(r => el('div', { class: 'panel row' }, el('div', { class: 'grow' }, el('a', { href: go(r.research_id) }, el('b', {}, r.title)), el('div', { class: 'mono muted' }, r.due_at ? 'Due ' + fmtDate(r.due_at) : '')),
      el('span', { class: 'chip ' + (r.state === 'submitted' ? 'ok' : 'info') }, r.state === 'submitted' ? (r.verdict === 'approve' ? 'approved' : 'changes asked') : r.state),
      r.state === 'invited' ? [el('button', { class: 'btn primary', onclick: async () => { try { await rpc('r_review_respond', { p_rid: r.research_id, p_accept: true }); draw(); } catch {} } }, 'Accept'),
        el('button', { class: 'btn', onclick: async () => { try { await rpc('r_review_respond', { p_rid: r.research_id, p_accept: false }); draw(); } catch {} } }, 'Decline')] : null))
      : [empty('No reviews', 'When someone invites you to review their research it appears here.')];
  }
  async function library() {
    const rows = await rpc('r_library'), q = el('input', { placeholder: 'Search the library', 'aria-label': 'Search the library' }), out = el('div', { class: 'stack' });
    const show = () => { const s = q.value.trim().toLowerCase(); const hit = rows.filter(r => !s || (r.title + ' ' + (r.tags || []).join(' ') + ' ' + (r.summary?.question || '')).toLowerCase().includes(s));
      out.replaceChildren(...(hit.length ? hit.map(r => el('div', { class: 'panel stack' }, el('div', { class: 'row spread' }, el('a', { href: go(r.id) }, el('h3', {}, r.title)), el('span', { class: 'chip ok' }, `${r.approved_reviews} approving reviews`)),
        r.summary ? el('p', { class: 'muted' }, r.summary.question) : null, el('div', { class: 'row' }, ...(r.tags || []).map(t => el('span', { class: 'chip' }, t)), el('span', { class: 'mono muted' }, `${r.team_names || r.lead_name}`)))) : [empty('Nothing here yet', 'Completed research appears in the library.')])); };
    q.addEventListener('input', show); show(); return [q, out];
  }
  const draw = async () => {
    tabs.replaceChildren(...[['mine', 'My research'], ['reviews', 'Reviews'], ['library', 'Library']].map(([k, t]) => el('button', { class: 'btn ' + (tab === k ? 'primary' : 'ghost'), onclick: () => { tab = k; draw(); } }, t)));
    try { body.replaceChildren(...(await ({ mine, reviews, library }[tab])())); } catch (e) { body.replaceChildren(empty('Could not load', e.message)); }
  };
  main.replaceChildren(el('div', { class: 'stack' }, el('div', { class: 'row spread' }, el('h1', {}, 'Research'), el('a', { class: 'btn ghost', href: 'docs/RESEARCH_PAPER_TEMPLATE.md', download: 'RESEARCH_PAPER_TEMPLATE.md' }, 'Paper template (Markdown)')), tabs, body));
  await draw();
}

// ---------------------------------------------------------------- one research
export async function researchView(main, me, hash) {
  const rid = hash.split('/')[2], again = () => researchView(main, me, hash);
  const [rq, mq, qq, sq, pq, vq, ppl, tl, minw, minc] = await Promise.all([
    sb.from('researches').select('*').eq('id', rid).maybeSingle(),
    sb.from('research_milestones').select('*').eq('research_id', rid).is('deleted_at', null).order('position'),
    sb.from('research_questions').select('*').eq('research_id', rid).order('position'),
    sb.from('milestone_submissions').select('*').eq('research_id', rid).order('created_at', { ascending: false }),
    sb.from('research_papers').select('*').eq('research_id', rid).order('version', { ascending: false }),
    sb.from('research_reviews').select('*').eq('research_id', rid).neq('state', 'removed').order('created_at'),
    sb.rpc('r_people', { p_rid: rid }), sb.rpc('r_timeline', { p_rid: rid }),
    sb.from('platform_settings').select('value').eq('key', 'research_min_words').maybeSingle(), sb.from('platform_settings').select('value').eq('key', 'research_min_chars').maybeSingle(),
  ]);
  const r = rq.data;
  if (!r) return main.replaceChildren(empty('Research not found', 'It may not be shared with you.', el('a', { class: 'btn', href: '#/research' }, 'Back to Research')));
  const MINW = Number(minw.data?.value ?? 100), MINC = Number(minc.data?.value ?? 100);
  const people = ppl.data || [], name = id => people.find(p => p.user_id === id)?.full_name || 'Someone';
  const team = people.filter(p => p.kind === 'member'), mine = team.find(p => p.user_id === me.id), invited = mine?.state === 'invited', isMember = mine?.state === 'accepted', isLead = r.lead_id === me.id;
  const myReview = (vq.data || []).find(v => v.reviewer_id === me.id);
  const editable = isMember && ['draft', 'active', 'rejected'].includes(r.status), ms = mq.data || [], approvedAll = ms.length >= 2 && ms.every(m => m.status === 'approved');
  const run = async (fn, ok) => { try { await fn(); if (ok) toast(ok, 'ok'); await again(); } catch { /* the database message is already shown */ } };
  const act = (t, fn, ok, cls = '') => el('button', { class: 'btn ' + cls, onclick: () => run(fn, ok) }, t);
  const sec = (title, kids, open = true) => el('details', { class: 'panel stack', open }, el('summary', {}, el('h2', { style: { display: 'inline' } }, title)), el('div', { class: 'stack', style: { marginTop: '12px' } }, kids));
  const flush = [];   // typed boxes to save before a status-changing action

  // ----- header, banners, top-level actions
  const head = el('div', { class: 'stack' }, el('a', { href: '#/research' }, '← Research'),
    el('div', { class: 'row spread' }, el('h1', {}, r.title), statusChip(r.status)),
    el('div', { class: 'row' }, ...(r.tags || []).map(t => el('span', { class: 'chip' }, t)), r.rtype ? el('span', { class: 'chip info' }, TYPES.find(t => t[0] === r.rtype)?.[1]) : null, r.deadline ? el('span', { class: 'mono muted' }, 'Due ' + fmtDate(r.deadline)) : null),
    r.status === 'rejected' && r.reject_reason ? el('p', { class: 'note' }, 'Not approved: ' + r.reject_reason) : null,
    r.assigned && r.instructions ? el('p', { class: 'note' }, 'Instructions from the admin: ' + r.instructions) : null,
    invited ? el('div', { class: 'panel row' }, el('span', { class: 'grow' }, 'You are invited to join this research.'), act('Accept', () => rpc('r_respond', { p_rid: rid, p_accept: true }), 'Joined.', 'primary'), act('Decline', () => rpc('r_respond', { p_rid: rid, p_accept: false }))) : null,
    r.summary ? el('div', { class: 'panel stack' }, el('span', { class: 'mono muted' }, 'Summary'), el('b', {}, r.summary.question), el('p', { class: 'muted' }, r.summary.method),
      el('ul', {}, (r.summary.findings || []).map(f => el('li', {}, f))), el('p', {}, el('span', { class: 'chip ' + (r.summary.confidence === 'High' ? 'ok' : r.summary.confidence === 'Low' ? 'warn' : 'info') }, r.summary.confidence + ' confidence'), ' ' + r.summary.confidence_why),
      el('p', { class: 'muted' }, 'Would change my mind: ' + r.summary.would_change), el('p', { class: 'muted' }, 'Limitations: ' + r.summary.limitations), el('ul', {}, (r.summary.next_steps || []).map(f => el('li', {}, 'Next: ' + f))), r.summary.data_code ? link(r.summary.data_code, 'Data and code') : null) : null,
    el('div', { class: 'row' },
      isLead && !r.assigned && ['draft', 'rejected'].includes(r.status) ? act('Submit for approval', async () => { for (const f of flush) await f(); await rpc('r_submit_for_approval', { p_rid: rid }); }, 'Sent to the admins for approval.', 'primary') : null,
      isLead && !['completed', 'withdrawn'].includes(r.status) ? act('Withdraw', async () => { if (confirm('Withdraw this research? Nothing is deleted and an admin can restore it.')) await rpc('r_action', { p_rid: rid, p_action: 'withdraw' }); else throw new Error('cancelled'); }) : null));

  // ----- topic
  const t = el('input', { value: r.title }), tg = el('input', { value: (r.tags || []).join(', ') }), ty = el('select', {}, opt(TYPES, r.rtype || ''));
  const topic = sec('1. Topic', isLead && ['draft', 'rejected', 'pending'].includes(r.status)
    ? [field('Title', t), field('Tags', tg), field('Type (only changes the method prompts in the paper template)', ty), el('div', {}, act('Save topic', () => rpc('r_set_topic', { p_rid: rid, p_title: t.value, p_tags: tg.value.split(',').map(x => x.trim()).filter(Boolean), p_type: ty.value || null }), 'Saved.'))]
    : [el('p', {}, r.title), el('p', { class: 'muted' }, 'The topic is locked after approval. An admin can change it.')], false);

  // ----- description (typed, no paste)
  const desc = typedBox({ rid, fieldName: 'description', value: r.description, locked: !editable, minWords: MINW }); flush.push(desc.save);
  const description = sec('2. Description', [el('p', { class: 'muted' }, 'Type this in your own words. What do you think needs researching, and why?'), desc.node,
    el('p', { class: 'mono muted' }, 'Pasting is switched off in this box. That is a nudge to think it through, not a lock: dictation or retyping still works.')]);

  // ----- questions
  const qs = (qq.data || []).map(q => {
    const body = el('input', { value: q.body, disabled: !editable }), st = el('select', { disabled: !editable }, opt([['open', 'Open'], ['answered', 'Answered'], ['dropped', 'Dropped']], q.status)), ans = el('input', { value: q.answer || '', placeholder: 'Short answer (pasting is fine here)', disabled: !editable });
    return el('div', { class: 'panel stack' }, el('div', { class: 'row' }, el('div', { class: 'grow' }, body), st), q.status !== 'open' || editable ? ans : null,
      editable ? el('div', {}, act('Save', () => rpc('r_q_save', { p_rid: rid, p_qid: q.id, p_body: body.value, p_status: st.value, p_answer: ans.value || null }), 'Saved.')) : null);
  });
  const nq = el('input', { placeholder: 'Add a question' });
  const questions = sec(`3. Questions (${qq.data?.length || 0})`, [...qs, editable ? el('div', { class: 'row' }, el('div', { class: 'grow' }, nq), act('Add', () => rpc('r_q_save', { p_rid: rid, p_qid: null, p_body: nq.value }), null, 'primary')) : null]);

  // ----- milestones and evidence
  const subs = sq.data || [];
  const rows = ms.map(m => {
    const mySubs = subs.filter(s => s.milestone_id === m.id), lastSub = mySubs[0];
    const locked = mySubs.some(s => s.status === 'approved');
    const canSubmit = isMember && r.status === 'active' && ms.length >= 2 && ['not_started', 'in_progress', 'changes_requested'].includes(m.status);
    const ex = el('textarea', { rows: 3, placeholder: `What did you find, or what convinced you this is done? At least ${MINC} characters.` }), links = el('textarea', { rows: 2, placeholder: 'Evidence links, one per line (up to 5)' });
    return el('div', { class: 'panel stack' }, el('div', { class: 'row spread' }, el('b', {}, m.title), el('span', { class: 'row' }, m.due ? el('span', { class: 'mono muted' }, 'Due ' + fmtDate(m.due)) : null, statusChip(m.status))),
      m.description ? el('p', { class: 'muted' }, m.description) : null,
      lastSub?.admin_comment ? el('p', { class: 'note' }, 'Admin: ' + lastSub.admin_comment) : null,
      lastSub ? el('p', { class: 'mono muted' }, `Last submission ${timeAgo(lastSub.created_at)} by ${name(lastSub.submitted_by)}: `, ...(lastSub.links || []).map((l, i) => [link(l, 'link ' + (i + 1)), ' '])) : null,
      isMember && m.status === 'not_started' && r.status === 'active' ? act('Start', () => rpc('r_m_start', { p_mid: m.id })) : null,
      canSubmit ? el('div', { class: 'stack' }, ex, links, el('div', {}, act('Submit evidence', () => rpc('r_m_submit', { p_mid: m.id, p_explanation: ex.value, p_links: links.value.split('\n').map(x => x.trim()).filter(Boolean) }), 'Submitted for review.', 'primary'))) : null,
      ms.length < 2 && isMember && r.status === 'active' ? el('p', { class: 'mono muted' }, 'Evidence unlocks once there are at least two milestones.') : null,
      editable && !locked ? act('Rename', async () => { const v = prompt('Milestone title', m.title); if (v) await rpc('r_m_save', { p_rid: rid, p_mid: m.id, p_title: v, p_desc: m.description, p_due: m.due }); else throw new Error('cancelled'); }, 'Saved.', 'ghost') : null);
  });
  const nm = el('input', { placeholder: 'New milestone title' }), nd = el('input', { type: 'date', 'aria-label': 'Due date (optional)' });
  const addM = title => rpc('r_m_save', { p_rid: rid, p_mid: null, p_title: title, p_due: nd.value || null });
  const milestones = sec(`4. Milestones (${ms.length})`, [...rows, editable ? el('div', { class: 'stack' }, el('div', { class: 'row' }, el('div', { class: 'grow' }, nm), nd, act('Add', () => addM(nm.value), null, 'primary')),
    el('div', { class: 'row' }, el('span', { class: 'mono muted' }, 'Suggested starters:'), ...STARTERS.map(s => el('button', { class: 'btn ghost', type: 'button', onclick: () => run(() => addM(s)) }, '+ ' + s)))) : null]);

  // ----- final submission
  const fin = typedBox({ rid, fieldName: 'final_description', value: r.final_description, locked: !(isMember && r.status === 'active'), minWords: MINW });
  const S = r.summary || {}, sIn = (k, ph) => el('input', { value: S[k] || '', placeholder: ph }), list3 = (k, ph) => [0, 1, 2].map(i => el('input', { value: (S[k] || [])[i] || '', placeholder: ph + ' ' + (i + 1) }));
  const sq_ = sIn('question', 'The research question'), sm_ = sIn('method', 'Method in 2 to 3 sentences'), sf_ = list3('findings', 'Key finding'), sc_ = el('select', {}, opt([['High', 'High'], ['Medium', 'Medium'], ['Low', 'Low']], S.confidence || 'Medium')),
    scw = sIn('confidence_why', 'Why this confidence?'), swc = sIn('would_change', 'What would change my conclusion?'), sl_ = sIn('limitations', 'Limitations'), sn_ = list3('next_steps', 'Next step'), sd_ = sIn('data_code', 'Data and code link (or why it cannot be shared)');
  const pick = el('input', { type: 'file', accept: 'application/pdf', 'aria-label': 'Choose the paper PDF' });
  const upload = () => run(async () => {
    const f = pick.files[0]; if (!f) throw (toast('Choose a PDF first.', 'bad'), new Error('none'));
    if (f.type !== 'application/pdf' || f.size > 20 * 1048576) throw (toast('The paper must be a PDF under 20 MB.', 'bad'), new Error('bad'));
    const path = `${rid}/${Date.now()}-${f.name.replace(/[^A-Za-z0-9._-]/g, '_').replace(/^[._-]+/, 'paper-')}`.replace(/(\.pdf)?$/i, '.pdf').replace(/\.pdf\.pdf$/i, '.pdf');
    const up = await sb.storage.from('research').upload(path, f, { contentType: 'application/pdf' }); if (up.error) throw (toast(up.error.message, 'bad'), up.error);
    try { await rpc('r_paper_register', { p_rid: rid, p_path: path }); } catch (e) { await sb.storage.from('research').remove([path]); throw e; }
  }, 'Paper uploaded.');
  const papers = await Promise.all((pq.data || []).map(async p => el('div', { class: 'row' }, el('span', { class: 'chip' }, 'v' + p.version), await signedLink('research', p.path, 'Download paper'), el('span', { class: 'mono muted' }, timeAgo(p.created_at)))));
  const finalSec = sec('5. Final submission', [
    el('p', { class: 'muted' }, approvedAll ? 'All milestones are approved. You can submit the research.' : 'Unlocks when every milestone is approved. Only the lead presses Submit.'),
    el('div', { class: 'row' }, el('a', { href: 'docs/RESEARCH_PAPER_TEMPLATE.md', download: 'RESEARCH_PAPER_TEMPLATE.md' }, 'Download the paper template (Markdown)')),
    ...papers, isMember && ['active', 'in_review', 'final_submitted'].includes(r.status) ? el('div', { class: 'row' }, pick, act('Upload paper (PDF)', upload)) : null,
    el('p', { class: 'muted' }, 'In your own words, what did you do and what did you learn?'), fin.node,
    isLead && r.status === 'active' ? el('div', { class: 'stack' }, el('h3', {}, 'Structured summary'), sq_, sm_, ...sf_, field('Confidence', sc_), scw, swc, sl_, ...sn_, sd_,
      act('Submit research', async () => { await fin.save(); await rpc('r_final_submit', { p_rid: rid, p_summary: { question: sq_.value, method: sm_.value, findings: sf_.map(i => i.value.trim()).filter(Boolean), confidence: sc_.value, confidence_why: scw.value, would_change: swc.value, limitations: sl_.value, next_steps: sn_.map(i => i.value.trim()).filter(Boolean), data_code: sd_.value || null } }); }, 'Research submitted.', approvedAll ? 'primary' : '')) : null], r.status === 'active' && approvedAll);

  // ----- peer review
  const revs = vq.data || [], canInvite = (isLead) && ['final_submitted', 'in_review'].includes(r.status);
  const revCards = revs.map(v => el('div', { class: 'panel stack' }, el('div', { class: 'row spread' }, el('b', {}, name(v.reviewer_id)), el('span', { class: 'chip ' + (v.state === 'submitted' ? (v.verdict === 'approve' ? 'ok' : 'warn') : 'info') }, v.state === 'submitted' ? (v.verdict === 'approve' ? 'approved' : 'changes requested') : v.state)),
    v.state === 'submitted' ? [el('div', { class: 'row' }, ...RUBRIC.map(([k, l]) => el('span', { class: 'chip ' + ({ strong: 'ok', okay: 'info', weak: 'warn' }[v.rubric?.[k]] || '') }, `${l}: ${v.rubric?.[k]}`))),
      v.must_fix ? el('p', {}, el('b', {}, 'Must fix: '), v.must_fix) : null, v.nice_to_have ? el('p', { class: 'muted' }, 'Nice to have: ' + v.nice_to_have) : null,
      v.reply ? el('p', { class: 'note' }, 'Author reply: ' + v.reply) : null,
      isMember ? el('div', { class: 'row' }, ((rp) => [el('div', { class: 'grow' }, rp), act('Reply', () => rpc('r_review_reply', { p_rid: rid, p_review: v.id, p_text: rp.value }), 'Reply saved.')])(el('input', { value: v.reply || '', placeholder: 'Reply to this review' }))) : null] : null));
  const rub = Object.fromEntries(RUBRIC.map(([k]) => [k, el('select', {}, el('option', { value: '' }, 'Choose…'), opt(RLABEL, ''))])), must = el('textarea', { rows: 3, placeholder: 'Must fix' }), nice = el('textarea', { rows: 3, placeholder: 'Nice to have' }), verdict = el('select', {}, el('option', { value: '' }, 'Verdict…'), opt([['approve', 'Approve'], ['changes', 'Request changes']], ''));
  const reviewForm = myReview?.state === 'accepted' && r.status === 'in_review' ? el('div', { class: 'panel stack' }, el('h3', {}, 'Your review'), ...RUBRIC.map(([k, l]) => field(l, rub[k])), must, nice, verdict,
    el('div', {}, act('Submit review', () => rpc('r_review_submit', { p_rid: rid, p_rubric: Object.fromEntries(RUBRIC.map(([k]) => [k, rub[k].value])), p_must: must.value, p_nice: nice.value, p_verdict: verdict.value }), 'Review submitted.', 'primary'))) : null;
  const review = sec('6. Peer review', [
    myReview?.state === 'invited' ? el('div', { class: 'panel row' }, el('span', { class: 'grow' }, 'You were asked to review this research.'), act('Accept', () => rpc('r_review_respond', { p_rid: rid, p_accept: true }), null, 'primary'), act('Decline', () => rpc('r_review_respond', { p_rid: rid, p_accept: false }))) : null,
    reviewForm, ...revCards, !revs.length ? el('p', { class: 'muted' }, 'No reviewers yet.') : null,
    canInvite ? el('div', {}, act('Invite a reviewer', async () => { await memberPicker({ title: 'Invite a reviewer', exclude: [...team.map(p => p.user_id), ...people.filter(p => p.kind === 'reviewer').map(p => p.user_id)], onPick: m => run(() => rpc('r_review_invite', { p_rid: rid, p_user: m.user_id }), 'Reviewer invited.') }); throw new Error('picker'); }, null, 'primary')) : null], ['final_submitted', 'in_review', 'completed'].includes(r.status) || !!myReview);

  // ----- team and timeline
  const teamSec = sec('Team', [...team.map(p => el('div', { class: 'row' }, avatar(p.full_name, p.avatar_path), el('span', { class: 'grow' }, p.full_name, p.is_lead ? el('span', { class: 'chip', style: { marginLeft: '8px' } }, 'lead') : null), el('span', { class: 'chip ' + (p.state === 'accepted' ? 'ok' : 'info') }, p.state),
    isLead && !p.is_lead ? act('Remove', () => rpc('r_remove_member', { p_rid: rid, p_user: p.user_id })) : null)),
    isLead && ['draft', 'pending', 'active', 'rejected'].includes(r.status) ? el('div', {}, act('Invite a teammate', async () => { await memberPicker({ title: 'Invite a teammate', exclude: team.map(p => p.user_id), onPick: m => run(() => rpc('r_invite', { p_rid: rid, p_user: m.user_id }), 'Invitation sent.') }); throw new Error('picker'); })) : null,
    isMember && !isLead ? el('div', {}, act('Leave this team', async () => { if (confirm('Leave this research team? Points you already earned are kept.')) await rpc('r_leave', { p_rid: rid }); else throw new Error('cancelled'); })) : null]);
  const timeline = sec('Activity', (tl.data || []).length ? (tl.data || []).slice(0, 30).map(e => el('div', { class: 'row' }, el('span', { class: 'mono muted' }, timeAgo(e.at)), el('span', {}, `${label(e.kind)}${e.actor_name ? ' · ' + e.actor_name : ''}${e.detail ? ' · ' + e.detail : ''}`))) : [el('p', { class: 'muted' }, 'Nothing yet.')], false);

  main.replaceChildren(el('div', { class: 'split' }, el('div', { class: 'stack', style: { gap: '16px' } }, head, topic, description, questions, milestones, finalSec, review), el('aside', { class: 'stack' }, teamSec, timeline)));
}
