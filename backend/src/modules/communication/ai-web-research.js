import { isIP } from 'node:net';

function normalize(value) {
  return String(value ?? '').toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/đ/g, 'd');
}
const topics = [
  [/creatine/, 'creatine supplementation resistance training systematic review'],
  [/protein|whey|chat dam/, 'dietary protein resistance training systematic review'],
  [/nuoc|hydrat|dien giai/, 'hydration exercise sports nutrition review'],
  [/cardio|tim mach|aerobic|di bo|chay bo/, 'aerobic exercise physical activity guidelines review'],
  [/giam mo|giam can|calo|calorie|kcal/, 'exercise weight management energy intake systematic review'],
  [/\bngu\b|phuc hoi|hoi phuc/, 'sleep recovery resistance exercise systematic review'],
  [/dinh duong|thuc don|bua an|an uong|nutrition/, 'sports nutrition healthy adults dietary recommendations review'],
  [/tap luyen|tap gym|tang co|bai tap|squat|giao an|physical activity/, 'resistance training healthy adults guidelines systematic review'],
];

// Deliberately select from public topics; raw questions/history/profile never enter search queries.
export function planAiWebQuery(content, history = []) {
  const question = normalize(content);
  if (!/(tim (?:tren )?web|tim kiem|tra cuu|trich nguon|dan nguon|nguon tham khao|nghien cuu|moi nhat|khuyen nghi moi)/.test(question)) return null;
  if (/(hoi vien|thanh toan|gia goi|tai khoan|mat khau)/.test(question)) return null;
  if (/(nhat ky|(?:lich tap|giao an|thuc don).*(?:cua toi|cua minh|da luu|dang ap dung|trong app))/.test(question)
      && !/(nghien cuu|trich nguon|dan nguon|nguon tham khao|khuyen nghi)/.test(question)) return null;
  const direct = topics.find(([pattern]) => pattern.test(question));
  if (direct) return direct[1];
  if (/y vua|vua noi|o tren|cau truoc|nguon (?:cho|dau)|dan nguon/.test(question)) {
    for (const turn of [...history].reverse()) {
      if (turn.role !== 'user') continue;
      const topic = topics.find(([pattern]) => pattern.test(normalize(turn.content)));
      if (topic) return topic[1];
    }
  }
  return null;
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
  return String(value ?? '').replace(/<[^>]*>/g, '').replace(/&amp;/g, '&')
    .replace(/&(?:lt|gt|quot|apos);/g, ' ').replace(/\s+/g, ' ').trim().slice(0, limit);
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

export function formatAiWebReply(reply, research) {
  if (!research || !['GYM', 'MIXED'].includes(reply.safetyCategory)) return reply;
  // Provider-written URLs cannot become verified citations. Only retrieved IDs can create links.
  let content = reply.content.replace(/\[([^\]\n]*)\]\(https?:\/\/[^\s)]+\)/gi, '$1')
    .replace(/https?:\/\/[^\s<>]+/gi, '');
  if (research.status !== 'FOUND') {
    content = content.replace(/\[S\d+\]/g, '');
    return { ...reply, content: `${content}\n\n${research.status === 'NO_RESULTS'
      ? 'Không tìm thấy nguồn web phù hợp cho lần tra cứu này; câu trả lời chỉ dựa trên dữ liệu app và kiến thức chung.'
      : 'Hiện chưa tra cứu được web; câu trả lời chỉ dựa trên dữ liệu app và kiến thức chung, chưa có nguồn web xác thực.'}` };
  }
  const used = new Map();
  content = content.replace(/\[S(\d+)\]/g, (_, raw) => {
    const source = research.sources[Number(raw)-1];
    if (!source || !safeSourceUrl(source.url)) throw new Error('AI_CITATION_INVALID');
    if (!used.has(source.id)) used.set(source.id, { ...source, number: used.size+1 });
    const item = used.get(source.id);
    return `[${item.number}](${source.url.replace(/\(/g,'%28').replace(/\)/g,'%29')})`;
  });
  if (!used.size) throw new Error('AI_CITATION_REQUIRED');
  const links = [...used.values()].map((s) => `[${s.number}. ${s.title.replace(/[\[\]()]/g,'')}](${s.url.replace(/\(/g,'%28').replace(/\)/g,'%29')})${s.publishedAt ? ` — ${s.publishedAt}` : ''}`);
  return { ...reply, content: `${content}\n\nNguồn web (tra cứu ${research.searchedAt.slice(0,10)}):\n${links.join('\n')}` };
}
