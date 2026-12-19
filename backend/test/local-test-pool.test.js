import assert from 'node:assert/strict';
import test from 'node:test';
import { createLocalTestPool } from '../scripts/fixtures/local-test-pool.js';

test('demo data tools only accept an explicit local test database outside production', async (t) => {
  const original = process.env;
  process.env = { ...original, NODE_ENV: 'test', DATABASE_URL: 'postgres://localhost/app' };
  t.after(() => { process.env = original; });
  delete process.env.TEST_DATABASE_URL;
  assert.throws(createLocalTestPool, /TEST_DATABASE_URL/);
  for (const url of ['postgres://example.org/db', 'postgres://localhost/db?host=example.org', 'postgres://localhost/']) {
    process.env.TEST_DATABASE_URL = url;
    assert.throws(createLocalTestPool, /local test database/);
  }
  process.env.TEST_DATABASE_URL = 'postgresql://127.0.0.1/isolated_test';
  const pool = createLocalTestPool();
  assert.equal(pool.options.connectionString, process.env.TEST_DATABASE_URL);
  await pool.end();
  process.env.NODE_ENV = 'production';
  assert.throws(createLocalTestPool, /outside production/);
});
