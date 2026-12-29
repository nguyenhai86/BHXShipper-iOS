import type { ZaloQuickTemplate } from './types'

export const SAFE_DEPOSIT_CASHIER_ID = 'cashier_safe_deposit'
export const SAFE_DEPOSIT_CASHIER_NAME = 'Đưa két'

export const GEMINI_MODEL_OPTIONS = [
  { id: 'gemini-3.5-flash-lite', label: 'Gemini 3.5 Flash-Lite (Khuyên dùng - 15 RPM / 500 ngày)' },
  { id: 'gemini-2.5-flash-lite', label: 'Gemini 2.5 Flash-Lite (Key cũ)' },
  { id: 'gemini-3-flash-preview', label: 'Gemini 3 Flash Preview (5 RPM / 20 ngày)' },
  { id: 'gemini-flash-lite-latest', label: 'Gemini Flash-Lite Latest (Tự động)' },
  { id: 'gemini-2.5-flash', label: 'Gemini 2.5 Flash (Key cũ)' },
  { id: 'gemini-3.5-flash', label: 'Gemini 3.5 Flash' },
  { id: 'gemini-3.6-flash', label: 'Gemini 3.6 Flash (5 RPM / 20 ngày)' },
  { id: 'gemini-3.8-flash', label: 'Gemini 3.8 Flash (5 RPM / 20 ngày)' },
  { id: 'openrouter/free', label: 'OpenRouter Free Auto (Tự chọn Vision miễn phí)' },
  { id: 'google/gemma-4-31b-it:free', label: 'OpenRouter Gemma 4 31B (Vision miễn phí)' },
  { id: 'google/gemma-4-26b-a4b-it:free', label: 'OpenRouter Gemma 4 26B (Vision miễn phí)' },
  { id: 'nvidia/nemotron-3.5-super-vl:free', label: 'OpenRouter Nemotron 3.5 VL (Vision miễn phí)' },
  { id: 'qwen/qwen3.8-27b', label: 'Groq Qwen 3.8 27B (Vision miễn phí - Siêu nhanh)' },
  { id: 'gpt-4o-mini', label: 'ChatGPT 4o-mini (OpenAI - Trả phí)' },
  { id: 'gpt-4.1-mini', label: 'ChatGPT 4.1-mini (OpenAI - Trả phí)' },
  { id: 'gpt-4o', label: 'ChatGPT 4o (OpenAI - Trả phí)' },
  { id: 'gpt-4.1', label: 'ChatGPT 4.1 (OpenAI - Trả phí)' },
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
