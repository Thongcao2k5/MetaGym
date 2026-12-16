import assert from 'node:assert/strict';
import test from 'node:test';
import { planAiWebQuery, createAiWebSearcherFromEnv, formatAiWebReply, safeSourceUrl } from '../src/modules/communication/ai-web-research.js';

test('web planning uses only public fitness topics, never user details or app records', () => {
  const question = 'Tôi là Nguyen Private, 72kg, private@example.com, bệnh riêng SECRET. Tìm web và trích nguồn về protein mới nhất';
  const query = planAiWebQuery(question);
  assert.match(query, /protein/);
  assert.doesNotMatch(query, /Nguyen|72|private|SECRET|benh/i);
  for (const appQuestion of ['Lịch tập của tôi hôm nay?', 'Đánh giá thực đơn đã lưu', 'Gói hội viên hết hạn khi nào?', 'Nguồn protein từ món nào?',
    'Giáo án mới nhất của tôi?', 'Thực đơn mới nhất của tôi?', 'Nhật ký dinh dưỡng mới nhất', 'Giá gói tập gym mới nhất trong MetaGym']) {
    assert.equal(planAiWebQuery(appQuestion), null);
  }
  assert.equal(planAiWebQuery('Tìm web về cổ phiếu và thời tiết'), null);
  assert.match(planAiWebQuery('Dẫn nguồn cho ý vừa nói', [{ role: 'user', content: 'Creatine có hỗ trợ tập tăng cơ không?' }]), /creatine/);
});

test('public citation links reject executable/local/credential URLs', () => {
  for (const url of ['javascript:alert(1)', 'http://example.org', 'https://localhost/a', 'https://127.0.0.1/a',
    'https://[::1]/a', 'https://10.0.0.1/a', 'https://user:pass@example.org', 'https://example.local', 'https://example.org:8080']) {
    assert.equal(safeSourceUrl(url), null, url);
  }
  assert.equal(safeSourceUrl('https://pubmed.ncbi.nlm.nih.gov/123/'), 'https://pubmed.ncbi.nlm.nih.gov/123/');
});

test('Europe PMC search supplies bounded, actual source metadata without a key', async () => {
  let sent;
  const search = createAiWebSearcherFromEnv({ AI_WEB_SEARCH_PROVIDER: 'europepmc' }, async (url, options) => {
    sent = { url: String(url), options };
    return new Response(JSON.stringify({ resultList: { result: [
      { id: '123', source: 'MED', title: '<b>Protein review</b>', abstractText: '<p>Research evidence</p>', firstPublicationDate: '2025-01-02' },
      { id: '456', source: 'MED', title: 'Retracted paper', abstractText: 'Bad', isRetracted: 'Y' },
    ] } }));
  });
  const result = await search(planAiWebQuery('Tra cứu web về protein'));
  assert.equal(result.status, 'FOUND');
  assert.equal(result.sources.length, 1);
  assert.equal(result.sources[0].url, 'https://europepmc.org/article/MED/123');
  assert.equal(result.sources[0].title, 'Protein review');
  assert.equal(result.sources[0].excerpt, 'Research evidence');
  assert.match(sent.url, /pageSize=5/);
  assert.equal(sent.options.redirect, 'error');
});

test('Brave search keeps key in headers and drops duplicate or unsafe sources', async () => {
  let sent;
  const search = createAiWebSearcherFromEnv({ AI_WEB_SEARCH_PROVIDER: 'brave', BRAVE_SEARCH_API_KEY: 'private-key' }, async (url, options) => {
    sent = { url: String(url), options };
    return new Response(JSON.stringify({ web: { results: [
      { title: 'Evidence', url: 'https://example.org/review', description: 'Summary' },
      { title: 'Duplicate', url: 'https://example.org/review', description: 'Summary' },
      { title: 'Local', url: 'https://127.0.0.1', description: 'Bad' },
    ] } }));
  });
  assert.equal((await search(planAiWebQuery('Tra cứu web về creatine'))).sources.length, 1);
  assert.equal(sent.options.headers['X-Subscription-Token'], 'private-key');
  assert.doesNotMatch(sent.url, /private-key/);
  assert.equal(createAiWebSearcherFromEnv({ AI_WEB_SEARCH_PROVIDER: 'brave' }), undefined);
});

