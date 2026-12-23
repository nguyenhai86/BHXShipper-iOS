import http from 'node:http'
import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

const __dirname = path.dirname(fileURLToPath(import.meta.url))
const distDir = path.join(__dirname, 'dist')
const indexPath = path.join(distDir, 'index.html')

const MIME_TYPES = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'application/javascript; charset=utf-8',
  '.mjs': 'application/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.svg': 'image/svg+xml',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.webp': 'image/webp',
  '.ico': 'image/x-icon',
  '.woff2': 'font/woff2',
  '.woff': 'font/woff',
  '.txt': 'text/plain; charset=utf-8',
}

const ALLOWED_SUPABASE_HOST = /^[a-z0-9][a-z0-9-]{1,62}\.supabase\.(co|in|red)$/i
const ALLOWED_GEMINI_MODEL = /^[a-z0-9][a-z0-9._-]{1,64}$/i
const MAX_PROXY_BODY_BYTES = 16 * 1024 * 1024 // 16 MB

function readRequestBody(req, maxBytes) {
  return new Promise((resolve, reject) => {
    const chunks = []
    let total = 0
    req.on('data', (chunk) => {
      total += chunk.length
      if (total > maxBytes) {
        reject(new Error('Request payload too large'))
        req.destroy()
        return
      }
      chunks.push(chunk)
    })
    req.on('end', () => resolve(Buffer.concat(chunks)))
    req.on('error', reject)
  })
}

async function handleSupabaseProxy(req, res) {
  if (req.method === 'OPTIONS') {
    res.writeHead(204, {
      'Access-Control-Allow-Origin': '*',
      'Access-Control-Allow-Methods': 'GET, POST, PUT, PATCH, DELETE, OPTIONS',
      'Access-Control-Allow-Headers': 'Content-Type, apikey, Authorization, Prefer, Range, Range-Unit, x-upsert, x-supabase-target',
    })
    res.end()
    return
  }

  const targetRaw = String(req.headers['x-supabase-target'] || '').trim()
  let targetUrl
  try {
    targetUrl = new URL(targetRaw)
  } catch {
    res.writeHead(400, { 'Content-Type': 'application/json; charset=utf-8' })
    res.end(JSON.stringify({ message: 'URL đích Supabase không hợp lệ.' }))
    return
  }

  if (
    targetUrl.protocol !== 'https:' ||
    !ALLOWED_SUPABASE_HOST.test(targetUrl.hostname) ||
    (!targetUrl.pathname.startsWith('/rest/v1/') && !targetUrl.pathname.startsWith('/storage/v1/'))
  ) {
    res.writeHead(400, { 'Content-Type': 'application/json; charset=utf-8' })
    res.end(JSON.stringify({ message: 'Chỉ cho phép kết nối tới máy chủ Supabase (*.supabase.co).' }))
    return
  }

  const forwardHeaders = {}
  for (const h of ['apikey', 'authorization', 'content-type', 'prefer', 'range', 'range-unit', 'x-upsert', 'accept']) {
    const val = req.headers[h]
    if (typeof val === 'string' && val.trim()) {
      forwardHeaders[h] = val
    }
  }

  const controller = new AbortController()
  const timer = setTimeout(() => controller.abort(), 30_000)

  try {
    const hasBody = req.method !== 'GET' && req.method !== 'HEAD'
    const body = hasBody ? await readRequestBody(req, MAX_PROXY_BODY_BYTES) : undefined

    const upstream = await fetch(targetUrl.toString(), {
      method: req.method,
      headers: forwardHeaders,
      body: hasBody && body && body.length > 0 ? body : undefined,
      signal: controller.signal,
    })

    const buf = Buffer.from(await upstream.arrayBuffer())
    const outHeaders = {
      'Content-Type': upstream.headers.get('content-type') || 'application/json; charset=utf-8',
      'Cache-Control': 'no-store',
      'X-Proxy-Mode': 'cloud-run-sg',
    }
    const contentRange = upstream.headers.get('content-range')
    if (contentRange) outHeaders['Content-Range'] = contentRange

    res.writeHead(upstream.status, outHeaders)
    res.end(buf)
  } catch (err) {
    const msg = err instanceof Error ? err.message : String(err)
    res.writeHead(502, { 'Content-Type': 'application/json; charset=utf-8' })
    res.end(JSON.stringify({ message: `Máy chủ trung gian không gọi được Supabase: ${msg}` }))
  } finally {
    clearTimeout(timer)
  }
}

