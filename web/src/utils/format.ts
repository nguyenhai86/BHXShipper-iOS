import type {
  Order,
  OrderStatus,
  PaymentMethod,
  CustomerSeverity,
  ZaloQuickTemplate,
  ZaloTemplateCategory,
} from '../domain'
import {
  ZALO_FORMULA_TOKENS,
  VND_BANKNOTES,
} from '../domain'

export function vietnameseNormalized(input: string): string {
  return (input || '')
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/đ/g, 'd')
    .replace(/Đ/g, 'D')
    .toLowerCase()
    .trim()
}

export function makeProductKey(name: string): string {
  return vietnameseNormalized(name).replace(/\s+/g, ' ').trim()
}

export function normalizedVNPhone(raw: string): string {
  const digits = (raw || '').replace(/\D/g, '')
  if (digits.startsWith('84') && digits.length >= 11) {
    return '0' + digits.slice(2)
  }
  return digits
}

export function phoneLast4(raw: string): string {
  const digits = normalizedVNPhone(raw)
  return digits.length >= 4 ? digits.slice(-4) : ''
}

export function isValidBHXInvoiceCode(code: string): boolean {
  const clean = (code || '').trim().toUpperCase()
  return /^OV\d{15}$/.test(clean)
}

const VND_NUMBER_FMT = new Intl.NumberFormat('vi-VN')

export function formatVND(amount: number): string {
  const safe = Math.round(Number.isFinite(amount) ? amount : 0)
  return VND_NUMBER_FMT.format(safe) + 'đ'
}

export function compactVND(amount: number): string {
  const abs = Math.abs(amount)
  const sign = amount < 0 ? '-' : ''
  if (abs >= 1_000_000) return `${sign}${(abs / 1_000_000).toFixed(1)}tr`
  if (abs >= 1_000) return `${sign}${Math.round(abs / 1_000)}k`
  return `${sign}${abs}đ`
}

export function toLocalDateKey(dateLike: Date | string): string {
  const d = typeof dateLike === 'string' ? new Date(dateLike) : dateLike
  if (Number.isNaN(d.getTime())) return ''
  const y = d.getFullYear()
  const m = String(d.getMonth() + 1).padStart(2, '0')
  const day = String(d.getDate()).padStart(2, '0')
  return `${y}-${m}-${day}`
}

export function isToday(iso: string | null | undefined): boolean {
  if (!iso) return false
  return toLocalDateKey(iso) === toLocalDateKey(new Date())
}

export function isYesterday(iso: string | null | undefined): boolean {
  if (!iso) return false
  const y = new Date()
  y.setDate(y.getDate() - 1)
  return toLocalDateKey(iso) === toLocalDateKey(y)
}

export function shortDateVN(iso: string): string {
  const d = new Date(iso)
  if (Number.isNaN(d.getTime())) return ''
  const day = String(d.getDate()).padStart(2, '0')
  const m = String(d.getMonth() + 1).padStart(2, '0')
  return `${day}/${m}`
}

export function shortTimeVN(iso: string): string {
  const d = new Date(iso)
  if (Number.isNaN(d.getTime())) return ''
  return `${String(d.getHours()).padStart(2, '0')}:${String(d.getMinutes()).padStart(2, '0')}`
}

export function shortDateTimeVN(iso: string): string {
  const d = new Date(iso)
  if (Number.isNaN(d.getTime())) return ''
  const day = String(d.getDate()).padStart(2, '0')
  const m = String(d.getMonth() + 1).padStart(2, '0')
  const hh = String(d.getHours()).padStart(2, '0')
  const mm = String(d.getMinutes()).padStart(2, '0')
  return `${day}/${m}/${d.getFullYear()} ${hh}:${mm}`
}

export function statusMeta(status: OrderStatus): { label: string; tone: string } {
  switch (status) {
    case 'CHO_NOP_TIEN':
      return { label: 'Chờ nộp', tone: 'amber' }
    case 'DA_GIAO_THU_NGAN':
      return { label: 'Đã nộp', tone: 'emerald' }
    case 'DA_THANH_TOAN_CK':
      return { label: 'Đã CK', tone: 'blue' }
    case 'LUU_VET_SIEU_THI':
      return { label: 'Tại ST', tone: 'teal' }
    case 'HUY_HOAN':
      return { label: 'Đã hủy', tone: 'red' }
  }
}

