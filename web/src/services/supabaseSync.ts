import type {
  Cashier,
  Customer,
  CustomerInterest,
  CustomerPhoto,
  CustomerPromise,
  HandoverBatch,
  Order,
  PendingDeletion,
  ShipperDatabase,
} from '../domain'
import { SAFE_DEPOSIT_CASHIER_ID, SAFE_DEPOSIT_CASHIER_NAME } from '../domain'

export interface SupabaseConfig {
  url: string
  anonKey: string
}

export interface SyncReport {
  pushedCount: number
  deletedCount: number
  pulledCount: number
  message: string
}

/**
 * Chuẩn hóa Project URL giống iOS + tự sửa các trường hợp hay dán nhầm:
 * - Thiếu https:// (vd: abcdef.supabase.co -> https://abcdef.supabase.co)
 * - Dán nhầm link Dashboard (https://supabase.com/dashboard/project/abcdef -> https://abcdef.supabase.co)
 * - Có path thừa phía sau (https://abcdef.supabase.co/rest/v1 -> https://abcdef.supabase.co)
 */
export function normalizeSupabaseUrl(raw: string): string {
  let trimmed = (raw || '').trim().replace(/^["'`]+|["'`]+$/g, '')
  if (!trimmed) return ''

  // Tự nhận diện nếu người dùng dán nhầm link Dashboard của Supabase
  const dashMatch = trimmed.match(/supabase\.com\/dashboard\/project\/([a-z0-9-]+)/i)
  if (dashMatch && dashMatch[1]) {
    return `https://${dashMatch[1].toLowerCase()}.supabase.co`
  }

  // Nếu người dùng chỉ dán mỗi Project Ref (chuỗi 20 ký tự a-z)
  if (/^[a-z0-9]{15,30}$/i.test(trimmed)) {
    return `https://${trimmed.toLowerCase()}.supabase.co`
  }

  if (!/^https?:\/\//i.test(trimmed)) {
    trimmed = `https://${trimmed}`
  }

  try {
    const parsed = new URL(trimmed)
    return `${parsed.protocol}//${parsed.host}`.replace(/\/+$/, '')
  } catch {
    return trimmed.replace(/\/+$/, '')
  }
}

export function cleanSupabaseKey(raw: string): string {
  return (raw || '').replace(/[\s"'`]+/g, '')
}

function buildHeaders(anonKey: string, extra: Record<string, string> = {}): Record<string, string> {
  const key = cleanSupabaseKey(anonKey)
  const headers: Record<string, string> = {
    apikey: key,
    Accept: 'application/json',
    ...extra,
  }
  // Chỉ gửi Authorization Bearer với legacy JWT (eyJ...); key mới sb_publishable_ không gửi Bearer
  if (key.startsWith('eyJ')) {
    headers.Authorization = `Bearer ${key}`
  }
  return headers
}

let supabaseProxyDisabled = false

function canUseServerProxy(): boolean {
  return typeof window !== 'undefined' && (window.location.protocol === 'https:' || window.location.protocol === 'http:')
}

/**
 * Gọi Supabase: ưu tiên đi qua Cloudflare Edge `/api/supabase-proxy` (ổn định tại Việt Nam, không bị nhà mạng chặn / CORS);
 * nếu chạy local/static host không có route proxy thì tự động chuyển sang gọi trực tiếp Supabase.
 */
async function supabaseFetch(
  targetUrl: string,
  init: RequestInit & { headers: Record<string, string> }
): Promise<{ res: Response; viaProxy: boolean }> {
  if (canUseServerProxy() && !supabaseProxyDisabled) {
    const proxyController = new AbortController()
    const proxyTimer = window.setTimeout(() => proxyController.abort(), 16_000)
    try {
      const proxyRes = await fetch('/api/supabase-proxy', {
        method: init.method || 'GET',
        headers: {
          ...init.headers,
          'x-supabase-target': targetUrl,
        },
        body: init.body,
        signal: proxyController.signal,
      })
      window.clearTimeout(proxyTimer)
      if (proxyRes.headers.has('X-Proxy-Mode')) {
        return { res: proxyRes, viaProxy: true }
      }
      supabaseProxyDisabled = true
    } catch {
      window.clearTimeout(proxyTimer)
    }
  }

  const controller = new AbortController()
  const timer = window.setTimeout(() => controller.abort(), 14_000)
  try {
    const directRes = await fetch(targetUrl, { ...init, signal: controller.signal })
    return { res: directRes, viaProxy: false }
  } finally {
    window.clearTimeout(timer)
  }
}

function emptyToNull(v: string | null | undefined): string | null {
  const t = (v || '').trim()
  return t.length > 0 ? t : null
}

function asIsoOrNow(v: unknown): string {
  if (typeof v === 'string' && v.trim()) {
    const d = new Date(v)
    if (!Number.isNaN(d.getTime())) return d.toISOString()
  }
  return new Date().toISOString()
}

function asIsoOrNull(v: unknown): string | null {
  if (typeof v === 'string' && v.trim()) {
    const d = new Date(v)
    if (!Number.isNaN(d.getTime())) return d.toISOString()
  }
  return null
}

async function parseError(res: Response): Promise<string> {
  try {
    const txt = await res.text()
    if (!txt) return `HTTP ${res.status}`
    try {
      const json = JSON.parse(txt)
      const parts = [json.message, json.error_description, json.hint, json.error].filter(Boolean)
      return parts.length > 0 ? parts.join(' — ') : txt.slice(0, 220)
    } catch {
      return txt.slice(0, 220)
    }
  } catch {
    return `HTTP ${res.status}`
  }
}

export async function testSupabaseConnection(cfg: SupabaseConfig): Promise<{ ok: boolean; message: string; normalizedUrl?: string }> {
  const base = normalizeSupabaseUrl(cfg.url)
  const key = cleanSupabaseKey(cfg.anonKey)
  if (!base || !key) {
    return { ok: false, message: 'Vui lòng nhập đầy đủ Supabase URL và Publishable/Anon Key.' }
  }
  try {
    const { res, viaProxy } = await supabaseFetch(`${base}/rest/v1/cashiers?select=id&limit=1`, {
      method: 'GET',
      headers: buildHeaders(key),
    })
    const contentType = res.headers.get('content-type') || ''
    if (!res.ok) {
      const errDetail = await parseError(res)
      if (res.status === 401 || res.status === 403) {
        return {
          ok: false,
          normalizedUrl: base,
          message: `Sai Publishable/Anon Key hoặc bị chặn quyền (${res.status}): ${errDetail}`,
        }
      }
      if (res.status === 404) {
        return {
          ok: false,
          normalizedUrl: base,
          message: `Kết nối được tới ${base} nhưng chưa thấy bảng cashiers (404). Hãy chạy SQL Schema trong Supabase SQL Editor.`,
        }
      }
      return { ok: false, normalizedUrl: base, message: `Lỗi kết nối (${res.status}): ${errDetail}` }
    }
    if (!contentType.includes('application/json')) {
      return {
        ok: false,
        normalizedUrl: base,
        message: `Địa chỉ ${base} không trả về JSON Supabase. Hãy kiểm tra lại Project URL (dạng https://xxxx.supabase.co).`,
      }
    }
    return {
      ok: true,
      normalizedUrl: base,
      message: viaProxy
        ? `Kết nối Supabase thành công qua Cloudflare Edge (${base})!`
        : `Kết nối Supabase thành công (${base})! Đã nhận diện bảng BHX Shipper V4/V6.`,
    }
  } catch (err) {
    return {
      ok: false,
      normalizedUrl: base,
      message: `Không thể kết nối tới ${base}: ${err instanceof Error ? err.message : String(err)}`,
    }
  }
}

async function fetchAllTable<T>(cfg: SupabaseConfig, table: string, orderBy = 'updated_at.desc'): Promise<T[]> {
  const base = normalizeSupabaseUrl(cfg.url)
  const pageSize = 1000
  const all: T[] = []
  let offset = 0

  while (true) {
    const url = `${base}/rest/v1/${table}?select=*&order=${encodeURIComponent(orderBy)}&limit=${pageSize}&offset=${offset}`
    const { res } = await supabaseFetch(url, {
      method: 'GET',
      headers: buildHeaders(cfg.anonKey),
    })
    if (!res.ok) {
      const errMsg = await parseError(res)
      // Bảng phụ V4 (customer_promises / customer_interests) có thể chưa tạo ở schema cũ -> fallback mảng rỗng
      if (
        (res.status === 404 || errMsg.includes('PGRST205') || errMsg.includes('does not exist')) &&
        (table === 'customer_promises' || table === 'customer_interests')
      ) {
        return []
      }
      throw new Error(`Lỗi kéo bảng ${table} (${res.status}): ${errMsg}`)
    }
    const batch = (await res.json()) as T[]
    all.push(...batch)
    if (batch.length < pageSize) break
    offset += pageSize
  }
  return all
}

async function upsertTable(
  cfg: SupabaseConfig,
  table: string,
  rows: Record<string, unknown>[],
  onConflict = 'id'
): Promise<void> {
  if (rows.length === 0) return
  const base = normalizeSupabaseUrl(cfg.url)
  const chunkSize = 200
  for (let i = 0; i < rows.length; i += chunkSize) {
    const slice = rows.slice(i, i + chunkSize)
    const { res } = await supabaseFetch(`${base}/rest/v1/${table}?on_conflict=${encodeURIComponent(onConflict)}`, {
      method: 'POST',
      headers: buildHeaders(cfg.anonKey, {
        'Content-Type': 'application/json',
        Prefer: 'resolution=merge-duplicates,return=minimal',
      }),
      body: JSON.stringify(slice),
    })
    if (!res.ok) {
      throw new Error(`Lỗi đẩy bảng ${table} (${res.status}): ${await parseError(res)}`)
    }
  }
}

async function deleteByIds(cfg: SupabaseConfig, table: string, ids: string[]): Promise<void> {
  if (ids.length === 0) return
  const base = normalizeSupabaseUrl(cfg.url)
  const chunkSize = 100
  for (let i = 0; i < ids.length; i += chunkSize) {
    const slice = ids.slice(i, i + chunkSize)
    const encoded = slice.map((id) => `"${id.replace(/"/g, '\\"')}"`).join(',')
    const { res } = await supabaseFetch(`${base}/rest/v1/${table}?id=in.(${encodeURIComponent(encoded)})`, {
      method: 'DELETE',
      headers: buildHeaders(cfg.anonKey, { Prefer: 'return=minimal' }),
    })
    if (!res.ok && res.status !== 404) {
      throw new Error(`Lỗi xóa trên bảng ${table} (${res.status}): ${await parseError(res)}`)
    }
  }
}

// ============================================================
// MAPPERS: Supabase snake_case <-> Web/iOS camelCase
// ============================================================

function mapCashierFromRemote(r: Record<string, unknown>): Cashier {
  return {
    id: String(r.id ?? ''),
    name: String(r.name ?? ''),
    isSafeDeposit: Boolean(r.is_safe_deposit),
    syncStatus: 'SYNCED',
    createdAt: asIsoOrNow(r.created_at),
    updatedAt: asIsoOrNow(r.updated_at),
  }
}

function mapCashierToRemote(c: Cashier): Record<string, unknown> {
  return {
    id: c.id,
    name: c.name,
    is_safe_deposit: c.isSafeDeposit,
    created_at: c.createdAt,
    updated_at: c.updatedAt,
  }
}

function mapCustomerFromRemote(r: Record<string, unknown>): Customer {
  const tagsRaw = r.tags
  let tags: string[] = []
  if (Array.isArray(tagsRaw)) {
    tags = tagsRaw.map((x) => String(x)).filter(Boolean)
  } else if (typeof tagsRaw === 'string') {
    try {
      const parsed = JSON.parse(tagsRaw)
      if (Array.isArray(parsed)) tags = parsed.map(String)
    } catch {
      tags = []
    }
  }
  const sev = String(r.severity ?? 'neutral')
  const validSev = sev === 'red' || sev === 'amber' || sev === 'green' ? sev : 'neutral'
  return {
    id: String(r.id ?? ''),
    name: String(r.name ?? ''),
    phone: String(r.phone ?? ''),
    zaloName: String(r.zalo_name ?? ''),
    zaloLink: String(r.zalo_link ?? ''),
    hasNoZalo: Boolean(r.has_no_zalo),
    address: String(r.address ?? ''),
    latitude: typeof r.latitude === 'number' ? r.latitude : null,
    longitude: typeof r.longitude === 'number' ? r.longitude : null,
    mapUrl: String(r.map_url ?? ''),
    note: String(r.note ?? ''),
    severity: validSev,
    aiWarningSummary: String(r.ai_warning_summary ?? ''),
    tags,
    loyaltyBarcode: String(r.loyalty_barcode ?? ''),
    loyaltyBarcodeFormat: r.loyalty_barcode_format === 'QR' ? 'QR' : 'CODE128',
    syncStatus: 'SYNCED',
    createdAt: asIsoOrNow(r.created_at),
    updatedAt: asIsoOrNow(r.updated_at),
  }
}

function mapCustomerToRemote(c: Customer): Record<string, unknown> {
  return {
    id: c.id,
    name: c.name,
    phone: emptyToNull(c.phone),
    zalo_name: c.zaloName,
    zalo_link: c.zaloLink,
    has_no_zalo: c.hasNoZalo,
    address: c.address,
    latitude: c.latitude,
    longitude: c.longitude,
    map_url: c.mapUrl,
    note: c.note,
    severity: c.severity,
    ai_warning_summary: c.aiWarningSummary,
    tags: c.tags,
    loyalty_barcode: c.loyaltyBarcode,
    loyalty_barcode_format: c.loyaltyBarcodeFormat,
    created_at: c.createdAt,
    updated_at: c.updatedAt,
  }
}

function mapPhotoFromRemote(r: Record<string, unknown>): CustomerPhoto {
  return {
    id: String(r.id ?? ''),
    customerId: String(r.customer_id ?? ''),
    customerPhone: emptyToNull(r.customer_phone as string | null),
    localPath: null,
    cloudUrl: emptyToNull(r.cloud_url as string | null),
    sortOrder: Number(r.sort_order ?? 0),
    syncStatus: 'SYNCED',
    createdAt: asIsoOrNow(r.created_at),
    updatedAt: asIsoOrNow(r.updated_at),
  }
}

function mapPhotoToRemote(p: CustomerPhoto, validPhones: Set<string>): Record<string, unknown> {
  const phone = emptyToNull(p.customerPhone)
  return {
    id: p.id,
    customer_id: p.customerId,
    customer_phone: phone && validPhones.has(phone) ? phone : null,
    cloud_url: emptyToNull(p.cloudUrl),
    sort_order: p.sortOrder,
    created_at: p.createdAt,
    updated_at: p.updatedAt,
  }
}

function mapBatchFromRemote(r: Record<string, unknown>): HandoverBatch {
  return {
    id: String(r.id ?? ''),
    cashierId: String(r.cashier_id ?? SAFE_DEPOSIT_CASHIER_ID),
    cashierName: String(r.cashier_name ?? ''),
    totalAmount: Number(r.total_amount ?? 0),
    orderCount: Number(r.order_count ?? 0),
    collageLocalPath: null,
    collageCloudUrl: emptyToNull(r.collage_cloud_url as string | null),
    handoverTime: asIsoOrNow(r.handover_time),
    note: String(r.note ?? ''),
    syncStatus: 'SYNCED',
    createdAt: asIsoOrNow(r.created_at),
    updatedAt: asIsoOrNow(r.updated_at),
  }
}

function mapBatchToRemote(b: HandoverBatch, validCashierIds: Set<string>): Record<string, unknown> {
  return {
    id: b.id,
    cashier_id: validCashierIds.has(b.cashierId) ? b.cashierId : SAFE_DEPOSIT_CASHIER_ID,
    cashier_name: b.cashierName,
    total_amount: Math.round(b.totalAmount),
    order_count: Math.round(b.orderCount),
    collage_cloud_url: emptyToNull(b.collageCloudUrl),
    handover_time: b.handoverTime,
    note: b.note,
    created_at: b.createdAt,
    updated_at: b.updatedAt,
  }
}

const KM_MARKER_REGEX = /\s*\[\[KM_PA:([^\]]*)\]\]\s*$/

function stripKmMarker(raw: string): string {
  return (raw || '').replace(KM_MARKER_REGEX, '').trim()
}

function encodeKmMarkerIntoNote(baseNote: string, o: Order): string {
  const clean = stripKmMarker(baseNote)
  if (!o.needsDistanceComplaint) return clean
  const fmt = (v?: number | null) =>
    v !== undefined && v !== null && Number.isFinite(v) ? (Number.isInteger(v) ? String(v) : v.toFixed(1)) : ''
  const r = o.distanceComplaintResolved ? '1' : '0'
  const n = encodeURIComponent((o.distanceComplaintNote || '').trim())
  const marker = `[[KM_PA:s=${fmt(o.systemDistanceKm)};a=${fmt(o.actualDistanceKm)};r=${r};n=${n}]]`
  return clean ? `${clean}\n${marker}` : marker
}

function extractKmMarker(raw: string): {
  cleanNote: string
  flagged: boolean
  sys: number | null
  act: number | null
  resolved: boolean
  cNote: string
} {
  const match = (raw || '').match(KM_MARKER_REGEX)
  if (!match) {
    return { cleanNote: raw || '', flagged: false, sys: null, act: null, resolved: false, cNote: '' }
  }
  const cleanNote = (raw || '').replace(KM_MARKER_REGEX, '').trim()
  let sys: number | null = null
  let act: number | null = null
  let resolved = false
  let cNote = ''
  for (const part of (match[1] || '').split(';')) {
    const idx = part.indexOf('=')
    if (idx <= 0) continue
    const k = part.slice(0, idx)
    const v = part.slice(idx + 1)
    if (k === 's' && v !== '') {
      const num = Number(v)
      if (Number.isFinite(num)) sys = num
    } else if (k === 'a' && v !== '') {
      const num = Number(v)
      if (Number.isFinite(num)) act = num
    } else if (k === 'r') {
      resolved = v === '1'
    } else if (k === 'n') {
      try {
        cNote = decodeURIComponent(v)
      } catch {
        cNote = v
      }
    }
  }
  return { cleanNote, flagged: true, sys, act, resolved, cNote }
}

function asNullableNumber(v: unknown): number | null {
  if (v === null || v === undefined || v === '') return null
  const n = Number(v)
  return Number.isFinite(n) ? n : null
}

function mapOrderFromRemote(r: Record<string, unknown>): Order {
  const rawNote = String(r.note ?? '')
  const marker = extractKmMarker(rawNote)
  const hasNativeCol = r.needs_distance_complaint !== undefined && r.needs_distance_complaint !== null
  const needsDistanceComplaint = hasNativeCol ? Boolean(r.needs_distance_complaint) : marker.flagged
  const systemDistanceKm = hasNativeCol ? asNullableNumber(r.system_distance_km) : marker.sys
  const actualDistanceKm = hasNativeCol ? asNullableNumber(r.actual_distance_km) : marker.act
  const distanceComplaintNote = hasNativeCol
    ? String(r.distance_complaint_note ?? '')
    : marker.cNote
  const distanceComplaintResolved = hasNativeCol
    ? Boolean(r.distance_complaint_resolved)
    : marker.resolved

  return {
    id: String(r.id ?? ''),
    customerId: emptyToNull(r.customer_id as string | null),
    customerPhone: emptyToNull(r.customer_phone as string | null),
    handoverBatchId: emptyToNull(r.handover_batch_id as string | null),
    cashierId: emptyToNull(r.cashier_id as string | null),
    batchCaptureId: emptyToNull(r.batch_capture_id as string | null),
    orderType: r.order_type === 'NHAN_TAI_SIEU_THI' ? 'NHAN_TAI_SIEU_THI' : 'GIAO_HANG',
    paymentMethod:
      r.payment_method === 'CHUYEN_KHOAN_ST'
        ? 'CHUYEN_KHOAN_ST'
        : r.payment_method === 'CHUYEN_KHOAN_SHIPPER'
          ? 'CHUYEN_KHOAN_SHIPPER'
          : 'TIEN_MAT',
    status: ((): Order['status'] => {
      const s = String(r.status ?? 'CHO_NOP_TIEN')
      if (
        s === 'CHO_NOP_TIEN' ||
        s === 'DA_GIAO_THU_NGAN' ||
        s === 'DA_THANH_TOAN_CK' ||
        s === 'LUU_VET_SIEU_THI' ||
        s === 'HUY_HOAN'
      ) {
        return s
      }
      return 'CHO_NOP_TIEN'
    })(),
    invoiceCode: String(r.invoice_code ?? ''),
    deliveryCode: String(r.delivery_code ?? ''),
    deliverySlot: String(r.delivery_slot ?? ''),
    summary: String(r.summary ?? ''),
    deliveryTime: asIsoOrNow(r.delivery_time),
    totalAmount: Number(r.total_amount ?? 0),
    collectAmount: Number(r.collect_amount ?? 0),
    transferAmount: Number(r.transfer_amount ?? 0),
    pointsUsed: Number(r.points_used ?? 0),
    customerNameHint: String(r.customer_name_hint ?? ''),
    customerPhoneHint: String(r.customer_phone_hint ?? ''),
    customerPhoneLast4: String(r.customer_phone_last4 ?? ''),
    receiverName: String(r.receiver_name ?? ''),
    receiverPhone: String(r.receiver_phone ?? ''),
    deliveryAddress: String(r.delivery_address ?? ''),
    cashierName: String(r.cashier_name ?? ''),
    handoverTime: asIsoOrNull(r.handover_time),
    localImagePath: null,
    cloudImageUrl: emptyToNull(r.cloud_image_url as string | null),
    originalBatchImagePath: null,
    ocrStatus: r.ocr_status === 'PENDING' ? 'PENDING' : r.ocr_status === 'MANUAL' ? 'MANUAL' : 'DONE',
    syncStatus: 'SYNCED',
    note: marker.cleanNote,
    staffCode: String(r.staff_code ?? ''),
    customerPaid: r.customer_paid === undefined || r.customer_paid === null ? true : Boolean(r.customer_paid),
    needsDistanceComplaint,
    systemDistanceKm,
    actualDistanceKm,
    distanceComplaintNote,
    distanceComplaintResolved,
    createdAt: asIsoOrNow(r.created_at),
    updatedAt: asIsoOrNow(r.updated_at),
  }
}

function mapOrderToRemote(
  o: Order,
  validCustomerIds: Set<string>,
  validPhones: Set<string>,
  validBatchIds: Set<string>,
  validCashierIds: Set<string>,
  useLegacyFallback = false
): Record<string, unknown> {
  const cId = emptyToNull(o.customerId)
  const cPhone = emptyToNull(o.customerPhone)
  const bId = emptyToNull(o.handoverBatchId)
  const caId = emptyToNull(o.cashierId)
  const cleanNote = stripKmMarker(o.note)
  const base: Record<string, unknown> = {
    id: o.id,
    customer_id: cId && validCustomerIds.has(cId) ? cId : null,
    customer_phone: cPhone && validPhones.has(cPhone) ? cPhone : null,
    handover_batch_id: bId && validBatchIds.has(bId) ? bId : null,
    cashier_id: caId && validCashierIds.has(caId) ? caId : null,
    batch_capture_id: emptyToNull(o.batchCaptureId),
    order_type: o.orderType,
    payment_method: o.paymentMethod,
    status: o.status,
    invoice_code: o.invoiceCode.trim(),
    delivery_code: o.deliveryCode.trim(),
    delivery_slot: o.deliverySlot,
    summary: o.summary,
    delivery_time: o.deliveryTime,
    total_amount: Math.round(o.totalAmount),
    collect_amount: Math.round(o.collectAmount),
    transfer_amount: Math.round(o.transferAmount),
    points_used: Math.round(o.pointsUsed),
    customer_name_hint: o.customerNameHint,
    customer_phone_hint: o.customerPhoneHint,
    customer_phone_last4: o.customerPhoneLast4,
    receiver_name: o.receiverName,
    receiver_phone: o.receiverPhone,
    delivery_address: o.deliveryAddress,
    cashier_name: o.cashierName,
    handover_time: o.handoverTime,
    cloud_image_url: emptyToNull(o.cloudImageUrl),
    ocr_status: o.ocrStatus,
    note: useLegacyFallback ? encodeKmMarkerIntoNote(cleanNote, o) : cleanNote,
    staff_code: o.staffCode,
    customer_paid: o.customerPaid,
    created_at: o.createdAt,
    updated_at: o.updatedAt,
  }
  if (!useLegacyFallback) {
    base.needs_distance_complaint = Boolean(o.needsDistanceComplaint)
    base.system_distance_km = o.systemDistanceKm ?? null
    base.actual_distance_km = o.actualDistanceKm ?? null
    base.distance_complaint_note = o.distanceComplaintNote || ''
    base.distance_complaint_resolved = Boolean(o.distanceComplaintResolved)
  }
  return base
}

function mapPromiseFromRemote(r: Record<string, unknown>): CustomerPromise {
  return {
    id: String(r.id ?? ''),
    customerId: emptyToNull(r.customer_id as string | null),
    customerPhone: emptyToNull(r.customer_phone as string | null),
    orderId: emptyToNull(r.order_id as string | null),
    kind: r.kind === 'NO_HANG' ? 'NO_HANG' : 'HEN_CO_HANG',
    itemName: String(r.item_name ?? ''),
    customerNameSnapshot: String(r.customer_name_snapshot ?? ''),
    note: String(r.note ?? ''),
    dueDate: asIsoOrNull(r.due_date),
    isCompleted: Boolean(r.is_completed),
    completedAt: asIsoOrNull(r.completed_at),
    syncStatus: 'SYNCED',
    createdAt: asIsoOrNow(r.created_at),
    updatedAt: asIsoOrNow(r.updated_at),
  }
}

function mapPromiseToRemote(
  p: CustomerPromise,
  validCustomerIds: Set<string>,
  validPhones: Set<string>,
  validOrderIds: Set<string>
): Record<string, unknown> {
  const cId = emptyToNull(p.customerId)
  const cPhone = emptyToNull(p.customerPhone)
  const oId = emptyToNull(p.orderId)
  return {
    id: p.id,
    customer_id: cId && validCustomerIds.has(cId) ? cId : null,
    customer_phone: cPhone && validPhones.has(cPhone) ? cPhone : null,
    order_id: oId && validOrderIds.has(oId) ? oId : null,
    kind: p.kind,
    item_name: p.itemName,
    customer_name_snapshot: p.customerNameSnapshot,
    note: p.note,
    due_date: p.dueDate,
    is_completed: p.isCompleted,
    completed_at: p.completedAt,
    created_at: p.createdAt,
    updated_at: p.updatedAt,
  }
}

function mapInterestFromRemote(r: Record<string, unknown>): CustomerInterest {
  return {
    id: String(r.id ?? ''),
    customerId: emptyToNull(r.customer_id as string | null),
    customerPhone: emptyToNull(r.customer_phone as string | null),
    customerNameSnapshot: String(r.customer_name_snapshot ?? ''),
    productName: String(r.product_name ?? ''),
    productKey: String(r.product_key ?? ''),
    note: String(r.note ?? ''),
    isHighPriority: Boolean(r.is_high_priority),
    lastContactedAt: asIsoOrNull(r.last_contacted_at),
    syncStatus: 'SYNCED',
    createdAt: asIsoOrNow(r.created_at),
    updatedAt: asIsoOrNow(r.updated_at),
  }
}

function mapInterestToRemote(
  i: CustomerInterest,
  validCustomerIds: Set<string>,
  validPhones: Set<string>
): Record<string, unknown> {
  const cId = emptyToNull(i.customerId)
  const cPhone = emptyToNull(i.customerPhone)
  return {
    id: i.id,
    customer_id: cId && validCustomerIds.has(cId) ? cId : null,
    customer_phone: cPhone && validPhones.has(cPhone) ? cPhone : null,
    customer_name_snapshot: i.customerNameSnapshot,
    product_name: i.productName,
    product_key: i.productKey,
    note: i.note,
    is_high_priority: i.isHighPriority,
    last_contacted_at: i.lastContactedAt,
    created_at: i.createdAt,
    updated_at: i.updatedAt,
  }
}

// ============================================================
// STORAGE UPLOAD (receipts / house-photos / collages)
// ============================================================

export async function uploadImageToSupabaseBucket(
  cfg: SupabaseConfig,
  bucket: 'receipts' | 'house-photos' | 'collages',
  objectPath: string,
  blob: Blob
): Promise<string> {
  const base = normalizeSupabaseUrl(cfg.url)
  const safePath = objectPath.replace(/^\/+/, '')
  const { res } = await supabaseFetch(`${base}/storage/v1/object/${bucket}/${safePath}`, {
    method: 'POST',
    headers: buildHeaders(cfg.anonKey, {
      'Content-Type': blob.type || 'image/jpeg',
      'x-upsert': 'true',
    }),
    body: blob,
  })
  if (!res.ok) {
    throw new Error(`Upload ảnh thất bại (${bucket}): ${await parseError(res)}`)
  }
  return `${base}/storage/v1/object/public/${bucket}/${safePath}`
}

// ============================================================
// PULL / PUSH / TWO-WAY SYNC (Strict FK Order)
// ============================================================

export async function pullDatabaseFromSupabase(cfg: SupabaseConfig): Promise<ShipperDatabase> {
  // Đọc theo thứ tự Cha -> Con
  const [cashiersRaw, customersRaw, photosRaw, batchesRaw, ordersRaw, promisesRaw, interestsRaw] = await Promise.all([
    fetchAllTable<Record<string, unknown>>(cfg, 'cashiers', 'created_at.asc'),
    fetchAllTable<Record<string, unknown>>(cfg, 'customers', 'updated_at.desc'),
    fetchAllTable<Record<string, unknown>>(cfg, 'customer_photos', 'sort_order.asc'),
    fetchAllTable<Record<string, unknown>>(cfg, 'handover_batches', 'handover_time.desc'),
    fetchAllTable<Record<string, unknown>>(cfg, 'orders', 'delivery_time.desc'),
    fetchAllTable<Record<string, unknown>>(cfg, 'customer_promises', 'created_at.desc'),
    fetchAllTable<Record<string, unknown>>(cfg, 'customer_interests', 'updated_at.desc'),
  ])

  const cashiers = cashiersRaw.map(mapCashierFromRemote)
  if (!cashiers.some((c) => c.id === SAFE_DEPOSIT_CASHIER_ID)) {
    const now = new Date().toISOString()
    cashiers.unshift({
      id: SAFE_DEPOSIT_CASHIER_ID,
      name: SAFE_DEPOSIT_CASHIER_NAME,
      isSafeDeposit: true,
      syncStatus: 'SYNCED',
      createdAt: now,
      updatedAt: now,
    })
  }

  return {
    cashiers,
    customers: customersRaw.map(mapCustomerFromRemote),
    customerPhotos: photosRaw.map(mapPhotoFromRemote),
    handoverBatches: batchesRaw.map(mapBatchFromRemote),
    orders: ordersRaw.map(mapOrderFromRemote),
    customerPromises: promisesRaw.map(mapPromiseFromRemote),
    customerInterests: interestsRaw.map(mapInterestFromRemote),
    pendingDeletions: [],
  }
}

export async function pushPendingToSupabase(
  cfg: SupabaseConfig,
  db: ShipperDatabase,
  forceAll = false
): Promise<{ updatedDb: ShipperDatabase; pushedCount: number; deletedCount: number }> {
  // 1) DELETE theo thứ tự Con -> Cha
  const deleteOrder: PendingDeletion['tableName'][] = [
    'customer_interests',
    'customer_promises',
    'orders',
    'handover_batches',
    'customer_photos',
    'customers',
    'cashiers',
  ]
  let deletedCount = 0
  for (const tbl of deleteOrder) {
    const ids = db.pendingDeletions.filter((d) => d.tableName === tbl).map((d) => d.recordId)
    if (ids.length > 0) {
      await deleteByIds(cfg, tbl, ids)
      deletedCount += ids.length
    }
  }

  const pick = <T extends { syncStatus: string }>(arr: T[]) =>
    forceAll ? arr : arr.filter((x) => x.syncStatus !== 'SYNCED')

  const validCashierIds = new Set(db.cashiers.map((c) => c.id))
  const validCustomerIds = new Set(db.customers.map((c) => c.id))
  const validPhones = new Set(db.customers.map((c) => c.phone.trim()).filter(Boolean))
  const validBatchIds = new Set(db.handoverBatches.map((b) => b.id))
  const validOrderIds = new Set(db.orders.map((o) => o.id))

  // 2) UPSERT theo thứ tự Cha -> Con
  const cashiersToPush = pick(db.cashiers)
  const customersToPush = pick(db.customers)
  const photosToPush = pick(db.customerPhotos).filter((p) => validCustomerIds.has(p.customerId))
  const batchesToPush = pick(db.handoverBatches)
  const ordersToPush = pick(db.orders)
  const promisesToPush = pick(db.customerPromises)
  const interestsToPush = pick(db.customerInterests)

  await upsertTable(cfg, 'cashiers', cashiersToPush.map(mapCashierToRemote))
  await upsertTable(cfg, 'customers', customersToPush.map(mapCustomerToRemote))
  await upsertTable(
    cfg,
    'customer_photos',
    photosToPush.map((p) => mapPhotoToRemote(p, validPhones))
  )
  await upsertTable(
    cfg,
    'handover_batches',
    batchesToPush.map((b) => mapBatchToRemote(b, validCashierIds))
  )
  try {
    await upsertTable(
      cfg,
      'orders',
      ordersToPush.map((o) => mapOrderToRemote(o, validCustomerIds, validPhones, validBatchIds, validCashierIds, false))
    )
  } catch (err) {
    const msg = (err instanceof Error ? err.message : String(err)).toLowerCase()
    if (
      msg.includes('needs_distance_complaint') ||
      msg.includes('system_distance_km') ||
      msg.includes('actual_distance_km') ||
      msg.includes('distance_complaint') ||
      msg.includes('pgrst204') ||
      msg.includes('schema cache')
    ) {
      await upsertTable(
        cfg,
        'orders',
        ordersToPush.map((o) => mapOrderToRemote(o, validCustomerIds, validPhones, validBatchIds, validCashierIds, true))
      )
    } else {
      throw err
    }
  }
  await upsertTable(
    cfg,
    'customer_promises',
    promisesToPush.map((p) => mapPromiseToRemote(p, validCustomerIds, validPhones, validOrderIds))
  )
  await upsertTable(
    cfg,
    'customer_interests',
    interestsToPush.map((i) => mapInterestToRemote(i, validCustomerIds, validPhones))
  )

  const pushedCount =
    cashiersToPush.length +
    customersToPush.length +
    photosToPush.length +
    batchesToPush.length +
    ordersToPush.length +
    promisesToPush.length +
    interestsToPush.length

  const markSynced = <T extends { syncStatus: string }>(arr: T[]): T[] =>
    arr.map((x) => ({ ...x, syncStatus: 'SYNCED' as const }))

  return {
    updatedDb: {
      cashiers: markSynced(db.cashiers),
      customers: markSynced(db.customers),
      customerPhotos: markSynced(db.customerPhotos),
      handoverBatches: markSynced(db.handoverBatches),
      orders: markSynced(db.orders),
      customerPromises: markSynced(db.customerPromises),
      customerInterests: markSynced(db.customerInterests),
      pendingDeletions: [],
    },
    pushedCount,
    deletedCount,
  }
}

function mergeByUpdatedAt<T extends { id: string; updatedAt: string; syncStatus: string }>(
  localArr: T[],
  remoteArr: T[],
  deletedIds: Set<string>
): T[] {
  const map = new Map<string, T>()
  for (const r of remoteArr) {
    if (!deletedIds.has(r.id)) {
      map.set(r.id, r)
    }
  }
  for (const l of localArr) {
    if (deletedIds.has(l.id)) continue
    const r = map.get(l.id)
    if (!r) {
      if (l.syncStatus !== 'SYNCED') {
        map.set(l.id, l)
      }
      continue
    }
    if (l.syncStatus !== 'SYNCED') {
      const lt = Date.parse(l.updatedAt) || 0
      const rt = Date.parse(r.updatedAt) || 0
      if (lt >= rt) {
        map.set(l.id, l)
      }
    }
  }
  return Array.from(map.values())
}

export async function syncTwoWayWithSupabase(
  cfg: SupabaseConfig,
  localDb: ShipperDatabase
): Promise<{ mergedDb: ShipperDatabase; report: SyncReport }> {
  // Bước 1: Đẩy thay đổi local (delete + pending upserts)
  const { updatedDb: afterPush, pushedCount, deletedCount } = await pushPendingToSupabase(cfg, localDb, false)

  // Bước 2: Kéo bản mới nhất từ Cloud về và gộp an toàn (Last-Write-Wins)
  const remoteDb = await pullDatabaseFromSupabase(cfg)
  const emptyDel = new Set<string>()

  const mergedDb: ShipperDatabase = {
    cashiers: mergeByUpdatedAt(afterPush.cashiers, remoteDb.cashiers, emptyDel),
    customers: mergeByUpdatedAt(afterPush.customers, remoteDb.customers, emptyDel),
    customerPhotos: mergeByUpdatedAt(afterPush.customerPhotos, remoteDb.customerPhotos, emptyDel),
    handoverBatches: mergeByUpdatedAt(afterPush.handoverBatches, remoteDb.handoverBatches, emptyDel),
    orders: mergeByUpdatedAt(afterPush.orders, remoteDb.orders, emptyDel),
    customerPromises: mergeByUpdatedAt(afterPush.customerPromises, remoteDb.customerPromises, emptyDel),
    customerInterests: mergeByUpdatedAt(afterPush.customerInterests, remoteDb.customerInterests, emptyDel),
    pendingDeletions: [],
  }

  // Sắp xếp dễ nhìn
  mergedDb.orders.sort((a, b) => Date.parse(b.deliveryTime) - Date.parse(a.deliveryTime))
  mergedDb.handoverBatches.sort((a, b) => Date.parse(b.handoverTime) - Date.parse(a.handoverTime))
  mergedDb.customers.sort((a, b) => Date.parse(b.updatedAt) - Date.parse(a.updatedAt))

  const pulledCount =
    remoteDb.orders.length +
    remoteDb.customers.length +
    remoteDb.handoverBatches.length +
    remoteDb.customerPromises.length +
    remoteDb.customerInterests.length

  return {
    mergedDb,
    report: {
      pushedCount,
      deletedCount,
      pulledCount,
      message: `Đồng bộ 2 chiều xong: đẩy ${pushedCount} bản ghi, xóa ${deletedCount}, tải ${remoteDb.orders.length} đơn & ${remoteDb.customers.length} khách.`,
    },
  }
}
