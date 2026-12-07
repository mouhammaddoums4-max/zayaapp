import { createClient, type SupabaseClient } from '@supabase/supabase-js';
import './style.css';

type Row = Record<string, unknown>;
type AdminPermissions = {
  photos: boolean; events: boolean; notifications: boolean; settings: boolean;
  users: boolean; manage_users: boolean; reports: boolean; staff: boolean;
  ads: boolean; payments: boolean; audit: boolean;
};
type Runtime = {
  community_enabled?: boolean;
  flowers_enabled?: boolean;
  flower_compliments_enabled?: boolean;
  flowers_per_day?: number;
};
type BroadcastSegment = { text: string; bold?: boolean; italic?: boolean; underline?: boolean };
type BroadcastBlock =
  | { type: 'text'; format: 'paragraph' | 'heading' | 'subheading'; segments: BroadcastSegment[] }
  | { type: 'image' | 'video'; url: string; caption: string; link_url?: string }
  | { type: 'button'; label: string; url: string };
type DashboardSnapshot = {
  users: { total: number; active: number; new_7d: number };
  matches: { active: number; new_7d: number };
  views_7d: number;
  pending_photos: number;
  open_reports: number;
  active_events: number;
  active_notifications: number;
  active_campaigns: number;
  activity: Array<{ day: string; new_members: number; matches: number; profile_views: number }>;
};

const url = import.meta.env.VITE_SUPABASE_URL as string | undefined;
const key = import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY as string | undefined;
const root = document.querySelector<HTMLDivElement>('#app')!;
let supabase: SupabaseClient | null = null;
let runtime: Runtime = {};
let permissions: AdminPermissions = {
  photos: false, events: false, notifications: false, settings: false,
  users: false, manage_users: false, reports: false, staff: false,
  ads: false, payments: false, audit: false,
};
let currentView = 'overview';
let adminEmail = '';

function esc(value: unknown): string {
  return String(value ?? '').replace(/[&<>"']/g, (character) => ({
    '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
  })[character] ?? character);
}

function feedback(message: string, isError = false): void {
  document.querySelector('.feedback')?.remove();
  const node = document.createElement('div');
  node.className = 'feedback' + (isError ? ' error' : '');
  node.textContent = message;
  document.body.append(node);
  window.setTimeout(() => node.remove(), 5200);
}

function brandMarkup(): string {
  return '<div class="brand"><img class="brand-logo" src="/zaya_logo_white.png" alt=""><span class="brand-wordmark"><strong>ZAYA</strong><small>CONNECTER · AIMER · BÂTIR</small></span></div>';
}

function showSetupError(): void {
  root.innerHTML = '<main class="login-wrap"><section class="login-card">' + brandMarkup() + '<h1>Configuration locale requise</h1><p class="muted">Copiez .env.example vers .env.local et renseignez l’URL Supabase ainsi que la clé publishable. Aucune clé service_role ne doit être utilisée dans le navigateur.</p></section></main>';
}

function renderLogin(message = ''): void {
  root.innerHTML =
    '<main class="login-wrap"><section class="login-card">' +
      brandMarkup() +
      '<span class="eyebrow">ESPACE SÉCURISÉ</span>' +
      '<h1>Connexion administrateur</h1>' +
      '<p class="muted">Connectez-vous avec un compte e-mail confirmé et autorisé dans Supabase.</p>' +
      '<form id="credentials"><div class="field"><label for="email">Adresse e-mail</label>' +
      '<input id="email" name="email" type="email" autocomplete="username" required></div>' +
      '<div class="field"><label for="password">Mot de passe</label>' +
      '<input id="password" name="password" type="password" autocomplete="current-password" required></div>' +
      '<button class="btn" type="submit">Se connecter</button></form>' +
      '<p class="muted small" id="login-message">' + esc(message) + '</p>' +
    '</section></main>';
  const form = document.querySelector<HTMLFormElement>('#credentials')!;
  const submit = form.querySelector<HTMLButtonElement>('button[type="submit"]')!;
  const loginMessage = document.querySelector<HTMLParagraphElement>('#login-message')!;
  form.addEventListener('submit', async (event) => {
    event.preventDefault();
    submit.disabled = true;
    try {
      const values = new FormData(form);
      const { error } = await supabase!.auth.signInWithPassword({
        email: (values.get('email') as string).trim().toLowerCase(),
        password: values.get('password') as string,
      });
      if (error) throw error;
      await openConsole();
    } catch (error) {
      loginMessage.textContent = error instanceof Error ? error.message : 'Connexion impossible.';
      submit.disabled = false;
    }
  });
}

async function rpc<T = unknown>(name: string, args: Row = {}): Promise<T> {
  if (!supabase) throw new Error('Supabase n’est pas configuré.');
  const { data, error } = await supabase.rpc(name, args);
  if (error) throw error;
  return data as T;
}

async function openConsole(): Promise<void> {
  const checks = await Promise.allSettled([
    rpc<AdminPermissions>('admin_permissions'),
    rpc<Runtime>('admin_get_runtime_config'),
  ]);
  permissions = checks[0].status === 'fulfilled' ? checks[0].value : permissions;
  if (Object.values(permissions).every((allowed) => !allowed)) {
    await supabase!.auth.signOut();
    renderLogin('Ce compte n’a aucun droit d’administration.');
    return;
  }
  runtime = checks[1].status === 'fulfilled' ? checks[1].value : {};
  renderShell();
}

function renderShell(): void {
  const tabs: Array<[string, string, string, boolean]> = [
    ['overview', 'Accueil', '⌂', true],
    ['users', 'Utilisateurs', '♙', permissions.users],
    ['photos', 'Vérification photos', '◉', permissions.photos],
    ['events', 'Événements', '▦', permissions.events],
    ['ads', 'Campagnes', '↗', permissions.ads],
    ['notifications', 'Notifications', '♢', permissions.notifications],
    ['reports', 'Signalements', '⚑', permissions.reports],
    ['payments', 'Paiements', '◇', permissions.payments],
    ['staff', 'Équipe et rôles', '♧', permissions.staff],
    ['audit', 'Journal d’audit', '≋', permissions.audit],
    ['settings', 'Réglages produit', '⚙', permissions.settings],
    ['assistant', 'Assistant IA', '✦', permissions.settings],
  ];
  root.innerHTML =
    '<main class="admin-shell"><aside class="sidebar">' + brandMarkup() +
      '<span class="sidebar-label">MENU PRINCIPAL</span><nav class="side-nav">' +
      tabs.filter((tab) => tab[3]).map((tab) =>
        '<button class="nav-item' + (tab[0] === currentView ? ' active' : '') + '" data-view="' + tab[0] + '"><span class="nav-glyph">' + tab[2] + '</span><span>' + tab[1] + '</span>' +
        (tab[0] === 'photos' ? '<span class="nav-live-dot"></span>' : '') + '</button>'
      ).join('') +
      '</nav><div class="sidebar-spacer"></div><div class="sidebar-footer"><span class="sidebar-status"></span><span>Supabase sécurisé</span><button id="signout" class="signout-link">Se déconnecter <span>↗</span></button></div></aside>' +
      '<div class="main-column"><header class="topbar"><form id="global-search" class="global-search"><span class="search-glyph">⌕</span><input name="query" placeholder="Rechercher un utilisateur, une campagne…" aria-label="Recherche globale"><kbd>↵</kbd></form>' +
      '<div class="topbar-actions"><button class="icon-button" data-view="notifications" aria-label="Notifications" ' + (permissions.notifications ? '' : 'disabled') + '>♧<span class="notification-dot"></span></button><button class="language-button"><span>🇫🇷</span> Français <span>⌄</span></button><div class="admin-avatar" id="admin-avatar">ZA</div></div></header>' +
      '<section class="shell"><div class="welcome"><div><span class="eyebrow">PILOTAGE DE LA PLATEFORME</span><h1 id="welcome-title">Bonjour, Admin <span class="wave">👋</span></h1><p id="welcome-caption">Voici un aperçu de ZAYA aujourd’hui.</p></div><button class="date-range"><span>▦</span> 7 derniers jours <span>⌄</span></button></div>' +
      '<div id="workspace" class="loading">Chargement sécurisé…</div></section></div></main>';
  root.classList.toggle('broadcast-mode', currentView === 'notifications');
  document.querySelector('#signout')!.addEventListener('click', async () => {
    await supabase!.auth.signOut();
    currentView = 'overview';
    renderLogin();
  });
  document.querySelectorAll<HTMLButtonElement>('[data-view]').forEach((button) =>
    button.addEventListener('click', () => {
      currentView = button.dataset.view ?? 'overview';
      renderShell();
    }),
  );
  document.querySelector<HTMLFormElement>('#global-search')!.addEventListener('submit', (event) => {
    event.preventDefault();
    const form = event.currentTarget as HTMLFormElement;
    const query = String(new FormData(form).get('query') ?? '').trim();
    const params = new URLSearchParams(window.location.search);
    if (query) params.set('userQuery', query); else params.delete('userQuery');
    history.replaceState(null, '', params.size ? '?' + params.toString() : window.location.pathname);
    currentView = 'users';
    renderShell();
  });
  void loadAdminIdentity();
  void loadView();
}

async function loadAdminIdentity(): Promise<void> {
  const { data } = await supabase!.auth.getUser();
  adminEmail = data.user?.email ?? '';
  const shortName = (adminEmail.split('@')[0] || 'Admin').replace(/[._-]+/g, ' ').replace(/\b\p{L}/gu, (letter) => letter.toUpperCase());
  const title = document.querySelector<HTMLElement>('#welcome-title');
  const avatar = document.querySelector<HTMLElement>('#admin-avatar');
  if (title) title.innerHTML = 'Bonjour, ' + esc(shortName) + ' <span class="wave">👋</span>';
  if (avatar) avatar.textContent = shortName.split(/\s+/).map((part) => part[0] ?? '').join('').slice(0, 2).toUpperCase();
}

async function loadView(): Promise<void> {
  const workspace = document.querySelector<HTMLDivElement>('#workspace');
  if (!workspace) return;
  workspace.innerHTML = '<div class="loading">Chargement sécurisé…</div>';
  try {
    if (currentView === 'photos') {
      const params = new URLSearchParams(window.location.search);
      await renderPhotosGrouped(workspace, params.get('photoQuery') ?? '');
    }
    else if (currentView === 'events') await renderEvents(workspace);
    else if (currentView === 'notifications') await renderNotifications(workspace);
    else if (currentView === 'users') await renderUsers(workspace, new URLSearchParams(window.location.search).get('userQuery') ?? '');
    else if (currentView === 'reports') await renderReports(workspace);
    else if (currentView === 'staff') await renderStaff(workspace);
    else if (currentView === 'ads') await renderAds(workspace);
    else if (currentView === 'payments') await renderPayments(workspace);
    else if (currentView === 'audit') await renderAudit(workspace);
    else if (currentView === 'settings') renderSettings(workspace);
    else if (currentView === 'assistant') await renderAssistant(workspace);
    else await renderOverview(workspace);
  } catch (error) {
    workspace.innerHTML = '<div class="empty">' + esc(error instanceof Error ? error.message : 'Chargement impossible.') + '</div>';
  }
}