export function paymentMeta(pm: PaymentMethod): { label: string; shortLabel: string; tone: string } {
  switch (pm) {
    case 'TIEN_MAT':
      return { label: 'Tiền mặt', shortLabel: 'Tiền mặt', tone: 'emerald' }
    case 'CHUYEN_KHOAN_ST':
      return { label: 'CK Siêu thị', shortLabel: 'CK ST', tone: 'blue' }
    case 'CHUYEN_KHOAN_SHIPPER':
      return { label: 'CK Cá nhân (Đưa két)', shortLabel: 'CK Cá nhân', tone: 'indigo' }
  }
}

export function severityMeta(sev: CustomerSeverity): { label: string; shortLabel: string; tone: string } {
  switch (sev) {
    case 'red':
      return { label: 'Rủi ro cao', shortLabel: 'Đỏ', tone: 'red' }
    case 'amber':
      return { label: 'Cần lưu ý', shortLabel: 'Chú ý', tone: 'amber' }
    case 'green':
      return { label: 'Thân thiện', shortLabel: 'Tốt', tone: 'emerald' }
    default:
      return { label: 'Bình thường', shortLabel: 'Thường', tone: 'neutral' }
  }
}

export function zaloCategoryMeta(cat: ZaloTemplateCategory): { label: string; tone: string } {
  switch (cat) {
    case 'arriving':
      return { label: 'Báo sắp giao', tone: 'emerald' }
    case 'paid_online':
      return { label: 'Đơn đã CK (0đ)', tone: 'blue' }
    case 'no_answer':
      return { label: 'Không nghe máy', tone: 'amber' }
    case 'debt_reminder':
      return { label: 'Nhắc tiền thiếu', tone: 'red' }
    case 'sales_offer':
      return { label: 'Chào / Báo hàng', tone: 'teal' }
    default:
      return { label: 'Tự tạo', tone: 'indigo' }
  }
}

export function renderZaloTemplate(
  tpl: Pick<ZaloQuickTemplate, 'body'>,
  params: {
    customerName?: string
    phone?: string
    amountText?: string
    totalAmountText?: string
    dateText?: string
    slotText?: string
    itemName?: string
    address?: string
    invoiceCode?: string
    deliveryCode?: string
  }
): string {
  const cleanName = (params.customerName || '').trim() || 'Anh/Chị'
  const money = params.amountText || '0đ'
  const total = params.totalAmountText || money
  return tpl.body
    .replaceAll('{ten}', cleanName)
    .replaceAll('{sdt}', params.phone || '')
    .replaceAll('{tien}', money)
    .replaceAll('{tong_tien}', total)
    .replaceAll('{ngay}', params.dateText || 'hôm nay')
    .replaceAll('{gio}', params.slotText || 'hôm nay')
    .replaceAll('{mon}', params.itemName || 'hàng mới')
    .replaceAll('{dia_chi}', params.address || '')
    .replaceAll('{ma_ov}', params.invoiceCode || '')
    .replaceAll('{ma_dgh}', params.deliveryCode || '')
    .replace(/\s{2,}/g, ' ')
    .trim()
}

export function samplePreviewZaloBody(rawBody: string): string {
  let out = rawBody
  for (const t of ZALO_FORMULA_TOKENS) {
    out = out.replaceAll(t.token, t.sample)
  }
  return out.trim()
}

export function buildGoogleMapsURL(lat: number | null, lng: number | null, address: string): string | null {
  if (lat != null && lng != null) {
    return `https://www.google.com/maps/dir/?api=1&destination=${lat},${lng}&travelmode=driving`
  }
  const clean = (address || '').trim()
  if (!clean) return null
  return `https://www.google.com/maps/dir/?api=1&destination=${encodeURIComponent(clean)}&travelmode=driving`
}

export function buildMultiStopGoogleMapsURL(
  stops: Array<{ lat: number | null; lng: number | null; address: string }>
): { url: string | null; count: number } {
  const resolved: string[] = []
  const seen = new Set<string>()
  for (const s of stops) {
    let token = ''
    if (s.lat != null && s.lng != null) {
      token = `${s.lat},${s.lng}`
    } else if (s.address.trim()) {
      token = s.address.trim()
    }
    if (!token) continue
    const key = token.toLowerCase()
    if (!seen.has(key)) {
      seen.add(key)
      resolved.push(token)
    }
    if (resolved.length >= 10) break
  }
  if (resolved.length === 0) return { url: null, count: 0 }
  if (resolved.length === 1) {
    return {
      url: `https://www.google.com/maps/dir/?api=1&destination=${encodeURIComponent(resolved[0])}&travelmode=driving`,
      count: 1,
    }
  }
  const dest = resolved[resolved.length - 1]
  const waypoints = resolved.slice(0, -1).join('|')
  return {
    url: `https://www.google.com/maps/dir/?api=1&destination=${encodeURIComponent(dest)}&waypoints=${encodeURIComponent(waypoints)}&travelmode=driving`,
    count: resolved.length,
  }
}

