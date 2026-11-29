import { createClient, type SupabaseClient } from '@supabase/supabase-js';
import './style.css';

type Row = Record<string, unknown>;
type Runtime = {
  community_enabled?: boolean;
  destiny_enabled?: boolean;
  magic_enabled?: boolean;
  destiny_max_profiles?: number;
  destiny_weights?: Record<string, number>;
  flowers_enabled?: boolean;
  flower_compliments_enabled?: boolean;
  flowers_per_day?: number;
};

const url = import.meta.env.VITE_SUPABASE_URL as string | undefined;
const key = import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY as string | undefined;
const root = document.querySelector<HTMLDivElement>('#app')!;
let supabase: SupabaseClient | null = null;
let runtime: Runtime = {};
let permissions = { photos: false, events: false, notifications: false, admin: false };
let currentView = 'overview';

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

function showSetupError(): void {
  root.innerHTML = '<main class="login-wrap"><section class="login-card"><div class="brand"><span class="brand-mark">Z</span>ZAYA Administration</div><h1>Configuration locale requise</h1><p class="muted">Copiez .env.example vers .env.local et renseignez l’URL Supabase ainsi que la clé publishable. Aucune clé service_role ne doit être utilisée dans le navigateur.</p></section></main>';
}

function renderLogin(message = ''): void {
  root.innerHTML =
    '<main class="login-wrap"><section class="login-card">' +
      '<div class="brand"><span class="brand-mark">Z</span>ZAYA Administration</div>' +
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
    rpc<boolean>('can_moderate_profile_photos'),
    rpc<boolean>('can_manage_events'),
    rpc<boolean>('can_manage_system_notifications'),
    rpc<Runtime>('admin_get_runtime_config'),
  ]);
  permissions = {
    photos: checks[0].status === 'fulfilled' && checks[0].value === true,
    events: checks[1].status === 'fulfilled' && checks[1].value === true,
    notifications: checks[2].status === 'fulfilled' && checks[2].value === true,
    admin: checks[3].status === 'fulfilled',
  };
  if (!permissions.photos && !permissions.events && !permissions.notifications && !permissions.admin) {
    await supabase!.auth.signOut();
    renderLogin('Ce compte n’a aucun droit d’administration.');
    return;
  }
  runtime = checks[3].status === 'fulfilled' ? checks[3].value : {};
  renderShell();
}

function renderShell(): void {
  const tabs: Array<[string, string, boolean]> = [
    ['overview', 'Vue d’ensemble', true],
    ['photos', 'Photos', permissions.photos],
    ['events', 'Événements', permissions.events],
    ['notifications', 'Notifications', permissions.notifications],
    ['settings', 'Destiny, Magic et réglages', permissions.admin],
  ];
  root.innerHTML =
    '<main class="admin"><header class="topbar"><div class="brand compact"><span class="brand-mark">Z</span>ZAYA Administration</div>' +
    '<div class="topbar-actions"><span class="muted small">Session sécurisée</span>' +
    '<button class="btn secondary" id="signout">Se déconnecter</button></div></header>' +
    '<section class="shell"><div class="welcome"><h1>Console d’administration</h1>' +
    '<p class="muted">Les actions sensibles sont validées par les fonctions et les rôles Supabase.</p></div>' +
    '<nav class="tabs">' + tabs.filter((tab) => tab[2]).map((tab) =>
      '<button class="tab' + (tab[0] === currentView ? ' active' : '') + '" data-view="' + tab[0] + '">' + tab[1] + '</button>'
    ).join('') + '</nav><div id="workspace" class="loading">Chargement…</div></section></main>';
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
  void loadView();
}

async function loadView(): Promise<void> {
  const workspace = document.querySelector<HTMLDivElement>('#workspace');
  if (!workspace) return;
  workspace.innerHTML = '<div class="loading">Chargement sécurisé…</div>';
  try {
    if (currentView === 'photos') await renderPhotos(workspace);
    else if (currentView === 'events') await renderEvents(workspace);
    else if (currentView === 'notifications') await renderNotifications(workspace);
    else if (currentView === 'settings') renderSettings(workspace);
    else await renderOverview(workspace);
  } catch (error) {
    workspace.innerHTML = '<div class="empty">' + esc(error instanceof Error ? error.message : 'Chargement impossible.') + '</div>';
  }
}

