import { createDatabasePool } from '../../src/config/database.js';

// Destructive demo scripts must never fall back to the application database.
export function createLocalTestPool() {
  const connectionString = process.env.TEST_DATABASE_URL;
  if (!connectionString || process.env.NODE_ENV === 'production') {
    throw new Error('A local TEST_DATABASE_URL outside production is required.');
  }
  const url = new URL(connectionString);
  if (!['postgres:', 'postgresql:'].includes(url.protocol)
      || !['localhost', '127.0.0.1', '[::1]'].includes(url.hostname)
      || url.search || url.pathname.length < 2) {
    throw new Error('Use a local test database URL with a database name and no query overrides.');
  }
  return createDatabasePool({ connectionString });
}
