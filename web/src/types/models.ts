export type OrderType = 'GIAO_HANG' | 'NHAN_TAI_SIEU_THI'
export type PaymentMethod = 'TIEN_MAT' | 'CHUYEN_KHOAN_ST' | 'CHUYEN_KHOAN_SHIPPER'
export type OrderStatus =
  | 'CHO_NOP_TIEN'
  | 'DA_GIAO_THU_NGAN'
  | 'DA_THANH_TOAN_CK'
  | 'LUU_VET_SIEU_THI'
  | 'HUY_HOAN'
export type OcrStatus = 'DONE' | 'PENDING' | 'MANUAL'
export type SyncStatus = 'PENDING' | 'SYNCING' | 'SYNCED' | 'FAILED'
export type CustomerSeverity = 'red' | 'amber' | 'green' | 'neutral'
export type LoyaltyBarcodeFormat = 'CODE128' | 'QR'
export type CustomerPromiseKind = 'HEN_CO_HANG' | 'NO_HANG'

export const SAFE_DEPOSIT_CASHIER_ID = 'cashier_safe_deposit'
export const SAFE_DEPOSIT_CASHIER_NAME = 'Đưa két'

export interface Cashier {
  id: string
  name: string
  isSafeDeposit: boolean
  syncStatus: SyncStatus
  createdAt: string
  updatedAt: string
}

export interface Customer {
  id: string
  name: string
  phone: string
  zaloName: string
  zaloLink: string
  hasNoZalo: boolean
  address: string
  latitude: number | null
  longitude: number | null
  mapUrl: string
  note: string
  severity: CustomerSeverity
  aiWarningSummary: string
  tags: string[]
  loyaltyBarcode: string
  loyaltyBarcodeFormat: LoyaltyBarcodeFormat
  syncStatus: SyncStatus
  createdAt: string
  updatedAt: string
}

export interface CustomerPhoto {
  id: string
  customerId: string
  customerPhone: string | null
  localPath: string | null
  cloudUrl: string | null
  sortOrder: number
  syncStatus: SyncStatus
  createdAt: string
  updatedAt: string
}

export interface HandoverBatch {
  id: string
  cashierId: string
  cashierName: string
  totalAmount: number
  orderCount: number
  collageLocalPath: string | null
  collageCloudUrl: string | null
  handoverTime: string
  note: string
  syncStatus: SyncStatus
  createdAt: string
  updatedAt: string
}

export interface Order {
  id: string
  customerId: string | null
  customerPhone: string | null
  handoverBatchId: string | null
  cashierId: string | null
  batchCaptureId: string | null
  orderType: OrderType
  paymentMethod: PaymentMethod
  status: OrderStatus
  invoiceCode: string
  deliveryCode: string
  deliverySlot: string
  summary: string
  deliveryTime: string
  totalAmount: number
  collectAmount: number
  transferAmount: number
  pointsUsed: number
  customerNameHint: string
  customerPhoneHint: string
  customerPhoneLast4: string
  receiverName: string
  receiverPhone: string
  deliveryAddress: string
  cashierName: string
  handoverTime: string | null
  localImagePath: string | null
  cloudImageUrl: string | null
  originalBatchImagePath: string | null
  ocrStatus: OcrStatus
  syncStatus: SyncStatus
  note: string
  staffCode: string
  customerPaid: boolean
  createdAt: string
  updatedAt: string
}

export interface CustomerPromise {
  id: string
  customerId: string | null
  customerPhone: string | null
  orderId: string | null
  kind: CustomerPromiseKind
  itemName: string
  customerNameSnapshot: string
  note: string
  dueDate: string | null
  isCompleted: boolean
  completedAt: string | null
  syncStatus: SyncStatus
  createdAt: string
  updatedAt: string
}

export interface CustomerInterest {
  id: string
  customerId: string | null
  customerPhone: string | null
  customerNameSnapshot: string
  productName: string
  productKey: string
  note: string
  isHighPriority: boolean
  lastContactedAt: string | null
  syncStatus: SyncStatus
  createdAt: string
  updatedAt: string
}

export interface PendingDeletion {
  tableName:
    | 'cashiers'
    | 'customers'
    | 'customer_photos'
    | 'handover_batches'
    | 'orders'
    | 'customer_promises'
    | 'customer_interests'
  recordId: string
  deletedAt: string
}

export interface GeminiAPIKeyEntry {
  id: string
  name: string
  apiKey: string
  model: string
  isEnabled: boolean
}

