import type { GeminiAPIKeyEntry, GeminiExtractedItem, GeminiImageAnalysisResult } from '../domain'
import { logAppError } from './errorLogger'

export type AIProviderType = 'gemini' | 'openrouter' | 'groq' | 'openai'

const GEMINI_FALLBACK_MODELS = [
  'gemini-3.5-flash-lite',
  'gemini-2.5-flash-lite',
  'gemini-3-flash-preview',
  'gemini-3.8-flash',
  'gemini-3.6-flash',
  'gemini-2.5-flash',
]
const OPENROUTER_FALLBACK_MODELS = [
  'openrouter/free',
  'google/gemma-4-31b-it:free',
  'google/gemma-4-26b-a4b-it:free',
  'nvidia/nemotron-3.5-super-vl:free',
  'particle-ai/particle-1:free',
]
const GROQ_FALLBACK_MODELS = ['qwen/qwen3.8-27b']
const OPENAI_FALLBACK_MODELS = ['gpt-4o-mini', 'gpt-4.1-mini', 'gpt-4o']

let geminiProxyDisabled = false
let openAIProxyDisabled = false

let roundRobinCursor = 0

export function detectAIProvider(apiKey: string, model?: string): AIProviderType {
  const cleanKey = (apiKey || '').trim().toLowerCase()
  if (cleanKey.startsWith('sk-or-')) return 'openrouter'
  if (cleanKey.startsWith('gsk_')) return 'groq'
  if (cleanKey.startsWith('sk-')) return 'openai'
  if (cleanKey.startsWith('aiza')) return 'gemini'

  const cleanModel = (model || '').trim().toLowerCase()
  if (cleanModel === 'openrouter/free' || cleanModel.endsWith(':free') || (cleanModel.includes('/') && !cleanModel.startsWith('qwen/'))) {
    return 'openrouter'
  }
  if (cleanModel.startsWith('qwen/') || cleanModel.startsWith('llama-')) return 'groq'
  if (/^(gpt-|o4-|o3-|chatgpt-)/.test(cleanModel)) return 'openai'
  return 'gemini'
}

export function providerDisplayLabel(provider: AIProviderType): string {
  switch (provider) {
    case 'openrouter':
      return 'OpenRouter'
    case 'groq':
      return 'Groq'
    case 'openai':
      return 'ChatGPT'
    default:
      return 'Gemini'
  }
}

export function isOpenAIEntry(apiKey: string, model?: string): boolean {
  return detectAIProvider(apiKey, model) === 'openai'
}

export function resolveEffectiveModel(entry: Pick<GeminiAPIKeyEntry, 'apiKey' | 'model'>): string {
  const raw = (entry.model || '').trim()
  const lower = raw.toLowerCase()
  const provider = detectAIProvider(entry.apiKey, raw)
  switch (provider) {
    case 'openrouter':
      if (!raw || (!lower.includes('/') && !lower.endsWith(':free'))) return 'openrouter/free'
      return raw
    case 'groq':
      if (!raw || lower.includes('gemini') || lower.startsWith('gpt-') || lower.endsWith(':free') || lower === 'openrouter/free') {
        return 'qwen/qwen3.8-27b'
      }
      return raw
    case 'openai':
      if (!raw || lower.includes('gemini') || lower.includes('/')) return 'gpt-4o-mini'
      return raw
    default:
      if (!raw || lower.includes('/') || /^(gpt-|o4-|o3-)/.test(lower)) return 'gemini-3.5-flash-lite'
      return raw
  }
}

export interface MoneyCheckResult {
  isMatched: boolean
  expectedCollect: number
  difference: number
  explanation: string
}

/**
 * Kiểm tra khớp tiền giống iOS V6.0:
 * Hỗ trợ cả 2 trường hợp trên phiếu BHX khi có trừ điểm Quà Tặng VIP / PMH:
 * - Case A (Gross): totalAmount chưa trừ điểm -> total - points - transfer ≈ collect
 * - Case B (Net): totalAmount là dòng "Cần thanh toán / Thành tiền" đã trừ điểm sẵn -> total - transfer ≈ collect
 */
export function evaluateOrderMoneyCheck(params: {
  totalAmount: number
  pointsUsed: number
  transferAmount: number
  collectAmount: number
}): MoneyCheckResult {
  const { totalAmount, pointsUsed, transferAmount, collectAmount } = params
  if (totalAmount <= 0 && collectAmount <= 0) {
    return { isMatched: true, expectedCollect: 0, difference: 0, explanation: 'Khớp số tiền' }
  }

  const expectedAfterPoints = Math.max(0, totalAmount - pointsUsed - transferAmount)
  const diffAfterPoints = Math.abs(expectedAfterPoints - collectAmount)
  if (diffAfterPoints <= 1000) {
    return {
      isMatched: true,
      expectedCollect: expectedAfterPoints,
      difference: diffAfterPoints,
      explanation: pointsUsed > 0 ? 'Khớp (đã trừ điểm / PMH)' : 'Khớp số tiền',
    }
  }

  if (pointsUsed > 0) {
    const expectedNet = Math.max(0, totalAmount - transferAmount)
    const diffNet = Math.abs(expectedNet - collectAmount)
    if (diffNet <= 1000) {
      return {
        isMatched: true,
        expectedCollect: expectedNet,
        difference: diffNet,
        explanation: 'Khớp (tổng phiếu đã trừ điểm Quà Tặng VIP)',
      }
    }
  }

  return {
    isMatched: false,
    expectedCollect: expectedAfterPoints,
    difference: diffAfterPoints,
    explanation: `Lệch ${diffAfterPoints.toLocaleString('vi-VN')}đ so với dự tính (${expectedAfterPoints.toLocaleString('vi-VN')}đ)`,
  }
}