function dateLabel(value: unknown): string {
  if (!value) return '—';
  const date = new Date(String(value));
  return Number.isNaN(date.getTime()) ? '—' : date.toLocaleString('fr-FR');
}

async function renderUsers(workspace: HTMLDivElement, query = ''): Promise<void> {
  const rows = await rpc<Row[]>('admin_list_users', { p_query: query || null, p_status: null, p_limit: 100, p_offset: 0 });
  workspace.innerHTML = '<section class="panel"><div class="row between"><div><h2>Utilisateurs</h2><p class="muted">Recherche par nom, numéro ou identifiant. Les numéros restent masqués dans les résultats.</p></div>' +
    '<form id="user-search" class="row"><input name="query" value="' + esc(query) + '" aria-label="Rechercher un utilisateur" placeholder="Nom, numéro ou ID"><select name="status"><option value="">Tous les statuts</option><option>active</option><option>suspended</option><option>banned</option><option>pending</option></select><button class="btn secondary">Rechercher</button></form></div>' +
    (rows.length ? '<div class="table-wrap"><table><thead><tr><th>Profil</th><th>Statut</th><th>Vérification</th><th>Ville</th><th>Photos validées</th><th>Inscription</th><th>Actions</th></tr></thead><tbody>' + rows.map((row) =>
      '<tr><td><strong>' + esc(row.display_name) + '</strong><div class="muted small">' + esc(row.id) + '</div></td><td>' + esc(row.status) + '</td><td>' + esc(row.verification_status) + '</td><td>' + esc(row.city ?? '—') + '</td><td>' + esc(row.approved_photo_count) + '</td><td>' + esc(dateLabel(row.created_at)) + '</td><td>' +
      (permissions.manage_users && ['active', 'suspended', 'banned'].includes(String(row.status)) ?
        (row.status === 'active' ? '<button class="btn danger" data-user-status="suspended" data-user-id="' + esc(row.id) + '">Suspendre</button> <button class="btn danger" data-user-status="banned" data-user-id="' + esc(row.id) + '">Bannir</button>' + ' <button class="btn secondary" data-require-pin-change data-user-id="' + esc(row.id) + '" data-user-name="' + esc(row.display_name) + '">Forcer le changement du code</button>' : '<button class="btn secondary" data-user-status="active" data-user-id="' + esc(row.id) + '">Rétablir</button>') : '—') +
      '</td></tr>'
    ).join('') + '</tbody></table></div>' : '<div class="empty">Aucun profil trouvé.</div>') + '</section>';
  if (permissions.manage_users) {
    const contactPanel = document.createElement('div');
    contactPanel.className = 'marketing-contacts-tool';
    contactPanel.innerHTML = '<p class="muted">Numéros visibles uniquement pour les membres actifs ayant accepté les SMS marketing ; chaque consultation est auditée.</p><button class="btn secondary" id="load-marketing-contacts">Voir les contacts autorisés</button><div id="marketing-contacts-results"></div>';
    workspace.querySelector('.panel')?.append(contactPanel);
    contactPanel.querySelector<HTMLButtonElement>('#load-marketing-contacts')!.addEventListener('click', async (event) => {
      const button = event.currentTarget as HTMLButtonElement;
      button.disabled = true;
      button.textContent = 'Chargement…';
      try {
        const contacts = await rpc<Row[]>('admin_marketing_contacts', { p_query: null, p_limit: 200, p_offset: 0 });
        const output = contactPanel.querySelector<HTMLDivElement>('#marketing-contacts-results')!;
        if (!contacts.length) {
          output.innerHTML = '<p class="empty">Aucun membre actif n’a actuellement donné son accord aux SMS marketing.</p>';
        } else {
          output.innerHTML = '<div class="table-wrap"><table><thead><tr><th>Membre</th><th>Téléphone</th><th>Consentement marketing</th></tr></thead><tbody>' +
            contacts.map((row) => '<tr><td>' + esc(row.display_name) + '</td><td><a href="tel:' + esc(row.phone) + '">' + esc(row.phone) + '</a></td><td>' + esc(dateLabel(row.consented_at)) + '</td></tr>').join('') +
            '</tbody></table></div><button class="btn secondary" id="export-marketing-contacts">Exporter le CSV</button><p class="muted small">Les SMS ne sont pas envoyés depuis cet écran.</p>';
          output.querySelector<HTMLButtonElement>('#export-marketing-contacts')!.onclick = () => {
            const field = (value: unknown) => {
              let text = String(value ?? '');
              if (/^[\s]*[=+@-]/.test(text)) text = "'" + text;
              return '"' + text.replaceAll('"', '""') + '"';
            };
            const content = [['Membre', 'Téléphone', 'Consentement marketing'], ...contacts.map((row) => [row.display_name, row.phone, row.consented_at])]
              .map((line) => line.map(field).join(',')).join('\r\n');
            const url = URL.createObjectURL(new Blob(['\uFEFF', content], { type: 'text/csv;charset=utf-8' }));
            const link = document.createElement('a');
            link.href = url;
            link.download = 'zaya-contacts-sms-consentis.csv';
            link.click();
            URL.revokeObjectURL(url);
          };
        }
      } catch (error) {
        feedback(error instanceof Error ? error.message : 'Chargement des contacts refusé.', true);
      } finally {
        button.disabled = false;
        button.textContent = 'Voir les contacts autorisés';
      }
    });
  }
  workspace.querySelector<HTMLFormElement>('#user-search')!.addEventListener('submit', async (event) => {
    event.preventDefault();
    const data = new FormData(event.currentTarget as HTMLFormElement);
    const query = String(data.get('query') ?? '').trim();
    const status = String(data.get('status') ?? '').trim();
    try {
      const params = new URLSearchParams(window.location.search);
      if (query) params.set('userQuery', query); else params.delete('userQuery');
      history.replaceState(null, '', params.toString() ? '?' + params.toString() : window.location.pathname);
      const filtered = await rpc<Row[]>('admin_list_users', { p_query: query || null, p_status: status || null, p_limit: 100, p_offset: 0 });
      const search = workspace.querySelector<HTMLInputElement>('[name="query"]')!;
      const select = workspace.querySelector<HTMLSelectElement>('[name="status"]')!;
      const preserved = new FormData(event.currentTarget as HTMLFormElement);
      search.value = String(preserved.get('query') ?? '');
      select.value = status;
      // Re-render the current list without issuing a second broad query.
      await renderUserRows(workspace, filtered);
    } catch (error) { feedback(error instanceof Error ? error.message : 'Recherche impossible.', true); }
  });
  bindUserActions(workspace);
}

async function renderUserRows(workspace: HTMLDivElement, rows: Row[]): Promise<void> {
  const body = workspace.querySelector<HTMLTableSectionElement>('tbody');
  const empty = workspace.querySelector('.empty');
  if (!body) return;
  if (empty) empty.remove();
  body.innerHTML = rows.map((row) =>
    '<tr><td><strong>' + esc(row.display_name) + '</strong><div class="muted small">' + esc(row.id) + '</div></td><td>' + esc(row.status) + '</td><td>' + esc(row.verification_status) + '</td><td>' + esc(row.city ?? '—') + '</td><td>' + esc(row.approved_photo_count) + '</td><td>' + esc(dateLabel(row.created_at)) + '</td><td>' +
    (permissions.manage_users && ['active', 'suspended', 'banned'].includes(String(row.status)) ?
      (row.status === 'active' ? '<button class="btn danger" data-user-status="suspended" data-user-id="' + esc(row.id) + '">Suspendre</button> <button class="btn danger" data-user-status="banned" data-user-id="' + esc(row.id) + '">Bannir</button>' + ' <button class="btn secondary" data-require-pin-change data-user-id="' + esc(row.id) + '" data-user-name="' + esc(row.display_name) + '">Forcer le changement du code</button>' : '<button class="btn secondary" data-user-status="active" data-user-id="' + esc(row.id) + '">Rétablir</button>') : '—') +
    '</td></tr>'
  ).join('');
  bindUserActions(workspace);
}

function bindUserActions(workspace: HTMLDivElement): void {
  workspace.querySelectorAll<HTMLButtonElement>('[data-require-pin-change]').forEach((button) => button.addEventListener('click', async () => {
    const name = button.dataset.userName || 'ce membre';
    if (!window.confirm(name + ' devra entrer son code actuel puis en choisir un nouveau lors de sa prochaine connexion. Le code reste confidentiel. Continuer ?')) return;
    const reason = window.prompt('Motif obligatoire (3 a 500 caracteres) :')?.trim();
    if (!reason || reason.length < 3) return;
    try {
      await rpc('admin_require_pin_change', { p_user: button.dataset.userId, p_reason: reason });
      feedback('Le changement du code sera demande a sa prochaine connexion.');
    } catch (error) { feedback(error instanceof Error ? error.message : 'Modification refusee.', true); }
  }));
  workspace.querySelectorAll<HTMLButtonElement>('[data-user-status]').forEach((button) => button.addEventListener('click', async () => {
    const next = button.dataset.userStatus!;
    const reason = window.prompt('Motif obligatoire (3 à 500 caractères) :')?.trim();
    if (!reason || reason.length < 3) return;
    try {
      await rpc('admin_set_profile_status', { p_user: button.dataset.userId, p_status: next, p_reason: reason });
      feedback('Statut utilisateur mis à jour.');
      await loadView();
    } catch (error) { feedback(error instanceof Error ? error.message : 'Modification refusée.', true); }
  }));
}

