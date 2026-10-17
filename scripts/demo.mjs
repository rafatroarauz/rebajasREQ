// npm run demo: back (BD de pruebas, .env.development) + front juntos; Ctrl+C cierra ambos.
import { spawn } from 'node:child_process'

const run = (cmd, opts = {}) =>
  spawn(cmd, { shell: true, stdio: 'inherit', ...opts, env: { ...process.env, ...opts.env } })

const procs = [
  spawn('.venv/Scripts/python.exe', ['-m', 'uvicorn', 'app.main:app', '--reload', '--port', '8001'], {
    cwd: 'backend',
    stdio: 'inherit',
    env: { ...process.env, ENV_FILE: '.env.development' },
  }),
  run('npm run dev:front'),
]

console.log('\n  Demo: http://localhost:5174  (usuarios de prueba: demo, demo2; la agencia va en la columna AGENCIA del Excel)\n')

const stop = () => procs.forEach((p) => p.pid && spawn(`taskkill /pid ${p.pid} /t /f`, { shell: true, stdio: 'ignore' }))
procs.forEach((p) => p.on('exit', () => { stop(); process.exit() }))
process.on('SIGINT', () => { stop(); process.exit() })