export async function compressImageToJpegBase64(
  file: Blob,
  maxDimension = 2048,
  quality = 0.85
): Promise<{ base64: string; dataUrl: string; blob: Blob }> {
  const bitmapUrl = URL.createObjectURL(file)
  try {
    const img = await new Promise<HTMLImageElement>((resolve, reject) => {
      const el = new Image()
      el.onload = () => resolve(el)
      el.onerror = () => reject(new Error('Không thể đọc ảnh này.'))
      el.src = bitmapUrl
    })

    let w = img.naturalWidth || img.width
    let h = img.naturalHeight || img.height
    if (w > maxDimension || h > maxDimension) {
      const ratio = Math.min(maxDimension / w, maxDimension / h)
      w = Math.round(w * ratio)
      h = Math.round(h * ratio)
    }

    const canvas = document.createElement('canvas')
    canvas.width = Math.max(1, w)
    canvas.height = Math.max(1, h)
    const ctx = canvas.getContext('2d')
    if (!ctx) throw new Error('Trình duyệt không hỗ trợ canvas nén ảnh.')
    ctx.drawImage(img, 0, 0, canvas.width, canvas.height)

    const dataUrl = canvas.toDataURL('image/jpeg', quality)
    const base64 = dataUrl.split(',')[1] || ''
    const blob = await new Promise<Blob>((resolve, reject) => {
      canvas.toBlob(
        (b) => (b ? resolve(b) : reject(new Error('Không thể tạo JPEG blob.'))),
        'image/jpeg',
        quality
      )
    })
    return { base64, dataUrl, blob }
  } finally {
    URL.revokeObjectURL(bitmapUrl)
  }
}

const BHX_RECEIPT_PROMPT = `Bạn là chuyên gia OCR hóa đơn Bách Hóa Xanh (BHX) và ảnh chụp màn hình App giao hàng BHX tại Việt Nam.
Phân tích ảnh và trả về DUY NHẤT một JSON hợp lệ (KHÔNG kèm markdown \`\`\`json, KHÔNG giải thích) theo cấu trúc:
{
  "source_type": "receipt_photo" | "app_screenshot",
  "items": [
    {
      "invoice_code": "Mã OV gồm 17 ký tự bắt đầu bằng OV + 15 chữ số, vd OV214355611103957, nếu không có để chuỗi rỗng",
      "delivery_code": "Mã ĐGH (12 chữ số) nếu có, vd 127154490310",
      "delivery_slot": "Khung giờ giao hàng nếu có, vd 14:00 - 16:00",
      "delivery_time_text": "dd/MM/yyyy HH:mm lấy trên hóa đơn nếu có",
      "summary": "Tóm tắt ngắn 2-5 món chính cách nhau bởi dấu phẩy",
      "has_shipping_fee_line": true/false,
      "has_bank_transfer_line": true/false,
      "is_store_pickup": true/false,
      "line_items_sum": 0,
      "total_amount": 0,
      "collect_amount": 0,
      "transfer_amount": 0,
      "points_used": 0,
      "payment_method": "TIEN_MAT" | "CHUYEN_KHOAN_ST",
      "customer_name": "Tên khách hàng (chỉ tên, bỏ Mr/Ms/Anh/Chị thừa nếu rõ)",
      "customer_phone": "SĐT đầy đủ 10 số nếu hiện đủ, nếu bị che dấu * thì để chuỗi rỗng",
      "customer_phone_last4": "4 số cuối SĐT khách hàng nếu có",
      "receiver_name": "Tên người nhận nếu khác khách hàng",
      "receiver_phone": "SĐT người nhận nếu có",
      "delivery_address": "Địa chỉ giao hàng đầy đủ nếu thấy",
      "note": "Ghi chú giao hàng nếu thấy",
      "staff_code": "Mã nhân viên / thu ngân in trên phiếu nếu thấy"
    }
  ]
}

QUY TẮC SỐ TIỀN & ĐỘ CHÍNH XÁC CỰC KỲ QUAN TRỌNG CHO PHIẾU BHX:
1. Tất cả số tiền là SỐ NGUYÊN VNĐ (ví dụ 155000, KHÔNG phải 155 hay 155.000). Chú ý giấy in nhiệt hay bị 1 vệt sọc trắng dọc làm đứt nét số 0/5/8 — hãy đối chiếu kỹ cột Thành tiền!
2. "line_items_sum": Cộng tổng cột Thành tiền bên phải của TẤT CẢ các dòng mặt hàng nhìn thấy trên phiếu (để đối chiếu kiểm toán học với total_amount; nếu không rõ để 0).
3. Khi khách dùng ĐIỂM TÍCH LŨY / QUÀ TẶNG VIP / TRỪ ĐIỂM / PMH / PHIẾU MUA HÀNG / ĐỔI ĐIỂM:
   - Phải trích xuất giá trị VNĐ đã trừ vào "points_used" (lưu ý: nếu phiếu ghi "Trừ điểm: -20 điểm (20.000đ)" hoặc "Sử dụng 15 điểm = 15.000đ" thì points_used = 20000 hoặc 15000 VNĐ; nếu ghi "20" điểm thì 1 điểm Quà Tặng VIP = 1.000đ -> 20000).
   - "total_amount" là TỔNG TIỀN HÀNG TRƯỚC KHI TRỪ ĐIỂM & CHUYỂN KHOẢN (dòng "Tổng tiền hàng" / "Tổng cộng" gốc trước khi trừ điểm).
   - "collect_amount" là số tiền CUỐI CÙNG Shipper phải thu của khách (dòng "Tiền phải thu" / "Cần thanh toán" / "Còn lại phải thu" / "Khách phải trả"). Nếu khách đã chuyển khoản toàn bộ hoặc dùng điểm hết -> collect_amount = 0.
4. Nếu thấy dòng "Đã thanh toán online" / "Chuyển khoản" / "VNPay" / "Momo" / "ZaloPay" / "OnePay":
   - Ghi số tiền đã chuyển vào "transfer_amount", đặt has_bank_transfer_line = true.
   - Nếu collect_amount = 0 và có chuyển khoản -> payment_method = "CHUYEN_KHOAN_ST".
5. Nếu là hóa đơn nhận tại siêu thị (không giao hàng, không có phí ship và ghi "Nhận tại siêu thị"): is_store_pickup = true.
6. Nếu ảnh chụp nhiều đơn trong danh sách App giao hàng, trả về từng đơn trong mảng "items".`