async function renderReports(workspace: HTMLDivElement): Promise<void> {
  const status = new URLSearchParams(window.location.search).get('reportStatus') ?? 'open';
  const rows = await rpc<Row[]>('admin_list_reports', { p_status: status, p_limit: 100 });
  workspace.innerHTML = '<section class="panel"><div class="row between"><div><h2>Signalements</h2><p class="muted">Priorité et décision sont journalisées côté serveur.</p></div>' +
    '<select id="report-status"><option value="open">À traiter</option><option value="in_review">En cours</option><option value="resolved">Résolus</option><option value="dismissed">Classés</option><option value="all">Tous</option></select></div>' +
    (rows.length ? '<div class="stack">' + rows.map((row) => '<article class="event-card"><div class="card-body"><div class="row between"><h3>' + esc(row.reason) + '</h3><span class="pill">' + esc(row.priority) + ' · ' + esc(row.status) + '</span></div>' +
      '<p>Signalé par ' + esc(row.reporter_name) + ' au sujet de ' + esc(row.reported_name) + ' · ' + esc(row.context) + '</p><p>' + esc(row.details ?? 'Aucun détail complémentaire.') + '</p><p class="muted small">' + esc(dateLabel(row.created_at)) + '</p>' +
      (['open', 'in_review'].includes(String(row.status)) ? '<div class="card-actions"><button class="btn secondary" data-report-status="in_review" data-report-id="' + esc(row.id) + '">Prendre en charge</button><button class="btn" data-report-status="resolved" data-report-id="' + esc(row.id) + '">Résoudre</button><button class="btn danger" data-report-status="dismissed" data-report-id="' + esc(row.id) + '">Classer</button></div>' : '<p class="muted">Décision : ' + esc(row.resolution ?? '—') + '</p>') +
      '</div></article>').join('') + '</div>' : '<div class="empty">Aucun signalement dans cette file.</div>') + '</section>';
  const select = workspace.querySelector<HTMLSelectElement>('#report-status')!;
  select.value = status;
  select.addEventListener('change', () => {
    const params = new URLSearchParams(window.location.search);
    params.set('reportStatus', select.value);
    history.replaceState(null, '', '?' + params.toString());
    void loadView();
  });
  workspace.querySelectorAll<HTMLButtonElement>('[data-report-status]').forEach((button) => button.addEventListener('click', async () => {
    const resolution = window.prompt('Note de décision obligatoire (3 à 1000 caractères) :')?.trim();
    if (!resolution || resolution.length < 3) return;
    try {
      await rpc('admin_update_report', { p_report: button.dataset.reportId, p_status: button.dataset.reportStatus, p_resolution: resolution });
      feedback('Signalement mis à jour.');
      await loadView();
    } catch (error) { feedback(error instanceof Error ? error.message : 'Décision refusée.', true); }
  }));
}

async function renderStaff(workspace: HTMLDivElement): Promise<void> {
  const rows = await rpc<Row[]>('admin_list_staff');
  workspace.innerHTML = '<div class="grid"><section class="panel"><h2>Inviter un membre de l’équipe</h2><p class="muted">L’invitation part par e-mail. Les droits sont attribués après validation serveur ; SUPER_ADMIN ne peut être accordé que par le bootstrap sécurisé.</p>' +
    '<form id="staff-invite"><div class="field"><label>E-mail professionnel</label><input name="email" type="email" required maxlength="160"></div><div class="field"><label>Rôle</label><select name="role"><option value="admin">ADMIN</option><option value="moderator">MODERATOR</option><option value="support">SUPPORT</option><option value="finance">FINANCE</option><option value="ads">ADS</option><option value="tech">TECH</option></select></div><div class="field"><label>Justification</label><textarea name="reason" minlength="3" maxlength="500" required></textarea></div><button class="btn">Envoyer l’invitation</button></form></section>' +
    '<section class="panel"><h2>Rôles attribués</h2>' + (rows.length ? '<div class="table-wrap"><table><thead><tr><th>Membre</th><th>E-mail</th><th>Rôle</th><th>Depuis</th><th></th></tr></thead><tbody>' + rows.map((row) => '<tr><td>' + esc(row.display_name ?? 'Compte équipe') + '</td><td>' + esc(row.email) + '</td><td>' + esc(String(row.role).toUpperCase()) + '</td><td>' + esc(dateLabel(row.created_at)) + '</td><td>' + (row.role === 'super_admin' ? '<span class="pill">Protégé</span>' : '<button class="btn danger" data-revoke-role="' + esc(row.user_id) + '" data-role="' + esc(row.role) + '">Retirer</button>') + '</td></tr>').join('') + '</tbody></table></div>' : '<div class="empty">Aucun rôle attribué.</div>') + '</section></div>';
  workspace.querySelector<HTMLFormElement>('#staff-invite')!.addEventListener('submit', (event) => {
    event.preventDefault();
    void inviteStaff(event.currentTarget as HTMLFormElement);
  });
  workspace.querySelectorAll<HTMLButtonElement>('[data-revoke-role]').forEach((button) => button.addEventListener('click', async () => {
    const reason = window.prompt('Motif obligatoire pour retirer ce rôle :')?.trim();
    if (!reason || reason.length < 3) return;
    try {
      await rpc('admin_set_staff_role', { p_user: button.dataset.revokeRole, p_role: button.dataset.role, p_enabled: false, p_reason: reason });
      feedback('Rôle retiré.');
      await loadView();
    } catch (error) { feedback(error instanceof Error ? error.message : 'Retrait refusé.', true); }
  }));
}

async function inviteStaff(form: HTMLFormElement): Promise<void> {
  const data = new FormData(form);
  try {
    const { data: result, error } = await supabase!.functions.invoke('admin-invite-staff', { body: {
      email: String(data.get('email')).trim().toLowerCase(), role: String(data.get('role')),
      reason: String(data.get('reason')).trim(),
    } });
    if (error) throw error;
    feedback(result?.message ?? 'Invitation envoyée.');
    form.reset();
    await loadView();
  } catch (error) { feedback(error instanceof Error ? error.message : 'Invitation impossible.', true); }
}

async function renderAds(workspace: HTMLDivElement): Promise<void> {
  const rows = await rpc<Row[]>('admin_list_ad_campaigns', { p_limit: 100 });
  workspace.innerHTML = '<section class="panel"><h2>Campagnes publicitaires</h2><p class="muted">Les campagnes restent en brouillon tant qu’elles ne sont pas validées. Le paiement et la diffusion sont contrôlés séparément côté serveur.</p>' +
    (rows.length ? '<div class="table-wrap"><table><thead><tr><th>Campagne</th><th>Annonceur</th><th>Statut</th><th>Emplacements</th><th>Impressions</th><th>Clics</th><th>Budget / payé</th><th>Actions</th></tr></thead><tbody>' + rows.map((row) => '<tr><td><strong>' + esc(row.name) + '</strong><div class="muted small">' + esc(row.headline) + '</div></td><td>' + esc(row.advertiser) + '</td><td>' + esc(row.status) + '</td><td>' + esc(Array.isArray(row.placements) ? row.placements.join(', ') : '') + '</td><td>' + esc(row.impressions) + '</td><td>' + esc(row.clicks) + '</td><td>' + esc(row.budget_gnf ?? '—') + ' / ' + esc(row.amount_paid_gnf) + ' GNF</td><td>' +
      (row.status === 'active' || row.status === 'scheduled' ? '<button class="btn danger" data-ad-status="suspended" data-ad-id="' + esc(row.id) + '">Suspendre</button>' : row.status === 'suspended' ? '<button class="btn secondary" data-ad-status="scheduled" data-ad-id="' + esc(row.id) + '">Reprogrammer</button>' : row.status === 'draft' ? '<button class="btn secondary" data-ad-status="pending_review" data-ad-id="' + esc(row.id) + '">Soumettre à revue</button>' : '—') +
      '</td></tr>').join('') + '</tbody></table></div>' : '<div class="empty">Aucune campagne enregistrée.</div>') + '</section>';
  workspace.querySelectorAll<HTMLButtonElement>('[data-ad-status]').forEach((button) => button.addEventListener('click', async () => {
    const status = button.dataset.adStatus!;
    const reason = status === 'suspended' ? window.prompt('Motif de suspension obligatoire :')?.trim() : null;
    if (status === 'suspended' && (!reason || reason.length < 3)) return;
    try {
      await rpc('admin_set_campaign_status', { p_campaign: button.dataset.adId, p_status: status, p_reason: reason ?? '' });
      feedback('Statut de campagne mis à jour.');
      await loadView();
    } catch (error) { feedback(error instanceof Error ? error.message : 'Action refusée.', true); }
  }));
}

async function renderPayments(workspace: HTMLDivElement): Promise<void> {
  const [overview, rows] = await Promise.all([
    rpc<Row>('admin_payment_overview'), rpc<Row[]>('admin_list_transactions', { p_status: null, p_limit: 100, p_offset: 0 }),
  ]);
  workspace.innerHTML = '<section class="panel"><h2>Paiements — consultation</h2><p class="muted">Les transactions et leur historique sont conservés ; aucun bouton d’édition ou de suppression n’est exposé.</p><div class="stats">' +
    '<div class="stat"><span>Total</span><strong>' + esc(overview.count_total) + '</strong></div><div class="stat"><span>En attente</span><strong>' + esc(overview.count_pending) + '</strong></div><div class="stat"><span>Confirmées</span><strong>' + esc(overview.count_confirmed) + '</strong></div><div class="stat"><span>Échecs / litiges</span><strong>' + esc(overview.count_failed) + '</strong></div><div class="stat"><span>Montant confirmé</span><strong>' + esc(overview.amount_confirmed) + ' ' + esc(overview.currency) + '</strong></div></div>' +
    (rows.length ? '<div class="table-wrap"><table><thead><tr><th>Référence</th><th>Membre</th><th>Service</th><th>Montant</th><th>Moyen</th><th>Statut</th><th>Date</th></tr></thead><tbody>' + rows.map((row) => '<tr><td>' + esc(row.reference) + '</td><td>' + esc(row.display_name) + '<div class="muted small">' + esc(row.user_id) + '</div></td><td>' + esc(row.service) + '</td><td>' + esc(row.amount) + ' ' + esc(row.currency) + '</td><td>' + esc(row.method) + ' · ' + esc(row.provider) + '</td><td>' + esc(row.status) + '</td><td>' + esc(dateLabel(row.created_at)) + '</td></tr>').join('') + '</tbody></table></div>' : '<div class="empty">Aucune transaction enregistrée.</div>') + '</section>';
}

async function renderAudit(workspace: HTMLDivElement): Promise<void> {
  const rows = await rpc<Row[]>('admin_list_audit', { p_limit: 100, p_before: null });
  workspace.innerHTML = '<section class="panel"><h2>Journal d’audit</h2><p class="muted">Consultation uniquement. Les entrées sont append-only et les valeurs sensibles ne sont pas chargées dans cette vue.</p>' +
    (rows.length ? '<div class="table-wrap"><table><thead><tr><th>Date</th><th>Action</th><th>Objet</th><th>Référence</th><th>Motif</th><th>Acteur</th></tr></thead><tbody>' + rows.map((row) => '<tr><td>' + esc(dateLabel(row.created_at)) + '</td><td>' + esc(row.action) + '</td><td>' + esc(row.entity) + '</td><td>' + esc(row.entity_id) + '</td><td>' + esc(row.reason ?? '—') + '</td><td>' + esc(row.actor ?? 'système') + '</td></tr>').join('') + '</tbody></table></div>' : '<div class="empty">Aucune action administrative journalisée.</div>') + '</section>';
}

