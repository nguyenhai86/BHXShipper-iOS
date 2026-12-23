import React, { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState } from 'react'
import type {
  Cashier,
  Customer,
  CustomerInterest,
  CustomerPromise,
  GeminiAPIKeyEntry,
  HandoverBatch,
  IPhoneBackupPayload,
  Order,
  OrderStatus,
  OrderType,
  PaymentMethod,
  ShiftCashReconciliation,
  ShipperDatabase,
  WebAppSettings,
  ZaloQuickTemplate,
} from '../types/models'
import {
  DEFAULT_ZALO_TEMPLATES,
  SAFE_DEPOSIT_CASHIER_ID,
  SAFE_DEPOSIT_CASHIER_NAME,
  VND_BANKNOTES,
  customerOwedAmount,
  defaultOrderStatus,
  isCustomerOwing,
  needsCashHandover,
} from '../types/models'
import { createUUID, makeProductKey, normalizedVNPhone, phoneLast4, toLocalDateKey, vietnameseNormalized } from '../utils/format'
import {
  cleanSupabaseKey,
  normalizeSupabaseUrl,
  pullDatabaseFromSupabase,
  pushPendingToSupabase,
  syncTwoWayWithSupabase,
  testSupabaseConnection,
} from '../services/supabaseSync'
import { consumeSetupCodeFromUrlHash, decodeTransferCode } from '../utils/configTransfer'
import { clearCloudflareConfig, fetchCloudflareConfig, saveCloudflareConfig } from '../services/cloudConfig'

const DB_STORAGE_KEY = 'bhx_shipper_web_db_v6'
const SETTINGS_STORAGE_KEY = 'bhx_shipper_web_settings_v6'
const CASH_COUNTER_STORAGE_KEY = 'bhx_shipper_web_cash_counter_v6'

export interface ToastMessage {
  id: string
  tone: 'success' | 'error' | 'info' | 'warning'
  text: string
}

export interface CashCounterState {
  counts: Record<number, number>
}

