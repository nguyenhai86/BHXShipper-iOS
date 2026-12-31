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


export interface Cashier {
  id: string
  name: string
  isSafeDeposit: boolean
  isActive: boolean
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
  needsDistanceComplaint?: boolean
  systemDistanceKm?: number | null
  actualDistanceKm?: number | null
  distanceComplaintNote?: string
  distanceComplaintResolved?: boolean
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

export type VisualVibe = 'cyber' | 'hyper' | 'aurora'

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
  vibe?: VisualVibe
  liteMode?: boolean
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
  line_items_sum?: number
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