async function renderOverview(workspace: HTMLDivElement): Promise<void> {
  const metrics = await rpc<DashboardSnapshot>('admin_dashboard_snapshot');
  const activity = Array.isArray(metrics.activity) ? metrics.activity : [];
  const max = Math.max(1, ...activity.flatMap((day) => [day.new_members, day.matches, day.profile_views]));
  const chartLine = (key: 'new_members' | 'matches' | 'profile_views'): string => activity.map((day, index) => {
    const x = activity.length <= 1 ? 40 : 40 + index * (640 / (activity.length - 1));
    const y = 210 - (Number(day[key] ?? 0) / max) * 170;
    return x.toFixed(1) + ',' + y.toFixed(1);
  }).join(' ');
  const sparkLine = (key: 'new_members' | 'matches' | 'profile_views'): string => activity.map((day, index) => {
    const valueMax = Math.max(1, ...activity.map((item) => Number(item[key] ?? 0)));
    const x = activity.length <= 1 ? 4 : 4 + index * (252 / (activity.length - 1));
    const y = 43 - (Number(day[key] ?? 0) / valueMax) * 36;
    return x.toFixed(1) + ',' + y.toFixed(1);
  }).join(' ');
  const chartDays = activity.map((day) => '<span>' + esc(new Date(String(day.day) + 'T12:00:00').toLocaleDateString('fr-FR', { weekday: 'short' })) + '</span>').join('');
  const number = (value: unknown): string => new Intl.NumberFormat('fr-FR').format(Number(value ?? 0));
  workspace.innerHTML =
    '<div class="dashboard-layout"><section class="metric-grid">' +
      '<article class="metric-card metric-purple"><div class="metric-top"><span>Utilisateurs inscrits</span><span class="metric-icon">♙</span></div><strong>' + number(metrics.users.total) + '</strong><span class="metric-foot">+' + number(metrics.users.new_7d) + ' cette semaine</span><svg class="sparkline" viewBox="0 0 260 48" preserveAspectRatio="none"><polyline points="' + sparkLine('new_members') + '"></polyline></svg></article>' +
      '<article class="metric-card metric-pink"><div class="metric-top"><span>Matches actifs</span><span class="metric-icon">♡</span></div><strong>' + number(metrics.matches.active) + '</strong><span class="metric-foot">+' + number(metrics.matches.new_7d) + ' cette semaine</span><svg class="sparkline" viewBox="0 0 260 48" preserveAspectRatio="none"><polyline points="' + sparkLine('matches') + '"></polyline></svg></article>' +
      '<article class="metric-card metric-cyan"><div class="metric-top"><span>Visites de profils · 7 j</span><span class="metric-icon">◉</span></div><strong>' + number(metrics.views_7d) + '</strong><span class="metric-foot">Consultations enregistrées</span><svg class="sparkline" viewBox="0 0 260 48" preserveAspectRatio="none"><polyline points="' + sparkLine('profile_views') + '"></polyline></svg></article>' +
      '<article class="metric-card metric-gold"><div class="metric-top"><span>Photos à examiner</span><span class="metric-icon">▧</span></div><strong>' + number(metrics.pending_photos) + '</strong><span class="metric-foot">' + number(metrics.open_reports) + ' signalement(s) ouvert(s)</span><svg class="sparkline" viewBox="0 0 260 48" preserveAspectRatio="none"><polyline points="' + sparkLine('new_members') + '"></polyline></svg></article>' +
    '</section><section class="dashboard-row"><article class="glass-panel activity-panel"><div class="panel-heading"><div><span class="eyebrow">TENDANCES</span><h2>Activité globale</h2></div><span class="range-chip">7 derniers jours⌄</span></div><div class="chart-legend"><span><i class="legend-purple"></i>Inscriptions</span><span><i class="legend-pink"></i>Matches</span><span><i class="legend-cyan"></i>Visites</span></div><svg class="activity-chart" viewBox="0 0 720 250" preserveAspectRatio="none"><g class="chart-grid"><path d="M40 40H680M40 95H680M40 150H680M40 210H680"></path></g><polyline class="chart-purple" points="' + chartLine('new_members') + '"></polyline><polyline class="chart-pink" points="' + chartLine('matches') + '"></polyline><polyline class="chart-cyan" points="' + chartLine('profile_views') + '"></polyline></svg><div class="chart-days">' + chartDays + '</div></article>' +
      '<article class="glass-panel focus-panel"><div class="panel-heading"><div><span class="eyebrow">À SUIVRE</span><h2>Centre de contrôle</h2></div><span class="pulse-mark">✦</span></div>' +
        '<button class="focus-row" data-view="photos"><span class="focus-icon pink-icon">▧</span><span><strong>Validation des photos</strong><small>Profils masqués avant revue</small></span><b>' + number(metrics.pending_photos) + '</b></button>' +
        '<button class="focus-row" data-view="reports"><span class="focus-icon purple-icon">⚑</span><span><strong>Signalements à traiter</strong><small>Examen et suivi des décisions</small></span><b>' + number(metrics.open_reports) + '</b></button>' +
        '<button class="focus-row" data-view="events"><span class="focus-icon cyan-icon">▦</span><span><strong>Événements à venir</strong><small>Réservations dans ZAYA</small></span><b>' + number(metrics.active_events) + '</b></button>' +
        '<button class="focus-row" data-view="notifications"><span class="focus-icon gold-icon">♢</span><span><strong>Notifications actives</strong><small>Promos et annonces système</small></span><b>' + number(metrics.active_notifications) + '</b></button>' +
      '</article></section><section class="dashboard-row lower-dashboard"><article class="glass-panel promo-panel"><div class="promo-art"><span>✦</span><small>ZAYA</small></div><div class="promo-copy"><span class="eyebrow">VISIBILITÉ & PROMOTIONS</span><h2>Campagnes publicitaires</h2><p>' + number(metrics.active_campaigns) + ' campagne(s) actuellement actives. Créez une annonce ou préparez une promotion.</p><button class="btn" data-view="ads">Gérer les campagnes <span>→</span></button></div></article>' +
      '<article class="glass-panel notification-panel"><div class="panel-heading"><div><span class="eyebrow">COMMUNICATION</span><h2>Notifications système</h2></div><span class="metric-icon">♢</span></div><p>Diffusez une annonce, une information de service ou une promotion à toute la communauté.</p><div class="notification-stat"><strong>' + number(metrics.active_notifications) + '</strong><span>notifications actuellement actives</span></div><button class="btn secondary" data-view="notifications">Écrire une notification <span>→</span></button></article>' +
      '<article class="glass-panel assistant-teaser"><div class="ai-orb">✦</div><span class="eyebrow">ZAYA COPILOT</span><h2>Votre assistant de pilotage</h2><p>Analyse les tendances et prépare des brouillons de campagnes et de notifications à valider.</p><button class="btn secondary" data-view="assistant">Ouvrir l’assistant <span>→</span></button></article></section></div>';
  workspace.querySelectorAll<HTMLButtonElement>('[data-view]').forEach((button) =>
    button.addEventListener('click', () => { currentView = button.dataset.view ?? 'overview'; renderShell(); }),
  );
}

async function renderAssistant(workspace: HTMLDivElement): Promise<void> {
  workspace.innerHTML = '<section class="assistant-shell"><div class="assistant-heading"><div class="ai-orb large-orb">✦</div><div><span class="eyebrow">ZAYA COPILOT</span><h2>Assistant de pilotage</h2><p>Analyse des indicateurs agrégés, idées de promotions et brouillons de notifications.</p></div><span class="ai-status"><i></i> Réponses avec validation humaine</span></div>' +
    '<div class="assistant-note"><strong>Vos données restent protégées.</strong> L’assistant reçoit uniquement des statistiques agrégées, sans photos, messages, numéros, e-mails ou critères sensibles. Il prépare des propositions ; il ne publie et ne modifie rien sans votre action.</div>' +
    '<div class="prompt-grid"><button data-ai-prompt="Analyse les tendances des sept derniers jours et donne trois priorités opérationnelles.">⌁ <span><strong>Analyser l’activité</strong><small>Voir les tendances et priorités</small></span></button><button data-ai-prompt="Propose une campagne promotionnelle pour les événements ZAYA. Donne un titre, un texte court, un appel à l’action et une durée conseillée.">↗ <span><strong>Préparer une promotion</strong><small>Créer un brouillon de campagne</small></span></button><button data-ai-prompt="Rédige une notification système accueillante pour les nouveaux membres. Propose un titre et un message.">♢ <span><strong>Rédiger une notification</strong><small>Créer un brouillon à valider</small></span></button></div>' +
    '<div id="ai-conversation" class="ai-conversation"><div class="assistant-message"><span class="message-orb">✦</span><p>Bonjour ! Je peux vous aider à comprendre les indicateurs et préparer les communications ZAYA. Que souhaitez-vous faire ?</p></div></div>' +
    '<form id="assistant-form" class="assistant-composer"><textarea name="message" rows="2" maxlength="1200" placeholder="Demandez une analyse, une idée de promo ou un brouillon…" required></textarea><button class="btn" type="submit">Envoyer <span>↑</span></button></form><p class="muted small assistant-footnote">Les brouillons ne sont jamais publiés automatiquement. Les accès restent contrôlés par Supabase.</p></section>';

  const input = workspace.querySelector<HTMLTextAreaElement>('[name="message"]')!;
  const form = workspace.querySelector<HTMLFormElement>('#assistant-form')!;
  const conversation = workspace.querySelector<HTMLDivElement>('#ai-conversation')!;
  workspace.querySelectorAll<HTMLButtonElement>('[data-ai-prompt]').forEach((button) => button.addEventListener('click', () => {
    input.value = button.dataset.aiPrompt ?? '';
    input.focus();
  }));
  form.addEventListener('submit', async (event) => {
    event.preventDefault();
    const message = input.value.trim();
    if (!message) return;
    const userMessage = document.createElement('div');
    userMessage.className = 'user-message';
    userMessage.textContent = message;
    conversation.append(userMessage);
    input.value = '';
    const pending = document.createElement('div');
    pending.className = 'assistant-message pending-message';
    pending.textContent = 'Analyse en cours…';
    conversation.append(pending);
    const submit = form.querySelector<HTMLButtonElement>('button[type="submit"]')!;
    submit.disabled = true;
    try {
      const { data, error } = await supabase!.functions.invoke('admin-assistant', { body: { message } });
      if (error) throw error;
      pending.textContent = data?.error === 'AI_PROVIDER_NOT_CONFIGURED'
        ? 'Le service IA attend la configuration de ses secrets côté Supabase. Aucun texte n’a été envoyé à un fournisseur.'
        : data?.error === 'REMOVE_PERSONAL_DATA'
          ? 'Retirez les numéros, adresses e-mail et identifiants personnels avant d’envoyer votre demande.'
          : String(data?.reply ?? 'Je n’ai pas pu préparer une réponse.');
    } catch (error) {
      let code = '';
      if (error && typeof error === 'object' && 'context' in error) {
        const context = (error as { context?: Response }).context;
        if (context instanceof Response) {
          const payload = await context.clone().json().catch(() => ({})) as { error?: string };
          code = payload.error ?? '';
        }
      }
      pending.textContent = code === 'AI_PROVIDER_NOT_CONFIGURED'
        ? 'Le service IA attend la configuration de ses secrets côté Supabase. Aucun texte n’a été envoyé à un fournisseur.'
        : code === 'REMOVE_PERSONAL_DATA'
          ? 'Retirez les numéros, adresses e-mail et identifiants personnels avant d’envoyer votre demande.'
          : 'L’assistant est momentanément indisponible. Réessayez après vérification de la configuration Supabase.';
    } finally {
      pending.classList.remove('pending-message');
      submit.disabled = false;
      conversation.scrollTop = conversation.scrollHeight;
    }
  });
}

