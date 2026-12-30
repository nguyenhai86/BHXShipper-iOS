import type { GeminiAPIKeyEntry, WebAppSettings, ZaloQuickTemplate } from '../domain'
import { DEFAULT_ZALO_TEMPLATES } from '../domain'
import { cleanSupabaseKey, normalizeSupabaseUrl } from './supabaseSync'
import { logAppError } from './errorLogger'

export interface CloudConfigResponse {
  available: boolean
  locked: boolean
  pinProtected?: boolean
  exists: boolean
  updatedAt: string | null
  config: Partial<WebAppSettings> | null
  message?: string
}

const SYNC_PIN_STORAGE_KEY = 'bhx_shipper_cloud_sync_pin_v1'

export function getStoredCloudSyncPin(): string {
  try {
    return (window.localStorage.getItem(SYNC_PIN_STORAGE_KEY) || '').trim()
  } catch {
    return ''
  }
}

export function setStoredCloudSyncPin(pin: string): void {
  const clean = (pin || '').trim()
  try {
    if (clean) {
      window.localStorage.setItem(SYNC_PIN_STORAGE_KEY, clean)
    } else {
      window.localStorage.removeItem(SYNC_PIN_STORAGE_KEY)
    }
  } catch {
    // ignore storage errors
  }
}

/** Nếu mở link có #pin=..., tự lưu mã PIN vào trình duyệt và xóa khỏi thanh địa chỉ ngay lập tức */
export function consumePinFromUrlHash(): string | null {
  try {
    const hash = window.location.hash || ''
    const idx = hash.indexOf('pin=')
    if (idx < 0) return null
    const raw = hash.slice(idx + 4).split('&')[0]
    const decoded = decodeURIComponent(raw).trim()
    if (!decoded) return null
    setStoredCloudSyncPin(decoded)
    if (!hash.includes('setup=')) {
      window.history.replaceState(null, '', `${window.location.pathname}${window.location.search}`)
    }
    return decoded
  } catch {
    return null
  }
}

const VALID_ZALO_CATS = new Set(['arriving', 'paid_online', 'no_answer', 'debt_reminder', 'sales_offer', 'custom'])

