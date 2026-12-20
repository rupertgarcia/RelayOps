// `prisma validate` only needs DATABASE_URL to exist (it never connects), so a dummy value
// keeps local and CI runs identical and independent of any .env file.
const { spawnSync } = require('node:child_process');

process.env.DATABASE_URL ||= 'postgresql://validate:validate@localhost:5432/validate?schema=public';
process.env.CHECKPOINT_DISABLE ||= '1';

const result = spawnSync('pnpm exec prisma validate --schema prisma/schema.prisma', {
  stdio: 'inherit',
  shell: true,
  env: process.env,
});

process.exit(result.status === null ? 1 : result.status);
