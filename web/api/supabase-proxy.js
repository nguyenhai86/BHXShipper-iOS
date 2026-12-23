const ALLOWED_SUPABASE_HOST = /^[a-z0-9][a-z0-9-]{1,62}\.supabase\.(co|in|red)$/i

export const config = {
  runtime: 'edge',
}

export default async function handler(request) {
  if (request.method === 'OPTIONS') {
    return new Response(null, {
      status: 204,
      headers: {
        'Access-Control-Allow-Origin': '*',
        'Access-Control-Allow-Methods': 'GET, POST, PUT, PATCH, DELETE, OPTIONS',
        'Access-Control-Allow-Headers': 'Content-Type, apikey, Authorization, Prefer, Range, Range-Unit, x-upsert, x-supabase-target',
      },
    })
  }

  const targetRaw = (request.headers.get('x-supabase-target') || '').trim()
  let targetUrl
  try {
    targetUrl = new URL(targetRaw)
  } catch {
    return new Response(JSON.stringify({ message: 'URL đích Supabase không hợp lệ.' }), {
      status: 400,
      headers: { 'Content-Type': 'application/json; charset=utf-8' },
    })
  }

  if (
    targetUrl.protocol !== 'https:' ||
    !ALLOWED_SUPABASE_HOST.test(targetUrl.hostname) ||
    (!targetUrl.pathname.startsWith('/rest/v1/') && !targetUrl.pathname.startsWith('/storage/v1/'))
  ) {
    return new Response(JSON.stringify({ message: 'Chỉ cho phép kết nối tới máy chủ Supabase (*.supabase.co).' }), {
      status: 400,
      headers: { 'Content-Type': 'application/json; charset=utf-8' },
    })
  }

  const forwardHeaders = new Headers()
  for (const h of ['apikey', 'authorization', 'content-type', 'prefer', 'range', 'range-unit', 'x-upsert', 'accept']) {
    const val = request.headers.get(h)
    if (val && val.trim()) forwardHeaders.set(h, val)
  }

  try {
    const hasBody = request.method !== 'GET' && request.method !== 'HEAD'
    const upstream = await fetch(targetUrl.toString(), {
      method: request.method,
      headers: forwardHeaders,
      body: hasBody ? request.body : undefined,
    })

    const outHeaders = new Headers({
      'Content-Type': upstream.headers.get('content-type') || 'application/json; charset=utf-8',
      'Cache-Control': 'no-store',
      'X-Proxy-Mode': 'vercel-edge',
    })
    const contentRange = upstream.headers.get('content-range')
    if (contentRange) outHeaders.set('Content-Range', contentRange)

    return new Response(upstream.body, {
      status: upstream.status,
      headers: outHeaders,
    })
  } catch (err) {
    return new Response(
      JSON.stringify({ message: `Vercel Edge không gọi được Supabase: ${err instanceof Error ? err.message : String(err)}` }),
      { status: 502, headers: { 'Content-Type': 'application/json; charset=utf-8' } }
    )
  }
}