export type ZaloTemplateCategory =
  | 'arriving'
  | 'paid_online'
  | 'no_answer'
  | 'debt_reminder'
  | 'sales_offer'
  | 'custom'

export interface ZaloQuickTemplate {
  id: string
  title: string
  category: ZaloTemplateCategory
  body: string
}

export interface WebAppSettings {
  supabaseUrl: string
  supabaseAnonKey: string
  cloudSyncEnabled: boolean
  lastSyncDate: string | null
  geminiKeyEntries: GeminiAPIKeyEntry[]
  dailyOrderGoal: number
  estimatedBonusPerOrder: number
  openingChangeFund: number
  zaloTemplates: ZaloQuickTemplate[]
  theme: 'light' | 'dark'
}

export interface ShipperDatabase {
  cashiers: Cashier[]
  customers: Customer[]
  customerPhotos: CustomerPhoto[]
  handoverBatches: HandoverBatch[]
  orders: Order[]
  customerPromises: CustomerPromise[]
  customerInterests: CustomerInterest[]
  pendingDeletions: PendingDeletion[]
}

/** Tương thích 100% với file bhx_shipper_v4_backup_*.json xuất từ iPhone */
export interface IPhoneBackupPayload {
  exportedAt?: string
  cashiers?: Cashier[]
  customers?: Customer[]
  customerPhotos?: CustomerPhoto[]
  handoverBatches?: HandoverBatch[]
  orders?: Order[]
  customerPromises?: CustomerPromise[]
  customerInterests?: CustomerInterest[]
}

export interface ShiftCashReconciliation {
  totalPendingToShop: number
  pendingOrderCount: number
  cashInPocketExpected: number
  cashInPocketOrderCount: number
  personalBankExpected: number
  personalBankOrderCount: number
  unpaidInsidePending: number
  unpaidInsidePendingCount: number
  advancedForHandedOverDebts: number
  advancedDebtsCount: number
  totalCustomerDebtAll: number
  isBalanced: boolean
}

export interface GeminiExtractedItem {
  invoice_code?: string
  delivery_code?: string
  delivery_slot?: string
  delivery_time_text?: string
  summary?: string
  has_shipping_fee_line?: boolean
  has_bank_transfer_line?: boolean
  is_store_pickup?: boolean
  total_amount?: number
  collect_amount?: number
  transfer_amount?: number
  points_used?: number
  payment_method?: 'TIEN_MAT' | 'CHUYEN_KHOAN_ST'
  customer_name?: string
  customer_phone?: string
  customer_phone_last4?: string
  receiver_name?: string
  receiver_phone?: string
  delivery_address?: string
  note?: string
  staff_code?: string
}

export interface GeminiImageAnalysisResult {
  source_type: 'receipt_photo' | 'app_screenshot'
  items: GeminiExtractedItem[]
}

export const GEMINI_MODEL_OPTIONS = [
  { id: 'gemini-3.5-flash-lite', label: 'Gemini 3.5 Flash-Lite (Khuyên dùng - Miễn phí)' },
  { id: 'gemini-3-flash-preview', label: 'Gemini 3 Flash Preview (Chính xác cao)' },
  { id: 'gemini-flash-lite-latest', label: 'Gemini Flash-Lite Latest (Tự động)' },
  { id: 'gemini-2.5-flash', label: 'Gemini 2.5 Flash (Key cũ)' },
  { id: 'gemini-3.5-flash', label: 'Gemini 3.5 Flash' },
  { id: 'gemini-3.6-flash', label: 'Gemini 3.6 Flash' },
  { id: 'gemini-3.8-flash', label: 'Gemini 3.8 Flash' },
]

export const DEFAULT_CUSTOMER_TAGS = [
  'Hay bùng hàng',
  'Khó tính',
  'Yêu cầu bỏ bọc',
  'Gọi trước',
  'Kiểm hàng kỹ',
  'Giao giờ HC',
  'Nhà chó dữ',
  'Khách quen',
  'Dễ tính',
  'Hay CK',
]

