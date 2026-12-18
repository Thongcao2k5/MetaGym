import { isIP } from 'node:net';

function normalize(value) {
  return String(value ?? '').toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/đ/g, 'd');
}

// Specific topics are ordered before general topics; only canonical strings leave the backend.
const topics = [
  [/nghi giua (?:cac )?hiep|thoi gian nghi.*(?:hiep|set|suc manh|tang co)|rest interval|inter-?set rest/,
    'rest interval resistance training muscular strength hypertrophy systematic review'],
  [/tap den (?:muc )?that bai|den (?:muc )?that bai|gan that bai|training to failure|muscular failure|proximity to failure|\brir\b/,
    'resistance training to muscular failure strength hypertrophy systematic review'],
  [/(?:phuc hoi|hoi phuc|tap|bai tap|chan thuong|dau|on dinh|khoe)\s*(?:khop\s*)?vai|\bvai\b.*(?:phuc hoi|hoi phuc|chan thuong|dau|rehab|rotator)|rotator cuff|shoulder (?:rehab|recovery|pain|impingement)/,
    'shoulder rehabilitation rotator cuff exercise systematic review'],
  [/(?:phuc hoi|hoi phuc|dau|chan thuong|bao ve)\s*(?:dau\s*)?goi|khop goi|knee (?:rehab|pain|osteoarthritis)/,
    'knee rehabilitation resistance exercise systematic review'],
  [/(?:phuc hoi|hoi phuc|dau|chan thuong|thoat vi)\s*(?:that\s*)?lung|cot song|low back pain|lumbar/,
    'low back pain exercise rehabilitation systematic review'],
  [/khoi dong|gian co|warm-?up|stretching|mobility/,
    'warm up stretching exercise performance injury prevention review'],
  [/khoi luong tap|so hiep.*tuan|tan suat tap|qua tai luy tien|progressive overload|training volume|training frequency|hypertrophy/,
    'resistance training volume frequency muscle hypertrophy systematic review'],
  [/\bcreatine\b/, 'creatine supplementation resistance training systematic review'],
  [/\bcaffeine\b|ca phe in|pre-?workout/, 'caffeine supplementation exercise performance systematic review'],
  [/omega[\s-]?3|dau ca|fish oil/, 'omega 3 supplementation exercise recovery inflammation review'],
  [/\bprotein\b|\bwhey\b|chat dam|\bdam\b.*(?:tang co|tap|giam mo|dinh duong)|amino|\bbcaa\b|\beaa\b/,
    'dietary protein resistance training systematic review'],
  [/\bnuoc\b|\bhydrat|dien giai|bu nuoc/, 'hydration exercise sports nutrition review'],
  [/nhin an gian doan|intermittent fasting|meal timing|nutrient timing|carbohydrate|\bcarb\b|tinh bot|(?:an\s+(?:gi|uong|nhe|truoc|sau)|bua an|dinh duong|nap\s+(?:nang luong|carb|tinh bot)|thuc an|do an|mon an|thuc don)\b.{0,24}\b(?:truoc|sau)\s+(?:khi\s+)?tap\b|\b(?:truoc|sau)\s+(?:khi\s+)?tap\b.{0,18}\b(?:(?:nen\s+)?an(?!\s+toan)|bua an|dinh duong|nap|carb|tinh bot)\b/,
    'nutrient timing carbohydrate exercise performance sports nutrition review'],
  [/giac ngu|\bngu\b|thieu ngu|chat luong ngu|sleep|phuc hoi co|hoi phuc co|phuc hoi sau tap|hoi phuc sau tap|phuc hoi the luc|hoi phuc the luc|\bdoms\b|dau moi co|recovery/,
    'sleep recovery resistance exercise systematic review'],
  [/\bhiit\b|cuong do cao ngat quang/, 'high intensity interval training cardiometabolic fitness systematic review'],
  [/cardio|tim mach|aerobic|di bo|chay bo|chay ben|vo2\s*max/, 'aerobic exercise physical activity guidelines review'],
  [/giam mo|giam can|tham hut calo|calo|calorie|kcal|tdee|energy deficit/,
    'exercise weight management energy intake systematic review'],
  [/dinh duong|thuc don|bua an|an uong|nutrition/, 'sports nutrition healthy adults dietary recommendations review'],
  [/tap luyen|tap gym|tang co|suc manh|bai tap|squat|deadlift|bench press|giao an|physical activity|resistance training/,
    'resistance training healthy adults guidelines systematic review'],
];