async function renderOverview(workspace: HTMLDivElement): Promise<void> {
  const photoRows = permissions.photos ? await rpc<Row[]>('admin_pending_profile_photos', { p_limit: 200 }) : [];
  const events = permissions.events ? await rpc<Row[]>('admin_list_events', { p_limit: 100 }) : [];
  const notifications = permissions.notifications ? await rpc<Row[]>('admin_list_system_notifications', { p_limit: 100 }) : [];
  workspace.innerHTML =
    '<div class="panel"><h2>État des outils</h2><div class="stats">' +
    '<div class="stat"><span>Photos en attente</span><strong>' + photoRows.length + '</strong></div>' +
    '<div class="stat"><span>Événements enregistrés</span><strong>' + events.length + '</strong></div>' +
    '<div class="stat"><span>Notifications système</span><strong>' + notifications.length + '</strong></div>' +
    '</div></div><div class="grid"><section class="panel"><h2>Modération</h2><p class="muted">Les nouvelles photos restent masquées avant validation. Une décision est auditée côté serveur.</p>' +
    (permissions.photos ? '<button class="btn" data-view="photos">Ouvrir la file photo</button>' : '<span class="pill">Droit modérateur requis</span>') +
    '</section><section class="panel"><h2>Destiny et Magic</h2><p class="muted">Réglages et nombre maximal de profils réels proposés.</p>' +
    (permissions.admin ? '<button class="btn secondary" data-view="settings">Gérer les fonctions</button>' : '<span class="pill">Droit administrateur requis</span>') +
    '</section></div><div class="notice">Les achats de billets payants ne sont pas activables tant qu’aucun prestataire de paiement n’est configuré. La console permet de publier des événements gratuits et leurs codes promo.</div>';
  workspace.querySelectorAll<HTMLButtonElement>('[data-view]').forEach((button) =>
    button.addEventListener('click', () => { currentView = button.dataset.view ?? 'overview'; renderShell(); }),
  );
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
  const rows = await rpc<Row[]>('admin_list_system_notifications', { p_limit: 100 });
  workspace.innerHTML =
    '<div class="grid"><section class="panel"><h2>Nouvelle annonce système</h2><p class="muted">Campagne générale : aucun ciblage fondé sur les profils ou conversations.</p>' +
      '<form id="notification-form">' +
        '<div class="field"><label>Type</label><select name="kind"><option value="announcement">Annonce</option><option value="promotion">Promotion</option><option value="advertisement">Publicité</option><option value="maintenance">Maintenance</option><option value="event">Événement</option></select></div>' +
        '<div class="field"><label>Titre</label><input name="title" minlength="3" maxlength="100" required></div>' +
        '<div class="field"><label>Message</label><textarea name="body" maxlength="1200" required></textarea></div>' +
        '<div class="field"><label>Lien facultatif (https:// ou zaya://)</label><input name="target_url" maxlength="2048"></div>' +
        '<div class="form-grid"><div class="field"><label>Début</label><input name="starts_at" type="datetime-local"></div><div class="field"><label>Fin facultative</label><input name="ends_at" type="datetime-local"></div></div>' +
        '<button class="btn" type="submit">Publier la notification</button>' +
      '</form></section><section class="panel"><h2>Historique des notifications</h2>' +
      (rows.length ? '<div class="stack">' + rows.map((row) =>
        '<article class="notification-card"><div class="card-body"><div class="row between"><h3>' + esc(row.title) + '</h3><span class="pill">' + esc(row.status) + '</span></div>' +
        '<p class="muted small">' + esc(row.kind) + ' · ' + esc(new Date(String(row.starts_at)).toLocaleString('fr-FR')) + '</p><p>' + esc(row.body) + '</p>' +
        (row.status === 'published' ? '<button class="btn secondary" data-archive-notification="' + esc(row.id) + '">Archiver</button>' : '') +
        '</div></article>'
      ).join('') + '</div>' : '<div class="empty">Aucune notification publiée.</div>') + '</section></div>';
  workspace.querySelector<HTMLFormElement>('#notification-form')!.addEventListener('submit', (event) => {
    event.preventDefault();
    void publishNotification(event.currentTarget as HTMLFormElement);
  });
  workspace.querySelectorAll<HTMLButtonElement>('[data-archive-notification]').forEach((button) =>
    button.addEventListener('click', async () => {
      try {
        await rpc('admin_archive_system_notification', { p_notification: button.dataset.archiveNotification });
        feedback('Notification archivée.');
        await loadView();
      } catch (error) { feedback(error instanceof Error ? error.message : 'Archivage impossible.', true); }
    }),
  );
}

async function publishNotification(form: HTMLFormElement): Promise<void> {
  const data = new FormData(form);
  const asDate = (key: string): string | null => {
    const value = String(data.get(key) ?? '');
    return value ? new Date(value).toISOString() : null;
  };
  try {
    await rpc('admin_publish_system_notification', {
      p_kind: String(data.get('kind')),
      p_title: String(data.get('title')).trim(),
      p_body: String(data.get('body')).trim(),
      p_target_url: String(data.get('target_url') ?? '').trim() || null,
      p_starts_at: asDate('starts_at') ?? new Date().toISOString(),
      p_ends_at: asDate('ends_at'),
    });
    feedback('Notification publiée.');
    form.reset();
    await loadView();
  } catch (error) { feedback(error instanceof Error ? error.message : 'Publication impossible.', true); }
}