interface EnvPresetConfig {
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

const ENV_PRESET = readEnvPresetConfig()

function createInitialDb(): ShipperDatabase {
  const now = new Date().toISOString()
  return {
    cashiers: [
      {
        id: SAFE_DEPOSIT_CASHIER_ID,
        name: SAFE_DEPOSIT_CASHIER_NAME,
        isSafeDeposit: true,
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

function createInitialSettings(): WebAppSettings {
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
    theme: 'light',
  }
}

function createInitialCashCounter(): CashCounterState {
  const counts: Record<number, number> = {}
  for (const n of VND_BANKNOTES) counts[n.value] = 0
  return { counts }
}

function safeLoad<T>(key: string, fallback: () => T): T {
  try {
    const raw = localStorage.getItem(key)
    if (!raw) return fallback()
    return { ...fallback(), ...JSON.parse(raw) } as T
  } catch {
    return fallback()
  }
}

function loadSettingsWithEnvFallback(): WebAppSettings {
  const loaded = safeLoad(SETTINGS_STORAGE_KEY, createInitialSettings)
  if (!Array.isArray(loaded.zaloTemplates) || loaded.zaloTemplates.length === 0) {
    loaded.zaloTemplates = DEFAULT_ZALO_TEMPLATES
  }
  // Nếu máy mới chưa có key trong localStorage -> tự nạp từ biến môi trường của Cloudflare Pages / Vercel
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

function ensureSafeDepositCashier(cashiers: Cashier[]): Cashier[] {
  if (cashiers.some((c) => c.id === SAFE_DEPOSIT_CASHIER_ID)) return cashiers
  const now = new Date().toISOString()
  return [
    {
      id: SAFE_DEPOSIT_CASHIER_ID,
      name: SAFE_DEPOSIT_CASHIER_NAME,
      isSafeDeposit: true,
      syncStatus: 'SYNCED',
      createdAt: now,
      updatedAt: now,
    },
    ...cashiers,
  ]
}

export function computeShiftCashReconciliation(orders: Order[]): ShiftCashReconciliation {
  const pendingOrders = orders.filter(needsCashHandover)
  const totalPendingToShop = pendingOrders.reduce((s, o) => s + o.collectAmount, 0)

  const cashInPocketOrders = pendingOrders.filter((o) => o.customerPaid && o.paymentMethod === 'TIEN_MAT')
  const personalBankOrders = pendingOrders.filter((o) => o.customerPaid && o.paymentMethod === 'CHUYEN_KHOAN_SHIPPER')
  const unpaidInsidePendingOrders = pendingOrders.filter((o) => !o.customerPaid)

  const cashInPocketExpected = cashInPocketOrders.reduce((s, o) => s + o.collectAmount, 0)
  const personalBankExpected = personalBankOrders.reduce((s, o) => s + o.collectAmount, 0)
  const unpaidInsidePending = unpaidInsidePendingOrders.reduce((s, o) => s + o.collectAmount, 0)

  const advancedDebts = orders.filter((o) => o.status === 'DA_GIAO_THU_NGAN' && isCustomerOwing(o))
  const advancedForHandedOverDebts = advancedDebts.reduce((s, o) => s + customerOwedAmount(o), 0)

  const allUnpaid = orders.filter(isCustomerOwing)
  const totalCustomerDebtAll = allUnpaid.reduce((s, o) => s + customerOwedAmount(o), 0)

  const sumComponents = cashInPocketExpected + personalBankExpected + unpaidInsidePending
  return {
    totalPendingToShop,
    pendingOrderCount: pendingOrders.length,
    cashInPocketExpected,
    cashInPocketOrderCount: cashInPocketOrders.length,
    personalBankExpected,
    personalBankOrderCount: personalBankOrders.length,
    unpaidInsidePending,
    unpaidInsidePendingCount: unpaidInsidePendingOrders.length,
    advancedForHandedOverDebts,
    advancedDebtsCount: advancedDebts.length,
    totalCustomerDebtAll,
    isBalanced: sumComponents === totalPendingToShop,
  }
}

interface ShipperStoreValue {
  db: ShipperDatabase
  settings: WebAppSettings
  cashCounter: CashCounterState
  toasts: ToastMessage[]
  isSyncing: boolean
  pendingSyncCount: number
  reconciliation: ShiftCashReconciliation
  hasEnvPreconfigured: boolean
  kvAvailable: boolean
  kvLoading: boolean
  kvSavedAt: string | null
  isSavingKv: boolean

  saveConfigToCloudflareKV: (overrideSettings?: WebAppSettings, silent?: boolean) => Promise<boolean>
  clearCloudflareKV: () => Promise<boolean>
  applyTransferCode: (rawCode: string) => Promise<boolean>
  notify: (text: string, tone?: ToastMessage['tone']) => void
  dismissToast: (id: string) => void

  // Settings
  updateSettings: (patch: Partial<WebAppSettings>) => void
  toggleTheme: () => void
  setCashCount: (denomination: number, count: number) => void
  resetCashCounter: () => void

  // Cashiers
  addCashier: (name: string) => Cashier | null
  deleteCashier: (id: string) => void

  // Customers
  upsertCustomer: (input: Partial<Customer> & { name: string }) => Customer
  deleteCustomer: (id: string) => void
  findMatchingCustomer: (phone?: string, last4?: string, nameHint?: string) => Customer | null
  getCustomerById: (id: string | null) => Customer | null
  resolveOrderCustomerName: (order: Order) => string

  // Orders
  createOrder: (input: Partial<Order>) => Order
  updateOrder: (id: string, patch: Partial<Order>) => void
  deleteOrder: (id: string) => void
  toggleOrderCustomerPaid: (id: string) => void
  markOrdersCustomerPaid: (ids: string[], paid: boolean) => void
  cancelOrRestoreOrder: (id: string) => void
  handoverOrders: (orderIds: string[], cashierId: string, note?: string) => HandoverBatch | null
  deleteHandoverBatch: (batchId: string) => void

  // Promises
  upsertPromise: (input: Partial<CustomerPromise> & { itemName: string }) => CustomerPromise
  togglePromiseCompleted: (id: string) => void
  deletePromise: (id: string) => void

  // Interests
  upsertInterest: (input: Partial<CustomerInterest> & { productName: string }) => CustomerInterest
  markInterestContacted: (id: string) => void
  toggleInterestPriority: (id: string) => void
  deleteInterest: (id: string) => void

  // Zalo Templates
  saveZaloTemplate: (tpl: ZaloQuickTemplate) => void
  deleteZaloTemplate: (id: string) => void
  moveZaloTemplate: (id: string, direction: -1 | 1) => void
  resetZaloTemplates: () => void

  // Gemini Keys
  saveGeminiKey: (entry: GeminiAPIKeyEntry) => void
  deleteGeminiKey: (id: string) => void
  toggleGeminiKey: (id: string) => void

  // Backup / Sync / Demo
  exportIPhoneBackupJSON: () => void
  importIPhoneBackupJSON: (rawText: string) => { importedOrders: number; importedCustomers: number }
  testSupabase: () => Promise<{ ok: boolean; message: string; normalizedUrl?: string }>
  syncTwoWay: () => Promise<void>
  pullFromCloud: () => Promise<void>
  pushToCloud: (forceAll?: boolean) => Promise<void>
  loadSampleData: () => void
  clearAllLocalData: () => void
}

const ShipperStoreContext = createContext<ShipperStoreValue | null>(null)

export const ShipperStoreProvider: React.FC<{ children: React.ReactNode }> = ({ children }) => {
  const [db, setDb] = useState<ShipperDatabase>(() => {
    const loaded = safeLoad(DB_STORAGE_KEY, createInitialDb)
    return { ...loaded, cashiers: ensureSafeDepositCashier(loaded.cashiers || []) }
  })

  const [settings, setSettings] = useState<WebAppSettings>(loadSettingsWithEnvFallback)

  const [cashCounter, setCashCounter] = useState<CashCounterState>(() =>
    safeLoad(CASH_COUNTER_STORAGE_KEY, createInitialCashCounter)
  )

  const [toasts, setToasts] = useState<ToastMessage[]>([])
  const [isSyncing, setIsSyncing] = useState(false)
  const [kvAvailable, setKvAvailable] = useState(false)
  const [kvLoading, setKvLoading] = useState(true)
  const [kvSavedAt, setKvSavedAt] = useState<string | null>(null)
  const [isSavingKv, setIsSavingKv] = useState(false)

  const dbRef = useRef(db)
  dbRef.current = db
  const settingsRef = useRef(settings)
  settingsRef.current = settings
  const kvAvailableRef = useRef(kvAvailable)
  kvAvailableRef.current = kvAvailable
  const bootSyncedRef = useRef(false)

  useEffect(() => {
    try {
      localStorage.setItem(DB_STORAGE_KEY, JSON.stringify(db))
    } catch {
      // ignore quota error
    }
  }, [db])

  useEffect(() => {
    try {
      localStorage.setItem(SETTINGS_STORAGE_KEY, JSON.stringify(settings))
    } catch {
      // ignore
    }
    document.documentElement.setAttribute('data-theme', settings.theme)
  }, [settings])

  useEffect(() => {
    try {
      localStorage.setItem(CASH_COUNTER_STORAGE_KEY, JSON.stringify(cashCounter))
    } catch {
      // ignore
    }
  }, [cashCounter])

  const dismissToast = useCallback((id: string) => {
    setToasts((prev) => prev.filter((t) => t.id !== id))
  }, [])

  const notify = useCallback((text: string, tone: ToastMessage['tone'] = 'info') => {
    const id = createUUID()
    setToasts((prev) => [...prev.slice(-3), { id, tone, text }])
    window.setTimeout(() => {
      setToasts((prev) => prev.filter((t) => t.id !== id))
    }, 4500)
  }, [])

  const saveConfigToCloudflareKV = useCallback(
    async (overrideSettings?: WebAppSettings, silent = false): Promise<boolean> => {
      const target = overrideSettings || settingsRef.current
      setIsSavingKv(true)
      try {
        const res = await saveCloudflareConfig(target)
        if (res.ok) {
          if (res.updatedAt) setKvSavedAt(res.updatedAt)
          if (!silent) {
            notify(
              'Đã lưu toàn bộ Key & Mẫu Zalo lên Cloudflare! Từ sau mở bất kỳ máy nào cũng tự có sẵn không cần đăng nhập.',
              'success'
            )
          }
          return true
        }
        if (!silent) {
          notify(`Không lưu được lên Cloudflare KV: ${res.message || 'Chưa kết nối KV'}`, 'error')
        }
        return false
      } finally {
        setIsSavingKv(false)
      }
    },
    [notify]
  )

  const clearCloudflareKV = useCallback(async (): Promise<boolean> => {
    setIsSavingKv(true)
    try {
      const res = await clearCloudflareConfig()
      if (res.ok) {
        setKvSavedAt(null)
        notify('Đã xóa cấu hình lưu trên Cloudflare KV.', 'info')
        return true
      }
      notify(`Không xóa được Cloudflare KV: ${res.message || 'Lỗi'}`, 'error')
      return false
    } finally {
      setIsSavingKv(false)
    }
  }, [notify])

  const triggerSupabaseSyncWithCreds = useCallback(
    async (supabaseUrl: string, supabaseAnonKey: string, silentIfEmpty = true) => {
      const url = normalizeSupabaseUrl(supabaseUrl)
      const key = cleanSupabaseKey(supabaseAnonKey)
      if (!url || !key) {
        if (!silentIfEmpty) {
          notify('Vui lòng nhập Supabase URL và Key trong Cài đặt trước khi đồng bộ.', 'warning')
        }
        return
      }
      setIsSyncing(true)
      try {
        const { mergedDb, report } = await syncTwoWayWithSupabase({ url, anonKey: key }, dbRef.current)
        setDb(mergedDb)
        setSettings((prev) => ({
          ...prev,
          supabaseUrl: url,
          supabaseAnonKey: key,
          cloudSyncEnabled: true,
          lastSyncDate: new Date().toISOString(),
        }))
        notify(report.message, 'success')
      } catch (err) {
        notify(`Lỗi đồng bộ Supabase: ${err instanceof Error ? err.message : String(err)}`, 'error')
      } finally {
        setIsSyncing(false)
      }
    },
    [notify]
  )

  // Khi mở web trên BẤT KỲ máy nào:
  // 1. Kiểm tra Link 1 chạm (#setup=BHXCFG...) nếu có
  // 2. Tự động nạp cấu hình từ Cloudflare KV (/api/cloud-config) — 0 cần đăng nhập, 0 cần nhập lại Key!
  // 3. Tự động kéo đơn hàng 2 chiều từ Supabase ngay lập tức
  useEffect(() => {
    if (bootSyncedRef.current) return
    bootSyncedRef.current = true
    void (async () => {
      try {
        const [fromHash, kvRes] = await Promise.all([
          consumeSetupCodeFromUrlHash(),
          fetchCloudflareConfig(),
        ])

        setKvAvailable(kvRes.available)
        kvAvailableRef.current = kvRes.available
        if (kvRes.updatedAt) setKvSavedAt(kvRes.updatedAt)

        if (fromHash) {
          const mergedFromHash: WebAppSettings = { ...settingsRef.current, ...fromHash }
          setSettings(mergedFromHash)
          notify('Đã tự động nạp toàn bộ Key & Mẫu Zalo từ Link 1 chạm — không cần đăng nhập!', 'success')
          if (kvRes.available) {
            await saveConfigToCloudflareKV(mergedFromHash, true)
          }
          if (mergedFromHash.supabaseUrl && mergedFromHash.supabaseAnonKey) {
            await triggerSupabaseSyncWithCreds(mergedFromHash.supabaseUrl, mergedFromHash.supabaseAnonKey, true)
          }
          return
        }

        if (kvRes.available && kvRes.exists && kvRes.config) {
          const mergedFromKv: WebAppSettings = {
            ...settingsRef.current,
            ...kvRes.config,
          }
          setSettings(mergedFromKv)
          if (mergedFromKv.supabaseUrl && mergedFromKv.supabaseAnonKey) {
            await triggerSupabaseSyncWithCreds(mergedFromKv.supabaseUrl, mergedFromKv.supabaseAnonKey, true)
          }
          return
        }

        const cur = settingsRef.current
        if (cur.supabaseUrl.trim() && cur.supabaseAnonKey.trim()) {
          await triggerSupabaseSyncWithCreds(cur.supabaseUrl, cur.supabaseAnonKey, true)
        }
      } finally {
        setKvLoading(false)
      }
    })()
  }, [notify, saveConfigToCloudflareKV, triggerSupabaseSyncWithCreds])

  const applyTransferCode = useCallback(
    async (rawCode: string): Promise<boolean> => {
      try {
        const patch = await decodeTransferCode(rawCode)
        const mergedSettings: WebAppSettings = { ...settingsRef.current, ...patch }
        setSettings(mergedSettings)
        notify(
          `Đã nạp cấu hình 1 chạm (${mergedSettings.geminiKeyEntries.length} Gemini Key, ${mergedSettings.zaloTemplates.length} Mẫu Zalo)!`,
          'success'
        )
        if (kvAvailableRef.current) {
          await saveConfigToCloudflareKV(mergedSettings, true)
        }
        if (mergedSettings.supabaseUrl && mergedSettings.supabaseAnonKey) {
          await triggerSupabaseSyncWithCreds(mergedSettings.supabaseUrl, mergedSettings.supabaseAnonKey, true)
        }
        return true
      } catch (err) {
        notify(`Mã cấu hình không hợp lệ: ${err instanceof Error ? err.message : String(err)}`, 'error')
        return false
      }
    },
    [notify, saveConfigToCloudflareKV, triggerSupabaseSyncWithCreds]
  )

  const updateSettings = useCallback((patch: Partial<WebAppSettings>) => {
    setSettings((prev) => ({ ...prev, ...patch }))
  }, [])

  const toggleTheme = useCallback(() => {
    setSettings((prev) => ({ ...prev, theme: prev.theme === 'dark' ? 'light' : 'dark' }))
  }, [])

  const setCashCount = useCallback((denomination: number, count: number) => {
    const safe = Math.max(0, Math.min(9999, Math.floor(Number.isFinite(count) ? count : 0)))
    setCashCounter((prev) => ({ counts: { ...prev.counts, [denomination]: safe } }))
  }, [])

  const resetCashCounter = useCallback(() => {
    setCashCounter(createInitialCashCounter())
  }, [])

  // Cashiers
  const addCashier = useCallback(
    (rawName: string): Cashier | null => {
      const name = rawName.trim()
      if (!name) return null
      if (db.cashiers.some((c) => vietnameseNormalized(c.name) === vietnameseNormalized(name))) {
        notify(`Thu ngân "${name}" đã tồn tại.`, 'warning')
        return null
      }
      const now = new Date().toISOString()
      const created: Cashier = {
        id: createUUID(),
        name,
        isSafeDeposit: false,
        syncStatus: 'PENDING',
        createdAt: now,
        updatedAt: now,
      }
      setDb((prev) => ({ ...prev, cashiers: [...prev.cashiers, created] }))
      notify(`Đã thêm thu ngân "${name}"`, 'success')
      return created
    },
    [db.cashiers, notify]
  )

  const deleteCashier = useCallback(
    (id: string) => {
      if (id === SAFE_DEPOSIT_CASHIER_ID) {
        notify('Không thể xóa mục mặc định "Đưa két".', 'warning')
        return
      }
      const now = new Date().toISOString()
      setDb((prev) => ({
        ...prev,
        cashiers: prev.cashiers.filter((c) => c.id !== id),
        pendingDeletions: [...prev.pendingDeletions, { tableName: 'cashiers', recordId: id, deletedAt: now }],
      }))
      notify('Đã xóa thu ngân.', 'info')
    },
    [notify]
  )

  // Customers
  const getCustomerById = useCallback(
    (id: string | null) => {
      if (!id) return null
      return db.customers.find((c) => c.id === id) || null
    },
    [db.customers]
  )

  const findMatchingCustomer = useCallback(
    (phone?: string, last4?: string, nameHint?: string): Customer | null => {
      const cleanPhone = normalizedVNPhone(phone || '')
      if (cleanPhone.length >= 9) {
        const byPhone = db.customers.find((c) => normalizedVNPhone(c.phone) === cleanPhone)
        if (byPhone) return byPhone
      }
      const cleanLast4 = (last4 || '').replace(/\D/g, '').slice(-4)
      if (cleanLast4.length === 4) {
        const matches = db.customers.filter((c) => phoneLast4(c.phone) === cleanLast4)
        if (matches.length === 1) return matches[0]
        if (matches.length > 1 && nameHint?.trim()) {
          const normHint = vietnameseNormalized(nameHint)
          const narrowed = matches.find(
            (c) => vietnameseNormalized(c.name).includes(normHint) || normHint.includes(vietnameseNormalized(c.name))
          )
          if (narrowed) return narrowed
        }
      }
      if (nameHint?.trim()) {
        const normHint = vietnameseNormalized(nameHint)
        if (normHint.length >= 3) {
          const byName = db.customers.find((c) => vietnameseNormalized(c.name) === normHint)
          if (byName) return byName
        }
      }
      return null
    },
    [db.customers]
  )

  const resolveOrderCustomerName = useCallback(
    (order: Order): string => {
      const linked = order.customerId ? db.customers.find((c) => c.id === order.customerId) : null
      if (linked?.name.trim()) return linked.name.trim()
      if (order.customerNameHint.trim()) return order.customerNameHint.trim()
      if (order.receiverName.trim()) return order.receiverName.trim()
      if (order.customerPhoneLast4) return `Khách ***${order.customerPhoneLast4}`
      return 'Khách lẻ'
    },
    [db.customers]
  )

  const upsertCustomer = useCallback(
    (input: Partial<Customer> & { name: string }): Customer => {
      const now = new Date().toISOString()
      const cleanPhone = normalizedVNPhone(input.phone || '')
      const existing =
        (input.id ? db.customers.find((c) => c.id === input.id) : null) ||
        (cleanPhone ? db.customers.find((c) => normalizedVNPhone(c.phone) === cleanPhone) : null)

      if (existing) {
        const updated: Customer = {
          ...existing,
          ...input,
          id: existing.id,
          phone: cleanPhone || existing.phone,
          syncStatus: 'PENDING',
          updatedAt: now,
        }
        setDb((prev) => ({
          ...prev,
          customers: prev.customers.map((c) => (c.id === updated.id ? updated : c)),
        }))
        return updated
      }

      const created: Customer = {
        id: input.id || createUUID(),
        name: input.name.trim() || 'Khách hàng mới',
        phone: cleanPhone,
        zaloName: input.zaloName || '',
        zaloLink: input.zaloLink || '',
        hasNoZalo: Boolean(input.hasNoZalo),
        address: input.address || '',
        latitude: input.latitude ?? null,
        longitude: input.longitude ?? null,
        mapUrl: input.mapUrl || '',
        note: input.note || '',
        severity: input.severity || 'neutral',
        aiWarningSummary: input.aiWarningSummary || '',
        tags: input.tags || [],
        loyaltyBarcode: input.loyaltyBarcode || '',
        loyaltyBarcodeFormat: input.loyaltyBarcodeFormat || 'CODE128',
        syncStatus: 'PENDING',
        createdAt: now,
        updatedAt: now,
      }
      setDb((prev) => ({ ...prev, customers: [created, ...prev.customers] }))
      return created
    },
    [db.customers]
  )

  const deleteCustomer = useCallback(
    (id: string) => {
      const now = new Date().toISOString()
      setDb((prev) => ({
        ...prev,
        customers: prev.customers.filter((c) => c.id !== id),
        customerPhotos: prev.customerPhotos.filter((p) => p.customerId !== id),
        orders: prev.orders.map((o) =>
          o.customerId === id ? { ...o, customerId: null, syncStatus: 'PENDING', updatedAt: now } : o
        ),
        pendingDeletions: [...prev.pendingDeletions, { tableName: 'customers', recordId: id, deletedAt: now }],
      }))
      notify('Đã xóa khách hàng.', 'info')
    },
    [notify]
  )

  // Orders
  const createOrder = useCallback((input: Partial<Order>): Order => {
    const now = new Date().toISOString()
    const orderType: OrderType = input.orderType || 'GIAO_HANG'
    const paymentMethod: PaymentMethod = input.paymentMethod || 'TIEN_MAT'
    const collectAmount = Math.max(0, Math.round(input.collectAmount ?? 0))
    const status: OrderStatus =
      input.status || defaultOrderStatus(orderType, paymentMethod, collectAmount, input.cashierName || '')

    const created: Order = {
      id: input.id || createUUID(),
      customerId: input.customerId ?? null,
      customerPhone: input.customerPhone ?? null,
      handoverBatchId: input.handoverBatchId ?? null,
      cashierId: input.cashierId ?? null,
      batchCaptureId: input.batchCaptureId ?? null,
      orderType,
      paymentMethod,
      status,
      invoiceCode: (input.invoiceCode || '').trim().toUpperCase(),
      deliveryCode: (input.deliveryCode || '').trim(),
      deliverySlot: input.deliverySlot || '',
      summary: input.summary || '',
      deliveryTime: input.deliveryTime || now,
      totalAmount: Math.max(0, Math.round(input.totalAmount ?? collectAmount)),
      collectAmount,
      transferAmount: Math.max(0, Math.round(input.transferAmount ?? 0)),
      pointsUsed: Math.max(0, Math.round(input.pointsUsed ?? 0)),
      customerNameHint: input.customerNameHint || '',
      customerPhoneHint: input.customerPhoneHint || '',
      customerPhoneLast4: input.customerPhoneLast4 || phoneLast4(input.customerPhone || input.customerPhoneHint || ''),
      receiverName: input.receiverName || '',
      receiverPhone: input.receiverPhone || '',
      deliveryAddress: input.deliveryAddress || '',
      cashierName: input.cashierName || '',
      handoverTime: input.handoverTime ?? null,
      localImagePath: input.localImagePath ?? null,
      cloudImageUrl: input.cloudImageUrl ?? null,
      originalBatchImagePath: input.originalBatchImagePath ?? null,
      ocrStatus: input.ocrStatus || 'MANUAL',
      syncStatus: 'PENDING',
      note: input.note || '',
      staffCode: input.staffCode || '',
      customerPaid: input.customerPaid ?? true,
      createdAt: now,
      updatedAt: now,
    }
    setDb((prev) => ({
      ...prev,
      orders: [created, ...prev.orders].sort((a, b) => Date.parse(b.deliveryTime) - Date.parse(a.deliveryTime)),
    }))
    return created
  }, [])

  const updateOrder = useCallback((id: string, patch: Partial<Order>) => {
    const now = new Date().toISOString()
    setDb((prev) => ({
      ...prev,
      orders: prev.orders.map((o) => (o.id === id ? { ...o, ...patch, syncStatus: 'PENDING', updatedAt: now } : o)),
    }))
  }, [])

  const deleteOrder = useCallback(
    (id: string) => {
      const now = new Date().toISOString()
      setDb((prev) => ({
        ...prev,
        orders: prev.orders.filter((o) => o.id !== id),
        pendingDeletions: [...prev.pendingDeletions, { tableName: 'orders', recordId: id, deletedAt: now }],
      }))
      notify('Đã xóa đơn hàng.', 'info')
    },
    [notify]
  )

  const toggleOrderCustomerPaid = useCallback((id: string) => {
    const now = new Date().toISOString()
    setDb((prev) => ({
      ...prev,
      orders: prev.orders.map((o) =>
        o.id === id ? { ...o, customerPaid: !o.customerPaid, syncStatus: 'PENDING', updatedAt: now } : o
      ),
    }))
  }, [])

  const markOrdersCustomerPaid = useCallback((ids: string[], paid: boolean) => {
    const idSet = new Set(ids)
    const now = new Date().toISOString()
    setDb((prev) => ({
      ...prev,
      orders: prev.orders.map((o) =>
        idSet.has(o.id) ? { ...o, customerPaid: paid, syncStatus: 'PENDING', updatedAt: now } : o
      ),
    }))
  }, [])

  const cancelOrRestoreOrder = useCallback((id: string) => {
    const now = new Date().toISOString()
    setDb((prev) => ({
      ...prev,
      orders: prev.orders.map((o) => {
        if (o.id !== id) return o
        if (o.status === 'HUY_HOAN') {
          return {
            ...o,
            status: defaultOrderStatus(o.orderType, o.paymentMethod, o.collectAmount, o.cashierName),
            syncStatus: 'PENDING',
            updatedAt: now,
          }
        }
        return {
          ...o,
          status: 'HUY_HOAN',
          handoverBatchId: null,
          cashierId: null,
          cashierName: '',
          handoverTime: null,
          syncStatus: 'PENDING',
          updatedAt: now,
        }
      }),
    }))
  }, [])

  const handoverOrders = useCallback(
    (orderIds: string[], cashierId: string, note = ''): HandoverBatch | null => {
      const idSet = new Set(orderIds)
      const targets = db.orders.filter((o) => idSet.has(o.id) && needsCashHandover(o))
      if (targets.length === 0) {
        notify('Không có đơn chờ nộp tiền hợp lệ trong danh sách đã chọn.', 'warning')
        return null
      }
      const cashier = db.cashiers.find((c) => c.id === cashierId) || db.cashiers[0]
      const now = new Date().toISOString()
      const totalAmount = targets.reduce((s, o) => s + o.collectAmount, 0)
      const batch: HandoverBatch = {
        id: createUUID(),
        cashierId: cashier.id,
        cashierName: cashier.name,
        totalAmount,
        orderCount: targets.length,
        collageLocalPath: null,
        collageCloudUrl: null,
        handoverTime: now,
        note: note.trim(),
        syncStatus: 'PENDING',
        createdAt: now,
        updatedAt: now,
      }
      const targetIds = new Set(targets.map((t) => t.id))
      setDb((prev) => ({
        ...prev,
        handoverBatches: [batch, ...prev.handoverBatches],
        orders: prev.orders.map((o) =>
          targetIds.has(o.id)
            ? {
                ...o,
                status: 'DA_GIAO_THU_NGAN',
                handoverBatchId: batch.id,
                cashierId: cashier.id,
                cashierName: cashier.name,
                handoverTime: now,
                syncStatus: 'PENDING',
                updatedAt: now,
              }
            : o
        ),
      }))
      notify(`Đã bàn giao ${targets.length} đơn (${totalAmount.toLocaleString('vi-VN')}đ) cho ${cashier.name}!`, 'success')
      return batch
    },
    [db.cashiers, db.orders, notify]
  )

  const deleteHandoverBatch = useCallback(
    (batchId: string) => {
      const now = new Date().toISOString()
      setDb((prev) => ({
        ...prev,
        handoverBatches: prev.handoverBatches.filter((b) => b.id !== batchId),
        orders: prev.orders.map((o) =>
          o.handoverBatchId === batchId
            ? {
                ...o,
                status: 'CHO_NOP_TIEN',
                handoverBatchId: null,
                cashierId: null,
                cashierName: '',
                handoverTime: null,
                syncStatus: 'PENDING',
                updatedAt: now,
              }
            : o
        ),
        pendingDeletions: [...prev.pendingDeletions, { tableName: 'handover_batches', recordId: batchId, deletedAt: now }],
      }))
      notify('Đã hoàn tác đợt nộp tiền; các đơn quay về Chờ nộp.', 'info')
    },
    [notify]
  )

  // Promises
  const upsertPromise = useCallback(
    (input: Partial<CustomerPromise> & { itemName: string }): CustomerPromise => {
      const now = new Date().toISOString()
      const existing = input.id ? db.customerPromises.find((p) => p.id === input.id) : null
      if (existing) {
        const updated: CustomerPromise = { ...existing, ...input, syncStatus: 'PENDING', updatedAt: now }
        setDb((prev) => ({
          ...prev,
          customerPromises: prev.customerPromises.map((p) => (p.id === updated.id ? updated : p)),
        }))
        return updated
      }
      const created: CustomerPromise = {
        id: input.id || createUUID(),
        customerId: input.customerId ?? null,
        customerPhone: input.customerPhone ?? null,
        orderId: input.orderId ?? null,
        kind: input.kind || 'HEN_CO_HANG',
        itemName: input.itemName.trim(),
        customerNameSnapshot: input.customerNameSnapshot || '',
        note: input.note || '',
        dueDate: input.dueDate ?? null,
        isCompleted: Boolean(input.isCompleted),
        completedAt: input.completedAt ?? null,
        syncStatus: 'PENDING',
        createdAt: now,
        updatedAt: now,
      }
      setDb((prev) => ({ ...prev, customerPromises: [created, ...prev.customerPromises] }))
      return created
    },
    [db.customerPromises]
  )

  const togglePromiseCompleted = useCallback((id: string) => {
    const now = new Date().toISOString()
    setDb((prev) => ({
      ...prev,
      customerPromises: prev.customerPromises.map((p) =>
        p.id === id
          ? {
              ...p,
              isCompleted: !p.isCompleted,
              completedAt: !p.isCompleted ? now : null,
              syncStatus: 'PENDING',
              updatedAt: now,
            }
          : p
      ),
    }))
  }, [])

  const deletePromise = useCallback(
    (id: string) => {
      const now = new Date().toISOString()
      setDb((prev) => ({
        ...prev,
        customerPromises: prev.customerPromises.filter((p) => p.id !== id),
        pendingDeletions: [...prev.pendingDeletions, { tableName: 'customer_promises', recordId: id, deletedAt: now }],
      }))
      notify('Đã xóa lời hẹn.', 'info')
    },
    [notify]
  )

  // Interests
  const upsertInterest = useCallback(
    (input: Partial<CustomerInterest> & { productName: string }): CustomerInterest => {
      const now = new Date().toISOString()
      const pName = input.productName.trim()
      const existing = input.id ? db.customerInterests.find((i) => i.id === input.id) : null
      if (existing) {
        const updated: CustomerInterest = {
          ...existing,
          ...input,
          productName: pName,
          productKey: makeProductKey(pName),
          syncStatus: 'PENDING',
          updatedAt: now,
        }
        setDb((prev) => ({
          ...prev,
          customerInterests: prev.customerInterests.map((i) => (i.id === updated.id ? updated : i)),
        }))
        return updated
      }
      const created: CustomerInterest = {
        id: input.id || createUUID(),
        customerId: input.customerId ?? null,
        customerPhone: input.customerPhone ?? null,
        customerNameSnapshot: input.customerNameSnapshot || '',
        productName: pName,
        productKey: makeProductKey(pName),
        note: input.note || '',
        isHighPriority: Boolean(input.isHighPriority),
        lastContactedAt: input.lastContactedAt ?? null,
        syncStatus: 'PENDING',
        createdAt: now,
        updatedAt: now,
      }
      setDb((prev) => ({ ...prev, customerInterests: [created, ...prev.customerInterests] }))
      return created
    },
    [db.customerInterests]
  )

  const markInterestContacted = useCallback((id: string) => {
    const now = new Date().toISOString()
    setDb((prev) => ({
      ...prev,
      customerInterests: prev.customerInterests.map((i) =>
        i.id === id ? { ...i, lastContactedAt: now, syncStatus: 'PENDING', updatedAt: now } : i
      ),
    }))
  }, [])

  const toggleInterestPriority = useCallback((id: string) => {
    const now = new Date().toISOString()
    setDb((prev) => ({
      ...prev,
      customerInterests: prev.customerInterests.map((i) =>
        i.id === id ? { ...i, isHighPriority: !i.isHighPriority, syncStatus: 'PENDING', updatedAt: now } : i
      ),
    }))
  }, [])

  const deleteInterest = useCallback(
    (id: string) => {
      const now = new Date().toISOString()
      setDb((prev) => ({
        ...prev,
        customerInterests: prev.customerInterests.filter((i) => i.id !== id),
        pendingDeletions: [...prev.pendingDeletions, { tableName: 'customer_interests', recordId: id, deletedAt: now }],
      }))
      notify('Đã xóa khách tiềm năng.', 'info')
    },
    [notify]
  )

  // Zalo Templates (tự đồng bộ lên Cloudflare KV nếu đang bật)
  const saveZaloTemplate = useCallback(
    (tpl: ZaloQuickTemplate) => {
      const prev = settingsRef.current
      const exists = prev.zaloTemplates.some((t) => t.id === tpl.id)
      const nextSettings: WebAppSettings = {
        ...prev,
        zaloTemplates: exists
          ? prev.zaloTemplates.map((t) => (t.id === tpl.id ? tpl : t))
          : [...prev.zaloTemplates, tpl],
      }
      setSettings(nextSettings)
      if (kvAvailableRef.current) void saveConfigToCloudflareKV(nextSettings, true)
    },
    [saveConfigToCloudflareKV]
  )

  const deleteZaloTemplate = useCallback(
    (id: string) => {
      const prev = settingsRef.current
      const nextSettings: WebAppSettings = {
        ...prev,
        zaloTemplates: prev.zaloTemplates.filter((t) => t.id !== id),
      }
      setSettings(nextSettings)
      if (kvAvailableRef.current) void saveConfigToCloudflareKV(nextSettings, true)
    },
    [saveConfigToCloudflareKV]
  )

  const moveZaloTemplate = useCallback(
    (id: string, direction: -1 | 1) => {
      const prev = settingsRef.current
      const list = [...prev.zaloTemplates]
      const idx = list.findIndex((t) => t.id === id)
      const next = idx + direction
      if (idx < 0 || next < 0 || next >= list.length) return
      ;[list[idx], list[next]] = [list[next], list[idx]]
      const nextSettings: WebAppSettings = { ...prev, zaloTemplates: list }
      setSettings(nextSettings)
      if (kvAvailableRef.current) void saveConfigToCloudflareKV(nextSettings, true)
    },
    [saveConfigToCloudflareKV]
  )

  const resetZaloTemplates = useCallback(() => {
    const nextSettings: WebAppSettings = { ...settingsRef.current, zaloTemplates: DEFAULT_ZALO_TEMPLATES }
    setSettings(nextSettings)
    if (kvAvailableRef.current) void saveConfigToCloudflareKV(nextSettings, true)
    notify('Đã khôi phục 5 mẫu Zalo mặc định.', 'info')
  }, [notify, saveConfigToCloudflareKV])

  // Gemini Keys (tự đồng bộ lên Cloudflare KV nếu đang bật)
  const saveGeminiKey = useCallback(
    (entry: GeminiAPIKeyEntry) => {
      const prev = settingsRef.current
      const exists = prev.geminiKeyEntries.some((e) => e.id === entry.id)
      const nextSettings: WebAppSettings = {
        ...prev,
        geminiKeyEntries: exists
          ? prev.geminiKeyEntries.map((e) => (e.id === entry.id ? entry : e))
          : [...prev.geminiKeyEntries, entry],
      }
      setSettings(nextSettings)
      if (kvAvailableRef.current) void saveConfigToCloudflareKV(nextSettings, true)
    },
    [saveConfigToCloudflareKV]
  )

  const deleteGeminiKey = useCallback(
    (id: string) => {
      const prev = settingsRef.current
      const nextSettings: WebAppSettings = {
        ...prev,
        geminiKeyEntries: prev.geminiKeyEntries.filter((e) => e.id !== id),
      }
      setSettings(nextSettings)
      if (kvAvailableRef.current) void saveConfigToCloudflareKV(nextSettings, true)
    },
    [saveConfigToCloudflareKV]
  )

  const toggleGeminiKey = useCallback(
    (id: string) => {
      const prev = settingsRef.current
      const nextSettings: WebAppSettings = {
        ...prev,
        geminiKeyEntries: prev.geminiKeyEntries.map((e) =>
          e.id === id ? { ...e, isEnabled: !e.isEnabled } : e
        ),
      }
      setSettings(nextSettings)
      if (kvAvailableRef.current) void saveConfigToCloudflareKV(nextSettings, true)
    },
    [saveConfigToCloudflareKV]
  )

  // Backup JSON compatible with iPhone V4/V6
  const exportIPhoneBackupJSON = useCallback(() => {
    const payload: IPhoneBackupPayload = {
      exportedAt: new Date().toISOString(),
      cashiers: db.cashiers,
      customers: db.customers,
      customerPhotos: db.customerPhotos,
      handoverBatches: db.handoverBatches,
      orders: db.orders,
      customerPromises: db.customerPromises,
      customerInterests: db.customerInterests,
    }
    const blob = new Blob([JSON.stringify(payload, null, 2)], { type: 'application/json;charset=utf-8' })
    const url = URL.createObjectURL(blob)
    const a = document.createElement('a')
    a.href = url
    a.download = `bhx_shipper_v4_backup_${toLocalDateKey(new Date())}.json`
    a.click()
    URL.revokeObjectURL(url)
    notify('Đã xuất file backup JSON chuẩn iPhone V4/V6!', 'success')
  }, [db, notify])

  const importIPhoneBackupJSON = useCallback(
    (rawText: string) => {
      const parsed = JSON.parse(rawText) as IPhoneBackupPayload
      if (!parsed || typeof parsed !== 'object') {
        throw new Error('File JSON không đúng định dạng backup BHX Shipper.')
      }

      const mergeById = <T extends { id: string }>(existing: T[], incoming: T[] = []): T[] => {
        const map = new Map<string, T>()
        for (const item of existing) map.set(item.id, item)
        for (const item of incoming) {
          if (item && item.id) map.set(item.id, item)
        }
        return Array.from(map.values())
      }

      const importedOrders = Array.isArray(parsed.orders) ? parsed.orders.length : 0
      const importedCustomers = Array.isArray(parsed.customers) ? parsed.customers.length : 0

      setDb((prev) => {
        const cashiers = ensureSafeDepositCashier(mergeById(prev.cashiers, parsed.cashiers))
        const customers = mergeById(prev.customers, parsed.customers)
        const customerPhotos = mergeById(prev.customerPhotos, parsed.customerPhotos)
        const handoverBatches = mergeById(prev.handoverBatches, parsed.handoverBatches).sort(
          (a, b) => Date.parse(b.handoverTime) - Date.parse(a.handoverTime)
        )
        const orders = mergeById(prev.orders, parsed.orders).sort(
          (a, b) => Date.parse(b.deliveryTime) - Date.parse(a.deliveryTime)
        )
        const customerPromises = mergeById(prev.customerPromises, parsed.customerPromises)
        const customerInterests = mergeById(prev.customerInterests, parsed.customerInterests)
        return {
          ...prev,
          cashiers,
          customers,
          customerPhotos,
          handoverBatches,
          orders,
          customerPromises,
          customerInterests,
        }
      })

      notify(`Đã nhập ${importedOrders} đơn hàng & ${importedCustomers} khách hàng từ iPhone backup!`, 'success')
      return { importedOrders, importedCustomers }
    },
    [notify]
  )

  // Supabase actions
  const testSupabase = useCallback(async () => {
    return testSupabaseConnection({ url: settings.supabaseUrl, anonKey: settings.supabaseAnonKey })
  }, [settings.supabaseAnonKey, settings.supabaseUrl])

  const syncTwoWay = useCallback(async () => {
    await triggerSupabaseSyncWithCreds(settings.supabaseUrl, settings.supabaseAnonKey, false)
  }, [settings.supabaseAnonKey, settings.supabaseUrl, triggerSupabaseSyncWithCreds])

  const pullFromCloud = useCallback(async () => {
    if (!settings.supabaseUrl.trim() || !settings.supabaseAnonKey.trim()) {
      notify('Chưa cấu hình Supabase URL / Key.', 'warning')
      return
    }
    setIsSyncing(true)
    try {
      const remoteDb = await pullDatabaseFromSupabase({
        url: settings.supabaseUrl,
        anonKey: settings.supabaseAnonKey,
      })
      setDb(remoteDb)
      setSettings((prev) => ({ ...prev, cloudSyncEnabled: true, lastSyncDate: new Date().toISOString() }))
      notify(
        `Đã tải toàn bộ dữ liệu từ iPhone/Cloud: ${remoteDb.orders.length} đơn & ${remoteDb.customers.length} khách.`,
        'success'
      )
    } catch (err) {
      notify(`Lỗi kéo từ Cloud: ${err instanceof Error ? err.message : String(err)}`, 'error')
    } finally {
      setIsSyncing(false)
    }
  }, [notify, settings.supabaseAnonKey, settings.supabaseUrl])

  const pushToCloud = useCallback(
    async (forceAll = false) => {
      if (!settings.supabaseUrl.trim() || !settings.supabaseAnonKey.trim()) {
        notify('Chưa cấu hình Supabase URL / Key.', 'warning')
        return
      }
      setIsSyncing(true)
      try {
        const { updatedDb, pushedCount, deletedCount } = await pushPendingToSupabase(
          { url: settings.supabaseUrl, anonKey: settings.supabaseAnonKey },
          db,
          forceAll
        )
        setDb(updatedDb)
        setSettings((prev) => ({ ...prev, cloudSyncEnabled: true, lastSyncDate: new Date().toISOString() }))
        notify(`Đã đẩy ${pushedCount} bản ghi & xóa ${deletedCount} bản ghi lên Supabase.`, 'success')
      } catch (err) {
        notify(`Lỗi đẩy lên Cloud: ${err instanceof Error ? err.message : String(err)}`, 'error')
      } finally {
        setIsSyncing(false)
      }
    },
    [db, notify, settings.supabaseAnonKey, settings.supabaseUrl]
  )

  const loadSampleData = useCallback(() => {
    const now = Date.now()
    const isoAgo = (hours: number) => new Date(now - hours * 3600_000).toISOString()
    const c1Id = 'demo_cust_1'
    const c2Id = 'demo_cust_2'
    const c3Id = 'demo_cust_3'
    const cashierThuId = 'demo_cashier_thu'
    const batch1Id = 'demo_batch_1'

    const cashiers: Cashier[] = [
      {
        id: SAFE_DEPOSIT_CASHIER_ID,
        name: SAFE_DEPOSIT_CASHIER_NAME,
        isSafeDeposit: true,
        syncStatus: 'SYNCED',
        createdAt: isoAgo(72),
        updatedAt: isoAgo(72),
      },
      {
        id: cashierThuId,
        name: 'Chị Thư (Ca sáng)',
        isSafeDeposit: false,
        syncStatus: 'PENDING',
        createdAt: isoAgo(72),
        updatedAt: isoAgo(72),
      },
    ]

    const customers: Customer[] = [
      {
        id: c1Id,
        name: 'Chị Lan Hương',
        phone: '0909123456',
        zaloName: 'Lan Hương',
        zaloLink: '',
        hasNoZalo: false,
        address: '128 Lê Lợi, Phường 4, Quận Gò Vấp',
        latitude: 10.8231,
        longitude: 106.6897,
        mapUrl: '',
        note: 'Khách quen hay đặt sữa & rau hữu cơ, thích giao trước 10h.',
        severity: 'green',
        aiWarningSummary: '',
        tags: ['Khách quen', 'Dễ tính'],
        loyaltyBarcode: '8934567890123',
        loyaltyBarcodeFormat: 'CODE128',
        syncStatus: 'PENDING',
        createdAt: isoAgo(96),
        updatedAt: isoAgo(2),
      },
      {
        id: c2Id,
        name: 'Anh Minh Tuấn',
        phone: '0918765432',
        zaloName: 'Minh Tuấn',
        zaloLink: '',
        hasNoZalo: false,
        address: '45/12 Nguyễn Văn Nghi, Hẻm xe hơi',
        latitude: 10.8264,
        longitude: 106.6812,
        mapUrl: '',
        note: 'Nhà có chó nhỏ, gọi trước 5 phút khi tới đầu hẻm.',
        severity: 'amber',
        aiWarningSummary: 'Cần gọi trước 5 phút',
        tags: ['Gọi trước', 'Nhà chó dữ'],
        loyaltyBarcode: '',
        loyaltyBarcodeFormat: 'CODE128',
        syncStatus: 'PENDING',
        createdAt: isoAgo(120),
        updatedAt: isoAgo(5),
      },
      {
        id: c3Id,
        name: 'Cô Ba Tạp Hóa',
        phone: '0987654321',
        zaloName: '',
        zaloLink: '',
        hasNoZalo: false,
        address: '89 Quang Trung, Phường 10',
        latitude: 10.8315,
        longitude: 106.6711,
        mapUrl: '',
        note: 'Hay gửi chuyển khoản cá nhân shipper cuối ngày.',
        severity: 'neutral',
        aiWarningSummary: '',
        tags: ['Hay CK', 'Kiểm hàng kỹ'],
        loyaltyBarcode: '',
        loyaltyBarcodeFormat: 'CODE128',
        syncStatus: 'PENDING',
        createdAt: isoAgo(150),
        updatedAt: isoAgo(1),
      },
    ]

    const handoverBatches: HandoverBatch[] = [
      {
        id: batch1Id,
        cashierId: cashierThuId,
        cashierName: 'Chị Thư (Ca sáng)',
        totalAmount: 315000,
        orderCount: 1,
        collageLocalPath: null,
        collageCloudUrl: null,
        handoverTime: isoAgo(3),
        note: 'Nộp đợt 1 đầu giờ trưa',
        syncStatus: 'PENDING',
        createdAt: isoAgo(3),
        updatedAt: isoAgo(3),
      },
    ]

    const orders: Order[] = [
      {
        id: 'demo_order_1',
        customerId: c1Id,
        customerPhone: '0909123456',
        handoverBatchId: null,
        cashierId: null,
        batchCaptureId: null,
        orderType: 'GIAO_HANG',
        paymentMethod: 'TIEN_MAT',
        status: 'CHO_NOP_TIEN',
        invoiceCode: 'OV214355611103957',
        deliveryCode: '127154490310',
        deliverySlot: '08:00 - 10:00',
        summary: 'Sữa tươi Vinamilk, trứng gà ta, rau cải ngọt',
        deliveryTime: isoAgo(1.5),
        totalAmount: 255000,
        collectAmount: 235000,
        transferAmount: 0,
        pointsUsed: 20000,
        customerNameHint: 'Chị Lan Hương',
        customerPhoneHint: '0909123456',
        customerPhoneLast4: '3456',
        receiverName: '',
        receiverPhone: '',
        deliveryAddress: '128 Lê Lợi, Phường 4, Quận Gò Vấp',
        cashierName: '',
        handoverTime: null,
        localImagePath: null,
        cloudImageUrl: null,
        originalBatchImagePath: null,
        ocrStatus: 'DONE',
        syncStatus: 'PENDING',
        note: 'Khách trừ 20 điểm Quà Tặng VIP (20.000đ)',
        staffCode: 'NV1042',
        customerPaid: true,
        createdAt: isoAgo(1.5),
        updatedAt: isoAgo(1.5),
      },
      {
        id: 'demo_order_2',
        customerId: c3Id,
        customerPhone: '0987654321',
        handoverBatchId: null,
        cashierId: null,
        batchCaptureId: null,
        orderType: 'GIAO_HANG',
        paymentMethod: 'CHUYEN_KHOAN_SHIPPER',
        status: 'CHO_NOP_TIEN',
        invoiceCode: 'OV214355611104102',
        deliveryCode: '127154490488',
        deliverySlot: '10:00 - 12:00',
        summary: 'Thùng mì Hảo Hảo, dầu ăn Simply 2L, nước mắm Nam Ngư',
        deliveryTime: isoAgo(0.8),
        totalAmount: 420000,
        collectAmount: 420000,
        transferAmount: 0,
        pointsUsed: 0,
        customerNameHint: 'Cô Ba Tạp Hóa',
        customerPhoneHint: '0987654321',
        customerPhoneLast4: '4321',
        receiverName: '',
        receiverPhone: '',
        deliveryAddress: '89 Quang Trung, Phường 10',
        cashierName: '',
        handoverTime: null,
        localImagePath: null,
        cloudImageUrl: null,
        originalBatchImagePath: null,
        ocrStatus: 'DONE',
        syncStatus: 'PENDING',
        note: 'Đã CK vào TK cá nhân shipper',
        staffCode: 'NV1042',
        customerPaid: true,
        createdAt: isoAgo(0.8),
        updatedAt: isoAgo(0.8),
      },
      {
        id: 'demo_order_3',
        customerId: c2Id,
        customerPhone: '0918765432',
        handoverBatchId: null,
        cashierId: null,
        batchCaptureId: null,
        orderType: 'GIAO_HANG',
        paymentMethod: 'TIEN_MAT',
        status: 'CHO_NOP_TIEN',
        invoiceCode: 'OV214355611104255',
        deliveryCode: '127154490599',
        deliverySlot: '14:00 - 16:00',
        summary: 'Thịt heo ba rọi, gạo ST25 5kg, dưa hấu',
        deliveryTime: isoAgo(0.3),
        totalAmount: 185000,
        collectAmount: 185000,
        transferAmount: 0,
        pointsUsed: 0,
        customerNameHint: 'Anh Minh Tuấn',
        customerPhoneHint: '0918765432',
        customerPhoneLast4: '5432',
        receiverName: '',
        receiverPhone: '',
        deliveryAddress: '45/12 Nguyễn Văn Nghi, Hẻm xe hơi',
        cashierName: '',
        handoverTime: null,
        localImagePath: null,
        cloudImageUrl: null,
        originalBatchImagePath: null,
        ocrStatus: 'DONE',
        syncStatus: 'PENDING',
        note: 'Hẹn chiều đi làm về gửi tiền',
        staffCode: 'NV1042',
        customerPaid: false,
        createdAt: isoAgo(0.3),
        updatedAt: isoAgo(0.3),
      },
      {
        id: 'demo_order_4',
        customerId: c1Id,
        customerPhone: '0909123456',
        handoverBatchId: batch1Id,
        cashierId: cashierThuId,
        batchCaptureId: null,
        orderType: 'GIAO_HANG',
        paymentMethod: 'TIEN_MAT',
        status: 'DA_GIAO_THU_NGAN',
        invoiceCode: 'OV214355611103810',
        deliveryCode: '127154490105',
        deliverySlot: '08:00 - 10:00',
        summary: 'Nước giặt OMO, giấy vệ sinh, trái cây nhập',
        deliveryTime: isoAgo(4.2),
        totalAmount: 315000,
        collectAmount: 315000,
        transferAmount: 0,
        pointsUsed: 0,
        customerNameHint: 'Chị Lan Hương',
        customerPhoneHint: '0909123456',
        customerPhoneLast4: '3456',
        receiverName: '',
        receiverPhone: '',
        deliveryAddress: '128 Lê Lợi, Phường 4, Quận Gò Vấp',
        cashierName: 'Chị Thư (Ca sáng)',
        handoverTime: isoAgo(3),
        localImagePath: null,
        cloudImageUrl: null,
        originalBatchImagePath: null,
        ocrStatus: 'DONE',
        syncStatus: 'PENDING',
        note: '',
        staffCode: 'NV1042',
        customerPaid: true,
        createdAt: isoAgo(4.2),
        updatedAt: isoAgo(3),
      },
      {
        id: 'demo_order_5',
        customerId: c2Id,
        customerPhone: '0918765432',
        handoverBatchId: null,
        cashierId: null,
        batchCaptureId: null,
        orderType: 'GIAO_HANG',
        paymentMethod: 'CHUYEN_KHOAN_ST',
        status: 'DA_THANH_TOAN_CK',
        invoiceCode: 'OV214355611103701',
        deliveryCode: '127154490011',
        deliverySlot: '16:00 - 18:00',
        summary: 'Tã bỉm, sữa hộp, táo Envy',
        deliveryTime: isoAgo(26),
        totalAmount: 540000,
        collectAmount: 0,
        transferAmount: 540000,
        pointsUsed: 0,
        customerNameHint: 'Anh Minh Tuấn',
        customerPhoneHint: '0918765432',
        customerPhoneLast4: '5432',
        receiverName: '',
        receiverPhone: '',
        deliveryAddress: '45/12 Nguyễn Văn Nghi, Hẻm xe hơi',
        cashierName: '',
        handoverTime: null,
        localImagePath: null,
        cloudImageUrl: null,
        originalBatchImagePath: null,
        ocrStatus: 'DONE',
        syncStatus: 'PENDING',
        note: 'Đã thanh toán Online trên App BHX',
        staffCode: 'NV1042',
        customerPaid: true,
        createdAt: isoAgo(26),
        updatedAt: isoAgo(26),
      },
    ]

    const customerPromises: CustomerPromise[] = [
      {
        id: 'demo_promise_1',
        customerId: c1Id,
        customerPhone: '0909123456',
        orderId: 'demo_order_1',
        kind: 'HEN_CO_HANG',
        itemName: 'Sầu riêng Ri6 hộp tách múi',
        customerNameSnapshot: 'Chị Lan Hương',
        note: 'Khi nào về hàng chín ngon báo Zalo ngay',
        dueDate: new Date(now + 18 * 3600_000).toISOString(),
        isCompleted: false,
        completedAt: null,
        syncStatus: 'PENDING',
        createdAt: isoAgo(2),
        updatedAt: isoAgo(2),
      },
    ]

    const customerInterests: CustomerInterest[] = [
      {
        id: 'demo_interest_1',
        customerId: c1Id,
        customerPhone: '0909123456',
        customerNameSnapshot: 'Chị Lan Hương',
        productName: 'Sữa tươi không đường thùng 48 hộp',
        productKey: makeProductKey('Sữa tươi không đường thùng 48 hộp'),
        note: 'Hay mua mỗi đầu tháng khi giảm giá',
        isHighPriority: true,
        lastContactedAt: null,
        syncStatus: 'PENDING',
        createdAt: isoAgo(10),
        updatedAt: isoAgo(10),
      },
      {
        id: 'demo_interest_2',
        customerId: c3Id,
        customerPhone: '0987654321',
        customerNameSnapshot: 'Cô Ba Tạp Hóa',
        productName: 'Dầu ăn Simply 2L khuyến mãi',
        productKey: makeProductKey('Dầu ăn Simply 2L khuyến mãi'),
        note: 'Lấy từ 3 chai trở lên',
        isHighPriority: false,
        lastContactedAt: null,
        syncStatus: 'PENDING',
        createdAt: isoAgo(15),
        updatedAt: isoAgo(15),
      },
    ]

    setDb({
      cashiers,
      customers,
      customerPhotos: [],
      handoverBatches,
      orders,
      customerPromises,
      customerInterests,
      pendingDeletions: [],
    })
    notify('Đã nạp dữ liệu mẫu để bạn trải nghiệm! Bạn có thể xóa sạch trong Cài đặt bất kỳ lúc nào.', 'success')
  }, [notify])

  const clearAllLocalData = useCallback(() => {
    setDb(createInitialDb())
    setCashCounter(createInitialCashCounter())
    notify('Đã xóa toàn bộ dữ liệu trên trình duyệt (dữ liệu trên Supabase vẫn giữ nguyên).', 'info')
  }, [notify])

  const reconciliation = useMemo(() => computeShiftCashReconciliation(db.orders), [db.orders])

  const pendingSyncCount = useMemo(() => {
    const countPending = <T extends { syncStatus: string }>(arr: T[]) =>
      arr.filter((x) => x.syncStatus !== 'SYNCED').length
    return (
      countPending(db.cashiers) +
      countPending(db.customers) +
      countPending(db.customerPhotos) +
      countPending(db.handoverBatches) +
      countPending(db.orders) +
      countPending(db.customerPromises) +
      countPending(db.customerInterests) +
      db.pendingDeletions.length
    )
  }, [db])

  const value: ShipperStoreValue = {
    db,
    settings,
    cashCounter,
    toasts,
    isSyncing,
    pendingSyncCount,
    reconciliation,
    hasEnvPreconfigured: ENV_PRESET.hasAnyEnv,
    kvAvailable,
    kvLoading,
    kvSavedAt,
    isSavingKv,
    saveConfigToCloudflareKV,
    clearCloudflareKV,
    applyTransferCode,
    notify,
    dismissToast,
    updateSettings,
    toggleTheme,
    setCashCount,
    resetCashCounter,
    addCashier,
    deleteCashier,
    upsertCustomer,
    deleteCustomer,
    findMatchingCustomer,
    getCustomerById,
    resolveOrderCustomerName,
    createOrder,
    updateOrder,
    deleteOrder,
    toggleOrderCustomerPaid,
    markOrdersCustomerPaid,
    cancelOrRestoreOrder,
    handoverOrders,
    deleteHandoverBatch,
    upsertPromise,
    togglePromiseCompleted,
    deletePromise,
    upsertInterest,
    markInterestContacted,
    toggleInterestPriority,
    deleteInterest,
    saveZaloTemplate,
    deleteZaloTemplate,
    moveZaloTemplate,
    resetZaloTemplates,
    saveGeminiKey,
    deleteGeminiKey,
    toggleGeminiKey,
    exportIPhoneBackupJSON,
    importIPhoneBackupJSON,
    testSupabase,
    syncTwoWay,
    pullFromCloud,
    pushToCloud,
    loadSampleData,
    clearAllLocalData,
  }

  return <ShipperStoreContext.Provider value={value}>{children}</ShipperStoreContext.Provider>
}

export function useShipperStore(): ShipperStoreValue {
  const ctx = useContext(ShipperStoreContext)
  if (!ctx) throw new Error('useShipperStore must be used inside ShipperStoreProvider')
  return ctx
}