async function renderPhotosGrouped(workspace: HTMLDivElement, query = ''): Promise<void> {
  const rows = await rpc<Row[]>('admin_photo_review_groups', { p_query: query || null, p_limit: 100 });
  const groups: Array<Row & { photos: Array<Row & { url: string }> }> = await Promise.all(rows.map(async (row): Promise<Row & { photos: Array<Row & { url: string }> }> => {
    const sourcePhotos = Array.isArray(row.photos) ? row.photos as Row[] : [];
    const photos = await Promise.all(sourcePhotos.map(async (photo) => {
      const { data } = await supabase!.storage.from('profile-photos').createSignedUrl(String(photo.storage_path), 300);
      return { ...photo, url: data?.signedUrl ?? '' };
    }));
    return { ...row, photos };
  }));
  const filtered = new URLSearchParams(window.location.search).get('photoFilter') ?? 'all';
  const visible = filtered === 'many' ? groups.filter((group) => Number(group.pending_count) >= 3) : groups;
  workspace.innerHTML = '<section class="panel"><div class="row between"><div><h2>Validation des photos</h2><p class="muted">Les profils sont groupés par personne. Les photos en attente restent cachées aux autres membres.</p></div><span class="pill">' + visible.length + ' utilisateur(s)</span></div>' +
    '<form id="photo-search" class="row photo-toolbar"><input name="query" value="' + esc(query) + '" placeholder="Rechercher nom, numéro ou ID" aria-label="Rechercher un profil à vérifier"><select id="photo-filter" aria-label="Filtrer les profils"><option value="all">Toutes les demandes</option><option value="many">3 photos ou plus</option></select><button class="btn secondary">Rechercher</button><button type="button" class="btn secondary" id="reload-photos">Actualiser</button></form>' +
    '<div class="row between selection-toolbar"><label class="row"><input type="checkbox" id="select-all-photos"> Tout sélectionner</label><span id="photo-selection-count" class="muted small">0 photo sélectionnée</span><div class="row"><button class="btn" id="approve-selected" disabled>Approuver la sélection</button><button class="btn danger" id="reject-selected" disabled>Refuser la sélection</button></div></div>' +
    (visible.length ? '<div class="photo-user-list">' + visible.map((group) => {
      const photos = group.photos as Array<Row & { url: string }>;
      return '<article class="photo-user-group"><div class="photo-user-heading"><label class="row"><input type="checkbox" data-select-user="' + esc(group.user_id) + '"><span><strong>' + esc(group.display_name) + '</strong><span class="muted small photo-user-meta">' + esc(group.phone_hint ?? '') + ' · ' + esc(group.user_id) + '</span></span></label><span class="pill">' + esc(group.pending_count) + ' photo(s) à examiner</span><span class="muted small">Première demande : ' + esc(dateLabel(group.first_submitted_at)) + '</span></div>' +
        '<div class="photo-review-grid">' + photos.map((photo) => '<label class="photo-review-card"><span class="photo-check"><input type="checkbox" data-photo-id="' + esc(photo.photo_id) + '" data-photo-user="' + esc(group.user_id) + '"> Sélectionner</span>' +
          (photo.url ? '<img src="' + esc(photo.url) + '" alt="Photo en attente de ' + esc(group.display_name) + '" loading="lazy">' : '<div class="photo-unavailable">Image indisponible</div>') +
          '<span class="muted small">Reçue le ' + esc(dateLabel(photo.created_at)) + '</span></label>').join('') + '</div></article>';
    }).join('') + '</div>' : '<div class="empty">Aucune photo en attente pour ce filtre.</div>') + '</section>';

  const search = workspace.querySelector<HTMLFormElement>('#photo-search')!;
  search.addEventListener('submit', (event) => {
    event.preventDefault();
    const params = new URLSearchParams(window.location.search);
    const value = String(new FormData(search).get('query') ?? '').trim();
    if (value) params.set('photoQuery', value); else params.delete('photoQuery');
    history.replaceState(null, '', '?' + params.toString());
    void renderPhotosGrouped(workspace, value);
  });
  const queryInput = search.querySelector<HTMLInputElement>('[name="query"]')!;
  queryInput.value = query;
  const filter = workspace.querySelector<HTMLSelectElement>('#photo-filter')!;
  filter.value = filtered;
  filter.addEventListener('change', () => {
    const params = new URLSearchParams(window.location.search);
    params.set('photoFilter', filter.value);
    history.replaceState(null, '', '?' + params.toString());
    void renderPhotosGrouped(workspace, query);
  });
  workspace.querySelector('#reload-photos')?.addEventListener('click', () => { void renderPhotosGrouped(workspace, query); });

  const photoChecks = (): HTMLInputElement[] => Array.from(workspace.querySelectorAll<HTMLInputElement>('[data-photo-id]'));
  const allCheck = workspace.querySelector<HTMLInputElement>('#select-all-photos')!;
  const approveButton = workspace.querySelector<HTMLButtonElement>('#approve-selected')!;
  const rejectButton = workspace.querySelector<HTMLButtonElement>('#reject-selected')!;
  const updateSelection = (): void => {
    const checked = photoChecks().filter((input) => input.checked);
    const label = workspace.querySelector<HTMLElement>('#photo-selection-count')!;
    label.textContent = checked.length + (checked.length === 1 ? ' photo sélectionnée' : ' photos sélectionnées');
    approveButton.disabled = checked.length === 0;
    rejectButton.disabled = checked.length === 0;
    allCheck.checked = checked.length > 0 && checked.length === photoChecks().length;
    workspace.querySelectorAll<HTMLInputElement>('[data-select-user]').forEach((groupCheck) => {
      const groupPhotos = photoChecks().filter((photo) => photo.dataset.photoUser === groupCheck.dataset.selectUser);
      groupCheck.checked = groupPhotos.length > 0 && groupPhotos.every((photo) => photo.checked);
    });
  };
  allCheck.addEventListener('change', () => { photoChecks().forEach((input) => { input.checked = allCheck.checked; }); updateSelection(); });
  workspace.querySelectorAll<HTMLInputElement>('[data-select-user]').forEach((groupCheck) => groupCheck.addEventListener('change', () => {
    photoChecks().filter((photo) => photo.dataset.photoUser === groupCheck.dataset.selectUser).forEach((photo) => { photo.checked = groupCheck.checked; });
    updateSelection();
  }));
  photoChecks().forEach((input) => input.addEventListener('change', updateSelection));
  approveButton.addEventListener('click', () => { void submitPhotoDecision(photoChecks().filter((item) => item.checked).map((item) => item.dataset.photoId!), 'approved'); });
  rejectButton.addEventListener('click', () => { void submitPhotoDecision(photoChecks().filter((item) => item.checked).map((item) => item.dataset.photoId!), 'rejected'); });
}

async function submitPhotoDecision(ids: string[], status: 'approved' | 'rejected'): Promise<void> {
  if (!ids.length) return;
  const reason = status === 'rejected' ? window.prompt('Motif obligatoire pour refuser ces photos :')?.trim() ?? '' : '';
  if (status === 'rejected' && reason.length < 3) return;
  try {
    await rpc<number>('admin_moderate_photos', { p_photos: ids, p_status: status, p_reason: reason || null });
    feedback(ids.length + (status === 'approved' ? ' photo(s) approuvée(s).' : ' photo(s) refusée(s).'));
    await loadView();
  } catch (error) { feedback(error instanceof Error ? error.message : 'Décision impossible.', true); }
}

async function renderPhotos(workspace: HTMLDivElement): Promise<void> {
  const rows = await rpc<Row[]>('admin_pending_profile_photos', { p_limit: 200 });
  const photos: Array<Row & { url: string }> = await Promise.all(rows.map(async (row): Promise<Row & { url: string }> => {
    const { data } = await supabase!.storage.from('profile-photos').createSignedUrl(String(row.storage_path), 300);
    return { ...row, url: data?.signedUrl ?? '' };
  }));
  workspace.innerHTML = '<section class="panel"><div class="row between"><div><h2>Validation des photos de profil</h2><p class="muted">Les photos en attente restent privées. Approuvez seulement les images conformes.</p></div>' +
    '<button class="btn secondary" id="reload-photos">Actualiser</button></div>' +
    (photos.length ? '<div class="photo-grid">' + photos.map((photo) =>
      '<article class="photo-card"><img src="' + esc(photo.url) + '" alt="Photo de ' + esc(photo.display_name) + '" loading="lazy">' +
      '<div class="card-body"><h3>' + esc(photo.display_name) + '</h3><p class="muted small">Reçue le ' + esc(new Date(String(photo.created_at)).toLocaleString('fr-FR')) + '</p>' +
      '<div class="card-actions"><button class="btn" data-approve="' + esc(photo.photo_id) + '">Approuver</button>' +
      '<button class="btn danger" data-reject="' + esc(photo.photo_id) + '">Refuser</button></div></div></article>'
    ).join('') + '</div>' : '<div class="empty">Aucune photo en attente de revue.</div>') + '</section>';
  workspace.querySelector('#reload-photos')?.addEventListener('click', () => { void loadView(); });
  workspace.querySelectorAll<HTMLButtonElement>('[data-approve]').forEach((button) =>
    button.addEventListener('click', () => { void moderatePhoto(button.dataset.approve!, 'approved', ''); }),
  );
  workspace.querySelectorAll<HTMLButtonElement>('[data-reject]').forEach((button) =>
    button.addEventListener('click', () => {
      const reason = window.prompt('Motif du refus (obligatoire) :')?.trim();
      if (reason) void moderatePhoto(button.dataset.reject!, 'rejected', reason);
    }),
  );
}