const CITATION_REQUEST_PATTERN =
  /(?:trich\s*(?:dan\s*)?nguon|dan\s+nguon|nguon\s+(?:tham khao|khoa hoc|nghien cuu|web|pubmed|europe\s*pmc)|nguon\s+(?:o\s+)?dau\b|co\s+nguon(?:\s+nao)?\s+(?:khong|ko|chua)\b|(?:cho|gui|xin|them|xem|kem|lay|doi|chuyen)\s+(?:(?:toi|minh|em|anh|chi|ban)\s+)?(?:xin\s+|xem\s+|them\s+|sang\s+|chu de\s+){0,3}nguon\b(?!\s+(?:protein|chat dam|dam|carb|carbohydrate|tinh bot|chat beo|beo|calo|calorie|kcal|nang luong|dinh duong|thuc pham|vitamin|khoang|chat xo))|\bnguon\s+(?:cho|cua|ve)\s+(?:y|noi dung|cau|phan|diem|thong tin|ket luan)\b)/;
const WEB_INTENT_PATTERN = new RegExp(
  `(?:tim (?:tren )?web|tim kiem|tra cuu|pubmed|europe\\s*pmc|nghien cuu|moi nhat|khuyen nghi moi|${CITATION_REQUEST_PATTERN.source})`,
);
const PERSONAL_ACCOUNT_PATTERN =
  /(thanh toan|gia goi|goi tap|goi hoi vien|the hoi vien|hoi vien het han|tai khoan|mat khau|dang nhap|hoa don|voucher|ma giam gia|vietqr|vnpay|momo|zalopay|thong tin hoi vien|phi hoi vien|dang ky hoi vien)/;
const APP_RECORD_PATTERN =
  /(nhat ky|\btrong app\b|(?:hom nay|ngay mai|tuan nay|tuan sau).{0,24}\b(?:toi|minh)\s+tap\b|\b(?:toi|minh)\s+tap\s+gi\b|(?:lich tap|giao an|thuc don|buoi tap).{0,32}(?:cua toi|cua minh|da luu|dang ap dung|trong app)|(?:cua toi|cua minh|da luu).{0,24}(?:lich tap|giao an|thuc don|nhat ky|buoi tap))/;
const EXPLICIT_RESEARCH_PATTERN = new RegExp(
  `(?:nghien cuu|pubmed|europe\\s*pmc|khuyen nghi|${CITATION_REQUEST_PATTERN.source})`,
);
const ANAPHORA_PATTERN =
  /(?:y vua|vua noi|vua roi|o tren|cau truoc|phan tren|y nay|dieu nay|thong tin nay|ket luan nay|cau tra loi|noi dung (?:nay|tren|vua)|nguon (?:o )?dau\b|co nguon(?:\s+nao)?\s+(?:khong|ko|chua)\b|xem nguon\b|cho (?:toi |minh )?nguon\b)/;
const FOLLOW_UP_PATTERN = new RegExp(`(?:${ANAPHORA_PATTERN.source}|${CITATION_REQUEST_PATTERN.source})`);
const EXPLICIT_NEW_TOPIC_CLAUSE =
  /\b(?:ve|sang)\s+(?!(?:y vua|vua noi|vua roi|o tren|cau truoc|phan tren|y nay|dieu nay|thong tin nay|ket luan nay|cau tra loi)\b)[a-z0-9]{2,}/;
const GENERAL_TOPIC_QUERIES = new Set([
  'sports nutrition healthy adults dietary recommendations review',
  'resistance training healthy adults guidelines systematic review',
]);

function matchPublicTopic(normalizedText) {
  return topics.find(([pattern]) => pattern.test(normalizedText))?.[1] ?? null;
}