async function handleGeminiProxy(req, res) {
  if (req.method === 'OPTIONS') {
    res.writeHead(204, {
      'Access-Control-Allow-Origin': '*',
      'Access-Control-Allow-Methods': 'POST, OPTIONS',
      'Access-Control-Allow-Headers': 'Content-Type, x-goog-api-key, x-gemini-model',
    })
    res.end()
    return
  }

  if (req.method !== 'POST') {
    res.writeHead(405, { 'Content-Type': 'application/json; charset=utf-8' })
    res.end(JSON.stringify({ error: { message: 'Method not allowed' } }))
    return
  }

  const model = String(req.headers['x-gemini-model'] || '').trim()
  const apiKey = String(req.headers['x-goog-api-key'] || '').trim()
  if (!ALLOWED_GEMINI_MODEL.test(model) || !apiKey) {
    res.writeHead(400, { 'Content-Type': 'application/json; charset=utf-8' })
    res.end(JSON.stringify({ error: { message: 'Thiếu model hoặc API key hợp lệ.' } }))
    return
  }

  const targetUrl = `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent`
  const controller = new AbortController()
  const timer = setTimeout(() => controller.abort(), 42_000)

  try {
    const body = await readRequestBody(req, MAX_PROXY_BODY_BYTES)
    const upstream = await fetch(targetUrl, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'x-goog-api-key': apiKey,
      },
      body,
      signal: controller.signal,
    })

    const buf = Buffer.from(await upstream.arrayBuffer())
    res.writeHead(upstream.status, {
      'Content-Type': upstream.headers.get('content-type') || 'application/json; charset=utf-8',
      'Cache-Control': 'no-store',
      'X-Proxy-Mode': 'cloud-run-sg',
    })
    res.end(buf)
  } catch (err) {
    const msg = err instanceof Error ? err.message : String(err)
    res.writeHead(502, { 'Content-Type': 'application/json; charset=utf-8' })
    res.end(JSON.stringify({ error: { message: `Máy chủ trung gian không gọi được Gemini: ${msg}` } }))
  } finally {
    clearTimeout(timer)
  }
}

function sendFile(res, filePath, isHashedAsset) {
  const ext = path.extname(filePath).toLowerCase()
  const contentType = MIME_TYPES[ext] || 'application/octet-stream'
  const cacheControl = isHashedAsset
    ? 'public, max-age=31536000, immutable'
    : 'no-cache, no-store, must-revalidate'

  fs.readFile(filePath, (err, data) => {
    if (err) {
      res.writeHead(500, { 'Content-Type': 'text/plain; charset=utf-8' })
      res.end('Internal Server Error')
      return
    }
    res.writeHead(200, {
      'Content-Type': contentType,
      'Cache-Control': cacheControl,
      'X-Content-Type-Options': 'nosniff',
      'Referrer-Policy': 'no-referrer',
      'Cross-Origin-Opener-Policy': 'same-origin-allow-popups',
    })
    res.end(data)
  })
}

const server = http.createServer((req, res) => {
  const reqUrl = new URL(req.url || '/', 'http://localhost')

  if (reqUrl.pathname === '/healthz') {
    res.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8' })
    res.end(JSON.stringify({ ok: true }))
    return
  }

  if (reqUrl.pathname === '/api/supabase-proxy') {
    void handleSupabaseProxy(req, res)
    return
  }

  if (reqUrl.pathname === '/api/gemini-proxy') {
    void handleGeminiProxy(req, res)
    return
  }

  let safePath = decodeURIComponent(reqUrl.pathname)
  if (safePath === '/') safePath = '/index.html'

  const resolved = path.resolve(distDir, `.${safePath}`)
  if (!resolved.startsWith(distDir)) {
    res.writeHead(403, { 'Content-Type': 'text/plain; charset=utf-8' })
    res.end('Forbidden')
    return
  }

  fs.stat(resolved, (err, stats) => {
    if (!err && stats.isFile()) {
      const isHashed = safePath.startsWith('/assets/')
      sendFile(res, resolved, isHashed)
      return
    }
    // SPA fallback
    sendFile(res, indexPath, false)
  })
})

const port = Number(process.env.PORT) || 8080
const host = process.env.K_SERVICE ? '0.0.0.0' : '127.0.0.1'

server.listen(port, host, () => {
  console.log(`BHX Shipper Web listening on http://localhost:${port}`)
})