function renderSettings(workspace: HTMLDivElement): void {
  const weights = runtime.destiny_weights ?? { same_city: 20, soon: 30, interest: 10, language: 5 };
  const boolField = (key: keyof Runtime, label: string): string =>
    '<label class="toggle"><span>' + label + '</span><input type="checkbox" data-config="' + key + '"' +
      (runtime[key] === true ? ' checked' : '') + '></label>';
  workspace.innerHTML =
    '<div class="grid"><section class="panel"><h2>Recommandations Destiny</h2>' +
      boolField('destiny_enabled', 'Activer Destiny') +
      '<div class="field"><label>Profils maximum par recherche (1–5)</label><input type="number" min="1" max="5" value="' + esc(runtime.destiny_max_profiles ?? 5) + '" data-config-number="destiny_max_profiles"></div>' +
      '<h3>Poids internes des critères non sensibles</h3><div class="weight-grid">' +
      '<div class="field"><label>Même commune</label><input type="number" min="0" max="100" value="' + esc(weights.same_city ?? 20) + '" data-weight="same_city"></div>' +
      '<div class="field"><label>Projet de mariage proche</label><input type="number" min="0" max="100" value="' + esc(weights.soon ?? 30) + '" data-weight="soon"></div>' +
      '<div class="field"><label>Intérêts communs</label><input type="number" min="0" max="100" value="' + esc(weights.interest ?? 10) + '" data-weight="interest"></div>' +
      '<div class="field"><label>Langues communes</label><input type="number" min="0" max="100" value="' + esc(weights.language ?? 5) + '" data-weight="language"></div>' +
      '</div><button class="btn" id="save-destiny">Enregistrer Destiny</button></section>' +
    '<section class="panel"><h2>Magic et compliments</h2>' + boolField('magic_enabled', 'Activer Magic (voix et texte)') +
      boolField('flowers_enabled', 'Autoriser la Fleur Premium') + boolField('flower_compliments_enabled', 'Autoriser le texte du compliment') +
      '<div class="field"><label>Fleurs par membre et par jour (0–50)</label><input type="number" min="0" max="50" value="' + esc(runtime.flowers_per_day ?? 3) + '" data-config-number="flowers_per_day"></div>' +
      '<button class="btn secondary" id="save-flags">Enregistrer les interrupteurs</button></section></div>' +
    '<section class="panel"><h2>Communauté</h2><p>Communauté est désactivée dans l’application. Son historique est conservé et aucun contenu n’est supprimé.</p><span class="pill">Désactivée côté serveur</span></section>' +
    '<section class="panel"><h2>Boost et achats</h2><p class="muted">Le parcours Boost est actuellement informatif. Le prix, la durée commerciale et le prestataire de paiement ne sont pas définis : aucun achat n’est activé ici.</p><span class="pill">À configurer avant commercialisation</span></section>';
  workspace.querySelector('#save-destiny')!.addEventListener('click', () => { void saveDestinySettings(workspace); });
  workspace.querySelector('#save-flags')!.addEventListener('click', () => { void saveFlags(workspace); });
}

async function setConfig(name: string, value: unknown): Promise<void> {
  await rpc('admin_update_runtime_config', { p_key: name, p_value: value });
}

async function saveDestinySettings(workspace: HTMLDivElement): Promise<void> {
  const weights: Record<string, number> = {};
  workspace.querySelectorAll<HTMLInputElement>('[data-weight]').forEach((input) => { weights[input.dataset.weight!] = Number(input.value); });
  const max = Number(workspace.querySelector<HTMLInputElement>('[data-config-number="destiny_max_profiles"]')!.value);
  try {
    await setConfig('destiny_enabled', workspace.querySelector<HTMLInputElement>('[data-config="destiny_enabled"]')!.checked);
    await setConfig('destiny_max_profiles', max);
    await setConfig('destiny_weights', weights);
    runtime = await rpc<Runtime>('admin_get_runtime_config');
    feedback('Réglages Destiny enregistrés et audités.');
    renderSettings(workspace);
  } catch (error) { feedback(error instanceof Error ? error.message : 'Enregistrement impossible.', true); }
}

async function saveFlags(workspace: HTMLDivElement): Promise<void> {
  try {
    for (const keyName of ['magic_enabled', 'flowers_enabled', 'flower_compliments_enabled']) {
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