function isPersonalOrAppOnlyTurn(normalizedText) {
  if (PERSONAL_ACCOUNT_PATTERN.test(normalizedText)) return true;
  if (APP_RECORD_PATTERN.test(normalizedText)) {
    if (!EXPLICIT_RESEARCH_PATTERN.test(normalizedText)) return true;
    const topic = matchPublicTopic(normalizedText);
    return !topic || GENERAL_TOPIC_QUERIES.has(topic);
  }
  return false;
}

// Deliberately select from public topics; raw questions/history/profile never enter search queries.
export function analyzeAiWebIntent(content, history = []) {
  const question = normalize(content);
  if (!WEB_INTENT_PATTERN.test(question)) {
    return { requested: false, blockedPersonal: false, query: null, reason: 'NO_WEB_INTENT' };
  }
  if (PERSONAL_ACCOUNT_PATTERN.test(question)) {
    return { requested: false, blockedPersonal: true, query: null, reason: 'ACCOUNT_BLOCKED' };
  }
  const directQuery = matchPublicTopic(question);
  if (APP_RECORD_PATTERN.test(question)) {
    if (!EXPLICIT_RESEARCH_PATTERN.test(question) || !directQuery || GENERAL_TOPIC_QUERIES.has(directQuery)) {
      return { requested: false, blockedPersonal: true, query: null, reason: 'APP_DATA_FIRST' };
    }
  }
  if (directQuery) {
    return { requested: true, blockedPersonal: false, query: directQuery, reason: 'DIRECT_TOPIC' };
  }
  if (FOLLOW_UP_PATTERN.test(question) && !EXPLICIT_NEW_TOPIC_CLAUSE.test(question)) {
    for (const turn of [...history].reverse()) {
      if (String(turn?.role ?? '').toLowerCase() !== 'user') continue;
      const turnNormalized = normalize(turn.content);
      if (PERSONAL_ACCOUNT_PATTERN.test(turnNormalized)) {
        return { requested: false, blockedPersonal: true, query: null, reason: 'ACCOUNT_BLOCKED' };
      }
      if (isPersonalOrAppOnlyTurn(turnNormalized)) {
        return { requested: false, blockedPersonal: true, query: null, reason: 'APP_DATA_FIRST' };
      }
      const historyQuery = matchPublicTopic(turnNormalized);
      if (historyQuery) {
        return { requested: true, blockedPersonal: false, query: historyQuery, reason: 'HISTORY_TOPIC' };
      }
      const isPureCitationFollowUp =
        FOLLOW_UP_PATTERN.test(turnNormalized) && !EXPLICIT_NEW_TOPIC_CLAUSE.test(turnNormalized);
      if (!isPureCitationFollowUp) break;
    }
  }
  return { requested: true, blockedPersonal: false, query: null, reason: 'TOPIC_UNSPECIFIED' };
}

export function planAiWebQuery(content, history = []) {
  return analyzeAiWebIntent(content, history).query;
}

export function analyzeCoachWebIntent(instructions = []) {
  const list = Array.isArray(instructions) ? instructions : [instructions];
  let lastRequestedIdx = -1;
  let blockedPersonal = false;
  for (let i = 0; i < list.length; i++) {
    const intent = analyzeAiWebIntent(list[i]);
    if (intent.requested) lastRequestedIdx = i;
    if (intent.blockedPersonal) blockedPersonal = true;
  }
  if (lastRequestedIdx === -1) {
    return {
      requested: false,
      blockedPersonal,
      query: null,
      reason: blockedPersonal ? 'ACCOUNT_BLOCKED' : 'NO_WEB_INTENT',
    };
  }
  const priorHistory = list.slice(0, lastRequestedIdx).map((content) => ({ role: 'user', content }));
  const resolved = analyzeAiWebIntent(list[lastRequestedIdx], priorHistory);
  if (resolved.query) {
    return { requested: true, blockedPersonal: false, query: resolved.query, reason: 'COACH_TOPIC' };
  }
  return {
    requested: resolved.requested,
    blockedPersonal: resolved.blockedPersonal,
    query: null,
    reason: resolved.reason,
  };
}