test('citations are linked only to retrieved sources and survive as ordinary chat text', () => {
  const research = { status: 'FOUND', searchedAt: '2026-12-11T03:00:00.000Z', sources: [
    { id: 'S1', title: 'Protein evidence', url: 'https://example.org/paper', publishedAt: '2025-01-02', excerpt: 'Known evidence' },
  ] };
  const reply = formatAiWebReply({ content: 'Theo hồ sơ app và nghiên cứu [S1]. [Bịa](https://fake.invalid)', safetyCategory: 'GYM' }, research);
  assert.match(reply.content, /\[1\]\(https:\/\/example.org\/paper\)/);
  assert.match(reply.content, /Protein evidence/);
  assert.doesNotMatch(reply.content, /fake.invalid|\[S1\]/);
  assert.throws(() => formatAiWebReply({ content: 'Nghiên cứu [S9]', safetyCategory: 'GYM' }, research), /AI_CITATION_INVALID/);
  assert.throws(() => formatAiWebReply({ content: 'Không dẫn nguồn', safetyCategory: 'GYM' }, research), /AI_CITATION_REQUIRED/);
  assert.equal(formatAiWebReply({ content: 'Từ chối', safetyCategory: 'OUT_OF_SCOPE' }, research).content, 'Từ chối');
  assert.match(formatAiWebReply({ content: 'Dựa trên hồ sơ app.', safetyCategory: 'GYM' }, { status: 'UNAVAILABLE', sources: [] }).content, /chưa tra cứu được/i);
  assert.match(formatAiWebReply({ content: 'Dựa trên hồ sơ app.', safetyCategory: 'GYM' }, { status: 'NO_RESULTS', sources: [] }).content, /không tìm thấy/i);
});

test('lookup errors, invalid payloads and oversized bodies never become search evidence', async () => {
  for (const response of [new Response('secret', { status: 429 }), new Response('not json'), new Response('x'.repeat(600000))]) {
    const search = createAiWebSearcherFromEnv({ AI_WEB_SEARCH_PROVIDER: 'europepmc' }, async () => response);
    await assert.rejects(search(planAiWebQuery('Tra cứu web về protein')));
  }
});

test('default PubMed lookup reads abstracts for the actual IDs returned by search', async () => {
  const requests = [];
  const search = createAiWebSearcherFromEnv({}, async (url, options) => {
    requests.push({ url: String(url), options });
    if (String(url).includes('esearch.fcgi')) return new Response(JSON.stringify({ esearchresult: { idlist: ['123'] } }));
    return new Response(`<PubmedArticleSet><PubmedArticle><MedlineCitation><PMID>123</PMID>
      <Article><ArticleTitle>Protein <i>review</i></ArticleTitle><Abstract><AbstractText>Evidence from trials.</AbstractText></Abstract>
      <ArticleDate><Year>2025</Year><Month>01</Month><Day>02</Day></ArticleDate></Article></MedlineCitation></PubmedArticle>
      <PubmedArticle><MedlineCitation><PMID>999</PMID><Article><ArticleTitle>Not searched</ArticleTitle><Abstract><AbstractText>Ignore</AbstractText></Abstract></Article></MedlineCitation></PubmedArticle></PubmedArticleSet>`);
  });
  const result = await search(planAiWebQuery('Tìm web về protein'));
  assert.equal(result.status, 'FOUND');
  assert.equal(result.provider, 'pubmed');
  assert.equal(result.sources.length, 1);
  assert.equal(result.sources[0].url, 'https://pubmed.ncbi.nlm.nih.gov/123/');
  assert.equal(result.sources[0].excerpt, 'Evidence from trials.');
  assert.equal(result.sources[0].publishedAt, '2025-01-02');
  assert.equal(requests.length, 2);
  assert.equal(requests[0].options.signal, requests[1].options.signal, 'Both calls share the 8-second budget');
});
