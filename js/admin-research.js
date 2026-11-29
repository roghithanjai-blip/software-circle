// admin-research.js: admin Research panel. Approvals queue, all research, assign, and the full research page.
// Rules are enforced in the database; admin edits to questions and milestones are logged and the team is notified there.
import { el, sb, rpc, toast, empty, timeAgo, fmtDate } from './core.js';
import { memberPicker, avatar } from './members.js';
import { statusChip, link, signedLink, field, opt } from './research.js';

const label = s => String(s).replace(/_/g, ' ');
const go = id => '#/research/' + id;
const ask = (msg, def = '') => { const v = prompt(msg, def); if (v === null) throw new Error('cancelled'); return v; };

export async function adminResearchHome(main) {
  let tab = 'queue';
  const body = el('div', { class: 'stack' }), tabs = el('div', { class: 'row' });
  const quiet = fn => async () => { try { await fn(); draw(); } catch { /* shown by rpc() or cancelled */ } };

  async function queue() {
    const [rows, idle] = await Promise.all([rpc('r_queue'), rpc('r_inactive')]);
    const KIND = { approval: 'New research', milestone: 'Milestone evidence', signoff: 'Ready for sign-off' };
    return [rows.length ? el('div', { class: 'stack' }, rows.map(q => el('div', { class: 'panel row' }, el('span', { class: 'chip info' }, KIND[q.kind]), el('div', { class: 'grow' }, el('a', { href: go(q.research_id) }, el('b', {}, q.title)), el('div', { class: 'mono muted' }, `${q.who || ''} · ${timeAgo(q.at)}`)),
      q.kind === 'approval' ? [el('button', { class: 'btn primary', onclick: quiet(() => rpc('r_admin_decide', { p_rid: q.research_id, p_approve: true })) }, 'Approve'),
        el('button', { class: 'btn', onclick: quiet(() => rpc('r_admin_decide', { p_rid: q.research_id, p_approve: false, p_reason: ask('Reason for rejecting (the team will see it)') })) }, 'Reject')] : el('a', { class: 'btn', href: go(q.research_id) }, 'Open')))) : empty('Nothing to approve', 'New researches, evidence and sign-offs show up here.'),
      idle.length ? el('div', { class: 'panel stack' }, el('h3', {}, 'No activity for 30 days'), idle.map(i => el('div', { class: 'row' }, el('a', { href: go(i.id) }, i.title), el('span', { class: 'mono muted' }, 'last active ' + timeAgo(i.last_activity_at))))) : null];
  }
  async function all() {
    const { data, error } = await sb.from('researches').select('id,title,status,tags,deleted_at,updated_at,lead:profiles!researches_lead_id_fkey(full_name)').order('updated_at', { ascending: false });
    if (error) throw error;
    const q = el('input', { placeholder: 'Search title or tag', 'aria-label': 'Search research' }), st = el('select', { style: { width: 'auto' }, 'aria-label': 'Filter by status' }, el('option', { value: 'all' }, 'All statuses'), ['draft', 'pending', 'active', 'final_submitted', 'in_review', 'completed', 'rejected', 'on_hold', 'withdrawn'].map(s => el('option', { value: s }, label(s))));
    const del = el('input', { type: 'checkbox' }), out = el('div', { class: 'stack' });
    const show = () => { const s = q.value.trim().toLowerCase(); const hit = data.filter(r => (st.value === 'all' || r.status === st.value) && (del.checked || !r.deleted_at) && (!s || (r.title + ' ' + (r.tags || []).join(' ') + ' ' + (r.lead?.full_name || '')).toLowerCase().includes(s)));
      out.replaceChildren(...(hit.length ? hit.map(r => el('div', { class: 'panel row' }, el('div', { class: 'grow' }, el('a', { href: go(r.id) }, el('b', {}, r.title + (r.deleted_at ? ' (deleted)' : ''))), el('div', { class: 'mono muted' }, `${r.lead?.full_name || 'No lead'} · ${timeAgo(r.updated_at)}`)), statusChip(r.status))) : [empty('No research matches', 'Change the filters.')])); };
    for (const x of [q, st, del]) x.addEventListener(x === q ? 'input' : 'change', show); show();
    return [el('div', { class: 'row' }, el('div', { class: 'grow' }, q), st, el('label', { class: 'chk muted' }, del, 'Show deleted')), out];
  }
  async function assign() {
    const topic = el('input', { placeholder: 'Topic' }), instr = el('textarea', { rows: 3, placeholder: 'Instructions (optional)' }), due = el('input', { type: 'date' }), picked = [];
    const chosen = el('div', { class: 'row' }), lead = el('select', { 'aria-label': 'Lead' });
    const redraw = () => { chosen.replaceChildren(...picked.map(m => el('span', { class: 'chip' }, m.full_name)), el('button', { class: 'btn ghost', type: 'button', onclick: () => memberPicker({ title: 'Add a member', exclude: picked.map(p => p.user_id), onPick: m => { picked.push(m); redraw(); } }) }, '+ Add member'));
      lead.replaceChildren(...picked.map(m => el('option', { value: m.user_id }, m.full_name))); };
    redraw();
    return [el('div', { class: 'panel stack', style: { maxWidth: '640px' } }, el('h3', {}, 'Assign a research'), field('Topic', topic), el('div', {}, el('span', { class: 'muted' }, 'Members'), chosen), field('Lead (for teams)', lead), field('Deadline (optional)', due), instr,
      el('div', {}, el('button', { class: 'btn primary', onclick: quiet(async () => { await rpc('r_assign', { p_title: topic.value, p_users: picked.map(p => p.user_id), p_lead: lead.value || null, p_deadline: due.value ? new Date(due.value + 'T23:59:00').toISOString() : null, p_instr: instr.value || null }); toast('Assigned. Each member must accept.', 'ok'); tab = 'queue'; }) }, 'Assign')))];
  }
  const draw = async () => {
    tabs.replaceChildren(...[['queue', 'Approvals'], ['all', 'All research'], ['assign', 'Assign']].map(([k, t]) => el('button', { class: 'btn ' + (tab === k ? 'primary' : 'ghost'), onclick: () => { tab = k; draw(); } }, t)));
    try { body.replaceChildren(...(await ({ queue, all, assign }[tab])())); } catch (e) { body.replaceChildren(empty('Could not load', e.message)); }
  };
  main.replaceChildren(el('div', { class: 'stack' }, el('h1', {}, 'Research'), tabs, body)); await draw();
}

