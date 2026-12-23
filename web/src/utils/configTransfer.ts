import type { GeminiAPIKeyEntry, WebAppSettings, ZaloQuickTemplate } from '../types/models'
import { DEFAULT_ZALO_TEMPLATES } from '../types/models'
import { createUUID } from './format'

export const TRANSFER_PREFIX = 'BHXCFG1:'

export interface TransferConfigPayload {
  v: 1
  supabaseUrl: string
  supabaseAnonKey: string
  cloudSyncEnabled: boolean
  geminiKeyEntries: GeminiAPIKeyEntry[]
  zaloTemplates: ZaloQuickTemplate[]
  dailyOrderGoal: number
  estimatedBonusPerOrder: number
  openingChangeFund: number
}

function bytesToBase64Url(bytes: Uint8Array): string {
  let bin = ''
  for (let i = 0; i < bytes.length; i++) {
    bin += String.fromCharCode(bytes[i])
  }
  return btoa(bin).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '')
}

function base64UrlToBytes(b64url: string): Uint8Array {
  let b64 = b64url.trim().replace(/-/g, '+').replace(/_/g, '/')
  while (b64.length % 4 !== 0) b64 += '='
  const bin = atob(b64)
  const out = new Uint8Array(bin.length)
  for (let i = 0; i < bin.length; i++) {
    out[i] = bin.charCodeAt(i)
  }
  return out
}

export function encodeTransferCode(settings: WebAppSettings): string {
  const payload: TransferConfigPayload = {
    v: 1,
    supabaseUrl: settings.supabaseUrl.trim(),
    supabaseAnonKey: settings.supabaseAnonKey.trim(),
    cloudSyncEnabled: Boolean(settings.supabaseUrl.trim() && settings.supabaseAnonKey.trim()),
    geminiKeyEntries: settings.geminiKeyEntries,
    zaloTemplates: settings.zaloTemplates,
    dailyOrderGoal: settings.dailyOrderGoal,
    estimatedBonusPerOrder: settings.estimatedBonusPerOrder,
    openingChangeFund: settings.openingChangeFund,
  }
  const json = JSON.stringify(payload)
  const bytes = new TextEncoder().encode(json)
  return TRANSFER_PREFIX + bytesToBase64Url(bytes)
}

export function buildMagicSetupLink(settings: WebAppSettings): string {
  const code = encodeTransferCode(settings)
  const base = `${window.location.origin}${window.location.pathname}`
  return `${base}#setup=${encodeURIComponent(code)}`
}

export function decodeTransferCode(rawInput: string): Partial<WebAppSettings> {
  let input = (rawInput || '').trim()
  if (!input) {
    throw new Error('Mã cấu hình trống.')
  }

  // Hỗ trợ dán cả URL chứa #setup=BHXCFG1:...
  const hashIdx = input.indexOf('#setup=')
  if (hashIdx >= 0) {
    input = decodeURIComponent(input.slice(hashIdx + '#setup='.length).split('&')[0])
  } else if (input.includes('BHXCFG1:')) {
    input = input.slice(input.indexOf('BHXCFG1:'))
  }

  let parsed: Partial<TransferConfigPayload>
  if (input.startsWith(TRANSFER_PREFIX)) {
    const encoded = input.slice(TRANSFER_PREFIX.length).replace(/\s+/g, '')
    const jsonText = new TextDecoder().decode(base64UrlToBytes(encoded))
    parsed = JSON.parse(jsonText) as Partial<TransferConfigPayload>
  } else if (input.startsWith('{')) {
    parsed = JSON.parse(input) as Partial<TransferConfigPayload>
  } else {
    throw new Error('Mã không hợp lệ. Mã đúng phải bắt đầu bằng BHXCFG1: hoặc là link #setup=...')
  }

  if (!parsed || typeof parsed !== 'object') {
    throw new Error('Dữ liệu cấu hình không hợp lệ.')
  }

  const cleanKeys: GeminiAPIKeyEntry[] = Array.isArray(parsed.geminiKeyEntries)
    ? parsed.geminiKeyEntries
        .filter((k) => k && typeof k.apiKey === 'string' && k.apiKey.trim().length > 0)
        .slice(0, 30)
        .map((k, idx) => ({
          id: typeof k.id === 'string' && k.id.trim() ? k.id.trim() : createUUID(),
          name: typeof k.name === 'string' && k.name.trim() ? k.name.trim() : `Key #${idx + 1}`,
          apiKey: k.apiKey.trim(),
          model: typeof k.model === 'string' && k.model.trim() ? k.model.trim() : 'gemini-2.5-flash',
          isEnabled: k.isEnabled !== false,
        }))
    : []

  const validCats = new Set(['arriving', 'paid_online', 'no_answer', 'debt_reminder', 'sales_offer', 'custom'])
  const cleanTemplates: ZaloQuickTemplate[] =
    Array.isArray(parsed.zaloTemplates) && parsed.zaloTemplates.length > 0
      ? parsed.zaloTemplates
          .filter((t) => t && typeof t.title === 'string' && typeof t.body === 'string')
          .slice(0, 40)
          .map((t) => ({
            id: typeof t.id === 'string' && t.id.trim() ? t.id.trim() : createUUID(),
            title: t.title.trim().slice(0, 100),
            category: (validCats.has(String(t.category)) ? t.category : 'custom') as ZaloQuickTemplate['category'],
            body: t.body.trim().slice(0, 1200),
          }))
      : DEFAULT_ZALO_TEMPLATES

  const supabaseUrl = typeof parsed.supabaseUrl === 'string' ? parsed.supabaseUrl.trim().slice(0, 512) : ''
  const supabaseAnonKey = typeof parsed.supabaseAnonKey === 'string' ? parsed.supabaseAnonKey.trim().slice(0, 2048) : ''

  return {
    supabaseUrl,
    supabaseAnonKey,
    cloudSyncEnabled: Boolean(supabaseUrl && supabaseAnonKey),
    geminiKeyEntries: cleanKeys,
    zaloTemplates: cleanTemplates,
    dailyOrderGoal:
      typeof parsed.dailyOrderGoal === 'number' && Number.isFinite(parsed.dailyOrderGoal)
        ? Math.max(0, Math.min(500, Math.round(parsed.dailyOrderGoal)))
        : 25,
    estimatedBonusPerOrder:
      typeof parsed.estimatedBonusPerOrder === 'number' && Number.isFinite(parsed.estimatedBonusPerOrder)
        ? Math.max(0, Math.min(1_000_000, Math.round(parsed.estimatedBonusPerOrder)))
        : 5000,
    openingChangeFund:
      typeof parsed.openingChangeFund === 'number' && Number.isFinite(parsed.openingChangeFund)
        ? Math.max(0, Math.min(50_000_000, Math.round(parsed.openingChangeFund)))
        : 200000,
  }
}

export function consumeSetupCodeFromUrlHash(): Partial<WebAppSettings> | null {
  try {
    const hash = window.location.hash || ''
    if (!hash.includes('setup=')) return null
    const decoded = decodeTransferCode(hash)
    // Xóa ngay chuỗi #setup= khỏi thanh địa chỉ để không lưu lại trong lịch sử trình duyệt
    window.history.replaceState(null, '', `${window.location.pathname}${window.location.search}`)
    return decoded
  } catch {
    return null
  }
}