export const ZALO_FORMULA_TOKENS = [
  { token: '{ten}', label: 'Tên khách', sample: 'Chị Lan' },
  { token: '{tien}', label: 'Tiền thu', sample: '235.000đ' },
  { token: '{tong_tien}', label: 'Tổng bill', sample: '250.000đ' },
  { token: '{ngay}', label: 'Ngày đơn', sample: '22/12' },
  { token: '{gio}', label: 'Khung giờ', sample: '14:00 - 16:00' },
  { token: '{mon}', label: 'Món hàng', sample: 'Sữa chua, mì gói' },
  { token: '{dia_chi}', label: 'Địa chỉ', sample: '123 Lê Lợi' },
  { token: '{ma_ov}', label: 'Mã OV', sample: 'OV214355611103957' },
  { token: '{ma_dgh}', label: 'Mã ĐGH', sample: '127154490310' },
  { token: '{sdt}', label: 'SĐT khách', sample: '0909123456' },
] as const

export const DEFAULT_ZALO_TEMPLATES: ZaloQuickTemplate[] = [
  {
    id: 'tpl_arriving_cash',
    title: 'Báo sắp giao (thu tiền)',
    category: 'arriving',
    body: 'Chào {ten}, em bên Bách Hóa Xanh đang giao đơn {tien} tới địa chỉ {dia_chi}, khoảng 5–10 phút nữa em tới ạ!',
  },
  {
    id: 'tpl_arriving_ck',
    title: 'Báo giao đơn đã CK (0đ)',
    category: 'paid_online',
    body: 'Chào {ten}, em bên Bách Hóa Xanh chuẩn bị giao đơn đã thanh toán chuyển khoản (0đ) tới nhà mình ạ. Em để trước cổng hay giao tận tay ạ?',
  },
  {
    id: 'tpl_no_answer',
    title: 'Gọi không nghe máy',
    category: 'no_answer',
    body: 'Chào {ten}, em bên Bách Hóa Xanh vừa gọi giao đơn nhưng chưa thấy mình bắt máy. Khi nào tiện nhận hàng {ten} nhắn lại giúp em nhé!',
  },
  {
    id: 'tpl_debt',
    title: 'Nhắc đơn chưa thanh toán',
    category: 'debt_reminder',
    body: 'Chào {ten}, em bên Bách Hóa Xanh gửi lại thông tin đơn ngày {ngay} số tiền {tien} còn chưa thanh toán. Khi nào tiện {ten} gửi giúp em nha, em cảm ơn ạ!',
  },
  {
    id: 'tpl_sales',
    title: 'Báo có hàng / Chào hàng',
    category: 'sales_offer',
    body: 'Chào {ten}, hôm nay Bách Hóa Xanh mới về {mon} rất tươi ngon giá tốt, {ten} có lấy thêm không để em mang qua luôn ạ?',
  },
]

export const VND_BANKNOTES = [
  { value: 500_000, label: '500k', color: '#1472a6' },
  { value: 200_000, label: '200k', color: '#c75729' },
  { value: 100_000, label: '100k', color: '#248c47' },
  { value: 50_000, label: '50k', color: '#c73d6b' },
  { value: 20_000, label: '20k', color: '#2666c7' },
  { value: 10_000, label: '10k', color: '#c28f1f' },
  { value: 5_000, label: '5k', color: '#387aa3' },
  { value: 2_000, label: '2k', color: '#7a705c' },
  { value: 1_000, label: '1k', color: '#857566' },
] as const

export function defaultOrderStatus(
  orderType: OrderType,
  paymentMethod: PaymentMethod,
  collectAmount: number,
  cashierName = ''
): OrderStatus {
  if (cashierName.trim()) return 'DA_GIAO_THU_NGAN'
  if (paymentMethod === 'CHUYEN_KHOAN_SHIPPER' && collectAmount > 0) return 'CHO_NOP_TIEN'
  if (orderType === 'NHAN_TAI_SIEU_THI') return 'LUU_VET_SIEU_THI'
  if (paymentMethod === 'CHUYEN_KHOAN_ST' && collectAmount === 0) return 'DA_THANH_TOAN_CK'
  if (collectAmount === 0 && paymentMethod === 'TIEN_MAT') return 'DA_THANH_TOAN_CK'
  return 'CHO_NOP_TIEN'
}

export function needsCashHandover(order: Order): boolean {
  return order.status === 'CHO_NOP_TIEN' && order.collectAmount > 0
}

export function isCustomerOwing(order: Order): boolean {
  return !order.customerPaid && order.status !== 'HUY_HOAN' && (order.collectAmount > 0 || order.totalAmount > 0)
}

export function customerOwedAmount(order: Order): number {
  if (!isCustomerOwing(order)) return 0
  return order.collectAmount > 0 ? order.collectAmount : order.totalAmount
}