export async function adminResearchView(main, me, hash) {
  const rid = hash.split('/')[2], again = () => adminResearchView(main, me, hash);
  const [rq, mq, qq, sq, pq, vq, ppl, tl, minr] = await Promise.all([
    sb.from('researches').select('*').eq('id', rid).maybeSingle(),
    sb.from('research_milestones').select('*').eq('research_id', rid).is('deleted_at', null).order('position'),
    sb.from('research_questions').select('*').eq('research_id', rid).order('position'),
    sb.from('milestone_submissions').select('*').eq('research_id', rid).order('created_at', { ascending: false }),
    sb.from('research_papers').select('*').eq('research_id', rid).order('version', { ascending: false }),
    sb.from('research_reviews').select('*').eq('research_id', rid).order('created_at'),
    sb.rpc('r_people', { p_rid: rid }), sb.rpc('r_timeline', { p_rid: rid }), sb.from('platform_settings').select('value').eq('key', 'research_reviewers').maybeSingle(),
  ]);
  const r = rq.data;
  if (!r) return main.replaceChildren(empty('Research not found', 'It may have been removed.', el('a', { class: 'btn', href: '#/research' }, 'Back')));
  const people = ppl.data || [], name = id => people.find(p => p.user_id === id)?.full_name || 'Someone', need = Number(minr.data?.value ?? 2);
  const run = async (fn, ok) => { try { await fn(); if (ok) toast(ok, 'ok'); await again(); } catch { /* shown already */ } };
  const act = (t, fn, ok, cls = '') => el('button', { class: 'btn ' + cls, onclick: () => run(fn, ok) }, t);
  const sec = (title, kids, open = true) => el('details', { class: 'panel stack', open }, el('summary', {}, el('h2', { style: { display: 'inline' } }, title)), el('div', { class: 'stack', style: { marginTop: '12px' } }, kids));
  const sig = f => { const s = r.signals?.[f]; return s ? `typed over ${Math.max(1, Math.round((s.typing_secs || 0) / 60))} min, ${s.paste_attempts || 0} paste attempt${s.paste_attempts === 1 ? '' : 's'}, ${s.words || 0} words` : 'no typing signals yet'; };
  const approvals = (vq.data || []).filter(v => v.state === 'submitted' && v.verdict === 'approve').length;
  const A = (a, t, cls) => act(t, () => rpc('r_action', { p_rid: rid, p_action: a }), null, cls);

  const header = el('div', { class: 'stack' }, el('a', { href: '#/research' }, '← Research'), el('div', { class: 'row spread' }, el('h1', {}, r.title + (r.deleted_at ? ' (deleted)' : '')), statusChip(r.status)),
    el('div', { class: 'row' }, ...(r.tags || []).map(t => el('span', { class: 'chip' }, t)), el('span', { class: 'mono muted' }, `${r.assigned ? 'Assigned' : 'Member-started'} · lead ${name(r.lead_id)} · inactive ${timeAgo(r.last_activity_at)}`)),
    r.status === 'rejected' ? el('p', { class: 'note' }, 'Rejected: ' + r.reject_reason) : null,
    el('div', { class: 'row' },
      r.status === 'pending' ? [act('Approve', () => rpc('r_admin_decide', { p_rid: rid, p_approve: true }), 'Approved.', 'primary'), act('Reject', () => rpc('r_admin_decide', { p_rid: rid, p_approve: false, p_reason: ask('Reason for rejecting') }), 'Rejected.')] : null,
      ['in_review', 'final_submitted'].includes(r.status) ? [act(`Sign off (${approvals}/${need} approvals)`, () => rpc('r_signoff', { p_rid: rid, p_action: 'sign_off' }), 'Completed.', approvals >= need ? 'primary' : ''), act('Send back', () => rpc('r_signoff', { p_rid: rid, p_action: 'send_back', p_note: ask('What needs more work?') }), 'Sent back.')] : null,
      ['on_hold', 'withdrawn'].includes(r.status) ? A('restore', 'Restore') : (!['completed'].includes(r.status) ? A('hold', 'Put on hold') : null),
      r.status === 'completed' ? (r.library_visible ? A('hide', 'Hide from library') : A('show', 'Show in library')) : null,
      r.deleted_at ? A('undelete', 'Restore from trash') : act('Delete', async () => { if (confirm('Soft delete this research? Admins can restore it.')) await rpc('r_action', { p_rid: rid, p_action: 'delete' }); else throw new Error('cancelled'); }, null, 'danger')));

  const signals = sec('Typing signals (information only)', [el('p', {}, el('b', {}, 'Description: '), sig('description')), el('p', {}, el('b', {}, 'Final description: '), sig('final_description')), el('p', { class: 'mono muted' }, 'The paste block is a nudge, not proof. Use these as context, never as automatic rejection.')], false);
  const text = sec('Description', [el('p', { style: { whiteSpace: 'pre-wrap' } }, r.description || 'Empty.'), r.final_description ? el('div', {}, el('h3', {}, 'Final description'), el('p', { style: { whiteSpace: 'pre-wrap' } }, r.final_description)) : null,
    r.summary ? el('div', { class: 'stack' }, el('h3', {}, 'Summary'), el('p', {}, r.summary.question), el('p', { class: 'muted' }, r.summary.method), el('ul', {}, (r.summary.findings || []).map(f => el('li', {}, f))), el('p', {}, `${r.summary.confidence} confidence: ${r.summary.confidence_why}`)) : null,
    ...(await Promise.all((pq.data || []).map(async p => el('div', { class: 'row' }, el('span', { class: 'chip' }, 'v' + p.version), await signedLink('research', p.path, 'Download paper')))))]);
  const questions = sec(`Questions (${qq.data?.length || 0})`, [...(qq.data || []).map(q => el('div', { class: 'panel row' }, el('div', { class: 'grow' }, el('b', {}, q.body), q.answer ? el('div', { class: 'muted' }, q.answer) : null), el('span', { class: 'chip' }, q.status),
    act('Edit', () => rpc('r_q_save', { p_rid: rid, p_qid: q.id, p_body: ask('Question', q.body), p_status: q.status, p_answer: q.answer }), 'Saved. The team was told.', 'ghost'), act('Delete', () => rpc('r_q_save', { p_rid: rid, p_qid: q.id, p_body: q.body, p_delete: true }), null, 'danger'))),
    act('Add a question', () => rpc('r_q_save', { p_rid: rid, p_qid: null, p_body: ask('New question') }))]);
  const subs = sq.data || [];
  const milestones = sec(`Milestones (${mq.data?.length || 0})`, (mq.data || []).map(m => el('div', { class: 'panel stack' }, el('div', { class: 'row spread' }, el('b', {}, m.title), el('span', { class: 'row' }, statusChip(m.status),
      act('Rename', () => rpc('r_m_save', { p_rid: rid, p_mid: m.id, p_title: ask('Milestone title', m.title), p_desc: m.description, p_due: m.due }), 'Saved. The team was told.', 'ghost'), act('Delete', async () => { if (confirm('Delete this milestone? Its evidence is archived.')) await rpc('r_m_save', { p_rid: rid, p_mid: m.id, p_title: m.title, p_delete: true }); else throw new Error('cancelled'); }, null, 'danger'))),
    ...subs.filter(s => s.milestone_id === m.id).map(s => el('div', { class: 'stack', style: { borderTop: '1px solid var(--line)', paddingTop: '10px' } }, el('div', { class: 'mono muted' }, `${name(s.submitted_by)} · ${timeAgo(s.created_at)} · ${s.status}`), el('p', {}, s.explanation),
      el('div', { class: 'row' }, ...(s.links || []).map((l, i) => link(l, 'evidence ' + (i + 1)))), s.admin_comment ? el('p', { class: 'note' }, s.admin_comment) : null,
      s.status === 'submitted' ? el('div', { class: 'row' }, act('Approve', () => rpc('r_m_review', { p_sid: s.id, p_approve: true }), 'Approved. Points awarded.', 'primary'), act('Request changes', () => rpc('r_m_review', { p_sid: s.id, p_approve: false, p_comment: ask('What needs to change?') }), 'Sent back.')) : null)))));
  const reviews = sec(`Reviews (${approvals}/${need} approving)`, (vq.data || []).length ? (vq.data || []).map(v => el('div', { class: 'panel stack' }, el('div', { class: 'row spread' }, el('b', {}, name(v.reviewer_id)), el('span', { class: 'chip ' + (v.verdict === 'approve' ? 'ok' : v.verdict ? 'warn' : 'info') }, v.state === 'submitted' ? v.verdict : v.state)),
    v.state === 'submitted' ? [el('div', { class: 'row' }, ...Object.entries(v.rubric || {}).map(([k, x]) => el('span', { class: 'chip' }, `${k}: ${x}`))), v.must_fix ? el('p', {}, 'Must fix: ' + v.must_fix) : null, v.nice_to_have ? el('p', { class: 'muted' }, v.nice_to_have) : null, v.reply ? el('p', { class: 'note' }, 'Author reply: ' + v.reply) : null] : null,
    v.state !== 'removed' ? act('Remove review', () => rpc('r_review_remove', { p_rid: rid, p_review: v.id, p_reason: ask('Why remove it?') }), null, 'danger') : null)) : [el('p', { class: 'muted' }, 'No reviewers yet.')], ['in_review', 'final_submitted', 'completed'].includes(r.status));
  const team = sec('Team', people.filter(p => p.kind === 'member').map(p => el('div', { class: 'row' }, avatar(p.full_name, p.avatar_path), el('span', { class: 'grow' }, p.full_name, p.is_lead ? ' (lead)' : ''), el('span', { class: 'chip' }, p.state), !p.is_lead ? act('Remove', () => rpc('r_remove_member', { p_rid: rid, p_user: p.user_id }), null, 'ghost') : null)));
  const timeline = sec('Activity log', (tl.data || []).slice(0, 40).map(e => el('div', { class: 'row' }, el('span', { class: 'mono muted' }, timeAgo(e.at)), el('span', {}, `${label(e.kind)}${e.actor_name ? ' · ' + e.actor_name : ''}${e.detail ? ' · ' + e.detail : ''}`))), false);
  main.replaceChildren(el('div', { class: 'split' }, el('div', { class: 'stack', style: { gap: '16px' } }, header, text, questions, milestones, reviews), el('aside', { class: 'stack' }, signals, team, timeline)));
}