export function planAiWebQueryFromInstructions(instructions = []) {
  return analyzeCoachWebIntent(instructions).query;
}

export function safeSourceUrl(raw) {
  if (typeof raw !== 'string' || raw.length > 2048) return null;
  try {
    const url = new URL(raw);
    const host = url.hostname.toLowerCase();
    if (url.protocol !== 'https:' || url.username || url.password || (url.port && url.port !== '443')
      || isIP(host) || host.startsWith('[') || !host.includes('.')
      || !/^[a-z0-9.-]+$/.test(host)
      || /(?:^|\.)(?:localhost|local|internal|lan|home|test|invalid|onion)$/.test(host)) return null;
    return url.href;
  } catch { return null; }
}

function plain(value, limit) {
  return String(value ?? '')
    .replace(/<[^>]*>/g, '')
    .replace(/&amp;/g, '&')
    .replace(/&(?:lt|gt|quot|apos);/g, ' ')
    .replace(/(?:END_)?META_GYM_CONTEXT/gi, '')
    .replace(/https?:\/\/[^\s<>)]+/gi, '')
    .replace(/[\u0000-\u001f\u007f]/g, ' ')
    .replace(/\s+/g, ' ')
    .trim()
    .slice(0, limit);
}
function sourcesFrom(rows) {
  const seen = new Set(), sources = [];
  for (const row of rows) {
    const url = safeSourceUrl(row.url), title = plain(row.title, 200), excerpt = plain(row.excerpt, 1500);
    if (!url || !title || !excerpt || seen.has(url)) continue;
    seen.add(url);
    sources.push({ id: `S${sources.length+1}`, title, url, excerpt,
      publishedAt: /^\d{4}-\d{2}-\d{2}/.test(row.publishedAt ?? '') ? row.publishedAt.slice(0,10) : null });
    if (sources.length === 5) break;
  }
  return sources;
}

async function boundedText(response) {
  if (!response.ok) throw new Error('WEB_SEARCH_UNAVAILABLE');
  const reader = response.body.getReader();
  const chunks = []; let size = 0;
  try {
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      size += value.byteLength;
      if (size > 512 * 1024) throw new Error('WEB_SEARCH_TOO_LARGE');
      chunks.push(value);
    }
    return Buffer.concat(chunks).toString('utf8');
  } finally { await reader.cancel().catch(() => {}); }
}
async function boundedJson(response) { return JSON.parse(await boundedText(response)); }

function pubmedRows(xml, ids) {
  if (!xml.includes('<PubmedArticleSet>') || !xml.includes('</PubmedArticleSet>')) throw new Error('WEB_SEARCH_INVALID');
  const rows = [];
  // PubMed's fixed record format; no XML entity/DTD resolution or page fetching is performed.
  for (const [, article] of xml.matchAll(/<PubmedArticle\b[^>]*>([\s\S]*?)<\/PubmedArticle>/g)) {
    const id = /<MedlineCitation\b[^>]*>[\s\S]*?<PMID\b[^>]*>(\d+)<\/PMID>/.exec(article)?.[1];
    if (!ids.includes(id) || /<PublicationType\b[^>]*>(?:Retracted Publication|Retraction of Publication)<\/PublicationType>/i.test(article)) continue;
    const title = /<ArticleTitle\b[^>]*>([\s\S]*?)<\/ArticleTitle>/.exec(article)?.[1];
    const excerpt = [...article.matchAll(/<AbstractText\b[^>]*>([\s\S]*?)<\/AbstractText>/g)].map((match) => match[1]).join(' ');
    const date = /<ArticleDate\b[^>]*>\s*<Year>(\d{4})<\/Year>\s*<Month>(\d{2})<\/Month>\s*<Day>(\d{2})<\/Day>/.exec(article);
    rows.push({ title, excerpt, url: `https://pubmed.ncbi.nlm.nih.gov/${id}/`,
      publishedAt: date ? `${date[1]}-${date[2]}-${date[3]}` : null });
  }
  return rows;
}

