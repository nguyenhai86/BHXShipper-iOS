// BHX Shipper High-Speed Service Worker (Cache-First immutable /assets/* + Network-First HTML shell)
const CACHE_NAME = 'bhx-shipper-shell-v10'

self.addEventListener('install', (event) => {
  self.skipWaiting()
  event.waitUntil(
    caches.open(CACHE_NAME).then((cache) => cache.addAll(['/', '/manifest.webmanifest']).catch(() => undefined))
  )
})

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches
      .keys()
      .then((keys) => Promise.all(keys.filter((k) => k !== CACHE_NAME).map((k) => caches.delete(k))))
      .then(() => self.clients.claim())
  )
})

self.addEventListener('fetch', (event) => {
  const req = event.request
  if (req.method !== 'GET') return
  const url = new URL(req.url)

  // Cache-First cho Google Fonts (font hiển thị tức thì ~2ms ở các lần mở sau)
  if (url.origin === 'https://fonts.googleapis.com' || url.origin === 'https://fonts.gstatic.com') {
    event.respondWith(
      caches.match(req).then((hit) => {
        if (hit) return hit
        return fetch(req).then((res) => {
          if (res && res.status === 200) {
            const clone = res.clone()
            caches.open(CACHE_NAME).then((cache) => cache.put(req, clone)).catch(() => undefined)
          }
          return res
        })
      })
    )
    return
  }

  // Không can thiệp các API động (Supabase, Gemini, Cloudflare KV)
  if (url.origin !== self.location.origin || url.pathname.startsWith('/api/')) return

  // Cache-First cho các chunk JS/CSS có mã băm bất biến của Vite (/assets/*) và icon tĩnh -> tải trang & chuyển tab gần như 0ms!
  if (url.pathname.startsWith('/assets/') || url.pathname.startsWith('/icons/')) {
    event.respondWith(
      caches.match(req).then((hit) => {
        if (hit) return hit
        return fetch(req).then((res) => {
          if (res && res.status === 200 && res.type === 'basic') {
            const clone = res.clone()
            caches.open(CACHE_NAME).then((cache) => cache.put(req, clone)).catch(() => undefined)
          }
          return res
        })
      })
    )
    return
  }

  // Network-First cho index.html để luôn nhận bản cập nhật mới nhất ngay lập tức
  event.respondWith(
    fetch(req)
      .then((res) => {
        if (res && res.status === 200 && res.type === 'basic') {
          const clone = res.clone()
          caches.open(CACHE_NAME).then((cache) => cache.put(req, clone)).catch(() => undefined)
        }
        return res
      })
      .catch(() => caches.match(req).then((hit) => hit || caches.match('/')))
  )
})
