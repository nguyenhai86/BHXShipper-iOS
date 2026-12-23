const ALLOWED_GEMINI_MODEL = /^[a-z0-9][a-z0-9._-]{1,64}$/i

export const config = {
  runtime: 'edge',
}

export default async function handler(request) {
  if (request.method === 'OPTIONS') {
    return new Response(null, {
      status: 204,
      headers: {
        'Access-Control-Allow-Origin': '*',
        'Access-Control-Allow-Methods': 'POST, OPTIONS',
        'Access-Control-Allow-Headers': 'Content-Type, x-goog-api-key, x-gemini-model',
      },
    })
  }

  if (request.method !== 'POST') {
    return new Response(JSON.stringify({ error: { message: 'Method not allowed' } }), {
      status: 405,
      headers: { 'Content-Type': 'application/json; charset=utf-8' },
    })
  }

  const model = (request.headers.get('x-gemini-model') || '').trim()
  const apiKey = (request.headers.get('x-goog-api-key') || '').trim()
  if (!ALLOWED_GEMINI_MODEL.test(model) || !apiKey) {
    return new Response(JSON.stringify({ error: { message: 'Thiếu model hoặc API key hợp lệ.' } }), {
      status: 400,
      headers: { 'Content-Type': 'application/json; charset=utf-8' },
    })
  }

  const targetUrl = `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent`
  try {
    const upstream = await fetch(targetUrl, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'x-goog-api-key': apiKey,
      },
      body: request.body,
    })

    return new Response(upstream.body, {
      status: upstream.status,
      headers: {
        'Content-Type': upstream.headers.get('content-type') || 'application/json; charset=utf-8',
        'Cache-Control': 'no-store',
        'X-Proxy-Mode': 'vercel-edge',
      },
    })
  } catch (err) {
    return new Response(
      JSON.stringify({ error: { message: `Vercel Edge không gọi được Gemini: ${err instanceof Error ? err.message : String(err)}` } }),
      { status: 502, headers: { 'Content-Type': 'application/json; charset=utf-8' } }
    )
  }
}
