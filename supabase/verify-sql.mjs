import { readdir, readFile } from "node:fs/promises";
import { PGlite } from "@electric-sql/pglite";

const database = new PGlite();

try {
  await database.exec(`
    create role authenticated;
    create role anon;
    create role service_role;
    create schema auth;
    grant usage on schema auth to authenticated;

    create table auth.users (id uuid primary key);

    create function auth.uid() returns uuid language sql stable as $$
      select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
    $$;
  `);

  for (const folder of ["migrations", "tests"]) {
    const directory = new URL(`./${folder}/`, import.meta.url);
    const files = (await readdir(directory)).filter(name => name.endsWith(".sql")).sort();
    if (files.length === 0) throw new Error(`No SQL files in ${folder}.`);

    for (const file of files) {
      const sql = await readFile(new URL(file, directory), "utf8");
      try {
        await database.exec(sql);
      } catch (error) {
        throw new Error(`Failed ${folder}/${file}`, { cause: error });
      }
      console.log(`PASS ${folder}/${file}`);
    }
  }
} finally {
  await database.close();
}
