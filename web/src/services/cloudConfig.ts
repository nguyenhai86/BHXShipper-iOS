import type { GeminiAPIKeyEntry, WebAppSettings, ZaloQuickTemplate } from '../domain'
import { DEFAULT_ZALO_TEMPLATES } from '../domain'
import { cleanSupabaseKey, normalizeSupabaseUrl } from './supabaseSync'
import { logAppError } from './errorLogger'

export interface CloudConfigResponse {
  available: boolean
  exists: boolean
  updatedAt: string | null
  config: Partial<WebAppSettings> | null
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

export async function fetchCloudflareConfig(): Promise<CloudConfigResponse> {
  if (typeof window === 'undefined' || (window.location.protocol !== 'https:' && window.location.protocol !== 'http:')) {
    return { available: false, exists: false, updatedAt: null, config: null }
  }

  const controller = new AbortController()
  const timer = window.setTimeout(() => controller.abort(), 10_000)
  try {
    const res = await fetch('/api/cloud-config', {
      method: 'GET',
      headers: { Accept: 'application/json' },
      cache: 'no-store',
      signal: controller.signal,
    })
    window.clearTimeout(timer)
    const contentType = res.headers.get('content-type') || ''
    if (!res.ok || !contentType.includes('application/json')) {
      return { available: false, exists: false, updatedAt: null, config: null }
    }
    const json = (await res.json()) as {
      available?: boolean
      exists?: boolean
      config?: Record<string, unknown> | null
    }
    if (!json.available) {
      return { available: false, exists: false, updatedAt: null, config: null }
    }
    if (!json.exists || !json.config || typeof json.config !== 'object') {
      return { available: true, exists: false, updatedAt: null, config: null }
    }
    const { patch, updatedAt } = sanitizeCloudConfig(json.config)
    return { available: true, exists: true, updatedAt, config: patch }
  } catch {
    window.clearTimeout(timer)
    return { available: false, exists: false, updatedAt: null, config: null }
  }
}

export async function saveCloudflareConfig(
  settings: WebAppSettings
): Promise<{ ok: boolean; updatedAt?: string; message?: string }> {
  try {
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
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(payload),
    })
    const json = (await res.json().catch(() => ({}))) as {
      ok?: boolean
      updatedAt?: string
      message?: string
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

export async function clearCloudflareConfig(): Promise<{ ok: boolean; message?: string }> {
  try {
    const res = await fetch('/api/cloud-config', { method: 'DELETE' })
    const json = (await res.json().catch(() => ({}))) as { ok?: boolean; message?: string }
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
