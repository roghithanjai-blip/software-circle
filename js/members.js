// members.js: the Members panel (everyone in the circle) and the picker used for team and reviewer invitations.
// Only safe fields come from members_directory(): never phone, roll number or email.
import { el, sb, empty } from './core.js';

const photo = p => p ? sb.storage.from('avatars').getPublicUrl(p).data.publicUrl : null;
export const avatar = (name, path, cls = 'mini-av') => { const u = photo(path); return u ? el('img', { class: cls, src: u, alt: '' }) : el('span', { class: cls + ' ph', 'aria-hidden': 'true' }, (name || '?').slice(0, 1).toUpperCase()); };
const ext = (u, t) => /^https:\/\/[^/@\s]+(\/\S*)?$/.test(u || '') ? el('a', { href: u, target: '_blank', rel: 'noopener noreferrer' }, t) : null;

export async function loadMembers() { const { data, error } = await sb.rpc('members_directory'); if (error) throw error; return data || []; }

function filterBar(all, onChange) {
  const q = el('input', { placeholder: 'Search by name', 'aria-label': 'Search members' });
  const roles = [...new Map(all.map(m => [m.role_key, m.role_label])).entries()];
  const sel = el('select', { 'aria-label': 'Filter by role', style: { width: 'auto' } }, el('option', { value: 'all' }, 'All roles'), roles.map(([k, l]) => el('option', { value: k }, l)));
  const fire = () => onChange(q.value.trim().toLowerCase(), sel.value);
  q.addEventListener('input', fire); sel.addEventListener('change', fire);
  return el('div', { class: 'row' }, el('div', { style: { flex: 1, minWidth: '200px' } }, q), sel);
}
const match = (m, q, role) => (role === 'all' || m.role_key === role) && m.full_name.toLowerCase().includes(q);

export async function membersView(main) {
  const all = await loadMembers(), list = el('div', { class: 'stack' });
  const draw = (q = '', role = 'all') => {
    const rows = all.filter(m => match(m, q, role));
    list.replaceChildren(...(rows.length ? rows.map(m => el('div', { class: 'panel row' }, avatar(m.full_name, m.avatar_path, 'mini-av lg'),
      el('div', { class: 'grow' }, el('b', {}, m.full_name), el('div', { class: 'mono muted' }, [m.role_label, m.year_of_study ? `Year ${m.year_of_study}` : null].filter(Boolean).join(' · '))),
      el('span', { class: 'mono muted' }, `${m.completed} completed`), ext(m.github_url, 'GitHub'), ext(m.linkedin_url, 'LinkedIn'))) : [empty('No one matches', 'Try another name or role.')]));
  };
  draw();
  main.replaceChildren(el('div', { class: 'stack' }, el('h1', {}, 'Members'), el('p', { class: 'muted' }, `${all.length} people in the circle.`), filterBar(all, draw), list));
}

// Opens a dialog to pick one person. exclude = user ids that cannot be chosen.
export async function memberPicker({ title = 'Choose a member', exclude = [], onPick }) {
  const all = (await loadMembers()).filter(m => !exclude.includes(m.user_id)), dlg = el('dialog', { class: 'dlg' }), list = el('div', { class: 'stack' });
  const draw = (q = '', role = 'all') => {
    const rows = all.filter(m => match(m, q, role));
    list.replaceChildren(...(rows.length ? rows.map(m => el('button', { class: 'btn ghost row', type: 'button', style: { justifyContent: 'flex-start' }, onclick: () => { dlg.close(); onPick(m); } },
      avatar(m.full_name, m.avatar_path), el('span', { class: 'grow', style: { textAlign: 'left' } }, m.full_name), el('span', { class: 'mono muted' }, m.role_label))) : [el('p', { class: 'muted' }, 'No one available.')]));
  };
  draw(); dlg.append(el('div', { class: 'stack' }, el('h2', {}, title), filterBar(all, draw), el('div', { style: { maxHeight: '320px', overflow: 'auto' } }, list),
    el('div', { class: 'row', style: { justifyContent: 'flex-end' } }, el('button', { class: 'btn ghost', type: 'button', onclick: () => dlg.close() }, 'Cancel'))));
  dlg.addEventListener('close', () => dlg.remove()); document.body.append(dlg); dlg.showModal();
}
