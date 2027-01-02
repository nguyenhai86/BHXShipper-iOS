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
  VisualVibe,
  WebAppSettings,
  ZaloQuickTemplate,
} from '../domain'
import {
  DEFAULT_ZALO_TEMPLATES,
  SAFE_DEPOSIT_CASHIER_ID,
  computeShiftCashReconciliation,
  defaultOrderStatus,
  needsCashHandover,
} from '../domain'
import { createUUID, makeProductKey, normalizedVNPhone, phoneLast4, toLocalDateKey, vietnameseNormalized } from '../utils/format'
import { logAppError } from '../services/errorLogger'
import {
  cleanSupabaseKey,
  mergeAdditiveByUpdatedAt,
  normalizeSupabaseUrl,
  pullCustomerPhotosFromSupabase,
  pullDatabaseFromSupabase,
  pullDistanceComplaintOrdersFromSupabase,
  pullOlderOrdersFromSupabase,
  pushPendingToSupabase,
  syncTwoWayWithSupabase,
  testSupabaseConnection,
} from '../services/supabaseSync'
import { consumeSetupCodeFromUrlHash, decodeTransferCode } from '../utils/configTransfer'
import {
  clearCloudflareConfig,
  consumePinFromUrlHash,
  fetchCloudflareConfig,
  getStoredCloudSyncPin,
  saveCloudflareConfig,
  setStoredCloudSyncPin,
} from '../services/cloudConfig'
import {
  CASH_COUNTER_STORAGE_KEY,
  DB_STORAGE_KEY,
  ENV_PRESET,
  SETTINGS_STORAGE_KEY,
  createInitialCashCounter,
  createInitialDb,
  ensureSafeDepositCashier,
  loadSettingsWithEnvFallback,
  safeLoad,
} from './storage'
import type { CashCounterState } from './storage'
import { createSampleShipperDatabase } from './sampleData'

export type { CashCounterState }

export interface ToastMessage {
  id: string
  tone: 'success' | 'error' | 'info' | 'warning'
  text: string
}

interface ShipperStoreValue {
  db: ShipperDatabase
  settings: WebAppSettings
  activeVibe: VisualVibe
  liteMode: boolean
  cashCounter: CashCounterState
  isSyncing: boolean
  isLoadingOlderOrders: boolean
  hasMoreOlderOrdersOnCloud: boolean
  loadingPhotoCustomerId: string | null
  pendingSyncCount: number
  reconciliation: ShiftCashReconciliation
  hasEnvPreconfigured: boolean
  kvAvailable: boolean
  kvLocked: boolean
  cloudSyncPin: string
  kvLoading: boolean
  kvSavedAt: string | null
  isSavingKv: boolean

  unlockCloudflareKV: (pin: string) => Promise<boolean>
  saveConfigToCloudflareKV: (overrideSettings?: WebAppSettings, silent?: boolean) => Promise<boolean>
  clearCloudflareKV: () => Promise<boolean>
  applyTransferCode: (rawCode: string) => Promise<boolean>
  notify: (text: string, tone?: ToastMessage['tone']) => void
  dismissToast: (id: string) => void

  // Settings
  updateSettings: (patch: Partial<WebAppSettings>) => void
  toggleTheme: () => void
  setVibe: (vibe: VisualVibe) => void
  cycleVibe: () => void
  toggleLiteMode: () => void
  setCashCount: (denomination: number, count: number) => void
  resetCashCounter: () => void

  // Cashiers
  addCashier: (name: string) => Cashier | null
  toggleCashierActive: (id: string, isActive: boolean) => void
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
  toggleOrderDistanceComplaint: (id: string) => void
  markDistanceComplaintsResolved: (ids: string[], resolved: boolean) => void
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
  loadOlderOrdersFromCloud: (limit?: number) => Promise<void>
  loadComplaintsHistoryFromCloud: (force?: boolean) => Promise<void>
  fetchCustomerPhotosOnDemand: (customerId: string, customerPhone?: string | null, force?: boolean) => Promise<void>
  loadSampleData: () => void
  clearAllLocalData: () => void
}

interface ToastContextValue {
  toasts: ToastMessage[]
  dismissToast: (id: string) => void
}

/** Dấu vân tay siêu nhanh (<0.2ms) giúp Auto-Sync ngầm bỏ qua re-render & bỏ qua ghi localStorage nếu không có dòng nào thay đổi */
function computeDbSyncSignature(db: ShipperDatabase): string {
  const summarize = <T extends { id: string; updatedAt: string; syncStatus: string }>(arr: T[]): string => {
    let maxTs = 0
    let pending = 0
    for (let i = 0; i < arr.length; i++) {
      const it = arr[i]
      const ts = Date.parse(it.updatedAt) || 0
      if (ts > maxTs) maxTs = ts
      if (it.syncStatus !== 'SYNCED') pending++
    }
    return `${arr.length}:${maxTs}:${pending}:${arr[0]?.id || ''}`
  }
  let collectSum = 0
  let complaintFlags = 0
  for (let i = 0; i < db.orders.length; i++) {
    const o = db.orders[i]
    collectSum += o.collectAmount
    if (o.needsDistanceComplaint) complaintFlags += o.distanceComplaintResolved ? 2 : 1
  }
  return [
    summarize(db.cashiers),
    summarize(db.customers),
    summarize(db.customerPhotos),
    summarize(db.handoverBatches),
    summarize(db.orders),
    summarize(db.customerPromises),
    summarize(db.customerInterests),
    String(db.pendingDeletions.length),
    String(collectSum),
    String(complaintFlags),
  ].join('|')
}

