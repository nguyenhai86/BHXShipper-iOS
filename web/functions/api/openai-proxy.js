export async function onRequest(context) {
  const { request } = context

  if (request.method === 'OPTIONS') {
    return new Response(null, {
      status: 204,
      headers: {
        'Access-Control-Allow-Origin': '*',
        'Access-Control-Allow-Methods': 'POST, OPTIONS',
        'Access-Control-Allow-Headers': 'Content-Type, Authorization, x-openai-api-key',
      },
    })
  }

  if (request.method !== 'POST') {
    return new Response(JSON.stringify({ error: { message: 'Method not allowed' } }), {
      status: 405,
      headers: { 'Content-Type': 'application/json; charset=utf-8' },
    })
  }

  const rawAuth = (request.headers.get('authorization') || '').trim()
  const headerKey = (request.headers.get('x-openai-api-key') || '').trim()
  const authHeader = rawAuth.toLowerCase().startsWith('bearer ')
    ? rawAuth
    : headerKey
      ? `Bearer ${headerKey}`
      : ''

  if (!authHeader) {
    return new Response(JSON.stringify({ error: { message: 'Thiếu OpenAI API key hợp lệ.' } }), {
      status: 400,
      headers: { 'Content-Type': 'application/json; charset=utf-8' },
    })
  }

  const targetUrl = 'https://api.openai.com/v1/chat/completions'
  try {
    const upstream = await fetch(targetUrl, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: authHeader,
      },
      body: request.body,
    })

    return new Response(upstream.body, {
      status: upstream.status,
      headers: {
        'Content-Type': upstream.headers.get('content-type') || 'application/json; charset=utf-8',
        'Cache-Control': 'no-store',
        'X-Proxy-Mode': 'cloudflare-edge',
      },
    })
  } catch (err) {
    return new Response(
      JSON.stringify({
        error: {
          message: `Cloudflare Edge không gọi được OpenAI: ${err instanceof Error ? err.message : String(err)}`,
        },
      }),
      { status: 502, headers: { 'Content-Type': 'application/json; charset=utf-8' } }
    )
  }
}