export function suggestedAmountsPaid(collectAmount: number): number[] {
  if (collectAmount <= 0) return [50_000, 100_000, 200_000, 500_000]
  const set = new Set<number>()
  const add = (v: number) => {
    if (v >= collectAmount) set.add(v)
  }
  add(collectAmount)
  add(Math.ceil(collectAmount / 10_000) * 10_000)
  add(Math.ceil(collectAmount / 50_000) * 50_000)
  add(Math.ceil(collectAmount / 100_000) * 100_000)
  if (collectAmount < 200_000) add(200_000)
  add(Math.ceil(collectAmount / 200_000) * 200_000)
  if (collectAmount < 500_000) add(500_000)
  add(Math.ceil(collectAmount / 500_000) * 500_000)
  if (collectAmount >= 500_000) add(Math.ceil(collectAmount / 1_000_000) * 1_000_000)
  return Array.from(set).sort((a, b) => a - b).slice(0, 6)
}

export function changeBreakdown(changeAmount: number): Array<{ value: number; label: string; color: string; count: number }> {
  if (changeAmount <= 0) return []
  let rem = changeAmount
  const out: Array<{ value: number; label: string; color: string; count: number }> = []
  for (const n of VND_BANKNOTES) {
    if (rem >= n.value) {
      const count = Math.floor(rem / n.value)
      rem %= n.value
      out.push({ ...n, count })
    }
  }
  return out
}

export function shiftGreeting(): string {
  const h = new Date().getHours()
  if (h >= 5 && h < 11) return 'Chào buổi sáng'
  if (h >= 11 && h < 14) return 'Ca trưa thuận lợi'
  if (h >= 14 && h < 18) return 'Chào buổi chiều'
  return 'Ca tối cẩn thận nhé'
}

export function exportOrdersToCSV(orders: Order[], customerNameResolver: (o: Order) => string): void {
  const headers = [
    'Ngày giờ',
    'Mã OV',
    'Mã ĐGH',
    'Khách hàng',
    'SĐT',
    'Loại đơn',
    'Thanh toán',
    'Trạng thái',
    'Tổng đơn',
    'Điểm sử dụng',
    'Đã CK',
    'Thu khách',
    'Khách đã trả',
    'Thu ngân',
    'Địa chỉ',
    'Nội dung',
    'Ghi chú',
  ]
  const esc = (v: string | number | boolean) => `"${String(v ?? '').replace(/"/g, '""')}"`
  const rows = orders.map((o) =>
    [
      shortDateTimeVN(o.deliveryTime),
      o.invoiceCode,
      o.deliveryCode,
      customerNameResolver(o),
      o.customerPhone || o.customerPhoneHint || (o.customerPhoneLast4 ? `***${o.customerPhoneLast4}` : ''),
      o.orderType === 'GIAO_HANG' ? 'Giao hàng' : 'Tại siêu thị',
      paymentMeta(o.paymentMethod).label,
      statusMeta(o.status).label,
      o.totalAmount,
      o.pointsUsed,
      o.transferAmount,
      o.collectAmount,
      o.customerPaid ? 'Đã trả' : 'Khách nợ',
      o.cashierName,
      o.deliveryAddress,
      o.summary,
      o.note,
    ]
      .map(esc)
      .join(',')
  )
  const csv = '\uFEFF' + [headers.map(esc).join(','), ...rows].join('\n')
  const blob = new Blob([csv], { type: 'text/csv;charset=utf-8;' })
  const url = URL.createObjectURL(blob)
  const a = document.createElement('a')
  a.href = url
  a.download = `bhx_shipper_orders_${toLocalDateKey(new Date())}.csv`
  a.click()
  URL.revokeObjectURL(url)
}

export function parseVNDateTimeText(raw: string | undefined): string {
  const s = (raw || '').trim()
  const m = s.match(/(\d{1,2})\/(\d{1,2})\/(\d{4})\s+(\d{1,2}):(\d{2})/)
  if (m) {
    const day = Number(m[1])
    const month = Number(m[2])
    const year = Number(m[3])
    const hour = Number(m[4])
    const min = Number(m[5])
    const d = new Date(year, month - 1, day, hour, min)
    if (!Number.isNaN(d.getTime())) return d.toISOString()
  }
  return new Date().toISOString()
}

export function createUUID(): string {
  if (typeof crypto !== 'undefined' && crypto.randomUUID) {
    return crypto.randomUUID()
  }
  return 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replace(/[xy]/g, (c) => {
    const r = (Math.random() * 16) | 0
    const v = c === 'x' ? r : (r & 0x3) | 0x8
    return v.toString(16)
  })
}
