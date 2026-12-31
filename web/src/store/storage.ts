import type { Cashier, GeminiAPIKeyEntry, ShipperDatabase, WebAppSettings } from '../domain'
import { DEFAULT_ZALO_TEMPLATES, SAFE_DEPOSIT_CASHIER_ID, SAFE_DEPOSIT_CASHIER_NAME, VND_BANKNOTES } from '../domain'
import { cleanSupabaseKey, normalizeSupabaseUrl } from '../services/supabaseSync'

export const DB_STORAGE_KEY = 'bhx_shipper_web_db_v6'
export const SETTINGS_STORAGE_KEY = 'bhx_shipper_web_settings_v6'
export const CASH_COUNTER_STORAGE_KEY = 'bhx_shipper_web_cash_counter_v6'

export interface CashCounterState {
  counts: Record<number, number>
}

export interface EnvPresetConfig {
  supabaseUrl: string
  supabaseAnonKey: string
  geminiKeyEntries: GeminiAPIKeyEntry[]
  hasAnyEnv: boolean
}

function readEnvPresetConfig(): EnvPresetConfig {
  const env = (import.meta.env || {}) as Record<string, string | undefined>
  const supabaseUrl = normalizeSupabaseUrl(env.VITE_SUPABASE_URL || '')
  const supabaseAnonKey = cleanSupabaseKey(env.VITE_SUPABASE_ANON_KEY || '')
  const defaultModel = (env.VITE_GEMINI_MODEL || 'gemini-3.5-flash-lite').trim() || 'gemini-3.5-flash-lite'
  const rawKeys = [env.VITE_GEMINI_API_KEYS || '', env.VITE_GEMINI_API_KEY || '']
    .join(',')
    .split(/[\n,;]+/)
    .map((k) => k.replace(/[\s"'`]+/g, ''))
    .filter(Boolean)

  const uniqueKeys = Array.from(new Set(rawKeys))
  const geminiKeyEntries: GeminiAPIKeyEntry[] = uniqueKeys.map((apiKey, idx) => ({
    id: `env_gemini_key_${idx + 1}`,
    name: uniqueKeys.length === 1 ? 'Key mặc định (Server)' : `Key Server #${idx + 1}`,
    apiKey,
    model: defaultModel,
    isEnabled: true,
  }))

  return {
    supabaseUrl,
    supabaseAnonKey,
    geminiKeyEntries,
    hasAnyEnv: Boolean((supabaseUrl && supabaseAnonKey) || geminiKeyEntries.length > 0),
  }
}

export const ENV_PRESET = readEnvPresetConfig()

export function createInitialDb(): ShipperDatabase {
  const now = new Date().toISOString()
  return {
    cashiers: [
      {
        id: SAFE_DEPOSIT_CASHIER_ID,
        name: SAFE_DEPOSIT_CASHIER_NAME,
        isSafeDeposit: true,
        isActive: true,
        syncStatus: 'SYNCED',
        createdAt: now,
        updatedAt: now,
      },
    ],
    customers: [],
    customerPhotos: [],
    handoverBatches: [],
    orders: [],
    customerPromises: [],
    customerInterests: [],
    pendingDeletions: [],
  }
}

export function createInitialSettings(): WebAppSettings {
  return {
    supabaseUrl: ENV_PRESET.supabaseUrl,
    supabaseAnonKey: ENV_PRESET.supabaseAnonKey,
    cloudSyncEnabled: Boolean(ENV_PRESET.supabaseUrl && ENV_PRESET.supabaseAnonKey),
    lastSyncDate: null,
    geminiKeyEntries: ENV_PRESET.geminiKeyEntries,
    dailyOrderGoal: 25,
    estimatedBonusPerOrder: 5000,
    openingChangeFund: 200000,
    zaloTemplates: DEFAULT_ZALO_TEMPLATES,
    theme: 'dark',
    vibe: 'cyber',
    liteMode: false,
  }
}

export function createInitialCashCounter(): CashCounterState {
  const counts: Record<number, number> = {}
  for (const n of VND_BANKNOTES) counts[n.value] = 0
  return { counts }
}

export function safeLoad<T>(key: string, fallback: () => T): T {
  try {
    const raw = localStorage.getItem(key)
    if (!raw) return fallback()
    return { ...fallback(), ...JSON.parse(raw) } as T
  } catch {
    return fallback()
  }
}

export function loadSettingsWithEnvFallback(): WebAppSettings {
  const loaded = safeLoad(SETTINGS_STORAGE_KEY, createInitialSettings)
  if (!Array.isArray(loaded.zaloTemplates) || loaded.zaloTemplates.length === 0) {
    loaded.zaloTemplates = DEFAULT_ZALO_TEMPLATES
  }
  if (!loaded.supabaseUrl.trim() && ENV_PRESET.supabaseUrl) {
    loaded.supabaseUrl = ENV_PRESET.supabaseUrl
  }
  if (!loaded.supabaseAnonKey.trim() && ENV_PRESET.supabaseAnonKey) {
    loaded.supabaseAnonKey = ENV_PRESET.supabaseAnonKey
  }
  if (loaded.supabaseUrl && loaded.supabaseAnonKey) {
    loaded.cloudSyncEnabled = true
  }
  if ((!Array.isArray(loaded.geminiKeyEntries) || loaded.geminiKeyEntries.length === 0) && ENV_PRESET.geminiKeyEntries.length > 0) {
    loaded.geminiKeyEntries = ENV_PRESET.geminiKeyEntries
  }
  return loaded
}

export function ensureSafeDepositCashier(cashiers: Cashier[]): Cashier[] {
  const normalized = cashiers.map((c) => ({
    ...c,
    isActive: c.isSafeDeposit || c.id === SAFE_DEPOSIT_CASHIER_ID ? true : c.isActive !== false,
  }))
  if (normalized.some((c) => c.id === SAFE_DEPOSIT_CASHIER_ID)) return normalized
  const now = new Date().toISOString()
  return [
    {
      id: SAFE_DEPOSIT_CASHIER_ID,
      name: SAFE_DEPOSIT_CASHIER_NAME,
      isSafeDeposit: true,
      isActive: true,
      syncStatus: 'SYNCED',
      createdAt: now,
      updatedAt: now,
    },
    ...normalized,
  ]
}
