const PROVIDER_ENDPOINTS = {
  openai: 'https://api.openai.com/v1/chat/completions',
  openrouter: 'https://openrouter.ai/api/v1/chat/completions',
  groq: 'https://api.groq.com/openai/v1/chat/completions',
}

export async function onRequest(context) {
  const { request } = context

  if (request.method === 'OPTIONS') {
    return new Response(null, {
      status: 204,
      headers: {
        'Access-Control-Allow-Origin': '*',
        'Access-Control-Allow-Methods': 'POST, OPTIONS',
        'Access-Control-Allow-Headers': 'Content-Type, Authorization, x-openai-api-key, x-ai-provider',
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
    return new Response(JSON.stringify({ error: { message: 'Thiếu AI API key hợp lệ.' } }), {
      status: 400,
      headers: { 'Content-Type': 'application/json; charset=utf-8' },
    })
  }

  const rawProvider = (request.headers.get('x-ai-provider') || '').trim().toLowerCase()
  const tokenLower = authHeader.slice(7).trim().toLowerCase()
  const provider =
    rawProvider && PROVIDER_ENDPOINTS[rawProvider]
      ? rawProvider
      : tokenLower.startsWith('sk-or-')
        ? 'openrouter'
        : tokenLower.startsWith('gsk_')
          ? 'groq'
          : 'openai'

  const targetUrl = PROVIDER_ENDPOINTS[provider]
  const upstreamHeaders = {
    'Content-Type': 'application/json',
    Authorization: authHeader,
  }
  if (provider === 'openrouter') {
    upstreamHeaders['HTTP-Referer'] = 'https://bhx-hai86-ship.pages.dev'
    upstreamHeaders['X-Title'] = 'BHX Shipper'
  }

  try {
    const upstream = await fetch(targetUrl, {
      method: 'POST',
      headers: upstreamHeaders,
      body: request.body,
    })

    return new Response(upstream.body, {
      status: upstream.status,
      headers: {
        'Content-Type': upstream.headers.get('content-type') || 'application/json; charset=utf-8',
        'Cache-Control': 'no-store',
        'X-Proxy-Mode': `cloudflare-edge-${provider}`,
      },
    })
  } catch (err) {
    return new Response(
      JSON.stringify({
        error: {
          message: `Cloudflare Edge không gọi được ${provider}: ${err instanceof Error ? err.message : String(err)}`,
        },
      }),
      { status: 502, headers: { 'Content-Type': 'application/json; charset=utf-8' } }
    )
  }
}