async function moderatePhoto(id: string, status: 'approved' | 'rejected', reason: string): Promise<void> {
  try {
    await rpc('admin_moderate_photo', { p_photo: id, p_status: status, p_reason: reason });
    feedback(status === 'approved' ? 'Photo approuvée.' : 'Photo refusée.');
    await loadView();
  } catch (error) {
    feedback(error instanceof Error ? error.message : 'Décision impossible.', true);
  }
}

async function renderEvents(workspace: HTMLDivElement): Promise<void> {
  const events = await rpc<Row[]>('admin_list_events', { p_limit: 100 });
  workspace.innerHTML =
    '<div class="grid"><section class="panel"><h2>Publier un événement</h2>' +
      '<div class="notice">Les événements gratuits et les codes promo sont disponibles. La vente de billets payants reste bloquée jusqu’à l’activation d’un paiement conforme.</div>' +
      '<form id="event-form" class="form-grid">' +
        '<div class="field span-2"><label>Titre</label><input name="title" minlength="3" maxlength="100" required></div>' +
        '<div class="field"><label>Catégorie</label><select name="category"><option value="concert">Concert</option><option value="rencontre">Rencontre</option><option value="sortie">Sortie</option><option value="autre">Autre</option></select></div>' +
        '<div class="field"><label>Ville</label><input name="city" value="Conakry" required></div>' +
        '<div class="field"><label>Pays (code ISO)</label><input name="country_code" value="GN" maxlength="2" required></div>' +
        '<div class="field"><label>Date et heure</label><input name="starts_at" type="datetime-local" required></div>' +
        '<div class="field span-2"><label>Description</label><textarea name="description" maxlength="3000" required></textarea></div>' +
        '<div class="field"><label>Places disponibles</label><input name="capacity" type="number" min="1" max="1000000" value="100" required></div>' +
        '<div class="field"><label>Affiche (URL HTTPS)</label><input name="poster_url" type="url" placeholder="https://…"></div>' +
        '<div class="field"><label>Code promo</label><input name="promo_code" maxlength="32"></div>' +
        '<div class="field"><label>Réduction (%)</label><input name="promo_percent" type="number" min="1" max="100"></div>' +
        '<div class="field"><label>Utilisations maximum</label><input name="promo_limit" type="number" min="1"></div>' +
        '<div class="span-2"><button class="btn" type="submit">Publier gratuitement</button></div>' +
      '</form></section><section class="panel"><h2>Événements publiés</h2>' +
      (events.length ? '<div class="stack">' + events.map((event) =>
        '<article class="event-card"><div class="card-body"><div class="row between"><h3>' + esc(event.title) + '</h3><span class="pill">' + esc(event.status) + '</span></div>' +
        '<p class="muted">' + esc(event.city) + ' · ' + esc(new Date(String(event.starts_at)).toLocaleString('fr-FR')) + '</p>' +
        '<p>' + esc(event.description) + '</p><p class="small">Places : ' + esc(event.reserved_count) + ' / ' + esc(event.capacity) +
        (event.promo_code ? ' · Promo ' + esc(event.promo_code) + ' (' + esc(event.promo_percent) + '%)' : '') + '</p>' +
        (event.status === 'published' ? '<button class="btn danger" data-cancel-event="' + esc(event.id) + '">Annuler l’événement</button>' : '') +
        '</div></article>'
      ).join('') + '</div>' : '<div class="empty">Aucun événement.</div>') +
    '</section></div>';
  workspace.querySelector<HTMLFormElement>('#event-form')!.addEventListener('submit', (event) => {
    event.preventDefault();
    void saveEvent(event.currentTarget as HTMLFormElement);
  });
  workspace.querySelectorAll<HTMLButtonElement>('[data-cancel-event]').forEach((button) =>
    button.addEventListener('click', async () => {
      if (!window.confirm('Annuler cet événement ?')) return;
      try {
        await rpc('admin_cancel_event', { p_id: button.dataset.cancelEvent });
        feedback('Événement annulé.');
        await loadView();
      } catch (error) { feedback(error instanceof Error ? error.message : 'Annulation impossible.', true); }
    }),
  );
}

async function saveEvent(form: HTMLFormElement): Promise<void> {
  const data = new FormData(form);
  const promoCode = String(data.get('promo_code') ?? '').trim().toUpperCase();
  const percent = String(data.get('promo_percent') ?? '').trim();
  const limit = String(data.get('promo_limit') ?? '').trim();
  const date = new Date(String(data.get('starts_at') ?? ''));
  const payload = {
    title: String(data.get('title') ?? '').trim(),
    category: String(data.get('category') ?? 'concert'),
    description: String(data.get('description') ?? '').trim(),
    city: String(data.get('city') ?? '').trim(),
    country_code: String(data.get('country_code') ?? 'GN').trim().toUpperCase(),
    starts_at: date.toISOString(),
    poster_url: String(data.get('poster_url') ?? '').trim() || null,
    ticket_price_gnf: 0,
    capacity: Number(data.get('capacity')),
    promo_code: promoCode || null,
    promo_percent: percent ? Number(percent) : null,
    promo_limit: limit ? Number(limit) : null,
  };
  try {
    await rpc('admin_save_event', { p_id: null, p_data: payload });
    feedback('Événement gratuit publié.');
    form.reset();
    await loadView();
  } catch (error) { feedback(error instanceof Error ? error.message : 'Publication impossible.', true); }
}