const ShipperStoreContext = createContext<ShipperStoreValue | null>(null)
const ToastContext = createContext<ToastContextValue | null>(null)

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
  const [isLoadingOlderOrders, setIsLoadingOlderOrders] = useState(false)
  const [hasMoreOlderOrdersOnCloud, setHasMoreOlderOrdersOnCloud] = useState(true)
  const [loadingPhotoCustomerId, setLoadingPhotoCustomerId] = useState<string | null>(null)
  const [kvAvailable, setKvAvailable] = useState(false)
  const [kvLocked, setKvLocked] = useState(false)
  const [cloudSyncPin, setCloudSyncPin] = useState<string>(() => getStoredCloudSyncPin())
  const [kvLoading, setKvLoading] = useState(true)
  const [kvSavedAt, setKvSavedAt] = useState<string | null>(null)
  const [isSavingKv, setIsSavingKv] = useState(false)

  const dbRef = useRef(db)
  dbRef.current = db
  const settingsRef = useRef(settings)
  settingsRef.current = settings
  const kvAvailableRef = useRef(kvAvailable)
  kvAvailableRef.current = kvAvailable
  const kvLockedRef = useRef(kvLocked)
  kvLockedRef.current = kvLocked
  const bootSyncedRef = useRef(false)
  const isSyncingRef = useRef(false)
  const isLoadingOlderRef = useRef(false)
  const lastAutoSyncMsRef = useRef(0)
  const deltaCursorByUrlRef = useRef<Record<string, string>>({})
  const oldestLoadedOrderIsoRef = useRef<string | null>(null)
  const loadedPhotoCustomerIdsRef = useRef<Set<string>>(new Set())
  const loadedComplaintsHistoryRef = useRef(false)

  const hasMountedDbRef = useRef(false)
  const dbDirtyRef = useRef(false)
  const dbPersistTimerRef = useRef<number | null>(null)

  useEffect(() => {
    const flushDbNow = () => {
      if (!dbDirtyRef.current) return
      dbDirtyRef.current = false
      if (dbPersistTimerRef.current !== null) {
        window.clearTimeout(dbPersistTimerRef.current)
        dbPersistTimerRef.current = null
      }
      try {
        localStorage.setItem(DB_STORAGE_KEY, JSON.stringify(dbRef.current))
      } catch {
        // ignore quota error
      }
    }
    const onVisibility = () => {
      if (document.visibilityState === 'hidden') flushDbNow()
    }
    window.addEventListener('pagehide', flushDbNow)
    window.addEventListener('beforeunload', flushDbNow)
    document.addEventListener('visibilitychange', onVisibility)
    return () => {
      flushDbNow()
      window.removeEventListener('pagehide', flushDbNow)
      window.removeEventListener('beforeunload', flushDbNow)
      document.removeEventListener('visibilitychange', onVisibility)
    }
  }, [])

  useEffect(() => {
    if (!hasMountedDbRef.current) {
      hasMountedDbRef.current = true
      return
    }
    dbDirtyRef.current = true
    if (dbPersistTimerRef.current !== null) {
      window.clearTimeout(dbPersistTimerRef.current)
    }
    dbPersistTimerRef.current = window.setTimeout(() => {
      dbPersistTimerRef.current = null
      if (!dbDirtyRef.current) return
      dbDirtyRef.current = false
      try {
        localStorage.setItem(DB_STORAGE_KEY, JSON.stringify(dbRef.current))
      } catch {
        // ignore quota error
      }
    }, 350)
  }, [db])

  const activeVibe: VisualVibe = settings.vibe ?? 'aurora'
  const liteMode = Boolean(settings.liteMode)

  useEffect(() => {
    try {
      localStorage.setItem(SETTINGS_STORAGE_KEY, JSON.stringify(settings))
    } catch {
      // ignore
    }
    const effectiveTheme = activeVibe === 'aurora' ? 'light' : 'dark'
    document.documentElement.setAttribute('data-theme', effectiveTheme)
    document.documentElement.setAttribute('data-vibe', activeVibe)
    document.documentElement.setAttribute('data-lite', liteMode ? 'true' : 'false')
  }, [activeVibe, liteMode, settings])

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
    if (tone === 'error') {
      const lower = text.toLowerCase()
      const category = lower.includes('supabase') || lower.includes('cloud') || lower.includes('đồng bộ') || lower.includes('kv')
        ? 'SYNC'
        : lower.includes('gemini') || lower.includes('chatgpt') || lower.includes('ai ') || lower.includes('api key')
          ? 'AI'
          : lower.includes('json') || lower.includes('backup') || lower.includes('sao lưu')
            ? 'BACKUP'
            : lower.includes('mạng') || lower.includes('fetch') || lower.includes('timeout')
              ? 'NETWORK'
              : 'UI'
      logAppError({
        level: 'ERROR',
        category,
        source: 'AppStore.notify',
        message: text,
      })
    }
    const id = createUUID()
    setToasts((prev) => [...prev.slice(-3), { id, tone, text }])
    window.setTimeout(() => {
      setToasts((prev) => prev.filter((t) => t.id !== id))
    }, 4500)
  }, [])

  const saveConfigToCloudflareKV = useCallback(
    async (overrideSettings?: WebAppSettings, silent = false): Promise<boolean> => {
      if (silent && kvLockedRef.current) return false
      const target = overrideSettings || settingsRef.current
      setIsSavingKv(true)
      try {
        const res = await saveCloudflareConfig(target)
        if (res.ok) {
          setKvLocked(false)
          kvLockedRef.current = false
          if (res.updatedAt) setKvSavedAt(res.updatedAt)
          if (!silent) {
            notify(
              'Đã lưu toàn bộ Key & Mẫu Zalo lên Cloudflare! Từ sau mở máy khác chỉ cần nhập PIN 1 lần là tự nạp hết.',
              'success'
            )
          }
          return true
        }
        if (res.locked) {
          setKvLocked(true)
          kvLockedRef.current = true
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
      if (res.locked) {
        setKvLocked(true)
        kvLockedRef.current = true
      }
      notify(`Không xóa được Cloudflare KV: ${res.message || 'Lỗi'}`, 'error')
      return false
    } finally {
      setIsSavingKv(false)
    }
  }, [notify])

  const triggerSupabaseSyncWithCreds = useCallback(
    async (supabaseUrl: string, supabaseAnonKey: string, silentIfEmpty = true, silentSuccess = false) => {
      const url = normalizeSupabaseUrl(supabaseUrl)
      const key = cleanSupabaseKey(supabaseAnonKey)
      if (!url || !key) {
        if (!silentIfEmpty) {
          notify('Vui lòng nhập Supabase URL và Key trong Cài đặt trước khi đồng bộ.', 'warning')
        }
        return
      }
      if (isSyncingRef.current) return
      isSyncingRef.current = true
      if (!silentSuccess) {
        setIsSyncing(true)
      }
      try {
        const beforeSig = computeDbSyncSignature(dbRef.current)
        const syncStartedIso = new Date().toISOString()
        const deltaSinceIso = deltaCursorByUrlRef.current[url] || null
        const { mergedDb, report } = await syncTwoWayWithSupabase(
          { url, anonKey: key },
          dbRef.current,
          { deltaSinceIso, recentOrdersDays: 7, includeAllHistory: false }
        )
        deltaCursorByUrlRef.current[url] = syncStartedIso
        lastAutoSyncMsRef.current = Date.now()
        const afterSig = computeDbSyncSignature(mergedDb)
        const hasChanges = report.pushedCount > 0 || report.deletedCount > 0 || beforeSig !== afterSig

        // Khi chạy Auto-Sync ngầm định kỳ mà không có dữ liệu nào thay đổi -> 0 re-render, 0 ghi localStorage!
        if (hasChanges || !silentSuccess) {
          if (hasChanges) {
            setDb(mergedDb)
          }
          setSettings((prev) => ({
            ...prev,
            supabaseUrl: url,
            supabaseAnonKey: key,
            cloudSyncEnabled: true,
            lastSyncDate: syncStartedIso,
          }))
        }
        if (!silentSuccess) {
          notify(report.message, 'success')
        }
      } catch (err) {
        if (!silentSuccess) {
          notify(`Lỗi đồng bộ Supabase: ${err instanceof Error ? err.message : String(err)}`, 'error')
        }
      } finally {
        isSyncingRef.current = false
        if (!silentSuccess) {
          setIsSyncing(false)
        }
      }
    },
    [notify]
  )

  const unlockCloudflareKV = useCallback(
    async (rawPin: string): Promise<boolean> => {
      const cleanPin = (rawPin || '').trim()
      if (!cleanPin) {
        notify('Vui lòng nhập mã PIN đồng bộ.', 'warning')
        return false
      }
      setIsSavingKv(true)
      try {
        const kvRes = await fetchCloudflareConfig(cleanPin)
        setKvAvailable(kvRes.available)
        kvAvailableRef.current = kvRes.available

        if (kvRes.locked) {
          setKvLocked(true)
          kvLockedRef.current = true
          notify('Mã PIN không đúng — không thể mở khóa kho cấu hình Cloudflare!', 'error')
          return false
        }

        setStoredCloudSyncPin(cleanPin)
        setCloudSyncPin(cleanPin)
        setKvLocked(false)
        kvLockedRef.current = false
        if (kvRes.updatedAt) setKvSavedAt(kvRes.updatedAt)

        if (kvRes.available && kvRes.exists && kvRes.config) {
          const mergedFromKv: WebAppSettings = {
            ...settingsRef.current,
            ...kvRes.config,
          }
          setSettings(mergedFromKv)
          notify(
            `Đã mở khóa PIN & nạp ${mergedFromKv.geminiKeyEntries.length} AI Key, Supabase và ${mergedFromKv.zaloTemplates.length} mẫu Zalo!`,
            'success'
          )
          if (mergedFromKv.supabaseUrl && mergedFromKv.supabaseAnonKey) {
            await triggerSupabaseSyncWithCreds(mergedFromKv.supabaseUrl, mergedFromKv.supabaseAnonKey, true)
          }
        } else {
          notify('Đã mở khóa mã PIN đồng bộ Cloudflare!', 'success')
        }
        return true
      } finally {
        setIsSavingKv(false)
      }
    },
    [notify, triggerSupabaseSyncWithCreds]
  )

  // Khi mở web trên BẤT KỲ máy nào:
  // 1. Kiểm tra #pin=... (nếu mở bằng Link Bookmark riêng) và Link 1 chạm (#setup=BHXCFG...)
  // 2. Tự động nạp cấu hình từ Cloudflare KV (/api/cloud-config) nếu trình duyệt đã lưu mã PIN
  // 3. Tự động kéo đơn hàng 7 ngày gần đây từ Supabase ngay lập tức
  useEffect(() => {
    if (bootSyncedRef.current) return
    bootSyncedRef.current = true
    void (async () => {
      try {
        const pinFromHash = consumePinFromUrlHash()
        if (pinFromHash) {
          setCloudSyncPin(pinFromHash)
        }
        const [fromHash, kvRes] = await Promise.all([
          consumeSetupCodeFromUrlHash(),
          fetchCloudflareConfig(pinFromHash || undefined),
        ])

        setKvAvailable(kvRes.available)
        kvAvailableRef.current = kvRes.available
        setKvLocked(Boolean(kvRes.locked))
        kvLockedRef.current = Boolean(kvRes.locked)
        if (kvRes.updatedAt) setKvSavedAt(kvRes.updatedAt)

        if (fromHash) {
          const mergedFromHash: WebAppSettings = { ...settingsRef.current, ...fromHash }
          setSettings(mergedFromHash)
          notify('Đã tự động nạp toàn bộ Key & Mẫu Zalo từ Link 1 chạm!', 'success')
          if (kvRes.available && !kvRes.locked) {
            await saveConfigToCloudflareKV(mergedFromHash, true)
          }
          if (mergedFromHash.supabaseUrl && mergedFromHash.supabaseAnonKey) {
            await triggerSupabaseSyncWithCreds(mergedFromHash.supabaseUrl, mergedFromHash.supabaseAnonKey, true)
          }
          return
        }

        if (kvRes.available && !kvRes.locked && kvRes.exists && kvRes.config) {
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

  const setVibe = useCallback((vibe: VisualVibe) => {
    setSettings((prev) => ({
      ...prev,
      vibe,
      theme: vibe === 'aurora' ? 'light' : 'dark',
    }))
  }, [])

  const cycleVibe = useCallback(() => {
    setSettings((prev) => {
      const cur: VisualVibe = prev.vibe ?? 'aurora'
      const next: VisualVibe = cur === 'aurora' ? 'cyber' : cur === 'cyber' ? 'hyper' : 'aurora'
      return {
        ...prev,
        vibe: next,
        theme: next === 'aurora' ? 'light' : 'dark',
      }
    })
  }, [])

  const toggleLiteMode = useCallback(() => {
    setSettings((prev) => {
      const next = !prev.liteMode
      return { ...prev, liteMode: next }
    })
  }, [])

  const toggleTheme = useCallback(() => {
    setSettings((prev) => {
      const isCurrentlyLight = (prev.vibe ?? 'aurora') === 'aurora'
      const nextVibe: VisualVibe = isCurrentlyLight ? 'cyber' : 'aurora'
      return {
        ...prev,
        vibe: nextVibe,
        theme: nextVibe === 'aurora' ? 'light' : 'dark',
      }
    })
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
      const existing = db.cashiers.find((c) => vietnameseNormalized(c.name) === vietnameseNormalized(name))
      if (existing) {
        if (!existing.isSafeDeposit && existing.isActive === false) {
          const now = new Date().toISOString()
          const restored: Cashier = { ...existing, isActive: true, syncStatus: 'PENDING', updatedAt: now }
          setDb((prev) => ({
            ...prev,
            cashiers: prev.cashiers.map((c) => (c.id === existing.id ? restored : c)),
          }))
          notify(`Đã khôi phục thu ngân "${existing.name}" về Đang làm việc.`, 'success')
          return restored
        }
        notify(`Thu ngân "${name}" đã tồn tại.`, 'warning')
        return null
      }
      const now = new Date().toISOString()
      const created: Cashier = {
        id: createUUID(),
        name,
        isSafeDeposit: false,
        isActive: true,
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

  const toggleCashierActive = useCallback(
    (id: string, isActive: boolean) => {
      if (id === SAFE_DEPOSIT_CASHIER_ID) {
        notify('Không thể ẩn mục mặc định "Đưa két".', 'warning')
        return
      }
      const target = dbRef.current.cashiers.find((c) => c.id === id)
      if (!target) return
      const now = new Date().toISOString()
      setDb((prev) => ({
        ...prev,
        cashiers: prev.cashiers.map((c) =>
          c.id === id ? { ...c, isActive, syncStatus: 'PENDING', updatedAt: now } : c
        ),
      }))
      notify(
        isActive
          ? `Đã khôi phục "${target.name}" vào danh sách Đang làm việc.`
          : `Đã chuyển "${target.name}" sang Đã nghỉ (vẫn giữ nguyên 100% lịch sử nộp tiền cũ).`,
        isActive ? 'success' : 'info'
      )
    },
    [notify]
  )

  const deleteCashier = useCallback(
    (id: string) => {
      if (id === SAFE_DEPOSIT_CASHIER_ID) {
        notify('Không thể xóa mục mặc định "Đưa két".', 'warning')
        return
      }
      const hasBatches = dbRef.current.handoverBatches.some((b) => b.cashierId === id)
      if (hasBatches) {
        notify('Thu ngân này đã có lịch sử nộp tiền — hãy bấm "Nghỉ việc" để ẩn khỏi bảng chọn mà vẫn giữ sổ cũ!', 'warning')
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

  // Customers — chỉ mục O(1) theo ID và SĐT chuẩn hóa giúp render bảng & khớp hóa đơn siêu nhanh
  const { customersById, customersByPhone } = useMemo(() => {
    const byId = new Map<string, Customer>()
    const byPhone = new Map<string, Customer>()
    for (const c of db.customers) {
      byId.set(c.id, c)
      const p = normalizedVNPhone(c.phone)
      if (p.length >= 9 && !byPhone.has(p)) {
        byPhone.set(p, c)
      }
    }
    return { customersById: byId, customersByPhone: byPhone }
  }, [db.customers])

  const getCustomerById = useCallback(
    (id: string | null) => {
      if (!id) return null
      return customersById.get(id) ?? null
    },
    [customersById]
  )

  const findMatchingCustomer = useCallback(
    (phone?: string, last4?: string, nameHint?: string): Customer | null => {
      const cleanPhone = normalizedVNPhone(phone || '')
      if (cleanPhone.length >= 9) {
        const byPhone = customersByPhone.get(cleanPhone)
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
        // Cấp độ 4: Cứu lỗi sọc trắng đầu in nhiệt lệch đúng 1 chữ số trong 4 số cuối (VD ***7661 -> ***7561) khi trùng tên duy nhất
        if (cleanLast4.length === 4 && normHint.length >= 2) {
          const streakMatches = db.customers.filter((c) => {
            const c4 = phoneLast4(c.phone)
            if (c4.length !== 4) return false
            const normC = vietnameseNormalized(c.name)
            if (!normC.includes(normHint) && !normHint.includes(normC)) return false
            let diffs = 0
            for (let i = 0; i < 4; i++) {
              if (c4[i] !== cleanLast4[i]) diffs++
            }
            return diffs === 1
          })
          if (streakMatches.length === 1) return streakMatches[0]
        }
        if (normHint.length >= 3) {
          const byName = db.customers.find((c) => vietnameseNormalized(c.name) === normHint)
          if (byName) return byName
        }
      }
      return null
    },
    [customersByPhone, db.customers]
  )

  const resolveOrderCustomerName = useCallback(
    (order: Order): string => {
      const linked = order.customerId ? customersById.get(order.customerId) : undefined
      if (linked?.name.trim()) return linked.name.trim()
      if (order.customerNameHint.trim()) return order.customerNameHint.trim()
      if (order.receiverName.trim()) return order.receiverName.trim()
      if (order.customerPhoneLast4) return `Khách ***${order.customerPhoneLast4}`
      return 'Khách lẻ'
    },
    [customersById]
  )

  const upsertCustomer = useCallback(
    (input: Partial<Customer> & { name: string }): Customer => {
      const now = new Date().toISOString()
      const cleanPhone = normalizedVNPhone(input.phone || '')
      const existing =
        (input.id ? customersById.get(input.id) : undefined) ||
        (cleanPhone ? customersByPhone.get(cleanPhone) : undefined) ||
        null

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
    [customersById, customersByPhone]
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
      needsDistanceComplaint: Boolean(input.needsDistanceComplaint),
      systemDistanceKm: input.systemDistanceKm ?? null,
      actualDistanceKm: input.actualDistanceKm ?? null,
      distanceComplaintNote: input.distanceComplaintNote || '',
      distanceComplaintResolved: Boolean(input.distanceComplaintResolved),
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

  const toggleOrderDistanceComplaint = useCallback(
    (id: string) => {
      const now = new Date().toISOString()
      let nextFlag = false
      setDb((prev) => ({
        ...prev,
        orders: prev.orders.map((o) => {
          if (o.id !== id) return o
          nextFlag = !o.needsDistanceComplaint
          return {
            ...o,
            needsDistanceComplaint: nextFlag,
            distanceComplaintResolved: nextFlag ? Boolean(o.distanceComplaintResolved) : false,
            syncStatus: 'PENDING',
            updatedAt: now,
          }
        }),
      }))
      notify(
        nextFlag ? 'Đã tích phản ánh lệch km cuối tháng!' : 'Đã bỏ tích phản ánh lệch km.',
        nextFlag ? 'warning' : 'info'
      )
    },
    [notify]
  )

  const markDistanceComplaintsResolved = useCallback(
    (ids: string[], resolved: boolean) => {
      const idSet = new Set(ids)
      const now = new Date().toISOString()
      setDb((prev) => ({
        ...prev,
        orders: prev.orders.map((o) =>
          idSet.has(o.id) ? { ...o, distanceComplaintResolved: resolved, syncStatus: 'PENDING', updatedAt: now } : o
        ),
      }))
      notify(
        resolved ? `Đã đánh dấu ${ids.length} đơn đã phản ánh xong!` : 'Đã mở lại trạng thái chờ phản ánh.',
        'success'
      )
    },
    [notify]
  )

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
    const url = normalizeSupabaseUrl(settings.supabaseUrl)
    const key = cleanSupabaseKey(settings.supabaseAnonKey)
    if (!url || !key) {
      notify('Chưa cấu hình Supabase URL / Key.', 'warning')
      return
    }
    setIsSyncing(true)
    try {
      const pullStartedIso = new Date().toISOString()
      const remoteDb = await pullDatabaseFromSupabase(
        { url, anonKey: key },
        { recentOrdersDays: 7, includeAllHistory: false }
      )
      deltaCursorByUrlRef.current[url] = pullStartedIso
      setHasMoreOlderOrdersOnCloud(true)
      oldestLoadedOrderIsoRef.current = null
      setDb((prev) => ({
        ...remoteDb,
        // Giữ lại ảnh nhà đã tải theo yêu cầu và các đơn cũ hơn 7 ngày đã tải trước đó
        customerPhotos: prev.customerPhotos,
        orders: mergeAdditiveByUpdatedAt(prev.orders, remoteDb.orders).sort(
          (a, b) => Date.parse(b.deliveryTime) - Date.parse(a.deliveryTime)
        ),
        handoverBatches: mergeAdditiveByUpdatedAt(prev.handoverBatches, remoteDb.handoverBatches).sort(
          (a, b) => Date.parse(b.handoverTime) - Date.parse(a.handoverTime)
        ),
      }))
      setSettings((prev) => ({ ...prev, cloudSyncEnabled: true, lastSyncDate: pullStartedIso }))
      notify(
        `Đã tải dữ liệu 7 ngày gần đây từ Cloud: ${remoteDb.orders.length} đơn & ${remoteDb.customers.length} khách.`,
        'success'
      )
    } catch (err) {
      notify(`Lỗi kéo từ Cloud: ${err instanceof Error ? err.message : String(err)}`, 'error')
    } finally {
      setIsSyncing(false)
    }
  }, [notify, settings.supabaseAnonKey, settings.supabaseUrl])

  const loadOlderOrdersFromCloud = useCallback(
    async (limit = 80) => {
      const url = normalizeSupabaseUrl(settingsRef.current.supabaseUrl)
      const key = cleanSupabaseKey(settingsRef.current.supabaseAnonKey)
      if (!url || !key) {
        notify('Chưa cấu hình Supabase URL / Key.', 'warning')
        return
      }
      if (isLoadingOlderRef.current) return
      isLoadingOlderRef.current = true
      setIsLoadingOlderOrders(true)
      try {
        const sevenDaysStart = new Date()
        sevenDaysStart.setHours(0, 0, 0, 0)
        sevenDaysStart.setDate(sevenDaysStart.getDate() - 6)
        const existingOldestMs = dbRef.current.orders.reduce((min, o) => {
          const ts = Date.parse(o.deliveryTime)
          return Number.isFinite(ts) && ts < min ? ts : min
        }, sevenDaysStart.getTime())
        const cursorIso =
          oldestLoadedOrderIsoRef.current || new Date(Math.min(sevenDaysStart.getTime(), existingOldestMs)).toISOString()

        const res = await pullOlderOrdersFromSupabase({ url, anonKey: key }, cursorIso, limit)
        setHasMoreOlderOrdersOnCloud(res.hasMore)
        if (res.oldestIso) {
          oldestLoadedOrderIsoRef.current = res.oldestIso
        }
        if (res.orders.length > 0) {
          const beforeCount = dbRef.current.orders.length
          setDb((prev) => ({
            ...prev,
            orders: mergeAdditiveByUpdatedAt(prev.orders, res.orders).sort(
              (a, b) => Date.parse(b.deliveryTime) - Date.parse(a.deliveryTime)
            ),
            handoverBatches:
              res.batches.length > 0
                ? mergeAdditiveByUpdatedAt(prev.handoverBatches, res.batches).sort(
                    (a, b) => Date.parse(b.handoverTime) - Date.parse(a.handoverTime)
                  )
                : prev.handoverBatches,
          }))
          const added = Math.max(0, res.orders.length - Math.max(0, beforeCount - dbRef.current.orders.length))
          notify(`Đã tải thêm ${added || res.orders.length} đơn cũ hơn từ Cloud!`, 'success')
        } else {
          setHasMoreOlderOrdersOnCloud(false)
          notify('Đã tải hết toàn bộ lịch sử đơn cũ trên Cloud.', 'info')
        }
      } catch (err) {
        notify(`Lỗi tải thêm đơn cũ: ${err instanceof Error ? err.message : String(err)}`, 'error')
      } finally {
        isLoadingOlderRef.current = false
        setIsLoadingOlderOrders(false)
      }
    },
    [notify]
  )

  const loadComplaintsHistoryFromCloud = useCallback(async (force = false) => {
    const url = normalizeSupabaseUrl(settingsRef.current.supabaseUrl)
    const key = cleanSupabaseKey(settingsRef.current.supabaseAnonKey)
    if (!url || !key) return
    if (loadedComplaintsHistoryRef.current && !force) return
    try {
      const flaggedOrders = await pullDistanceComplaintOrdersFromSupabase({ url, anonKey: key })
      loadedComplaintsHistoryRef.current = true
      if (flaggedOrders.length > 0) {
        setDb((prev) => ({
          ...prev,
          orders: mergeAdditiveByUpdatedAt(prev.orders, flaggedOrders).sort(
            (a, b) => Date.parse(b.deliveryTime) - Date.parse(a.deliveryTime)
          ),
        }))
      }
    } catch {
      // ignore silent history load failure
    }
  }, [])

  const fetchCustomerPhotosOnDemand = useCallback(
    async (customerId: string, customerPhone?: string | null, force = false) => {
      const url = normalizeSupabaseUrl(settingsRef.current.supabaseUrl)
      const key = cleanSupabaseKey(settingsRef.current.supabaseAnonKey)
      if (!url || !key || !customerId) return
      if (loadedPhotoCustomerIdsRef.current.has(customerId) && !force) return
      setLoadingPhotoCustomerId(customerId)
      try {
        const remotePhotos = await pullCustomerPhotosFromSupabase({ url, anonKey: key }, customerId, customerPhone)
        loadedPhotoCustomerIdsRef.current.add(customerId)
        if (remotePhotos.length > 0) {
          setDb((prev) => ({
            ...prev,
            customerPhotos: mergeAdditiveByUpdatedAt(prev.customerPhotos, remotePhotos),
          }))
        }
      } catch {
        // ignore transient network failure
      } finally {
        setLoadingPhotoCustomerId((cur) => (cur === customerId ? null : cur))
      }
    },
    []
  )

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
    setDb(createSampleShipperDatabase())
    notify('Đã nạp dữ liệu mẫu để bạn trải nghiệm! Bạn có thể xóa sạch trong Cài đặt bất kỳ lúc nào.', 'success')
  }, [notify])
  const clearAllLocalData = useCallback(() => {
    setDb(createInitialDb())
    setCashCounter(createInitialCashCounter())
    deltaCursorByUrlRef.current = {}
    oldestLoadedOrderIsoRef.current = null
    loadedPhotoCustomerIdsRef.current.clear()
    loadedComplaintsHistoryRef.current = false
    setHasMoreOlderOrdersOnCloud(true)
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

  // Auto-Sync 1: Tự động đẩy ngầm lên Supabase 2.5s sau khi có thay đổi cục bộ trên Web Laptop
  useEffect(() => {
    if (pendingSyncCount <= 0) return
    const cur = settingsRef.current
    if (!cur.supabaseUrl.trim() || !cur.supabaseAnonKey.trim()) return
    const timer = window.setTimeout(() => {
      if (typeof navigator !== 'undefined' && !navigator.onLine) return
      const latest = settingsRef.current
      if (!latest.supabaseUrl.trim() || !latest.supabaseAnonKey.trim()) return
      void triggerSupabaseSyncWithCreds(latest.supabaseUrl, latest.supabaseAnonKey, true, true)
    }, 2500)
    return () => window.clearTimeout(timer)
  }, [pendingSyncCount, triggerSupabaseSyncWithCreds])

  // Auto-Sync 2 & 3: Tự đồng bộ ngầm (Delta Sync siêu nhẹ!) mỗi khi quay lại tab / có mạng trở lại / định kỳ mỗi 50 giây
  useEffect(() => {
    const maybeSilentPull = (minGapMs: number) => {
      if (typeof document !== 'undefined' && document.visibilityState !== 'visible') return
      if (typeof navigator !== 'undefined' && !navigator.onLine) return
      const cur = settingsRef.current
      if (!cur.supabaseUrl.trim() || !cur.supabaseAnonKey.trim()) return
      if (Date.now() - lastAutoSyncMsRef.current < minGapMs) return
      void triggerSupabaseSyncWithCreds(cur.supabaseUrl, cur.supabaseAnonKey, true, true)
    }

    const onFocusOrVisible = () => maybeSilentPull(15_000)
    const onOnline = () => maybeSilentPull(3_000)

    window.addEventListener('focus', onFocusOrVisible)
    document.addEventListener('visibilitychange', onFocusOrVisible)
    window.addEventListener('online', onOnline)

    const intervalId = window.setInterval(() => {
      maybeSilentPull(48_000)
    }, 50_000)

    return () => {
      window.removeEventListener('focus', onFocusOrVisible)
      document.removeEventListener('visibilitychange', onFocusOrVisible)
      window.removeEventListener('online', onOnline)
      window.clearInterval(intervalId)
    }
  }, [triggerSupabaseSyncWithCreds])

  const value: ShipperStoreValue = useMemo(
    () => ({
      db,
      settings,
      activeVibe,
      liteMode,
      cashCounter,
      isSyncing,
      isLoadingOlderOrders,
      hasMoreOlderOrdersOnCloud,
      loadingPhotoCustomerId,
      pendingSyncCount,
      reconciliation,
      hasEnvPreconfigured: ENV_PRESET.hasAnyEnv,
      kvAvailable,
      kvLocked,
      cloudSyncPin,
      kvLoading,
      kvSavedAt,
      isSavingKv,
      unlockCloudflareKV,
      saveConfigToCloudflareKV,
      clearCloudflareKV,
      applyTransferCode,
      notify,
      dismissToast,
      updateSettings,
      toggleTheme,
      setVibe,
      cycleVibe,
      toggleLiteMode,
      setCashCount,
      resetCashCounter,
      addCashier,
      toggleCashierActive,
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
      toggleOrderDistanceComplaint,
      markDistanceComplaintsResolved,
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
      loadOlderOrdersFromCloud,
      loadComplaintsHistoryFromCloud,
      fetchCustomerPhotosOnDemand,
      loadSampleData,
      clearAllLocalData,
    }),
    [
      activeVibe,
      addCashier,
      applyTransferCode,
      cancelOrRestoreOrder,
      cashCounter,
      clearAllLocalData,
      clearCloudflareKV,
      cloudSyncPin,
      createOrder,
      cycleVibe,
      db,
      deleteCashier,
      deleteCustomer,
      deleteGeminiKey,
      deleteHandoverBatch,
      deleteInterest,
      deleteOrder,
      deletePromise,
      deleteZaloTemplate,
      dismissToast,
      exportIPhoneBackupJSON,
      fetchCustomerPhotosOnDemand,
      findMatchingCustomer,
      getCustomerById,
      handoverOrders,
      hasMoreOlderOrdersOnCloud,
      importIPhoneBackupJSON,
      isLoadingOlderOrders,
      isSavingKv,
      isSyncing,
      kvAvailable,
      kvLoading,
      kvLocked,
      kvSavedAt,
      liteMode,
      loadComplaintsHistoryFromCloud,
      loadOlderOrdersFromCloud,
      loadSampleData,
      loadingPhotoCustomerId,
      markDistanceComplaintsResolved,
      markInterestContacted,
      markOrdersCustomerPaid,
      moveZaloTemplate,
      notify,
      pendingSyncCount,
      pullFromCloud,
      pushToCloud,
      reconciliation,
      resetCashCounter,
      resetZaloTemplates,
      resolveOrderCustomerName,
      saveConfigToCloudflareKV,
      saveGeminiKey,
      saveZaloTemplate,
      setCashCount,
      setVibe,
      settings,
      syncTwoWay,
      testSupabase,
      toggleCashierActive,
      toggleGeminiKey,
      toggleInterestPriority,
      toggleLiteMode,
      toggleOrderCustomerPaid,
      toggleOrderDistanceComplaint,
      togglePromiseCompleted,
      toggleTheme,
      unlockCloudflareKV,
      updateOrder,
      updateSettings,
      upsertCustomer,
      upsertInterest,
      upsertPromise,
    ]
  )

  const toastValue = useMemo<ToastContextValue>(() => ({ toasts, dismissToast }), [dismissToast, toasts])

  return (
    <ShipperStoreContext.Provider value={value}>
      <ToastContext.Provider value={toastValue}>{children}</ToastContext.Provider>
    </ShipperStoreContext.Provider>
  )
}

export function useShipperStore(): ShipperStoreValue {
  const ctx = useContext(ShipperStoreContext)
  if (!ctx) throw new Error('useShipperStore must be used inside ShipperStoreProvider')
  return ctx
}

export function useShipperToasts(): ToastContextValue {
  const ctx = useContext(ToastContext)
  if (!ctx) throw new Error('useShipperToasts must be used inside ShipperStoreProvider')
  return ctx
}