export function createAiWebSearcherFromEnv(env = process.env, fetchImpl = fetch) {
  const provider = env.AI_WEB_SEARCH_PROVIDER?.trim().toLowerCase()
    || (env.BRAVE_SEARCH_API_KEY?.trim() ? 'brave' : 'pubmed');
  if (!['brave', 'europepmc', 'pubmed'].includes(provider) || (provider === 'brave' && !env.BRAVE_SEARCH_API_KEY?.trim())) return undefined;
  return async (query) => {
    // Only canonical topics generated by this module may be sent outside the app.
    if (!topics.some(([, canonical]) => canonical === query)) throw new Error('WEB_QUERY_INVALID');
    const now = new Date();
    const signal = AbortSignal.timeout(8000);
    if (provider === 'pubmed') {
      const search = new URL('https://eutils.ncbi.nlm.nih.gov/entrez/eutils/esearch.fcgi');
      search.search = new URLSearchParams({ db: 'pubmed', retmode: 'json', retmax: '5', sort: 'pub_date',
        term: `(${query}) AND (${now.getUTCFullYear()-5}/01/01:${now.toISOString().slice(0,10).replace(/-/g,'/')}[dp]) NOT (preprint[pt] OR retracted publication[pt])` });
      const result = await boundedJson(await fetchImpl(search.href, { redirect: 'error', signal }));
      const ids = result.esearchresult?.idlist;
      if (!Array.isArray(ids) || ids.length > 5 || ids.some((id) => !/^\d+$/.test(id))) throw new Error('WEB_SEARCH_INVALID');
      let sources = [];
      if (ids.length) {
        const detail = new URL('https://eutils.ncbi.nlm.nih.gov/entrez/eutils/efetch.fcgi');
        detail.search = new URLSearchParams({ db: 'pubmed', retmode: 'xml', id: ids.join(',') });
        const xml = await boundedText(await fetchImpl(detail.href, { redirect: 'error', signal }));
        sources = sourcesFrom(pubmedRows(xml, ids));
      }
      return { status: sources.length ? 'FOUND' : 'NO_RESULTS', provider, query, searchedAt: now.toISOString(), sources };
    }
    const url = new URL(provider === 'brave' ? 'https://api.search.brave.com/res/v1/web/search'
      : 'https://www.ebi.ac.uk/europepmc/webservices/rest/search');
    const headers = { accept: 'application/json' };
    if (provider === 'brave') {
      url.search = new URLSearchParams({ q: query, count: '5', safesearch: 'strict', text_decorations: 'false', extra_snippets: 'true' });
      headers['X-Subscription-Token'] = env.BRAVE_SEARCH_API_KEY.trim();
    } else {
      url.search = new URLSearchParams({ query: `(${query}) AND SRC:MED AND FIRST_PDATE:[${now.getUTCFullYear()-5}-01-01 TO ${now.toISOString().slice(0,10)}] sort_date:y`,
        format: 'json', resultType: 'core', pageSize: '5' });
    }
    const payload = await boundedJson(await fetchImpl(url.href, { headers, redirect: 'error', signal }));
    let rows;
    if (provider === 'brave') {
      if (!Array.isArray(payload.web?.results) && payload.type !== 'search') throw new Error('WEB_SEARCH_INVALID');
      rows = (payload.web?.results ?? []).slice(0,5).map((r) => ({ title: r.title, url: r.url,
        excerpt: [r.description, ...(r.extra_snippets ?? []).slice(0,2)].filter(Boolean).join(' '), publishedAt: r.page_age }));
    } else {
      if (!Array.isArray(payload.resultList?.result)) throw new Error('WEB_SEARCH_INVALID');
      rows = payload.resultList.result.slice(0,5).filter((r) => r.source === 'MED' && /^\d+$/.test(r.id) && r.isRetracted !== 'Y')
        .map((r) => ({ title: r.title, url: `https://europepmc.org/article/MED/${r.id}`, excerpt: r.abstractText, publishedAt: r.firstPublicationDate }));
    }
    const sources = sourcesFrom(rows);
    return { status: sources.length ? 'FOUND' : 'NO_RESULTS', provider, query,
      searchedAt: now.toISOString(), sources };
  };
}

