const SECTION_ALIASES = {
  'gym-plans': 'plans',
  'gym-profile': 'gym',
  checkin: 'face-checkin',
  'face-id': 'face-checkin',
  'diem-danh': 'face-checkin',
  'catalog-training': 'equipment',
  incidents: 'coach-incidents',
  foods: 'nutrition-foods',
  notifications: 'notification',
  design: 'design-system',
  'ui-kit': 'design-system',
  images: 'media-library',
  library: 'media-library',
  sharing: 'media-sharing',
  'api-keys': 'media-sharing',
  storage: 'media-analytics',
  analytics: 'media-analytics',
  settings: 'media-settings',
  system: 'system-info',
  nhansu: 'staff',
  'staff-positions': 'staff',
  positions: 'staff',
  voucher: 'vouchers',
  promo: 'vouchers',
  schedule: 'coach-schedule',
  calendar: 'coach-schedule',
  articles: 'news',
  'news-articles': 'news',
  tintuc: 'news',
  'session-incident': 'session-incidents',
  'phan-anh': 'session-incidents',
  'phan-anh-buoi-tap': 'session-incidents',
};

export function normalizeSection(rawSection) {
  const key = String(rawSection || '').trim().toLowerCase();
  if (!key) return 'dashboard';
  return SECTION_ALIASES[key] || key;
}

export function parseHash(hash = globalThis.location?.hash || '') {
  const cleaned = String(hash || '').replace(/^#/, '');
  const [rawPath, rawQuery = ''] = cleaned.split('?');
  const segments = rawPath.replace(/^\/?admin\/?/, '').split('/').filter(Boolean);
  const pathPart = segments[0] || 'dashboard';
  const subId = segments[1] ? decodeURIComponent(segments[1]) : null;
  const section = normalizeSection(pathPart);
  const params = new URLSearchParams(rawQuery);
  if (subId && !params.has('id')) {
    params.set('id', subId);
  }
  return { section, rawSection: pathPart, subId, params, raw: hash || '#/admin/dashboard' };
}

export function buildHash(section, params = {}) {
  const search = params instanceof URLSearchParams ? new URLSearchParams(params) : new URLSearchParams();
  if (!(params instanceof URLSearchParams)) {
    for (const [key, value] of Object.entries(params || {})) {
      if (value === undefined || value === null || value === '' || value === 'ALL') continue;
      search.set(key, String(value));
    }
  }
  const qs = search.toString();
  const cleanSection = normalizeSection(section);
  return `#/admin/${cleanSection}${qs ? `?${qs}` : ''}`;
}

export function navigate(section, params = {}, { replace = false } = {}) {
  const target = buildHash(section, params);
  if (!globalThis.location) return target;
  if (replace && globalThis.history?.replaceState) {
    globalThis.history.replaceState(null, '', target);
    return target;
  }
  if (globalThis.location.hash !== target) {
    globalThis.location.hash = target;
  }
  return target;
}

export function updateQuery(patch = {}, { replace = true } = {}) {
  const current = parseHash();
  const next = new URLSearchParams(current.params);
  for (const [key, value] of Object.entries(patch)) {
    if (value === undefined || value === null || value === '' || value === 'ALL') {
      next.delete(key);
    } else {
      next.set(key, String(value));
    }
  }
  const target = buildHash(current.rawSection || current.section, next);
  if (replace && globalThis.history?.replaceState) {
    globalThis.history.replaceState(null, '', target);
  } else if (globalThis.location) {
    globalThis.location.hash = target;
  }
  return target;
}