function normalizeMoney(val: unknown): number {
  if (typeof val === 'number' && Number.isFinite(val)) return Math.max(0, Math.round(val))
  if (typeof val === 'string') {
    const cleaned = val.replace(/[^\d-]/g, '')
    const parsed = Number(cleaned)
    return Number.isFinite(parsed) ? Math.max(0, Math.round(parsed)) : 0
  }
  return 0
}

function sanitizeExtractedItem(raw: Record<string, unknown>, qrVerifiedOV?: string | null): GeminiExtractedItem {
  let total = normalizeMoney(raw.total_amount)
  let collect = normalizeMoney(raw.collect_amount)
  const transfer = normalizeMoney(raw.transfer_amount)
  let points = normalizeMoney(raw.points_used)
  const lineItemsSum = normalizeMoney(raw.line_items_sum)

  // Tự động quy đổi điểm raw (< 1000 điểm) sang VNĐ (1 điểm Quà Tặng VIP = 1.000đ) nếu khớp chênh lệch
  if (points > 0 && points < 1000) {
    const scaled = points * 1000
    const gap = total - transfer - collect
    if (Math.abs(gap - scaled) <= 1000 || total >= scaled) {
      points = scaled
    }
  }

  // Nếu total_amount == 0 nhưng collect + transfer + points > 0 -> suy ra total
  if (total === 0 && (collect > 0 || transfer > 0 || points > 0)) {
    total = collect + transfer + points
  }

  // Cấp độ 4: Sửa lỗi sọc trắng đầu in nhiệt khiến tiền thu bị lẻ không phải bội số 500đ (VD 192.100 hoặc 192.008)
  if (collect > 0 && collect % 500 !== 0) {
    const expected = Math.max(0, total - points - transfer)
    const fromSum = lineItemsSum > 0 ? Math.max(0, lineItemsSum - points - transfer) : 0
    if (expected > 0 && expected % 500 === 0 && Math.abs(expected - collect) <= 1000) {
      collect = expected
    } else if (fromSum > 0 && fromSum % 500 === 0 && Math.abs(fromSum - collect) <= 1000) {
      collect = fromSum
    }
  }

  const hasBankLine = Boolean(raw.has_bank_transfer_line) || transfer > 0
  let paymentMethod: 'TIEN_MAT' | 'CHUYEN_KHOAN_ST' =
    raw.payment_method === 'CHUYEN_KHOAN_ST' ? 'CHUYEN_KHOAN_ST' : 'TIEN_MAT'

  if (collect === 0 && (hasBankLine || transfer > 0)) {
    paymentMethod = 'CHUYEN_KHOAN_ST'
  }
  // Tránh trường hợp collect > total vô lý do OCR đọc nhầm
  if (collect > total && total > 0 && points === 0 && transfer === 0) {
    total = collect
  }

  const rawOV = String(raw.invoice_code ?? '')
    .toUpperCase()
    .replace(/^0V/, 'OV')
    .replace(/[^A-Z0-9]/g, '')
  // Cấp độ 3: Nếu mã QR giải mã ra OV 17 ký tự hợp lệ -> luôn chốt cứng làm chuẩn 100%!
  const invoiceCode = qrVerifiedOV && /^OV\d{15}$/.test(qrVerifiedOV) ? qrVerifiedOV : rawOV

  // Chặn lỗi OCR đọc nhầm năm tương lai (VD 2026 -> 2028)
  const currentYear = new Date().getFullYear()
  let deliveryTimeText = String(raw.delivery_time_text ?? '').trim()
  deliveryTimeText = deliveryTimeText.replace(/\/(\d{4})\b/, (m, yrStr: string) => {
    const yr = Number(yrStr)
    return Number.isFinite(yr) && yr > currentYear ? `/${currentYear}` : m
  })

  const deliveryCode = String(raw.delivery_code ?? '').replace(/\D/g, '')
  const rawPhone = String(raw.customer_phone ?? '').replace(/\D/g, '')
  const phone = rawPhone.length >= 9 && rawPhone.length <= 12 ? rawPhone : ''
  const last4Raw = String(raw.customer_phone_last4 ?? '').replace(/\D/g, '')
  const last4 = last4Raw.length >= 4 ? last4Raw.slice(-4) : phone.length >= 4 ? phone.slice(-4) : ''

  return {
    invoice_code: invoiceCode,
    delivery_code: deliveryCode,
    delivery_slot: String(raw.delivery_slot ?? '').trim(),
    delivery_time_text: deliveryTimeText,
    summary: String(raw.summary ?? '').trim(),
    has_shipping_fee_line: Boolean(raw.has_shipping_fee_line),
    has_bank_transfer_line: hasBankLine,
    is_store_pickup: Boolean(raw.is_store_pickup),
    line_items_sum: lineItemsSum,
    total_amount: total,
    collect_amount: collect,
    transfer_amount: transfer,
    points_used: points,
    payment_method: paymentMethod,
    customer_name: String(raw.customer_name ?? '').trim(),
    customer_phone: phone,
    customer_phone_last4: last4,
    receiver_name: String(raw.receiver_name ?? '').trim(),
    receiver_phone: String(raw.receiver_phone ?? '').replace(/\D/g, ''),
    delivery_address: String(raw.delivery_address ?? '').trim(),
    note: String(raw.note ?? '').trim(),
    staff_code: String(raw.staff_code ?? '').trim(),
  }
}

