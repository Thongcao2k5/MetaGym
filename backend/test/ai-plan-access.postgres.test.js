import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import test from 'node:test';
import pg from 'pg';
import { migrate } from '../scripts/migrate.js';

test('0057 denies direct client access while retaining owner access, RLS defense and safe rollback',
 { skip: !process.env.TEST_DATABASE_URL }, async (t) => {
 const url = new URL(process.env.TEST_DATABASE_URL);
 const name = 'mg_access_' + randomUUID().replaceAll('-', '');
 const admin = new pg.Client({ connectionString: url.toString() });
 await admin.connect();
 await admin.query('CREATE DATABASE "' + name + '"');
 url.pathname = '/' + name;
 const db = new pg.Client({ connectionString: url.toString() });
 await db.connect();
 t.after(async () => { await db.end(); await admin.query('DROP DATABASE "' + name + '"'); await admin.end(); });
 await migrate({ connectionString: url.toString(), log() {} });
 const up = await readFile(new URL('../../database/migrations/0057_ai_plan_access.up.sql', import.meta.url), 'utf8');
 const down = await readFile(new URL('../../database/migrations/0057_ai_plan_access.down.sql', import.meta.url), 'utf8');
 for (const role of ['anon', 'authenticated']) {
   // Roles are created inside the test transaction and disappear on rollback.
   await db.query('BEGIN');
   try {
     if (!(await db.query('SELECT 1 FROM pg_roles WHERE rolname=$1', [role])).rowCount)
       await db.query('CREATE ROLE ' + role + ' NOLOGIN');
     await db.query('GRANT ALL ON public.coach_ai_plan_results, public.coach_weekly_plan_drafts TO PUBLIC,' + role);
     await db.query(up);
     for (const table of ['coach_ai_plan_results', 'coach_weekly_plan_drafts']) {
       assert.equal((await db.query("SELECT has_table_privilege($1,$2,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE') AS allowed", [role, table])).rows[0].allowed, false);
       for (const sql of ['SELECT * FROM ', 'DELETE FROM ', 'TRUNCATE ']) {
         await db.query('SAVEPOINT denied');
         await db.query('SET LOCAL ROLE ' + role);
         await assert.rejects(db.query(sql + table), { code: '42501' });
         await db.query('ROLLBACK TO denied');
       }
       for (const sql of ['INSERT INTO ' + table + ' DEFAULT VALUES', 'UPDATE ' + table + " SET summary='forbidden'"]) {
         await db.query('SAVEPOINT denied');
         await db.query('SET LOCAL ROLE ' + role);
         await assert.rejects(db.query(sql), { code: '42501' });
         await db.query('ROLLBACK TO denied');
       }
       // Owner continues to read/write through the backend connection.
       await db.query('SELECT * FROM ' + table);
       await db.query('UPDATE ' + table + " SET summary='owner'");
       await db.query('DELETE FROM ' + table);
       await db.query('SAVEPOINT owner_insert');
       await assert.rejects(db.query('INSERT INTO ' + table + ' DEFAULT VALUES'), { code: '23502' });
       await db.query('ROLLBACK TO owner_insert');
       await db.query('GRANT SELECT,INSERT,UPDATE,DELETE ON ' + table + ' TO ' + role);
       await db.query('SET LOCAL ROLE ' + role);
       assert.equal((await db.query('SELECT * FROM ' + table)).rowCount, 0);
       await db.query('SAVEPOINT rls_insert');
       await assert.rejects(db.query('INSERT INTO ' + table + ' DEFAULT VALUES'), { code: '42501' });
       await db.query('ROLLBACK TO rls_insert');
       assert.equal((await db.query('UPDATE ' + table + " SET summary='forbidden'")).rowCount, 0);
       await db.query('RESET ROLE');
     }
     await db.query('SAVEPOINT unsafe_down');
     await assert.rejects(db.query(down), /Unsafe to disable RLS/);
     await db.query('ROLLBACK TO unsafe_down');
     await db.query(up);
     await db.query(down);
     await db.query(up);
   } finally { await db.query('ROLLBACK'); }
 }
 await db.query(up); // Plain PostgreSQL can lack both Supabase roles.
});