function stripUnverifiedExternalLinks(text, { stripCitationTokens = false } = {}) {
  let cleaned = String(text ?? '').replace(/\[([^\]\n]*)\]\(((?:[^\s()]|\([^\s()]*\))+)\)/g, (full, label, target) => {
    const trimmed = target.trim();
    if (/^\/(?!\/)/.test(trimmed)) return full;
    return label;
  });
  cleaned = cleaned
    .replace(/https?:\/\/[^\s<>)]+/gi, '')
    .replace(/\bwww\.[^\s<>)]+/gi, '');
  if (stripCitationTokens) {
    cleaned = cleaned.replace(/\[S\d+\]/g, '');
  }
  return cleaned
    .split('\n')
    .map((line) => line.replace(/ {2,}/g, ' ').replace(/ +([.,;:!?])/g, '$1').trimEnd())
    .join('\n')
    .trim();
}

export function formatAiWebReplyWithSources(reply, research, { appendSourceList = true } = {}) {
  const safeCategory = reply?.safetyCategory;
  // Provider-written external URLs cannot become verified citations, even when web research was not run.
  let content = stripUnverifiedExternalLinks(reply?.content ?? '', {
    stripCitationTokens: !research || research.status !== 'FOUND' || !['GYM', 'MIXED'].includes(safeCategory),
  });
  if (!research || !['GYM', 'MIXED'].includes(safeCategory)) {
    return { reply: { ...reply, content }, usedSources: [] };
  }
  if (research.status !== 'FOUND') {
    const notice = research.status === 'NO_RESULTS'
      ? 'Không tìm thấy nguồn web phù hợp cho lần tra cứu này; câu trả lời chỉ dựa trên dữ liệu app và kiến thức chung.'
      : research.status === 'UNSPECIFIED_TOPIC'
        ? 'Chưa xác định chủ đề cụ thể nên chưa tra cứu web; hãy nêu rõ chủ đề bạn muốn tìm nguồn tham khảo.'
        : 'Hiện chưa tra cứu được web; câu trả lời chỉ dựa trên dữ liệu app và kiến thức chung, chưa có nguồn web xác thực.';
    return {
      reply: { ...reply, content: content ? `${content}\n\n${notice}` : notice },
      usedSources: [],
    };
  }
  const used = new Map();
  content = content.replace(/\[S(\d+)\]/g, (_, raw) => {
    const source = research.sources?.[Number(raw) - 1];
    if (!source || !safeSourceUrl(source.url)) throw new Error('AI_CITATION_INVALID');
    if (!used.has(source.id)) used.set(source.id, { ...source, number: used.size + 1 });
    const item = used.get(source.id);
    return `[${item.number}](${source.url.replace(/\(/g, '%28').replace(/\)/g, '%29')})`;
  });
  if (!used.size) throw new Error('AI_CITATION_REQUIRED');
  const usedSources = [...used.values()].map((s) => ({
    id: s.id,
    number: s.number,
    title: s.title,
    url: s.url,
    publishedAt: s.publishedAt ?? null,
  }));
  if (!appendSourceList) {
    return { reply: { ...reply, content }, usedSources };
  }
  const links = usedSources.map(
    (s) => `[${s.number}. ${s.title.replace(/[\[\]()]/g, '')}](${s.url.replace(/\(/g, '%28').replace(/\)/g, '%29')})${s.publishedAt ? ` — ${s.publishedAt}` : ''}`,
  );
  const searchedDate = typeof research.searchedAt === 'string' ? research.searchedAt.slice(0, 10) : '';
  return {
    reply: { ...reply, content: `${content}\n\nNguồn web (tra cứu ${searchedDate}):\n${links.join('\n')}` },
    usedSources,
  };
}

export function formatAiWebReply(reply, research) {
  return formatAiWebReplyWithSources(reply, research, { appendSourceList: true }).reply;
}