async function renderNotifications(workspace: HTMLDivElement): Promise<void> {
  const [rows, recipients] = await Promise.all([
    rpc<Row[]>('admin_list_system_notifications', { p_limit: 100 }),
    rpc<number>('admin_estimate_system_notification_recipients'),
  ]);
  const cards = rows.length ? rows.map((row) => {
    const status = broadcastStatus(row);
    return '<article class="broadcast-history-card"><div class="broadcast-history-copy"><div class="broadcast-history-meta">' +
      '<span class="broadcast-kind">' + esc(broadcastKindLabel(String(row.kind))) + '</span><span class="broadcast-status ' + status.className + '">' + esc(status.label) + '</span></div>' +
      '<h3>' + esc(row.title) + '</h3><p>' + esc(row.body) + '</p><small>' + esc(dateLabel(row.starts_at)) + '</small></div>' +
      '<div class="broadcast-history-actions">' +
      (row.status === 'draft' ? '<button class="btn secondary" data-edit-broadcast="' + esc(row.id) + '">Modifier</button>' : '') +
      (row.status !== 'archived' ? '<button class="btn secondary" data-archive-notification="' + esc(row.id) + '">' +
        (status.label === 'Programmé' ? 'Annuler' : 'Archiver') + '</button>' : '') +
      '</div></article>';
  }).join('') : '<div class="empty broadcast-empty">Aucune campagne pour le moment.</div>';
  workspace.innerHTML =
    '<section class="broadcast-studio"><header class="broadcast-heading"><div><span class="broadcast-kicker">COMMUNICATION ZAYA</span>' +
      '<h2>Créer un Broadcast</h2><p>Préparez une annonce, vérifiez son rendu puis diffusez-la dans le fil officiel ZAYA.</p></div>' +
      '<span class="broadcast-audience"><span>Audience générale</span><strong>' + number(recipients) + '</strong><small>profils actifs estimés</small></span></header>' +
      '<div class="broadcast-editor-grid"><form id="broadcast-form" class="broadcast-editor-card">' +
        '<input type="hidden" name="notification_id">' +
        '<div class="field"><label for="broadcast-kind">Catégorie</label><select id="broadcast-kind" name="kind">' +
          '<option value="announcement">Annonce</option><option value="event">Événement</option><option value="promotion">Promotion</option>' +
          '<option value="advertisement">Publicité</option><option value="maintenance">Information importante</option></select></div>' +
        '<div class="field"><label for="broadcast-title">Titre du Broadcast <span class="required-mark">*</span></label>' +
          '<input id="broadcast-title" name="title" minlength="3" maxlength="100" required placeholder="Un titre clair et accueillant">' +
          '<small class="field-counter"><span id="broadcast-title-count">0</span>/100</small></div>' +
        '<div class="field"><label>Contenu du message <span class="required-mark">*</span></label>' +
          '<div class="broadcast-toolbar" role="toolbar" aria-label="Mise en forme du message">' +
            '<button type="button" data-command="formatBlock" data-value="h2" aria-label="Titre">Titre</button>' +
            '<button type="button" data-command="bold" aria-label="Gras"><strong>B</strong></button>' +
            '<button type="button" data-command="italic" aria-label="Italique"><em>I</em></button>' +
            '<button type="button" data-command="underline" aria-label="Souligné"><u>U</u></button>' +
            '<button type="button" data-command="insertUnorderedList" aria-label="Liste à puces">• Liste</button>' +
            '<button type="button" data-command="insertOrderedList" aria-label="Liste numérotée">1. Liste</button>' +
          '</div><div id="broadcast-editor" class="broadcast-content-editor" contenteditable="true" role="textbox" aria-multiline="true" data-placeholder="Écrivez votre message ici..." tabindex="0"></div>' +
          '<small class="field-counter"><span id="broadcast-body-count">0</span>/1200 caractères</small></div>' +
        '<details class="broadcast-attachments"><summary>Ajouter une image ou une vidéo</summary><p>Utilisez une URL HTTPS publique pour le média. L’envoi direct de fichiers et la bibliothèque média ne sont pas encore disponibles.</p>' +
          '<div class="field"><label for="broadcast-image-url">Image (URL HTTPS)</label><input id="broadcast-image-url" name="image_url" type="url" placeholder="https://..."></div>' +
          '<div class="field"><label for="broadcast-image-caption">Légende de l’image</label><input id="broadcast-image-caption" name="image_caption" maxlength="200"></div>' +
          '<div class="field"><label for="broadcast-image-link">Lien au clic (facultatif)</label><input id="broadcast-image-link" name="image_link_url" placeholder="https://... ou zaya://..."></div>' +
          '<div class="field"><label for="broadcast-video-url">Vidéo ou aperçu (URL HTTPS)</label><input id="broadcast-video-url" name="video_url" type="url" placeholder="https://..."></div>' +
          '<div class="field"><label for="broadcast-video-caption">Légende de la vidéo</label><input id="broadcast-video-caption" name="video_caption" maxlength="200"></div></details>' +
        '<fieldset class="broadcast-action"><legend>Bouton d’action (facultatif)</legend><div class="form-grid">' +
          '<div class="field"><label for="broadcast-button-label">Libellé</label><input id="broadcast-button-label" name="button_label" maxlength="40" placeholder="Voir l’événement"></div>' +
          '<div class="field"><label for="broadcast-button-url">Destination (HTTPS ou zaya://)</label><input id="broadcast-button-url" name="button_url" type="url" placeholder="https://..."></div>' +
        '</div></fieldset>' +
        '<div class="form-grid broadcast-schedule"><div class="field"><label for="broadcast-starts-at">Programmer pour</label><input id="broadcast-starts-at" name="starts_at" type="datetime-local"></div>' +
          '<div class="field"><label for="broadcast-ends-at">Fin (facultative)</label><input id="broadcast-ends-at" name="ends_at" type="datetime-local"></div></div>' +
        '<p class="broadcast-delivery-note">La campagne apparaît dans le fil officiel à la date choisie. Les notifications push ne sont pas connectées à ce module.</p>' +
        '<div class="broadcast-actions"><button type="button" class="btn secondary" data-broadcast-action="draft">Enregistrer comme brouillon</button>' +
          '<button type="button" class="btn secondary" data-broadcast-action="preview">Prévisualiser</button>' +
          '<button type="button" class="btn secondary" data-broadcast-action="schedule">Programmer l’envoi</button>' +
          '<button type="button" class="btn" data-broadcast-action="send">Envoyer maintenant</button></div>' +
      '</form><aside class="broadcast-preview-card"><div class="broadcast-preview-heading"><span>APERÇU EN DIRECT</span><div class="broadcast-preview-tabs">' +
        '<button type="button" class="active" data-preview-kind="broadcast">Broadcast</button><button type="button" data-preview-kind="push">Notification</button></div></div>' +
        '<div class="broadcast-phone"><div class="broadcast-phone-speaker"></div><div class="broadcast-phone-screen"><div class="broadcast-phone-brand"><span class="broadcast-heart">♡</span><strong>Zaya</strong><small>Aujourd’hui · aperçu</small></div>' +
          '<div id="broadcast-phone-content" class="broadcast-phone-content"></div></div></div>' +
        '<p class="broadcast-preview-footnote">Le rendu mobile est simulé à partir du contenu structuré. Vérifiez le message avant publication.</p></aside></div>' +
      '<section class="broadcast-history"><div class="broadcast-section-heading"><div><span class="broadcast-kicker">SUIVI</span><h2>Campagnes et brouillons</h2></div></div>' +
        '<div class="broadcast-history-list">' + cards + '</div></section></section>';

  const form = workspace.querySelector<HTMLFormElement>('#broadcast-form')!;
  const editor = form.querySelector<HTMLDivElement>('#broadcast-editor')!;
  const updatePreview = (): void => {
    const blocks = broadcastContent(form);
    const title = form.querySelector<HTMLInputElement>('[name="title"]')!.value.trim();
    const body = broadcastBody(blocks);
    form.querySelector<HTMLElement>('#broadcast-title-count')!.textContent = String(title.length);
    form.querySelector<HTMLElement>('#broadcast-body-count')!.textContent = String(body.length);
    renderBroadcastPreview(workspace, title, body, blocks);
  };
  form.querySelectorAll<HTMLButtonElement>('[data-command]').forEach((button) => {
    button.addEventListener('mousedown', (event) => event.preventDefault());
    button.addEventListener('click', () => {
      editor.focus();
      const command = button.dataset.command ?? '';
      document.execCommand(command, false, button.dataset.value ?? undefined);
      updatePreview();
    });
  });
  editor.addEventListener('paste', (event) => {
    event.preventDefault();
    const text = event.clipboardData?.getData('text/plain') ?? '';
    document.execCommand('insertText', false, text);
  });
  form.addEventListener('input', updatePreview);
  workspace.querySelectorAll<HTMLButtonElement>('[data-preview-kind]').forEach((button) => {
    button.addEventListener('click', () => {
      workspace.querySelectorAll('[data-preview-kind]').forEach((tab) => tab.classList.remove('active'));
      button.classList.add('active');
      updatePreview();
    });
  });
  workspace.querySelectorAll<HTMLButtonElement>('[data-broadcast-action]').forEach((button) => {
    button.addEventListener('click', () => {
      const action = button.dataset.broadcastAction;
      if (action === 'preview') {
        workspace.querySelector<HTMLButtonElement>('[data-preview-kind="broadcast"]')!.click();
        return;
      }
      void handleBroadcastAction(form, action === 'schedule' ? 'schedule' : action === 'send' ? 'send' : 'draft');
    });
  });
  workspace.querySelectorAll<HTMLButtonElement>('[data-edit-broadcast]').forEach((button) => {
    button.addEventListener('click', () => {
      const row = rows.find((item) => String(item.id) === button.dataset.editBroadcast);
      if (row) loadBroadcastDraft(form, row);
    });
  });
  workspace.querySelectorAll<HTMLButtonElement>('[data-archive-notification]').forEach((button) =>
    button.addEventListener('click', async () => {
      try {
        if (!window.confirm('Archiver cette campagne ? Une campagne programmée ne sera alors plus diffusée.')) return;
        await rpc('admin_archive_system_notification', { p_notification: button.dataset.archiveNotification });
        feedback('Campagne archivée.');
        await loadView();
      } catch (error) { feedback(error instanceof Error ? error.message : 'Archivage impossible.', true); }
    }),
  );
  updatePreview();
}

function broadcastKindLabel(kind: string): string {
  return ({
    announcement: 'Annonce', event: 'Événement', promotion: 'Promotion',
    advertisement: 'Publicité', maintenance: 'Information importante',
  })[kind] ?? kind;
}

function broadcastStatus(row: Row): { label: string; className: string } {
  if (row.status === 'draft') return { label: 'Brouillon', className: 'status-draft' };
  if (row.status === 'archived') return { label: 'Archivé', className: 'status-archived' };
  const startsAt = new Date(String(row.starts_at));
  if (row.status === 'published' && !Number.isNaN(startsAt.getTime()) && startsAt.getTime() > Date.now()) {
    return { label: 'Programmé', className: 'status-scheduled' };
  }
  return { label: 'Publié', className: 'status-published' };
}

function allowedBroadcastUrl(value: string, media = false): boolean {
  try {
    const urlValue = new URL(value);
    return (media ? urlValue.protocol === 'https:' : ['https:', 'zaya:'].includes(urlValue.protocol)) &&
      !/\s/.test(value);
  } catch {
    return false;
  }
}

function richTextSegments(node: Node, marks: Omit<BroadcastSegment, 'text'> = {}): BroadcastSegment[] {
  if (node.nodeType === Node.TEXT_NODE) {
    const text = node.textContent ?? '';
    return text ? [{ text, ...marks }] : [];
  }
  if (node.nodeType !== Node.ELEMENT_NODE) return [];
  const element = node as HTMLElement;
  const next = {
    ...marks,
    ...(element.tagName === 'B' || element.tagName === 'STRONG' ? { bold: true } : {}),
    ...(element.tagName === 'I' || element.tagName === 'EM' ? { italic: true } : {}),
    ...(element.tagName === 'U' ? { underline: true } : {}),
  };
  if (element.tagName === 'BR') return [{ text: '\n', ...marks }];
  return Array.from(element.childNodes).flatMap((child) => richTextSegments(child, next));
}

function broadcastContent(form: HTMLFormElement): BroadcastBlock[] {
  const editor = form.querySelector<HTMLDivElement>('#broadcast-editor')!;
  const blocks: BroadcastBlock[] = [];
  for (const child of Array.from(editor.childNodes)) {
    if (child.nodeType === Node.TEXT_NODE && !child.textContent?.trim()) continue;
    const format = child.nodeType === Node.ELEMENT_NODE &&
      ['H1', 'H2'].includes((child as HTMLElement).tagName) ? 'heading' :
      child.nodeType === Node.ELEMENT_NODE && ['H3', 'H4'].includes((child as HTMLElement).tagName) ? 'subheading' : 'paragraph';
    const segments = richTextSegments(child).filter((segment) => segment.text.length > 0);
    if (segments.length) blocks.push({ type: 'text', format, segments });
  }
  const data = new FormData(form);
  const imageUrl = String(data.get('image_url') ?? '').trim();
  const imageCaption = String(data.get('image_caption') ?? '').trim();
  const imageLinkUrl = String(data.get('image_link_url') ?? '').trim();
  if (imageUrl) blocks.push({ type: 'image', url: imageUrl, caption: imageCaption, ...(imageLinkUrl ? { link_url: imageLinkUrl } : {}) });
  const videoUrl = String(data.get('video_url') ?? '').trim();
  const videoCaption = String(data.get('video_caption') ?? '').trim();
  if (videoUrl) blocks.push({ type: 'video', url: videoUrl, caption: videoCaption });
  const buttonLabel = String(data.get('button_label') ?? '').trim();
  const buttonUrl = String(data.get('button_url') ?? '').trim();
  if (buttonLabel || buttonUrl) blocks.push({ type: 'button', label: buttonLabel, url: buttonUrl });
  return blocks;
}

function broadcastBody(blocks: BroadcastBlock[]): string {
  return blocks.filter((block): block is Extract<BroadcastBlock, { type: 'text' }> => block.type === 'text')
    .map((block) => block.segments.map((segment) => segment.text).join('')).join('\n').trim();
}

function appendFormattedText(parent: HTMLElement, block: Extract<BroadcastBlock, { type: 'text' }>): void {
  const node = document.createElement(block.format === 'heading' ? 'h3' : block.format === 'subheading' ? 'h4' : 'p');
  for (const segment of block.segments) {
    const span = document.createElement('span');
    span.textContent = segment.text;
    if (segment.bold) span.style.fontWeight = '700';
    if (segment.italic) span.style.fontStyle = 'italic';
    if (segment.underline) span.style.textDecoration = 'underline';
    node.append(span);
  }
  parent.append(node);
}