function sanitizeCloudConfig(raw: Record<string, unknown>): {
  patch: Partial<WebAppSettings>
  updatedAt: string | null
} {
  const supabaseUrl =
    typeof raw.supabaseUrl === 'string' ? normalizeSupabaseUrl(raw.supabaseUrl).slice(0, 512) : ''
  const supabaseAnonKey =
    typeof raw.supabaseAnonKey === 'string' ? cleanSupabaseKey(raw.supabaseAnonKey).slice(0, 2048) : ''

  const geminiKeyEntries: GeminiAPIKeyEntry[] = Array.isArray(raw.geminiKeyEntries)
    ? raw.geminiKeyEntries
        .filter((k): k is Record<string, unknown> => Boolean(k && typeof k === 'object'))
        .filter((k) => typeof k.apiKey === 'string' && k.apiKey.trim().length > 0)
        .slice(0, 30)
        .map((k, idx) => ({
          id: typeof k.id === 'string' && k.id.trim() ? k.id.trim() : `kv_key_${idx + 1}`,
          name: typeof k.name === 'string' && k.name.trim() ? k.name.trim() : `Key #${idx + 1}`,
          apiKey: String(k.apiKey).replace(/[\s"'`]+/g, ''),
          model:
            typeof k.model === 'string' && k.model.trim() ? k.model.trim() : 'gemini-3.5-flash-lite',
          isEnabled: k.isEnabled !== false,
        }))
    : []

  const zaloTemplates: ZaloQuickTemplate[] =
    Array.isArray(raw.zaloTemplates) && raw.zaloTemplates.length > 0
      ? raw.zaloTemplates
          .filter((t): t is Record<string, unknown> => Boolean(t && typeof t === 'object'))
          .filter((t) => typeof t.title === 'string' && typeof t.body === 'string')
          .slice(0, 40)
          .map((t, idx) => ({
            id: typeof t.id === 'string' && t.id.trim() ? t.id.trim() : `kv_tpl_${idx + 1}`,
            title: String(t.title).trim().slice(0, 120),
            category: (VALID_ZALO_CATS.has(String(t.category))
              ? String(t.category)
              : 'custom') as ZaloQuickTemplate['category'],
            body: String(t.body).trim().slice(0, 1500),
          }))
      : DEFAULT_ZALO_TEMPLATES

  const patch: Partial<WebAppSettings> = {
    supabaseUrl,
    supabaseAnonKey,
    cloudSyncEnabled: Boolean(supabaseUrl && supabaseAnonKey),
    geminiKeyEntries,
    zaloTemplates,
  }

  if (typeof raw.dailyOrderGoal === 'number' && Number.isFinite(raw.dailyOrderGoal)) {
    patch.dailyOrderGoal = Math.max(0, Math.min(500, Math.round(raw.dailyOrderGoal)))
  }
  if (typeof raw.estimatedBonusPerOrder === 'number' && Number.isFinite(raw.estimatedBonusPerOrder)) {
    patch.estimatedBonusPerOrder = Math.max(0, Math.min(1_000_000, Math.round(raw.estimatedBonusPerOrder)))
  }
  if (typeof raw.openingChangeFund === 'number' && Number.isFinite(raw.openingChangeFund)) {
    patch.openingChangeFund = Math.max(0, Math.min(50_000_000, Math.round(raw.openingChangeFund)))
  }

  const updatedAt = typeof raw.updatedAt === 'string' && raw.updatedAt.trim() ? raw.updatedAt.trim() : null
  return { patch, updatedAt }
}

export async function fetchCloudflareConfig(overridePin?: string): Promise<CloudConfigResponse> {
  if (typeof window === 'undefined' || (window.location.protocol !== 'https:' && window.location.protocol !== 'http:')) {
    return { available: false, locked: false, exists: false, updatedAt: null, config: null }
  }

  const pin = (overridePin !== undefined ? overridePin : getStoredCloudSyncPin()).trim()
  const headers: Record<string, string> = { Accept: 'application/json' }
  if (pin) headers['X-BHX-Pin'] = pin

  const controller = new AbortController()
  const timer = window.setTimeout(() => controller.abort(), 10_000)
  try {
    const res = await fetch('/api/cloud-config', {
      method: 'GET',
      headers,
      cache: 'no-store',
      signal: controller.signal,
    })
    window.clearTimeout(timer)
    const contentType = res.headers.get('content-type') || ''
    if (!contentType.includes('application/json')) {
      return { available: false, locked: false, exists: false, updatedAt: null, config: null }
    }
    const json = (await res.json()) as {
      available?: boolean
      locked?: boolean
      pinProtected?: boolean
      exists?: boolean
      message?: string
      config?: Record<string, unknown> | null
    }
    if (res.status === 401 || json.locked) {
      return {
        available: true,
        locked: true,
        pinProtected: true,
        exists: false,
        updatedAt: null,
        config: null,
        message: json.message || 'Cần nhập mã PIN đồng bộ để mở khóa.',
      }
    }
    if (!res.ok || !json.available) {
      return { available: false, locked: false, exists: false, updatedAt: null, config: null }
    }
    if (!json.exists || !json.config || typeof json.config !== 'object') {
      return { available: true, locked: false, pinProtected: Boolean(json.pinProtected), exists: false, updatedAt: null, config: null }
    }
    const { patch, updatedAt } = sanitizeCloudConfig(json.config)
    return { available: true, locked: false, pinProtected: Boolean(json.pinProtected), exists: true, updatedAt, config: patch }
  } catch {
    window.clearTimeout(timer)
    return { available: false, locked: false, exists: false, updatedAt: null, config: null }
  }
}

export async function saveCloudflareConfig(
  settings: WebAppSettings,
  overridePin?: string
): Promise<{ ok: boolean; locked?: boolean; updatedAt?: string; message?: string }> {
  try {
    const pin = (overridePin !== undefined ? overridePin : getStoredCloudSyncPin()).trim()
    const headers: Record<string, string> = { 'Content-Type': 'application/json' }
    if (pin) headers['X-BHX-Pin'] = pin

    const payload = {
      supabaseUrl: normalizeSupabaseUrl(settings.supabaseUrl),
      supabaseAnonKey: cleanSupabaseKey(settings.supabaseAnonKey),
      geminiKeyEntries: settings.geminiKeyEntries,
      zaloTemplates: settings.zaloTemplates,
      dailyOrderGoal: settings.dailyOrderGoal,
      estimatedBonusPerOrder: settings.estimatedBonusPerOrder,
      openingChangeFund: settings.openingChangeFund,
      theme: settings.theme,
    }
    const res = await fetch('/api/cloud-config', {
      method: 'PUT',
      headers,
      body: JSON.stringify(payload),
    })
    const json = (await res.json().catch(() => ({}))) as {
      ok?: boolean
      locked?: boolean
      updatedAt?: string
      message?: string
    }
    if (res.status === 401 || json.locked) {
      return { ok: false, locked: true, message: json.message || 'Sai hoặc thiếu mã PIN đồng bộ Cloudflare.' }
    }
    if (!res.ok || !json.ok) {
      const msg = json.message || `HTTP ${res.status}`
      logAppError({
        level: 'ERROR',
        category: 'SYNC',
        source: 'cloudConfig.saveCloudflareConfig',
        message: 'Lưu cấu hình lên Cloudflare KV thất bại',
        detail: msg,
        httpStatus: res.status,
      })
      return { ok: false, message: msg }
    }
    return { ok: true, updatedAt: json.updatedAt }
  } catch (err) {
    const msg = err instanceof Error ? err.message : String(err)
    logAppError({
      level: 'ERROR',
      category: 'NETWORK',
      source: 'cloudConfig.saveCloudflareConfig',
      message: 'Lỗi mạng khi lưu Cloudflare KV',
      detail: msg,
    })
    return { ok: false, message: msg }
  }
}

export async function clearCloudflareConfig(overridePin?: string): Promise<{ ok: boolean; locked?: boolean; message?: string }> {
  try {
    const pin = (overridePin !== undefined ? overridePin : getStoredCloudSyncPin()).trim()
    const headers: Record<string, string> = {}
    if (pin) headers['X-BHX-Pin'] = pin

    const res = await fetch('/api/cloud-config', { method: 'DELETE', headers })
    const json = (await res.json().catch(() => ({}))) as { ok?: boolean; locked?: boolean; message?: string }
    if (res.status === 401 || json.locked) {
      return { ok: false, locked: true, message: json.message || 'Sai hoặc thiếu mã PIN đồng bộ Cloudflare.' }
    }
    if (!res.ok || !json.ok) {
      const msg = json.message || `HTTP ${res.status}`
      logAppError({
        level: 'ERROR',
        category: 'SYNC',
        source: 'cloudConfig.clearCloudflareConfig',
        message: 'Xóa bản lưu Cloudflare KV thất bại',
        detail: msg,
        httpStatus: res.status,
      })
      return { ok: false, message: msg }
    }
    return { ok: true }
  } catch (err) {
    const msg = err instanceof Error ? err.message : String(err)
    logAppError({
      level: 'ERROR',
      category: 'NETWORK',
      source: 'cloudConfig.clearCloudflareConfig',
      message: 'Lỗi mạng khi xóa Cloudflare KV',
      detail: msg,
    })
    return { ok: false, message: msg }
  }
}
