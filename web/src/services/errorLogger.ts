import type { WebAppSettings } from '../domain'

export type WebLogLevel = 'ERROR' | 'WARN' | 'INFO'

export type WebLogCategory =
  | 'AI'
  | 'NETWORK'
  | 'SYNC'
  | 'STORAGE'
  | 'BACKUP'
  | 'UI'
  | 'SYSTEM'

export interface WebLogEntry {
  id: string
  timestamp: string
  level: WebLogLevel
  category: WebLogCategory
  source: string
  message: string
  detail?: string
  httpStatus?: number
  durationMs?: number
  metadata?: Record<string, string>
}

const STORAGE_KEY = 'bhx_web_diagnostic_logs_v1'
const MAX_ENTRIES = 300

let cachedEntries: WebLogEntry[] | null = null
let globalHandlersInstalled = false
const listeners = new Set<() => void>()

export function redactSecrets(input: string): string {
  if (!input) return ''
  return input
    .replace(/sk-[A-Za-z0-9_-]{12,}/g, 'sk-***REDACTED***')
    .replace(/gsk_[A-Za-z0-9_-]{12,}/g, 'gsk_***REDACTED***')
    .replace(/AIza[0-9A-Za-z_-]{12,}/g, 'AIza***REDACTED***')
    .replace(/sbp_[0-9A-Za-z_-]{10,}/g, 'sbp_***REDACTED***')
    .replace(/cfut_[0-9A-Za-z_-]{10,}/g, 'cfut_***REDACTED***')
    .replace(/eyJ[A-Za-z0-9_-]{12,}\.[A-Za-z0-9_-]{12,}\.[A-Za-z0-9_-]{8,}/g, 'jwt***REDACTED***')
    .replace(/(Bearer\s+)[A-Za-z0-9_.-]{10,}/gi, '$1***REDACTED***')
    .replace(/(key=|apikey=|api_key=)[^&\s"']+/gi, '$1***REDACTED***')
}

function loadEntries(): WebLogEntry[] {
  if (cachedEntries) return cachedEntries
  if (typeof window === 'undefined') {
    cachedEntries = []
    return cachedEntries
  }
  try {
    const raw = window.localStorage.getItem(STORAGE_KEY)
    if (!raw) {
      cachedEntries = []
      return cachedEntries
    }
    const parsed = JSON.parse(raw)
    cachedEntries = Array.isArray(parsed) ? parsed.slice(0, MAX_ENTRIES) : []
  } catch {
    cachedEntries = []
  }
  return cachedEntries
}

function persistEntries(entries: WebLogEntry[]): void {
  if (typeof window === 'undefined') return
  try {
    window.localStorage.setItem(STORAGE_KEY, JSON.stringify(entries.slice(0, MAX_ENTRIES)))
  } catch {
    // Nếu localStorage đầy, cắt còn 100 dòng gần nhất
    try {
      window.localStorage.setItem(STORAGE_KEY, JSON.stringify(entries.slice(0, 100)))
    } catch {
      // ignore
    }
  }
}

function emitChange(): void {
  listeners.forEach((fn) => {
    try {
      fn()
    } catch {
      // ignore
    }
  })
}

export function subscribeErrorLogs(listener: () => void): () => void {
  listeners.add(listener)
  return () => {
    listeners.delete(listener)
  }
}

export function getErrorLogs(): WebLogEntry[] {
  return [...loadEntries()]
}

export function getErrorCount(): number {
  return loadEntries().filter((e) => e.level === 'ERROR').length
}

export function clearErrorLogs(): void {
  cachedEntries = []
  if (typeof window !== 'undefined') {
    try {
      window.localStorage.removeItem(STORAGE_KEY)
    } catch {
      // ignore
    }
  }
  emitChange()
}

export function logAppError(params: {
  level?: WebLogLevel
  category: WebLogCategory
  source: string
  message: string
  detail?: string
  httpStatus?: number
  durationMs?: number
  metadata?: Record<string, string>
}): void {
  const safeMeta: Record<string, string> | undefined = params.metadata
    ? Object.fromEntries(
        Object.entries(params.metadata).map(([k, v]) => [k, redactSecrets(String(v).slice(0, 240))])
      )
    : undefined

  const entry: WebLogEntry = {
    id: `${Date.now()}_${Math.random().toString(36).slice(2, 8)}`,
    timestamp: new Date().toISOString(),
    level: params.level ?? 'ERROR',
    category: params.category,
    source: params.source,
    message: redactSecrets(String(params.message || '').slice(0, 600)),
    detail: params.detail ? redactSecrets(String(params.detail).slice(0, 1500)) : undefined,
    httpStatus: params.httpStatus,
    durationMs: params.durationMs,
    metadata: safeMeta,
  }

  const next = [entry, ...loadEntries()].slice(0, MAX_ENTRIES)
  cachedEntries = next
  persistEntries(next)
  emitChange()
}

export function installGlobalWebErrorHandlers(): void {
  if (typeof window === 'undefined' || globalHandlersInstalled) return
  globalHandlersInstalled = true

  window.addEventListener('error', (event) => {
    const msg = event.message || 'Uncaught window error'
    const detail = event.error?.stack || `${event.filename || ''}:${event.lineno || 0}:${event.colno || 0}`
    logAppError({
      level: 'ERROR',
      category: 'SYSTEM',
      source: 'window.onerror',
      message: msg,
      detail,
    })
  })

  window.addEventListener('unhandledrejection', (event) => {
    const reason = event.reason
    const msg = reason instanceof Error ? reason.message : String(reason ?? 'Unhandled promise rejection')
    const detail = reason instanceof Error ? reason.stack : undefined
    logAppError({
      level: 'ERROR',
      category: 'SYSTEM',
      source: 'window.unhandledrejection',
      message: msg,
      detail,
    })
  })
}

export function buildWebDiagnosticReport(params: {
  settings: WebAppSettings
  ordersCount: number
  customersCount: number
  kvAvailable: boolean
  limit?: number
}): string {
  const { settings, ordersCount, customersCount, kvAvailable, limit = 150 } = params
  const entries = loadEntries().slice(0, limit)
  const errCount = entries.filter((e) => e.level === 'ERROR').length
  const warnCount = entries.filter((e) => e.level === 'WARN').length
  const activeKeys = settings.geminiKeyEntries.filter((k) => k.isEnabled && k.apiKey.trim())

  const keysSummary = activeKeys
    .map((k, idx) => {
      const clean = k.apiKey.trim()
      const isOpenAI = clean.toLowerCase().startsWith('sk-') || /^(gpt-|o4-|o3-|chatgpt-)/i.test(k.model || '')
      return `  ${idx + 1}. [${isOpenAI ? 'ChatGPT' : 'Gemini'}] ${k.name || `Key #${idx + 1}`} • model=${k.model} • key=•••${clean.slice(-4)}`
    })
    .join('\n')

  const ua = typeof navigator !== 'undefined' ? navigator.userAgent : 'unknown'
  const online = typeof navigator !== 'undefined' ? (navigator.onLine ? 'Online' : 'Offline') : 'unknown'
  const url = typeof window !== 'undefined' ? window.location.origin : 'unknown'

  const lines: string[] = [
    '=== BHX SHIPPER WEB LAPTOP — BÁO CÁO LOG LỖI CHẨN ĐOÁN ===',
    `Thời điểm xuất: ${new Date().toLocaleString('vi-VN')}`,
    `Phiên bản Web: v${typeof __APP_VERSION__ !== 'undefined' ? __APP_VERSION__ : '1.1.0'}`,
    `Origin: ${url} • Trạng thái mạng: ${online}`,
    `Trình duyệt: ${ua}`,
    `Cloudflare KV: ${kvAvailable ? 'BẬT' : 'Tắt'} • Supabase: ${settings.supabaseUrl ? 'Đã cấu hình' : 'Chưa bật'}`,
    `Dữ liệu cục bộ: ${ordersCount} đơn hàng • ${customersCount} khách hàng`,
    `AI API Keys đang bật (${activeKeys.length}/${settings.geminiKeyEntries.length}):`,
    keysSummary || '  (Chưa có Key nào)',
    `Tổng số log xuất: ${entries.length} (${errCount} LỖI, ${warnCount} CẢNH BÁO)`,
    '==========================================================',
    '',
  ]

  if (entries.length === 0) {
    lines.push('(Chưa ghi nhận lỗi nào)')
  } else {
    entries.forEach((e, idx) => {
      const timeStr = new Date(e.timestamp).toLocaleString('vi-VN')
      let header = `#${idx + 1} [${timeStr}] [${e.level}] [${e.category}] ${e.source}`
      if (e.httpStatus) header += ` (HTTP ${e.httpStatus})`
      if (typeof e.durationMs === 'number') header += ` (${e.durationMs}ms)`
      lines.push(header)
      lines.push(`  -> ${e.message}`)
      if (e.metadata && Object.keys(e.metadata).length > 0) {
        const metaStr = Object.entries(e.metadata)
          .sort(([a], [b]) => a.localeCompare(b))
          .map(([k, v]) => `${k}=${v}`)
          .join(' | ')
        lines.push(`  meta: ${metaStr}`)
      }
      if (e.detail) {
        lines.push(`  detail: ${e.detail}`)
      }
      lines.push('')
    })
  }

  return lines.join('\n')
}

export function downloadWebDiagnosticReport(params: {
  settings: WebAppSettings
  ordersCount: number
  customersCount: number
  kvAvailable: boolean
}): void {
  const report = buildWebDiagnosticReport({ ...params, limit: MAX_ENTRIES })
  const blob = new Blob([report], { type: 'text/plain;charset=utf-8' })
  const url = URL.createObjectURL(blob)
  const a = document.createElement('a')
  a.href = url
  a.download = `bhx_shipper_web_error_log_${Math.floor(Date.now() / 1000)}.txt`
  document.body.appendChild(a)
  a.click()
  document.body.removeChild(a)
  URL.revokeObjectURL(url)
}
