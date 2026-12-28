// Build the CLI and browser entry points with the local MoonBit toolchain.
import { spawnSync } from 'node:child_process'
import { createHash } from 'node:crypto'
import { copyFileSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'

const cwd = fileURLToPath(new URL('../', import.meta.url))
const flags = process.argv.slice(2)
if (flags.some(x => !['--frozen', '--binaries'].includes(x))) {
  throw Error('usage: node scripts/build.mjs [--frozen] [--binaries]')
}
function run(tool, args) {
  const p = spawnSync(tool, args, { cwd, encoding: 'utf8', stdio: ['ignore', 'pipe', 'inherit'] })
  if (p.error) throw p.error
  if (p.status !== 0) {
    process.stderr.write(p.stdout)
    throw Error(tool + ' failed with exit ' + p.status)
  }
  return p.stdout
}
delete process.env.MOON_WORK
mkdirSync(new URL('../dist/', import.meta.url), { recursive: true })
const artifacts = {}
for (const name of ['tzschedule', 'calendar', 'browser']) {
  const pkg = 'cmd/' + name
  const args = ['build', pkg, '--target', 'js', '--release', '--deny-warn', '--output-json']
  if (flags.includes('--frozen')) args.push('--frozen')
  const paths = run(process.env.TZ_MOON || 'moon', args).split(/\r?\n/)
    .filter(line => line.startsWith('{')).map(line => JSON.parse(line))
    .filter(x => x.$message_type === 'artifact' && x.package === 'HhWw96/tzschedulecheck/' + pkg)
  if (paths.length !== 1 || !paths[0].path.endsWith('.js')) throw Error('Missing executable for ' + pkg)
  copyFileSync(paths[0].path, new URL('../dist/' + name + '.js', import.meta.url))
  artifacts[name] = createHash('sha256').update(readFileSync(paths[0].path)).digest('hex')
  console.log('Built dist/' + name + '.js')
}
// A source build is platform-specific. Released runtime files have their own manifest.
writeFileSync(new URL('../dist/build.json', import.meta.url), JSON.stringify(artifacts) + '\n')
if (!flags.includes('--binaries')) {
  process.stdout.write(run(process.execPath, ['scripts/site.mjs']))
  process.stdout.write(run(process.execPath, ['scripts/report.mjs', '--demo', 'dist/review.html']))
}
