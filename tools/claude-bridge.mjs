// Мост «телефон → ПК → Claude по подписке». Запуск на ПК: node tools/claude-bridge.mjs
// Принимает то же тело, что Netto шлёт в Claude Messages API, и отвечает в том же формате,
// но читает документ через `claude -p` (подписка, залогиненная на этом ПК). Ключ API не нужен.
// Токен: ~/.netto-bridge-token (создаётся сам). Слушает BIND (по умолчанию 0.0.0.0) порт PORT (8787).
// Открывать наружу только через Tailscale; без токена запросы отклоняются.
import http from 'node:http'
import { spawn } from 'node:child_process'
import { randomBytes, timingSafeEqual } from 'node:crypto'
import { existsSync, mkdtempSync, readFileSync, writeFileSync, rmSync } from 'node:fs'
import { homedir, tmpdir } from 'node:os'
import { join } from 'node:path'

const PORT = Number(process.env.PORT || 8787)
const BIND = process.env.BIND || '0.0.0.0'
const MODEL = process.env.CLAUDE_MODEL || 'opus'
const TIMEOUT_MS = 170_000
const MAX_BODY = 40_000_000
const tokenFile = join(homedir(), '.netto-bridge-token')
if (!existsSync(tokenFile)) writeFileSync(tokenFile, randomBytes(24).toString('hex'), { mode: 0o600 })
const TOKEN = readFileSync(tokenFile, 'utf8').trim()

function authorized(header) {
  const given = Buffer.from((header || '').replace(/^Bearer /, ''))
  const want = Buffer.from(TOKEN)
  return given.length === want.length && timingSafeEqual(given, want)
}

function readBody(req) {
  return new Promise((resolve, reject) => {
    const chunks = []
    let size = 0
    req.on('data', (c) => {
      size += c.length
      if (size > MAX_BODY) { reject(new Error('too large')); req.destroy(); return }
      chunks.push(c)
    })
    req.on('end', () => resolve(Buffer.concat(chunks).toString('utf8')))
    req.on('error', reject)
  })
}

/// Тело Messages API → промпт, схема и файлы во временной папке.
export function plan(body, dir) {
  const content = body.messages?.[0]?.content ?? []
  const parts = []
  let n = 0
  for (const block of content) {
    if (block.type === 'text') parts.push(block.text)
    else if (block.source?.data) {
      const ext = block.source.media_type === 'application/pdf' ? 'pdf' : 'jpg'
      const path = join(dir, `doc${n++}.${ext}`)
      writeFileSync(path, Buffer.from(block.source.data, 'base64'))
      parts.unshift(`Read the file ${path} with the Read tool, then follow the instruction below.`)
    }
  }
  return {
    prompt: parts.join('\n\n'),
    system: typeof body.system === 'string' ? body.system : '',
    schema: body.output_config?.format?.schema ?? null
  }
}

function runClaude({ prompt, system, schema }, dir) {
  const args = ['-p', '--output-format', 'json', '--model', MODEL, '--tools', 'Read',
    '--allowedTools', 'Read', '--add-dir', dir, '--no-session-persistence']
  if (system) args.push('--append-system-prompt', system)
  if (schema) args.push('--json-schema', JSON.stringify(schema))
  return new Promise((resolve, reject) => {
    const child = spawn('claude', args, { cwd: dir, windowsHide: true })
    child.stdin.end(prompt)
    let out = ''
    let err = ''
    const timer = setTimeout(() => { child.kill(); reject(new Error('timeout')) }, TIMEOUT_MS)
    child.stdout.on('data', (d) => (out += d))
    child.stderr.on('data', (d) => (err += d))
    child.on('error', reject)
    child.on('close', (code) => {
      clearTimeout(timer)
      if (code !== 0) reject(new Error(`claude exit ${code}: ${(err || explain(out)).slice(0, 300)}`))
      else resolve(out)
    })
  })
}

/// Текст ошибки из JSON-ответа claude (например, истёк вход: нужен `claude auth login`).
function explain(raw) {
  try { return String(JSON.parse(raw).result ?? raw) } catch { return String(raw) }
}

/// Ответ `claude -p --output-format json` → текст JSON-ответа.
export function answerText(raw) {
  const json = JSON.parse(raw)
  if (json.is_error) throw new Error(String(json.result ?? 'claude error').slice(0, 300))
  if (json.structured_output != null) return JSON.stringify(json.structured_output)
  return String(json.result ?? '')
}

const server = http.createServer(async (req, res) => {
  const send = (status, obj) => {
    console.log(new Date().toISOString(), req.method, req.url, status, req.socket.remoteAddress)
    res.writeHead(status, { 'content-type': 'application/json' })
    res.end(JSON.stringify(obj))
  }
  if (req.method !== 'POST' || req.url !== '/v1/messages') return send(404, {})
  if (!authorized(req.headers.authorization)) return send(401, {})
  const dir = mkdtempSync(join(tmpdir(), 'netto-bridge-'))
  try {
    const body = JSON.parse(await readBody(req))
    const text = answerText(await runClaude(plan(body, dir), dir))
    send(200, { type: 'message', stop_reason: 'end_turn', content: [{ type: 'text', text }] })
  } catch (e) {
    console.error(new Date().toISOString(), String(e.message || e))
    send(502, { error: String(e.message || e) })
  } finally {
    rmSync(dir, { recursive: true, force: true })
  }
})

if (process.argv[1] && import.meta.url.endsWith(process.argv[1].replaceAll('\\', '/').split('/').pop())) {
  server.listen(PORT, BIND, () => {
    console.log(`Netto bridge: http://${BIND}:${PORT}  токен лежит в ${tokenFile}`)
  })
}
