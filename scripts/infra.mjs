import { randomBytes } from 'node:crypto';
import { spawnSync } from 'node:child_process';
import { existsSync, writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

process.chdir(fileURLToPath(new URL('../', import.meta.url)));
if (!existsSync('.env.rtc')) {
  const local = [
    'LIVEKIT_API_KEY=local' + randomBytes(9).toString('hex'),
    'LIVEKIT_API_SECRET=' + randomBytes(36).toString('hex'),
    'LIVEKIT_URL=http://127.0.0.1:17880',
    '',
  ];
  writeFileSync('.env.rtc', local.join('\n'), {flag:'wx',mode:0o600});
}
const args = ['compose'];
if (existsSync('.env')) args.push('--env-file', '.env');
args.push('--env-file', '.env.rtc', 'up', '-d');
if (process.argv[2] !== 'rtc') args.push('postgres','redis','minio');
args.push('livekit');
const result=spawnSync('docker',args,{stdio:'inherit'});
if(result.error)throw result.error;
process.exitCode=result.status??1;
