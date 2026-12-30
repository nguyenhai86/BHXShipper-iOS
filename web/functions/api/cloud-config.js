const KV_KEY = 'shipper_settings_v1'
const MAX_PAYLOAD_BYTES = 100 * 1024 // 100 KB

function jsonResponse(data, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'no-store',
    },
  })
}

function safeEqualStrings(a, b) {
  const enc = new TextEncoder()
  const ba = enc.encode(String(a))
  const bb = enc.encode(String(b))
  const maxLen = Math.max(ba.length, bb.length)
  let diff = ba.length ^ bb.length
  for (let i = 0; i < maxLen; i++) {
    diff |= (ba[i] || 0) ^ (bb[i] || 0)
  }
  return diff === 0
}

export async function onRequest(context) {
  const { request, env } = context
  const kv = env && env.BHX_CONFIG_KV

  if (request.method === 'OPTIONS') {
    return new Response(null, {
      status: 204,
      headers: {
        'Access-Control-Allow-Origin': '*',
        'Access-Control-Allow-Methods': 'GET, PUT, POST, DELETE, OPTIONS',
        'Access-Control-Allow-Headers': 'Content-Type, X-BHX-Pin',
      },
    })
  }

  if (!kv) {
    return jsonResponse({ available: false, locked: false, exists: false, config: null }, 200)
  }

  const requiredPin = env && typeof env.BHX_SYNC_PIN === 'string' ? env.BHX_SYNC_PIN.trim() : ''
  const pinProtected = requiredPin.length > 0
  if (pinProtected) {
    const suppliedPin = (request.headers.get('x-bhx-pin') || '').trim()
    if (!suppliedPin || !safeEqualStrings(suppliedPin, requiredPin)) {
      if (request.method === 'GET') {
        return jsonResponse(
          {
            available: true,
            locked: true,
            pinProtected: true,
            exists: false,
            config: null,
            message: 'Cần nhập mã PIN đồng bộ để mở khóa cấu hình.',
          },
          401
        )
      }
      return jsonResponse(
        { ok: false, locked: true, pinProtected: true, message: 'Sai hoặc thiếu mã PIN đồng bộ Cloudflare.' },
        401
      )
    }
  }

  if (request.method === 'GET') {
    try {
      const raw = await kv.get(KV_KEY, 'text')
      if (!raw) {
        return jsonResponse({ available: true, locked: false, pinProtected, exists: false, config: null }, 200)
      }
      const parsed = JSON.parse(raw)
      return jsonResponse({ available: true, locked: false, pinProtected, exists: true, config: parsed }, 200)
    } catch (err) {
      return jsonResponse(
        { available: true, locked: false, pinProtected, exists: false, error: err instanceof Error ? err.message : String(err) },
        500
      )
    }
  }

  if (request.method === 'PUT' || request.method === 'POST') {
    try {
      const text = await request.text()
      if (text.length > MAX_PAYLOAD_BYTES) {
        return jsonResponse({ ok: false, message: 'Dữ liệu cấu hình vượt quá giới hạn 100KB.' }, 413)
      }
      const body = JSON.parse(text)
      if (!body || typeof body !== 'object') {
        return jsonResponse({ ok: false, message: 'Payload JSON không hợp lệ.' }, 400)
      }

      const cleanKeys = Array.isArray(body.geminiKeyEntries)
        ? body.geminiKeyEntries
            .filter((k) => k && typeof k.apiKey === 'string' && k.apiKey.trim())
            .slice(0, 30)
            .map((k, idx) => ({
              id: typeof k.id === 'string' && k.id.trim() ? k.id.trim() : `key_${idx + 1}`,
              name: typeof k.name === 'string' && k.name.trim() ? k.name.trim().slice(0, 80) : `Key #${idx + 1}`,
              apiKey: String(k.apiKey).replace(/[\s"'`]+/g, '').slice(0, 256),
              model: typeof k.model === 'string' && k.model.trim() ? k.model.trim().slice(0, 80) : 'gemini-3.5-flash-lite',
              isEnabled: k.isEnabled !== false,
            }))
        : []

      const cleanTemplates = Array.isArray(body.zaloTemplates)
        ? body.zaloTemplates
            .filter((t) => t && typeof t.title === 'string' && typeof t.body === 'string')
            .slice(0, 40)
            .map((t, idx) => ({
              id: typeof t.id === 'string' && t.id.trim() ? t.id.trim() : `tpl_${idx + 1}`,
              title: t.title.trim().slice(0, 120),
              category: typeof t.category === 'string' ? t.category : 'custom',
              body: t.body.trim().slice(0, 1500),
            }))
        : []

      const updatedAt = new Date().toISOString()
      const sanitized = {
        supabaseUrl: typeof body.supabaseUrl === 'string' ? body.supabaseUrl.trim().slice(0, 512) : '',
        supabaseAnonKey:
          typeof body.supabaseAnonKey === 'string'
            ? body.supabaseAnonKey.replace(/[\s"'`]+/g, '').slice(0, 2048)
            : '',
        cloudSyncEnabled: Boolean(body.supabaseUrl && body.supabaseAnonKey),
        geminiKeyEntries: cleanKeys,
        zaloTemplates: cleanTemplates,
        dailyOrderGoal:
          typeof body.dailyOrderGoal === 'number' && Number.isFinite(body.dailyOrderGoal)
            ? Math.max(0, Math.min(500, Math.round(body.dailyOrderGoal)))
            : 25,
        estimatedBonusPerOrder:
          typeof body.estimatedBonusPerOrder === 'number' && Number.isFinite(body.estimatedBonusPerOrder)
            ? Math.max(0, Math.min(1_000_000, Math.round(body.estimatedBonusPerOrder)))
            : 5000,
        openingChangeFund:
          typeof body.openingChangeFund === 'number' && Number.isFinite(body.openingChangeFund)
            ? Math.max(0, Math.min(50_000_000, Math.round(body.openingChangeFund)))
            : 200000,
        theme: body.theme === 'dark' ? 'dark' : 'light',
        updatedAt,
      }

      await kv.put(KV_KEY, JSON.stringify(sanitized))
      return jsonResponse({ ok: true, updatedAt, config: sanitized }, 200)
    } catch (err) {
      return jsonResponse(
        { ok: false, message: `Lỗi lưu cấu hình lên Cloudflare KV: ${err instanceof Error ? err.message : String(err)}` },
        500
      )
    }
  }

  if (request.method === 'DELETE') {
    try {
      await kv.delete(KV_KEY)
      return jsonResponse({ ok: true }, 200)
    } catch (err) {
      return jsonResponse(
        { ok: false, message: `Lỗi xóa cấu hình trên Cloudflare KV: ${err instanceof Error ? err.message : String(err)}` },
        500
      )
    }
  }

  return jsonResponse({ ok: false, message: 'Method not allowed' }, 405)
}