function extractJsonText(rawText: string): string {
  const trimmed = rawText.trim()
  const fenceMatch = trimmed.match(/```(?:json)?\s*([\s\S]*?)```/i)
  if (fenceMatch && fenceMatch[1]) return fenceMatch[1].trim()
  const start = trimmed.indexOf('{')
  const end = trimmed.lastIndexOf('}')
  if (start >= 0 && end > start) return trimmed.slice(start, end + 1)
  return trimmed
}

function canUseGeminiServerProxy(): boolean {
  return typeof window !== 'undefined' && (window.location.protocol === 'https:' || window.location.protocol === 'http:')
}

async function fetchGeminiGenerate(
  apiKey: string,
  model: string,
  payload: unknown,
  timeoutMs = 38_000
): Promise<Response> {
  const cleanKey = apiKey.replace(/[\s"'`]+/g, '')
  const body = JSON.stringify(payload)

  // Ưu tiên đi qua Cloudflare Edge / Server Proxy trước để vượt mọi mạng chặn Google ở Việt Nam
  if (canUseGeminiServerProxy() && !geminiProxyDisabled) {
    const proxyController = new AbortController()
    const proxyTimer = window.setTimeout(() => proxyController.abort(), timeoutMs)
    try {
      const proxyRes = await fetch('/api/gemini-proxy', {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'x-goog-api-key': cleanKey,
          'x-gemini-model': model,
        },
        signal: proxyController.signal,
        body,
      })
      window.clearTimeout(proxyTimer)
      if (proxyRes.headers.has('X-Proxy-Mode')) {
        return proxyRes
      }
      // Host tĩnh không có /api/gemini-proxy -> tắt proxy cho phiên này và gọi trực tiếp
      geminiProxyDisabled = true
    } catch {
      window.clearTimeout(proxyTimer)
      // Fallback sang gọi trực tiếp nếu proxy lỗi mạng cục bộ
    }
  }

  const controller = new AbortController()
  const timer = window.setTimeout(() => controller.abort(), timeoutMs)
  try {
    const endpoint = `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent`
    return await fetch(endpoint, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'x-goog-api-key': cleanKey,
      },
      signal: controller.signal,
      body,
    })
  } finally {
    window.clearTimeout(timer)
  }
}

const keyModelCooldownUntil = new Map<string, number>()

function cooldownSlotKey(model: string, apiKey: string): string {
  return `${model}|${apiKey.slice(-8)}`
}

