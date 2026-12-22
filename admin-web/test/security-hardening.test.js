import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import test from 'node:test';
import { exportToExcel } from '../src/components/export.js';
import { createDomEnvironment } from './helpers/dom-harness.js';

test('CSV treats formula-like member text as text and preserves real numeric totals', async () => {
  createDomEnvironment();
  const originalCreate = URL.createObjectURL;
  const originalRevoke = URL.revokeObjectURL;
  let captured;
  URL.createObjectURL = (blob) => { captured = blob; return 'blob:csv-test'; };
  URL.revokeObjectURL = () => {};
  try {
    const values = ['=1+1', '+1', '-1+1', '@SUM(1)', '  =1', '\ttext', '\rtext', '\ntext', '＝1', 'normal', 'a,"b', -125, 0];
    assert.equal(exportToExcel({ columns: [{ label: 'Name', key: 'name' }], rows: values.map(name => ({ name })) }), true);
    const actual = await captured.text();
    for (const value of values.slice(0, 9)) {
      const escaped = `'${value}`;
      const csv = /[",\r\n]/.test(escaped) ? `"${escaped.replace(/"/g, '""')}"` : escaped;
      assert.ok(actual.includes(csv), `Expected text escaping for ${JSON.stringify(value)}`);
    }
    assert.ok(actual.endsWith('normal\r\n"a,""b"\r\n-125\r\n0'));
  } finally {
    URL.createObjectURL = originalCreate;
    URL.revokeObjectURL = originalRevoke;
  }
});

test('Cloudflare policy blocks embedding and injected scripts while permitting the exact startup script', () => {
  const headers = readFileSync(new URL('../public/_headers', import.meta.url), 'utf8');
  const html = readFileSync(new URL('../index.html', import.meta.url), 'utf8');
  for (const [, script] of html.matchAll(/<script>([\s\S]*?)<\/script>/g)) {
    const digest = createHash('sha256').update(script.replace(/\r\n/g, '\n')).digest('base64');
    assert.ok(headers.includes(`'sha256-${digest}'`));
  }
  const scriptPolicy = headers.match(/script-src ([^;]+)/)[1];
  assert.ok(!scriptPolicy.includes("'unsafe-inline'"));
  assert.ok(!scriptPolicy.includes("'unsafe-eval'"));
  for (const expected of ["frame-ancestors 'none'", "object-src 'none'", "base-uri 'none'", 'X-Content-Type-Options: nosniff', 'X-Frame-Options: DENY', 'Referrer-Policy: no-referrer', 'camera=(self)']) assert.ok(headers.includes(expected));
});