function renderBroadcastPreview(workspace: HTMLDivElement, title: string, body: string, blocks: BroadcastBlock[]): void {
  const screen = workspace.querySelector<HTMLDivElement>('#broadcast-phone-content');
  if (!screen) return;
  const isPush = workspace.querySelector('[data-preview-kind="push"]')?.classList.contains('active') === true;
  screen.replaceChildren();
  const heading = document.createElement('h3');
  heading.textContent = title || 'Titre du Broadcast';
  screen.append(heading);
  if (isPush) {
    const summary = document.createElement('p');
    summary.className = 'broadcast-push-summary';
    summary.textContent = body ? body.slice(0, 120) + (body.length > 120 ? '…' : '') : 'Aperçu compact de la notification.';
    screen.append(summary);
    return;
  }
  for (const block of blocks) {
    if (block.type === 'text') {
      appendFormattedText(screen, block);
    } else if (block.type === 'image') {
      if (!allowedBroadcastUrl(block.url, true)) continue;
      const image = document.createElement('img');
      image.className = 'broadcast-preview-image';
      image.src = block.url;
      image.alt = block.caption || 'Image du Broadcast';
      if (block.link_url && allowedBroadcastUrl(block.link_url)) {
        const link = document.createElement('a');
        link.href = block.link_url;
        link.target = '_blank';
        link.rel = 'noopener noreferrer';
        link.append(image);
        screen.append(link);
      } else {
        screen.append(image);
      }
      if (block.caption) {
        const caption = document.createElement('small');
        caption.textContent = block.caption;
        screen.append(caption);
      }
    } else if (block.type === 'video') {
      const video = document.createElement('a');
      video.className = 'broadcast-preview-link';
      video.textContent = block.caption || 'Voir la vidéo';
      video.href = allowedBroadcastUrl(block.url, true) ? block.url : '#';
      video.target = '_blank';
      video.rel = 'noopener noreferrer';
      screen.append(video);
    } else {
      const button = document.createElement('span');
      button.className = 'broadcast-preview-button';
      button.textContent = block.label || 'Bouton d’action';
      screen.append(button);
    }
  }
}

function loadBroadcastDraft(form: HTMLFormElement, row: Row): void {
  const content = Array.isArray(row.content) ? row.content as BroadcastBlock[] : [];
  form.querySelector<HTMLInputElement>('[name="notification_id"]')!.value = String(row.id);
  form.querySelector<HTMLSelectElement>('[name="kind"]')!.value = String(row.kind);
  form.querySelector<HTMLInputElement>('[name="title"]')!.value = String(row.title);
  form.querySelector<HTMLInputElement>('[name="image_url"]')!.value = content.find((block) => block.type === 'image')?.url ?? '';
  form.querySelector<HTMLInputElement>('[name="image_caption"]')!.value = content.find((block) => block.type === 'image')?.caption ?? '';
  form.querySelector<HTMLInputElement>('[name="image_link_url"]')!.value = content.find((block) => block.type === 'image')?.link_url ?? '';
  form.querySelector<HTMLInputElement>('[name="video_url"]')!.value = content.find((block) => block.type === 'video')?.url ?? '';
  form.querySelector<HTMLInputElement>('[name="video_caption"]')!.value = content.find((block) => block.type === 'video')?.caption ?? '';
  const button = content.find((block) => block.type === 'button');
  form.querySelector<HTMLInputElement>('[name="button_label"]')!.value = button?.type === 'button' ? button.label : '';
  form.querySelector<HTMLInputElement>('[name="button_url"]')!.value = button?.type === 'button' ? button.url : '';
  const editor = form.querySelector<HTMLDivElement>('#broadcast-editor')!;
  editor.replaceChildren();
  for (const block of content) {
    if (block.type !== 'text') continue;
    const node = document.createElement(block.format === 'heading' ? 'h2' : block.format === 'subheading' ? 'h3' : 'p');
    for (const segment of block.segments) {
      let child: HTMLElement = document.createElement('span');
      child.textContent = segment.text;
      if (segment.underline) { const underline = document.createElement('u'); underline.append(child); child = underline; }
      if (segment.italic) { const italic = document.createElement('em'); italic.append(child); child = italic; }
      if (segment.bold) { const bold = document.createElement('strong'); bold.append(child); child = bold; }
      node.append(child);
    }
    editor.append(node);
  }
  const starts = new Date(String(row.starts_at));
  form.querySelector<HTMLInputElement>('[name="starts_at"]')!.value =
    Number.isNaN(starts.getTime()) ? '' : new Date(starts.getTime() - starts.getTimezoneOffset() * 60000).toISOString().slice(0, 16);
  const ends = row.ends_at ? new Date(String(row.ends_at)) : null;
  form.querySelector<HTMLInputElement>('[name="ends_at"]')!.value =
    !ends || Number.isNaN(ends.getTime()) ? '' : new Date(ends.getTime() - ends.getTimezoneOffset() * 60000).toISOString().slice(0, 16);
  form.scrollIntoView({ behavior: 'smooth', block: 'start' });
  form.dispatchEvent(new Event('input', { bubbles: true }));
}

async function handleBroadcastAction(form: HTMLFormElement, action: 'draft' | 'schedule' | 'send'): Promise<void> {
  const data = new FormData(form);
  const blocks = broadcastContent(form);
  const title = String(data.get('title') ?? '').trim();
  const body = broadcastBody(blocks);
  const imageUrl = String(data.get('image_url') ?? '').trim();
  const imageLinkUrl = String(data.get('image_link_url') ?? '').trim();
  const videoUrl = String(data.get('video_url') ?? '').trim();
  const buttonLabel = String(data.get('button_label') ?? '').trim();
  const buttonUrl = String(data.get('button_url') ?? '').trim();
  const startValue = String(data.get('starts_at') ?? '');
  const endValue = String(data.get('ends_at') ?? '');
  if (title.length < 3 || title.length > 100 || !body || body.length > 1200) {
    feedback('Ajoutez un titre (3 à 100 caractères) et un message (1 à 1200 caractères).', true);
    return;
  }
  if ((imageUrl && !allowedBroadcastUrl(imageUrl, true)) || (imageLinkUrl && !allowedBroadcastUrl(imageLinkUrl)) ||
      (videoUrl && !allowedBroadcastUrl(videoUrl, true)) ||
      ((buttonLabel || buttonUrl) && (!buttonLabel || !buttonUrl || !allowedBroadcastUrl(buttonUrl)))) {
    feedback('Vérifiez les médias HTTPS et le libellé et la destination du bouton.', true);
    return;
  }
  if (action === 'schedule' && !startValue) {
    feedback('Choisissez une date et une heure pour programmer le Broadcast.', true);
    return;
  }
  const startsAt = action === 'send' ? new Date() : startValue ? new Date(startValue) : new Date();
  const endsAt = endValue ? new Date(endValue) : null;
  if (Number.isNaN(startsAt.getTime()) || (endsAt && (Number.isNaN(endsAt.getTime()) || endsAt <= startsAt))) {
    feedback('La date de fin doit être postérieure à la date de diffusion.', true);
    return;
  }
  const buttons = Array.from(form.querySelectorAll<HTMLButtonElement>('[data-broadcast-action]'));
  buttons.forEach((button) => { button.disabled = true; });
  try {
    if (action !== 'draft') {
      const recipients = await rpc<number>('admin_estimate_system_notification_recipients');
      const intent = action === 'send' ? 'envoyer maintenant' : 'programmer';
      if (!window.confirm('Confirmer : ' + intent + ' ce Broadcast à environ ' + number(recipients) +
          ' profils actifs dans le fil officiel ZAYA ?')) return;
    }
    const id = await rpc<string>('admin_save_system_notification_draft', {
      p_notification: String(data.get('notification_id') ?? '') || null,
      p_kind: String(data.get('kind')),
      p_title: title,
      p_body: body,
      p_target_url: buttonUrl || null,
      p_content: blocks,
    });
    if (action === 'draft') {
      form.querySelector<HTMLInputElement>('[name="notification_id"]')!.value = id;
      feedback('Brouillon enregistré.');
      await loadView();
      return;
    }
    await rpc('admin_publish_system_notification_draft', {
      p_notification: id,
      p_starts_at: startsAt.toISOString(),
      p_ends_at: endsAt?.toISOString() ?? null,
    });
    feedback(action === 'send' ? 'Broadcast publié dans le fil officiel.' : 'Broadcast programmé.');
    await loadView();
  } catch (error) {
    feedback(error instanceof Error ? error.message : 'Opération Broadcast impossible.', true);
  } finally {
    buttons.forEach((button) => { button.disabled = false; });
  }
}

function renderSettings(workspace: HTMLDivElement): void {
  const boolField = (key: keyof Runtime, label: string): string =>
    '<label class="toggle"><span>' + label + '</span><input type="checkbox" data-config="' + key + '"' +
      (runtime[key] === true ? ' checked' : '') + '></label>';
  workspace.innerHTML =
    '<div class="grid"><section class="panel"><h2>Compliments</h2>' +
      boolField('flowers_enabled', 'Autoriser la Fleur Premium') + boolField('flower_compliments_enabled', 'Autoriser le texte du compliment') +
      '<div class="field"><label>Fleurs par membre et par jour (0–50)</label><input type="number" min="0" max="50" value="' + esc(runtime.flowers_per_day ?? 3) + '" data-config-number="flowers_per_day"></div>' +
      '<button class="btn secondary" id="save-flags">Enregistrer les interrupteurs</button></section></div>' +
    '<section class="panel"><h2>Communauté</h2><p>Communauté est désactivée dans l’application. Son historique est conservé et aucun contenu n’est supprimé.</p><span class="pill">Désactivée côté serveur</span></section>' +
    '<section class="panel"><h2>Boost et achats</h2><p class="muted">Le parcours Boost est actuellement informatif. Le prix, la durée commerciale et le prestataire de paiement ne sont pas définis : aucun achat n’est activé ici.</p><span class="pill">À configurer avant commercialisation</span></section>';
  workspace.querySelector('#save-flags')!.addEventListener('click', () => { void saveFlags(workspace); });
}

async function setConfig(name: string, value: unknown): Promise<void> {
  await rpc('admin_update_runtime_config', { p_key: name, p_value: value });
}

async function saveFlags(workspace: HTMLDivElement): Promise<void> {
  try {
    for (const keyName of ['flowers_enabled', 'flower_compliments_enabled']) {
      await setConfig(keyName, workspace.querySelector<HTMLInputElement>('[data-config="' + keyName + '"]')!.checked);
    }
    await setConfig('flowers_per_day', Number(workspace.querySelector<HTMLInputElement>('[data-config-number="flowers_per_day"]')!.value));
    runtime = await rpc<Runtime>('admin_get_runtime_config');
    feedback('Interrupteurs enregistrés.');
    renderSettings(workspace);
  } catch (error) { feedback(error instanceof Error ? error.message : 'Enregistrement impossible.', true); }
}

async function initialize(): Promise<void> {
  if (!url || !key) { showSetupError(); return; }
  supabase = createClient(url, key);
  const { data: { session } } = await supabase.auth.getSession();
  if (!session) { renderLogin(); return; }
  try { await openConsole(); } catch { renderLogin('La session n’a pas de rôle d’administration actif.'); }
}

void initialize();