function isSlotCoolingDown(model: string, apiKey: string): boolean {
  const slot = cooldownSlotKey(model, apiKey)
  const until = keyModelCooldownUntil.get(slot)
  if (!until) return false
  if (until > Date.now()) return true
  keyModelCooldownUntil.delete(slot)
  return false
}

function markSlotCooldown(model: string, apiKey: string, status?: number): void {
  let durationMs = 10_000
  if (status === 404) durationMs = 6 * 3600_000
  else if (status === 401 || status === 403) durationMs = 300_000
  else if (status === 429) durationMs = 65_000
  else if (status === 500 || status === 502 || status === 503 || status === 504) durationMs = 20_000
  keyModelCooldownUntil.set(cooldownSlotKey(model, apiKey), Date.now() + durationMs)
}

function openAICompatibleDirectUrl(provider: AIProviderType): string {
  if (provider === 'openrouter') return 'https://openrouter.ai/api/v1/chat/completions'
  if (provider === 'groq') return 'https://api.groq.com/openai/v1/chat/completions'
  return 'https://api.openai.com/v1/chat/completions'
}

async function fetchOpenAICompatibleChat(
  provider: AIProviderType,
  apiKey: string,
  payload: unknown,
  timeoutMs = 38_000
): Promise<Response> {
  const cleanKey = apiKey.replace(/[\s"'`]+/g, '')
  const body = JSON.stringify(payload)

  if (canUseGeminiServerProxy() && !openAIProxyDisabled) {
    const proxyController = new AbortController()
    const proxyTimer = window.setTimeout(() => proxyController.abort(), timeoutMs)
    try {
      const proxyRes = await fetch('/api/openai-proxy', {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          Authorization: `Bearer ${cleanKey}`,
          'x-ai-provider': provider,
        },
        signal: proxyController.signal,
        body,
      })
      window.clearTimeout(proxyTimer)
      if (proxyRes.headers.has('X-Proxy-Mode')) {
        return proxyRes
      }
      openAIProxyDisabled = true
    } catch {
      window.clearTimeout(proxyTimer)
    }
  }

  const controller = new AbortController()
  const timer = window.setTimeout(() => controller.abort(), timeoutMs)
  const headers: Record<string, string> = {
    'Content-Type': 'application/json',
    Authorization: `Bearer ${cleanKey}`,
  }
  if (provider === 'openrouter') {
    headers['HTTP-Referer'] = 'https://bhx-hai86-ship.pages.dev'
    headers['X-Title'] = 'BHX Shipper'
  }
  try {
    return await fetch(openAICompatibleDirectUrl(provider), {
      method: 'POST',
      headers,
      signal: controller.signal,
      body,
    })
  } finally {
    window.clearTimeout(timer)
  }
}

async function callOpenAICompatibleVisionOnce(
  provider: AIProviderType,
  apiKey: string,
  model: string,
  base64Jpeg: string,
  qrVerifiedOV?: string | null,
  timeoutMs = 38_000,
  allowResponseFormat = true
): Promise<GeminiImageAnalysisResult> {
  const qrNote =
    qrVerifiedOV && /^OV\d{15}$/.test(qrVerifiedOV)
      ? `\nMÃ QR CHUẨN TUYỆT ĐỐI 100% ĐÃ GIẢI MÃ TỪ GÓC PHẢI HÓA ĐƠN: "${qrVerifiedOV}" -> BẮT BUỘC dùng đúng mã này cho "invoice_code" của hóa đơn này!`
      : ''

  const isReasoning = /^(o3-|o4-)/i.test(model)
  const imgUrlObj: Record<string, unknown> = {
    url: `data:image/jpeg;base64,${base64Jpeg}`,
  }
  if (provider === 'openai') {
    imgUrlObj.detail = 'high'
  }

  const payload: Record<string, unknown> = {
    model,
    messages: [
      {
        role: 'user',
        content: [
          { type: 'text', text: BHX_RECEIPT_PROMPT + qrNote },
          {
            type: 'image_url',
            image_url: imgUrlObj,
          },
        ],
      },
    ],
  }
  if (!isReasoning) {
    payload.temperature = 0.05
  }
  if (allowResponseFormat && provider !== 'openrouter') {
    payload.response_format = { type: 'json_object' }
  }

  const res = await fetchOpenAICompatibleChat(provider, apiKey, payload, timeoutMs)
  if (!res.ok) {
    let msg = `HTTP ${res.status}`
    try {
      const errJson = await res.json()
      msg = errJson?.error?.message || msg
    } catch {
      // ignore
    }
    if (
      allowResponseFormat &&
      res.status === 400 &&
      (msg.toLowerCase().includes('response_format') || msg.toLowerCase().includes('json_object'))
    ) {
      return callOpenAICompatibleVisionOnce(provider, apiKey, model, base64Jpeg, qrVerifiedOV, timeoutMs, false)
    }
    const err = new Error(msg) as Error & { status?: number }
    err.status = res.status
    throw err
  }

  const data = await res.json()
  const rawContent = data?.choices?.[0]?.message?.content
  const candidateText: string =
    typeof rawContent === 'string'
      ? rawContent
      : Array.isArray(rawContent)
        ? rawContent.map((b: { text?: string }) => b?.text || '').join('\n')
        : ''

  if (!candidateText.trim()) {
    throw new Error(`${providerDisplayLabel(provider)} trả về nội dung rỗng.`)
  }

  const parsed = JSON.parse(extractJsonText(candidateText)) as {
    source_type?: string
    items?: Record<string, unknown>[]
  }

  const rawItems = Array.isArray(parsed.items) ? parsed.items : []
  const lockQrForSingle = rawItems.length === 1 ? qrVerifiedOV : null
  const items = rawItems.map((it) => sanitizeExtractedItem(it, lockQrForSingle))
  return {
    source_type: parsed.source_type === 'app_screenshot' ? 'app_screenshot' : 'receipt_photo',
    items,
  }
}

function supportsZeroThinkingModel(model: string): boolean {
  const lower = model.toLowerCase()
  return lower.includes('flash') && (lower.includes('2.5') || lower.includes('gemini-3') || lower.includes('latest'))
}

async function callGeminiVisionOnce(
  apiKey: string,
  model: string,
  base64Jpeg: string,
  qrVerifiedOV?: string | null,
  timeoutMs = 34_000,
  allowThinkingOptimization = true
): Promise<GeminiImageAnalysisResult> {
  const qrNote =
    qrVerifiedOV && /^OV\d{15}$/.test(qrVerifiedOV)
      ? `\nMÃ QR CHUẨN TUYỆT ĐỐI 100% ĐÃ GIẢI MÃ TỪ GÓC PHẢI HÓA ĐƠN: "${qrVerifiedOV}" -> BẮT BUỘC dùng đúng mã này cho "invoice_code" của hóa đơn này!`
      : ''

  const appliedZeroThinking = allowThinkingOptimization && supportsZeroThinkingModel(model)
  const generationConfig: Record<string, unknown> = {
    temperature: 0.05,
    mediaResolution: 'MEDIA_RESOLUTION_HIGH',
    responseMimeType: 'application/json',
  }
  if (appliedZeroThinking) {
    if (model.toLowerCase().includes('gemini-3')) {
      generationConfig.thinkingConfig = { thinkingLevel: 'MINIMAL' }
    } else {
      generationConfig.thinkingConfig = { thinkingBudget: 0 }
    }
  }

  const res = await fetchGeminiGenerate(
    apiKey,
    model,
    {
      contents: [
        {
          parts: [
            { text: BHX_RECEIPT_PROMPT + qrNote },
            {
              inlineData: {
                mimeType: 'image/jpeg',
                data: base64Jpeg,
              },
            },
          ],
        },
      ],
      generationConfig,
    },
    timeoutMs
  )

  if (!res.ok) {
    let msg = `HTTP ${res.status}`
    try {
      const errJson = await res.json()
      msg = errJson?.error?.message || msg
    } catch {
      // ignore
    }
    if (appliedZeroThinking && res.status === 400) {
      return callGeminiVisionOnce(apiKey, model, base64Jpeg, qrVerifiedOV, timeoutMs, false)
    }
    const err = new Error(msg) as Error & { status?: number }
    err.status = res.status
    throw err
  }

  const data = await res.json()
  const rawParts: Array<{ text?: string; thought?: boolean }> = data?.candidates?.[0]?.content?.parts || []
  // Lọc bỏ các phần "thought: true" của Gemini 2.5/3/3.5 để không làm hỏng JSON kết quả
  const nonThoughtParts = rawParts.filter((p) => p && p.thought !== true)
  const effectiveParts = nonThoughtParts.length > 0 ? nonThoughtParts : rawParts
  const candidateText: string = effectiveParts.map((p) => p.text || '').join('\n')

  if (!candidateText.trim()) {
    throw new Error('Gemini trả về nội dung rỗng.')
  }

  const parsed = JSON.parse(extractJsonText(candidateText)) as {
    source_type?: string
    items?: Record<string, unknown>[]
  }

  const rawItems = Array.isArray(parsed.items) ? parsed.items : []
  const lockQrForSingle = rawItems.length === 1 ? qrVerifiedOV : null
  const items = rawItems.map((it) => sanitizeExtractedItem(it, lockQrForSingle))
  return {
    source_type: parsed.source_type === 'app_screenshot' ? 'app_screenshot' : 'receipt_photo',
    items,
  }
}

function fallbackModelsForProvider(provider: AIProviderType): string[] {
  if (provider === 'openrouter') return OPENROUTER_FALLBACK_MODELS
  if (provider === 'groq') return GROQ_FALLBACK_MODELS
  if (provider === 'openai') return OPENAI_FALLBACK_MODELS
  return GEMINI_FALLBACK_MODELS
}

function isFallbackOnlyKeyEntry(entry: GeminiAPIKeyEntry): boolean {
  const model = resolveEffectiveModel(entry).trim().toLowerCase()
  const provider = detectAIProvider(entry.apiKey, model)
  return provider === 'openrouter' && (model === '' || model === 'openrouter/free' || model.endsWith(':free'))
}

let fallbackRoundRobinCursor = 0

export async function analyzeReceiptWithGemini(
  base64Jpeg: string,
  keyEntries: GeminiAPIKeyEntry[],
  qrVerifiedOV?: string | null
): Promise<{ result: GeminiImageAnalysisResult; usedKeyName: string; usedModel: string }> {
  const activeKeys = keyEntries.filter((k) => k.isEnabled && k.apiKey.trim().length > 0)
  if (activeKeys.length === 0) {
    throw new Error('Chưa có AI API Key (Gemini / OpenRouter / Groq / ChatGPT) nào được bật. Vui lòng vào Cài đặt để thêm Key.')
  }

  // Tách 2 tầng ưu tiên: Tầng 1 xoay vòng đều các Key chính (Gemini...), Tầng 2 dự phòng (OpenRouter Free) chỉ chạy khi toàn bộ Tầng 1 lỗi/hết lượt
  const primaryRaw = activeKeys.filter((k) => !isFallbackOnlyKeyEntry(k))
  const fallbackRaw = activeKeys.filter((k) => isFallbackOnlyKeyEntry(k))

  const tiers: Array<{ tierName: 'primary' | 'fallback'; keys: GeminiAPIKeyEntry[] }> = []
  if (primaryRaw.length > 0) {
    const startIdx = roundRobinCursor % primaryRaw.length
    roundRobinCursor = (roundRobinCursor + 1) % 100_000
    tiers.push({
      tierName: 'primary',
      keys: [...primaryRaw.slice(startIdx), ...primaryRaw.slice(0, startIdx)],
    })
  }
  if (fallbackRaw.length > 0) {
    const startIdx = fallbackRoundRobinCursor % fallbackRaw.length
    fallbackRoundRobinCursor = (fallbackRoundRobinCursor + 1) % 100_000
    tiers.push({
      tierName: 'fallback',
      keys: [...fallbackRaw.slice(startIdx), ...fallbackRaw.slice(0, startIdx)],
    })
  }

  const errors: string[] = []
  const triedSlots = new Set<string>()
  let attempts = 0

  const maxDepth = Math.max(
    GEMINI_FALLBACK_MODELS.length,
    OPENROUTER_FALLBACK_MODELS.length,
    GROQ_FALLBACK_MODELS.length,
    OPENAI_FALLBACK_MODELS.length
  )

  for (const tier of tiers) {
    // Lượt 1 trong tầng: Chạy ĐÚNG model người dùng cấu hình trên từng Key
    for (const entry of tier.keys) {
      const model = resolveEffectiveModel(entry)
      const provider = detectAIProvider(entry.apiKey, model)
      const label = providerDisplayLabel(provider)
      const slot = cooldownSlotKey(model, entry.apiKey)
      triedSlots.add(slot)
      if (isSlotCoolingDown(model, entry.apiKey)) {
        continue
      }

      attempts += 1
      const startedAt = Date.now()
      try {
        const result =
          provider === 'gemini'
            ? await callGeminiVisionOnce(entry.apiKey, model, base64Jpeg, qrVerifiedOV)
            : await callOpenAICompatibleVisionOnce(provider, entry.apiKey, model, base64Jpeg, qrVerifiedOV)
        return { result, usedKeyName: entry.name || label, usedModel: model }
      } catch (err) {
        const status = (err as { status?: number })?.status
        const msg = err instanceof Error ? err.message : String(err)
        errors.push(`${entry.name || label}/${model}: ${msg}`)
        markSlotCooldown(model, entry.apiKey, status)
        logAppError({
          level: 'WARN',
          category: 'AI',
          source: `AI.Failover(${label})`,
          message: `Key ${entry.name || label} [${model}] lỗi -> tự chuyển Key khác`,
          detail: msg,
          httpStatus: status,
          durationMs: Date.now() - startedAt,
          metadata: {
            provider: label,
            tier: tier.tierName,
            keyName: entry.name || label,
            keyTail: `•••${entry.apiKey.trim().slice(-4)}`,
            model,
            pass: '1',
            attempt: String(attempts),
          },
        })
      }
    }

    // Lượt 2 trong tầng: Xoay vòng model dự phòng theo đúng từng hãng (chạy hết dự phòng Gemini trước khi chạm OpenRouter Free)
    for (let depth = 0; depth < maxDepth; depth += 1) {
      for (const entry of tier.keys) {
        const provider = detectAIProvider(entry.apiKey, entry.model)
        const label = providerDisplayLabel(provider)
        const backups = fallbackModelsForProvider(provider)
        if (depth >= backups.length) continue
        const model = backups[depth]
        const slot = cooldownSlotKey(model, entry.apiKey)
        if (triedSlots.has(slot)) continue
        triedSlots.add(slot)
        if (isSlotCoolingDown(model, entry.apiKey)) continue

        attempts += 1
        const startedAt = Date.now()
        try {
          const result =
            provider === 'gemini'
              ? await callGeminiVisionOnce(entry.apiKey, model, base64Jpeg, qrVerifiedOV)
              : await callOpenAICompatibleVisionOnce(provider, entry.apiKey, model, base64Jpeg, qrVerifiedOV)
          return { result, usedKeyName: entry.name || label, usedModel: model }
        } catch (err) {
          const status = (err as { status?: number })?.status
          const msg = err instanceof Error ? err.message : String(err)
          errors.push(`${entry.name || label}/${model}: ${msg}`)
          markSlotCooldown(model, entry.apiKey, status)
          logAppError({
            level: 'WARN',
            category: 'AI',
            source: `AI.Backup(${label})`,
            message: `Dự phòng ${entry.name || label} [${model}] lỗi -> thử tiếp`,
            detail: msg,
            httpStatus: status,
            durationMs: Date.now() - startedAt,
            metadata: {
              provider: label,
              tier: tier.tierName,
              keyName: entry.name || label,
              keyTail: `•••${entry.apiKey.trim().slice(-4)}`,
              model,
              pass: '2',
              attempt: String(attempts),
            },
          })
        }
      }
    }
  }

  const finalMessage = `Toàn bộ ${activeKeys.length} AI Key đều thất bại: ${errors[0] || 'Lỗi không xác định'}`
  logAppError({
    level: 'ERROR',
    category: 'AI',
    source: 'geminiService.analyzeReceiptWithGemini',
    message: finalMessage,
    detail: errors.slice(0, 6).join('\n'),
    metadata: {
      activeKeys: String(activeKeys.length),
      attempts: String(attempts),
    },
  })
  throw new Error(finalMessage)
}

export async function testGeminiKey(entry: Pick<GeminiAPIKeyEntry, 'apiKey' | 'model'>): Promise<{
  ok: boolean
  message: string
}> {
  const key = entry.apiKey.trim()
  const model = resolveEffectiveModel(entry)
  const provider = detectAIProvider(key, model)
  const label = providerDisplayLabel(provider)
  if (!key) return { ok: false, message: 'Chưa nhập API Key.' }

  const startedAt = Date.now()
  try {
    if (provider !== 'gemini') {
      const isReasoning = /^(o3-|o4-)/i.test(model)
      const payload: Record<string, unknown> = {
        model,
        messages: [{ role: 'user', content: 'Trả lời ngắn gọn 2 từ: OK BHX' }],
      }
      if (isReasoning) {
        payload.max_completion_tokens = 256
      } else if (provider === 'openai') {
        payload.max_tokens = 64
      } else {
        // OpenRouter & Groq có thể route qua model reasoning -> để đủ 512 token cho content không bị rỗng
        payload.max_tokens = 512
      }
      const res = await fetchOpenAICompatibleChat(provider, key, payload, 25_000)
      if (!res.ok) {
        const errJson = await res.json().catch(() => null)
        const msg = errJson?.error?.message || `HTTP ${res.status}`
        logAppError({
          level: 'ERROR',
          category: 'AI',
          source: `geminiService.testGeminiKey(${label})`,
          message: `Test ${label} Key thất bại (${model})`,
          detail: msg,
          httpStatus: res.status,
          durationMs: Date.now() - startedAt,
          metadata: { provider: label, model, keyTail: `•••${key.slice(-4)}` },
        })
        return { ok: false, message: msg }
      }
      const okJson = await res.json().catch(() => null)
      const routedModel = okJson?.model || model
      return { ok: true, message: `${label} Key hợp lệ! Model ${routedModel} phản hồi tốt.` }
    }

    const res = await fetchGeminiGenerate(
      key,
      model,
      {
        contents: [{ parts: [{ text: 'Trả lời đúng 1 chữ: OK' }] }],
        generationConfig: { maxOutputTokens: 64 },
      },
      20_000
    )
    if (!res.ok) {
      const errJson = await res.json().catch(() => null)
      const msg = errJson?.error?.message || `HTTP ${res.status}`
      logAppError({
        level: 'ERROR',
        category: 'AI',
        source: 'geminiService.testGeminiKey(Gemini)',
        message: `Test Gemini Key thất bại (${model})`,
        detail: msg,
        httpStatus: res.status,
        durationMs: Date.now() - startedAt,
        metadata: { provider: 'Gemini', model, keyTail: `•••${key.slice(-4)}` },
      })
      return { ok: false, message: msg }
    }
    return { ok: true, message: `Gemini Key hợp lệ! Model ${model} phản hồi tốt.` }
  } catch (err) {
    const msg = err instanceof Error ? err.message : String(err)
    logAppError({
      level: 'ERROR',
      category: 'AI',
      source: `geminiService.testGeminiKey(${label})`,
      message: `Lỗi mạng khi test Key (${model})`,
      detail: msg,
      durationMs: Date.now() - startedAt,
      metadata: { provider: label, model, keyTail: `•••${key.slice(-4)}` },
    })
    return { ok: false, message: msg }
  }
}
