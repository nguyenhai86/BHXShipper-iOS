import React, { useEffect, useMemo, useState } from 'react'
import {
  Calculator,
  Check,
  CheckCircle2,
  Copy,
  ExternalLink,
  MapPin,
  MessageCircle,
  Plus,
  RotateCcw,
  Search,
  Settings,
  Trash2,
  User,
  Wallet,
  X,
} from 'lucide-react'
import type { Customer, CustomerSeverity, Order, OrderType, PaymentMethod } from '../types/models'
import { DEFAULT_CUSTOMER_TAGS, SAFE_DEPOSIT_CASHIER_ID, needsCashHandover } from '../types/models'
import { useShipperStore } from '../store/useShipperStore'
import {
  buildGoogleMapsURL,
  changeBreakdown,
  formatVND,
  renderZaloTemplate,
  shortDateTimeVN,
  shortDateVN,
  statusMeta,
  suggestedAmountsPaid,
  vietnameseNormalized,
  zaloCategoryMeta,
} from '../utils/format'
import { evaluateOrderMoneyCheck } from '../services/geminiService'
import { CopyOVButton } from './CopyOVButton'

// ============================================================
// 1. ZALO FORMULA TEMPLATE MODAL
// ============================================================
export interface ZaloModalContext {
  customerName: string
  phone?: string
  zaloLink?: string
  amountText?: string
  totalAmountText?: string
  dateText?: string
  slotText?: string
  itemName?: string
  address?: string
  invoiceCode?: string
  deliveryCode?: string
  onSent?: () => void
}

export const ZaloTemplateModal: React.FC<{
  context: ZaloModalContext | null
  onClose: () => void
  onOpenSettingsTemplates: () => void
}> = ({ context, onClose, onOpenSettingsTemplates }) => {
  const { settings, notify } = useShipperStore()
  const [selectedId, setSelectedId] = useState<string>('')
  const [draft, setDraft] = useState<string>('')

  const templates = settings.zaloTemplates

  useEffect(() => {
    if (!context) return
    const first = templates[0]
    if (first) {
      setSelectedId(first.id)
      setDraft(renderZaloTemplate(first, context))
    }
  }, [context, templates])

  if (!context) return null

  const cleanPhone = (context.phone || '').replace(/\D/g, '')
  const zaloUrl = context.zaloLink?.trim()
    ? context.zaloLink.trim()
    : cleanPhone
      ? `https://zalo.me/${cleanPhone}`
      : 'https://chat.zalo.me/'

  const handleCopy = async () => {
    try {
      await navigator.clipboard.writeText(draft)
      notify('Đã sao chép tin nhắn Zalo!', 'success')
      context.onSent?.()
    } catch {
      notify('Không thể tự copy — bạn hãy bôi đen và Ctrl+C nhé.', 'warning')
    }
  }

  const handleCopyAndOpen = async () => {
    try {
      await navigator.clipboard.writeText(draft)
    } catch {
      // ignore
    }
    window.open(zaloUrl, '_blank', 'noopener,noreferrer')
    notify('Đã copy nội dung và mở Zalo Web!', 'success')
    context.onSent?.()
    onClose()
  }

  return (
    <div className="modal-backdrop" onClick={onClose}>
      <div className="modal-dialog wide" onClick={(e) => e.stopPropagation()}>
        <div className="modal-header">
          <div>
            <h3 className="modal-title">Gửi tin nhắn Zalo theo mẫu công thức</h3>
            <div className="card-subtitle">
              Khách: <strong>{context.customerName || 'Khách lẻ'}</strong>
              {cleanPhone ? ` · ${cleanPhone}` : ''}
            </div>
          </div>
          <button className="btn btn-icon" onClick={onClose} aria-label="Đóng">
            <X size={16} />
          </button>
        </div>

        <div className="modal-body">
          <div className="row-stack" style={{ justifyContent: 'space-between' }}>
            <span className="field-label">Chọn mẫu tin ({templates.length} mẫu)</span>
            <button
              className="btn btn-sm"
              onClick={() => {
                onClose()
                onOpenSettingsTemplates()
              }}
            >
              <Settings size={13} /> Chỉnh sửa mẫu / Công thức
            </button>
          </div>

          <div className="row-stack">
            {templates.map((tpl) => {
              const meta = zaloCategoryMeta(tpl.category)
              return (
                <button
                  key={tpl.id}
                  className={`chip ${selectedId === tpl.id ? 'active' : ''}`}
                  onClick={() => {
                    setSelectedId(tpl.id)
                    setDraft(renderZaloTemplate(tpl, context))
                  }}
                >
                  <span>{tpl.title}</span>
                  {selectedId !== tpl.id && <span className={`badge ${meta.tone}`}>{meta.label}</span>}
                </button>
              )
            })}
          </div>

          <div className="field">
            <label className="field-label">Nội dung đã ghép tự động (có thể chỉnh sửa trước khi gửi)</label>
            <textarea
              className="textarea"
              rows={5}
              value={draft}
              onChange={(e) => setDraft(e.target.value)}
            />
          </div>
        </div>

        <div className="modal-footer">
          <button className="btn" onClick={handleCopy}>
            <Copy size={14} /> Chỉ sao chép
          </button>
          <button className="btn btn-primary" onClick={handleCopyAndOpen}>
            <MessageCircle size={14} /> Copy &amp; Mở Zalo ({cleanPhone ? cleanPhone : 'Zalo Web'})
            <ExternalLink size={13} />
          </button>
        </div>
      </div>
    </div>
  )
}

// ============================================================
// 2. QUICK CHANGE CALCULATOR MODAL
// ============================================================
export const ChangeCalculatorModal: React.FC<{
  collectAmount: number | null
  title?: string
  onClose: () => void
}> = ({ collectAmount, title, onClose }) => {
  const [billAmount, setBillAmount] = useState<number>(collectAmount ?? 0)
  const [paidAmount, setPaidAmount] = useState<number>(0)

  useEffect(() => {
    if (collectAmount === null) return
    setBillAmount(collectAmount)
    const suggestions = suggestedAmountsPaid(collectAmount)
    setPaidAmount(suggestions[1] ?? suggestions[0] ?? collectAmount)
  }, [collectAmount])

  if (collectAmount === null) return null

  const suggestions = suggestedAmountsPaid(billAmount)
  const diff = paidAmount - billAmount
  const breakdown = changeBreakdown(Math.max(0, diff))

  return (
    <div className="modal-backdrop" onClick={onClose}>
      <div className="modal-dialog" onClick={(e) => e.stopPropagation()}>
        <div className="modal-header">
          <div>
            <h3 className="modal-title">{title || 'Máy tính tiền thối nhanh'}</h3>
            <div className="card-subtitle">Chạm mệnh giá khách đưa để biết ngay số tờ cần thối</div>
          </div>
          <button className="btn btn-icon" onClick={onClose}>
            <X size={16} />
          </button>
        </div>

        <div className="modal-body">
          <div className="grid-2">
            <div className="field">
              <label className="field-label">Cần thu của khách (VNĐ)</label>
              <input
                type="number"
                className="input mono"
                value={billAmount}
                onChange={(e) => setBillAmount(Math.max(0, Number(e.target.value) || 0))}
              />
            </div>
            <div className="field">
              <label className="field-label">Khách đưa (VNĐ)</label>
              <input
                type="number"
                className="input mono"
                value={paidAmount}
                onChange={(e) => setPaidAmount(Math.max(0, Number(e.target.value) || 0))}
              />
            </div>
          </div>

          <div className="field">
            <span className="field-label">Gợi ý tờ khách hay đưa</span>
            <div className="row-stack">
              {suggestions.map((amt) => (
                <button
                  key={amt}
                  className={`chip mono ${paidAmount === amt ? 'active' : ''}`}
                  onClick={() => setPaidAmount(amt)}
                >
                  {formatVND(amt)}
                </button>
              ))}
            </div>
          </div>

          <div
            className="card"
            style={{
              background: diff < 0 ? 'var(--red-soft)' : 'var(--brand-soft)',
              borderColor: diff < 0 ? 'var(--red-border)' : 'var(--brand-border)',
              textAlign: 'center',
            }}
          >
            <div className="field-label" style={{ color: diff < 0 ? 'var(--red)' : 'var(--brand)' }}>
              {diff < 0 ? 'Khách đưa còn thiếu' : diff === 0 ? 'Khách đưa vừa đủ' : 'Tiền cần thối lại khách'}
            </div>
            <div
              className="mono"
              style={{
                fontSize: 34,
                fontWeight: 800,
                color: diff < 0 ? 'var(--red)' : 'var(--brand)',
                marginTop: 4,
              }}
            >
              {formatVND(Math.abs(diff))}
            </div>

            {breakdown.length > 0 && (
              <div className="row-stack" style={{ justifyContent: 'center', marginTop: 12 }}>
                {breakdown.map((b) => (
                  <span
                    key={b.value}
                    className="banknote-tag"
                    style={{ background: b.color, padding: '5px 10px' }}
                  >
                    {b.count} × {b.label}
                  </span>
                ))}
              </div>
            )}
          </div>
        </div>

        <div className="modal-footer">
          <button className="btn btn-primary" onClick={onClose}>
            Xong
          </button>
        </div>
      </div>
    </div>
  )
}

// ============================================================
// 3. HANDOVER MODAL (Bàn giao thu ngân / Đưa két)
// ============================================================
export const HandoverModal: React.FC<{
  orderIds: string[] | null
  onClose: () => void
  onCompleted?: () => void
}> = ({ orderIds, onClose, onCompleted }) => {
  const { db, handoverOrders, addCashier } = useShipperStore()
  const [cashierId, setCashierId] = useState<string>(SAFE_DEPOSIT_CASHIER_ID)
  const [note, setNote] = useState('')
  const [newCashierName, setNewCashierName] = useState('')

  const targetOrders = useMemo(() => {
    if (!orderIds) return []
    const set = new Set(orderIds)
    return db.orders.filter((o) => set.has(o.id) && needsCashHandover(o))
  }, [db.orders, orderIds])

  useEffect(() => {
    if (orderIds && db.cashiers.length > 0) {
      setCashierId(db.cashiers[0].id)
      setNote('')
    }
  }, [orderIds, db.cashiers])

  if (!orderIds) return null

  const totalAmount = targetOrders.reduce((s, o) => s + o.collectAmount, 0)
  const unpaidCount = targetOrders.filter((o) => !o.customerPaid).length

  const handleQuickAddCashier = () => {
    const created = addCashier(newCashierName)
    if (created) {
      setCashierId(created.id)
      setNewCashierName('')
    }
  }

  const handleSubmit = () => {
    const batch = handoverOrders(
      targetOrders.map((o) => o.id),
      cashierId,
      note
    )
    if (batch) {
      onCompleted?.()
      onClose()
    }
  }

  return (
    <div className="modal-backdrop" onClick={onClose}>
      <div className="modal-dialog" onClick={(e) => e.stopPropagation()}>
        <div className="modal-header">
          <div>
            <h3 className="modal-title">Xác nhận nộp tiền / Đưa két</h3>
            <div className="card-subtitle">
              {targetOrders.length} đơn hợp lệ · Tổng nộp:{' '}
              <strong className="mono">{formatVND(totalAmount)}</strong>
            </div>
          </div>
          <button className="btn btn-icon" onClick={onClose}>
            <X size={16} />
          </button>
        </div>

        <div className="modal-body">
          {unpaidCount > 0 && (
            <div className="badge amber" style={{ padding: '8px 12px', borderRadius: 10, whiteSpace: 'normal' }}>
              Lưu ý: Có {unpaidCount} đơn khách chưa trả tiền nằm trong đợt nộp này (bạn đang ứng trước nộp siêu thị).
            </div>
          )}

          <div className="field">
            <label className="field-label">Chọn thu ngân nhận tiền / Đưa két</label>
            <div className="row-stack">
              {db.cashiers.map((c) => (
                <button
                  key={c.id}
                  className={`chip ${cashierId === c.id ? 'active' : ''}`}
                  onClick={() => setCashierId(c.id)}
                >
                  <Wallet size={13} /> {c.name}
                </button>
              ))}
            </div>
          </div>

          <div className="row-stack">
            <input
              className="input"
              style={{ flex: 1 }}
              placeholder="Thêm nhanh tên thu ngân mới..."
              value={newCashierName}
              onChange={(e) => setNewCashierName(e.target.value)}
            />
            <button className="btn" onClick={handleQuickAddCashier} disabled={!newCashierName.trim()}>
              <Plus size={14} /> Thêm
            </button>
          </div>

          <div className="field">
            <label className="field-label">Ghi chú đợt bàn giao (tuỳ chọn)</label>
            <input
              className="input"
              placeholder="VD: Nộp ca sáng, đã ký sổ thu ngân..."
              value={note}
              onChange={(e) => setNote(e.target.value)}
            />
          </div>
        </div>

        <div className="modal-footer">
          <button className="btn" onClick={onClose}>
            Hủy
          </button>
          <button className="btn btn-primary" onClick={handleSubmit} disabled={targetOrders.length === 0}>
            <Check size={14} /> Xác nhận nộp {formatVND(totalAmount)}
          </button>
        </div>
      </div>
    </div>
  )
}

// ============================================================
// 4. CUSTOMER CREATE/EDIT MODAL
// ============================================================
function parseLatLngFromText(raw: string): { lat: number; lng: number } | null {
  const m = raw.match(/(-?\d{1,2}\.\d{3,})\s*[, ]\s*(-?\d{1,3}\.\d{3,})/)
  if (!m) return null
  const lat = Number(m[1])
  const lng = Number(m[2])
  if (Math.abs(lat) <= 90 && Math.abs(lng) <= 180) return { lat, lng }
  return null
}

export const CustomerFormModal: React.FC<{
  customer: Partial<Customer> | null
  onClose: () => void
  onSaved?: (c: Customer) => void
}> = ({ customer, onClose, onSaved }) => {
  const { upsertCustomer, notify } = useShipperStore()

  const [name, setName] = useState('')
  const [phone, setPhone] = useState('')
  const [address, setAddress] = useState('')
  const [zaloName, setZaloName] = useState('')
  const [zaloLink, setZaloLink] = useState('')
  const [hasNoZalo, setHasNoZalo] = useState(false)
  const [severity, setSeverity] = useState<CustomerSeverity>('neutral')
  const [note, setNote] = useState('')
  const [tags, setTags] = useState<string[]>([])
  const [mapUrl, setMapUrl] = useState('')
  const [latText, setLatText] = useState('')
  const [lngText, setLngText] = useState('')
  const [loyaltyBarcode, setLoyaltyBarcode] = useState('')

  useEffect(() => {
    if (!customer) return
    setName(customer.name || '')
    setPhone(customer.phone || '')
    setAddress(customer.address || '')
    setZaloName(customer.zaloName || '')
    setZaloLink(customer.zaloLink || '')
    setHasNoZalo(Boolean(customer.hasNoZalo))
    setSeverity(customer.severity || 'neutral')
    setNote(customer.note || '')
    setTags(customer.tags || [])
    setMapUrl(customer.mapUrl || '')
    setLatText(customer.latitude != null ? String(customer.latitude) : '')
    setLngText(customer.longitude != null ? String(customer.longitude) : '')
    setLoyaltyBarcode(customer.loyaltyBarcode || '')
  }, [customer])

  if (!customer) return null

  const toggleTag = (tag: string) => {
    setTags((prev) => (prev.includes(tag) ? prev.filter((t) => t !== tag) : [...prev, tag]))
  }

  const handleMapUrlChange = (val: string) => {
    setMapUrl(val)
    const coords = parseLatLngFromText(val)
    if (coords) {
      setLatText(String(coords.lat))
      setLngText(String(coords.lng))
    }
  }

  const handleSave = () => {
    if (!name.trim()) {
      notify('Vui lòng nhập tên khách hàng.', 'warning')
      return
    }
    const lat = latText.trim() ? Number(latText) : null
    const lng = lngText.trim() ? Number(lngText) : null
    const saved = upsertCustomer({
      id: customer.id,
      name: name.trim(),
      phone: phone.trim(),
      address: address.trim(),
      zaloName: zaloName.trim(),
      zaloLink: zaloLink.trim(),
      hasNoZalo,
      severity,
      note: note.trim(),
      tags,
      mapUrl: mapUrl.trim(),
      latitude: lat != null && Number.isFinite(lat) ? lat : null,
      longitude: lng != null && Number.isFinite(lng) ? lng : null,
      loyaltyBarcode: loyaltyBarcode.trim(),
    })
    notify(customer.id ? 'Đã cập nhật hồ sơ khách hàng.' : 'Đã thêm khách hàng mới!', 'success')
    onSaved?.(saved)
    onClose()
  }

  return (
    <div className="modal-backdrop" onClick={onClose}>
      <div className="modal-dialog wide" onClick={(e) => e.stopPropagation()}>
        <div className="modal-header">
          <h3 className="modal-title">{customer.id ? 'Chỉnh sửa khách hàng' : 'Thêm khách hàng mới'}</h3>
          <button className="btn btn-icon" onClick={onClose}>
            <X size={16} />
          </button>
        </div>

        <div className="modal-body">
          <div className="grid-2">
            <div className="field">
              <label className="field-label">Tên khách hàng *</label>
              <input className="input" value={name} onChange={(e) => setName(e.target.value)} placeholder="VD: Chị Lan Hương" />
            </div>
            <div className="field">
              <label className="field-label">Số điện thoại</label>
              <input className="input mono" value={phone} onChange={(e) => setPhone(e.target.value)} placeholder="0909123456" />
            </div>
          </div>

          <div className="field">
            <label className="field-label">Địa chỉ giao hàng</label>
            <input className="input" value={address} onChange={(e) => setAddress(e.target.value)} placeholder="Số nhà, đường, hẻm..." />
          </div>

          <div className="grid-2">
            <div className="field">
              <label className="field-label">Mức độ ưu tiên / Cảnh báo</label>
              <select
                className="select"
                value={severity}
                onChange={(e) => setSeverity(e.target.value as CustomerSeverity)}
              >
                <option value="neutral">Bình thường</option>
                <option value="green">Thân thiện / Khách quen</option>
                <option value="amber">Cần lưu ý (Gọi trước, chó dữ...)</option>
                <option value="red">Rủi ro cao (Hay bùng hàng / Khó tính)</option>
              </select>
            </div>
            <div className="field">
              <label className="field-label">Mã thẻ Quà Tặng VIP (Barcode)</label>
              <input
                className="input mono"
                value={loyaltyBarcode}
                onChange={(e) => setLoyaltyBarcode(e.target.value)}
                placeholder="VD: 893..."
              />
            </div>
          </div>

          <div className="field">
            <label className="field-label">Thẻ ghi nhớ nhanh (Tags)</label>
            <div className="row-stack">
              {DEFAULT_CUSTOMER_TAGS.map((tag) => (
                <button
                  key={tag}
                  type="button"
                  className={`chip ${tags.includes(tag) ? 'active' : ''}`}
                  onClick={() => toggleTag(tag)}
                >
                  {tag}
                </button>
              ))}
            </div>
          </div>

          <div className="grid-2">
            <div className="field">
              <label className="field-label">Tên Zalo</label>
              <input className="input" value={zaloName} onChange={(e) => setZaloName(e.target.value)} placeholder="Tên hiển thị Zalo" />
            </div>
            <div className="field">
              <label className="field-label">Link Zalo riêng (tuỳ chọn)</label>
              <input className="input" value={zaloLink} onChange={(e) => setZaloLink(e.target.value)} placeholder="https://zalo.me/..." />
            </div>
          </div>

          <label className="row-stack" style={{ cursor: 'pointer', fontSize: 13 }}>
            <input type="checkbox" checked={hasNoZalo} onChange={(e) => setHasNoZalo(e.target.checked)} />
            <span>Khách này không sử dụng Zalo</span>
          </label>

          <div className="field">
            <label className="field-label">Dán link Google Maps hoặc tọa độ GPS (tự tách Vĩ độ/Kinh độ)</label>
            <input
              className="input"
              value={mapUrl}
              onChange={(e) => handleMapUrlChange(e.target.value)}
              placeholder="VD: https://maps.google.com/?q=10.8231,106.6897 hoặc 10.8231, 106.6897"
            />
          </div>
          <div className="grid-2">
            <div className="field">
              <label className="field-label">Vĩ độ (Latitude)</label>
              <input className="input mono" value={latText} onChange={(e) => setLatText(e.target.value)} placeholder="10.8231" />
            </div>
            <div className="field">
              <label className="field-label">Kinh độ (Longitude)</label>
              <input className="input mono" value={lngText} onChange={(e) => setLngText(e.target.value)} placeholder="106.6897" />
            </div>
          </div>

          <div className="field">
            <label className="field-label">Ghi chú chi tiết</label>
            <textarea className="textarea" rows={3} value={note} onChange={(e) => setNote(e.target.value)} placeholder="Đặc điểm nhà, giờ nhận hàng..." />
          </div>
        </div>

        <div className="modal-footer">
          <button className="btn" onClick={onClose}>
            Hủy
          </button>
          <button className="btn btn-primary" onClick={handleSave}>
            <Check size={14} /> Lưu khách hàng
          </button>
        </div>
      </div>
    </div>
  )
}

// ============================================================
// 5. ORDER DETAIL SLIDE-OVER DRAWER
// ============================================================
export const OrderDetailDrawer: React.FC<{
  orderId: string | null
  onClose: () => void
  onOpenZalo: (ctx: ZaloModalContext) => void
  onOpenChangeCalc: (amount: number, title: string) => void
  onOpenHandover: (ids: string[]) => void
}> = ({ orderId, onClose, onOpenZalo, onOpenChangeCalc, onOpenHandover }) => {
  const {
    db,
    updateOrder,
    deleteOrder,
    toggleOrderCustomerPaid,
    cancelOrRestoreOrder,
    resolveOrderCustomerName,
    upsertPromise,
    togglePromiseCompleted,
    notify,
  } = useShipperStore()

  const order = useMemo(() => db.orders.find((o) => o.id === orderId) || null, [db.orders, orderId])
  const linkedCustomer = useMemo(
    () => (order?.customerId ? db.customers.find((c) => c.id === order.customerId) || null : null),
    [db.customers, order]
  )
  const orderPromises = useMemo(
    () => (order ? db.customerPromises.filter((p) => p.orderId === order.id) : []),
    [db.customerPromises, order]
  )

  const [editing, setEditing] = useState(false)
  const [form, setForm] = useState<Partial<Order>>({})
  const [newPromiseItem, setNewPromiseItem] = useState('')

  useEffect(() => {
    if (order) {
      setForm(order)
      setEditing(false)
      setNewPromiseItem('')
    }
  }, [order])

  if (!order) return null

  const custName = resolveOrderCustomerName(order)
  const st = statusMeta(order.status)
  const moneyCheck = evaluateOrderMoneyCheck({
    totalAmount: editing ? Number(form.totalAmount ?? 0) : order.totalAmount,
    pointsUsed: editing ? Number(form.pointsUsed ?? 0) : order.pointsUsed,
    transferAmount: editing ? Number(form.transferAmount ?? 0) : order.transferAmount,
    collectAmount: editing ? Number(form.collectAmount ?? 0) : order.collectAmount,
  })
  const mapsUrl = buildGoogleMapsURL(
    linkedCustomer?.latitude ?? null,
    linkedCustomer?.longitude ?? null,
    order.deliveryAddress || linkedCustomer?.address || ''
  )

  const saveEdit = () => {
    updateOrder(order.id, {
      invoiceCode: (form.invoiceCode || '').trim().toUpperCase(),
      deliveryCode: (form.deliveryCode || '').trim(),
      orderType: (form.orderType || order.orderType) as OrderType,
      paymentMethod: (form.paymentMethod || order.paymentMethod) as PaymentMethod,
      totalAmount: Math.max(0, Math.round(Number(form.totalAmount) || 0)),
      pointsUsed: Math.max(0, Math.round(Number(form.pointsUsed) || 0)),
      transferAmount: Math.max(0, Math.round(Number(form.transferAmount) || 0)),
      collectAmount: Math.max(0, Math.round(Number(form.collectAmount) || 0)),
      customerId: form.customerId ?? null,
      customerPhone: form.customerPhone ?? null,
      customerNameHint: form.customerNameHint || '',
      deliveryAddress: form.deliveryAddress || '',
      deliverySlot: form.deliverySlot || '',
      summary: form.summary || '',
      note: form.note || '',
    })
    setEditing(false)
    notify('Đã lưu chỉnh sửa đơn hàng.', 'success')
  }

  const handleAddPromise = () => {
    if (!newPromiseItem.trim()) return
    upsertPromise({
      customerId: order.customerId,
      customerPhone: order.customerPhone || linkedCustomer?.phone || null,
      orderId: order.id,
      kind: 'NO_HANG',
      itemName: newPromiseItem.trim(),
      customerNameSnapshot: custName,
      note: `Từ đơn ${order.invoiceCode || order.deliveryCode}`,
    })
    setNewPromiseItem('')
    notify('Đã ghi nhận nợ hàng / hẹn giao bù cho đơn này.', 'success')
  }

  return (
    <div className="drawer-backdrop" onClick={onClose}>
      <div className="drawer-panel" onClick={(e) => e.stopPropagation()}>
        <div className="modal-header">
          <div>
            <div className="row-stack">
              <h3 className="modal-title">{custName}</h3>
              <span className={`badge ${st.tone}`}>{st.label}</span>
              {!order.customerPaid && order.status !== 'HUY_HOAN' && <span className="badge red">Khách chưa trả</span>}
            </div>
            <div className="row-stack" style={{ marginTop: 4 }}>
              {order.invoiceCode ? (
                <CopyOVButton code={order.invoiceCode} />
              ) : (
                <span className="card-subtitle mono">Chưa có mã OV</span>
              )}
              <span className="card-subtitle mono">· {shortDateTimeVN(order.deliveryTime)}</span>
            </div>
          </div>
          <button className="btn btn-icon" onClick={onClose}>
            <X size={16} />
          </button>
        </div>

        <div className="modal-body" style={{ flex: 1 }}>
          {/* Quick Action Row */}
          <div className="row-stack">
            {order.invoiceCode && <CopyOVButton code={order.invoiceCode} variant="button" label="Copy mã OV" />}
            {order.deliveryCode && (
              <CopyOVButton code={order.deliveryCode} variant="button" label="Copy ĐGH" />
            )}
            <button
              className="btn btn-sm"
              onClick={() =>
                onOpenZalo({
                  customerName: custName,
                  phone: linkedCustomer?.phone || order.customerPhone || order.customerPhoneHint,
                  zaloLink: linkedCustomer?.zaloLink,
                  amountText: formatVND(order.collectAmount),
                  totalAmountText: formatVND(order.totalAmount),
                  dateText: shortDateVN(order.deliveryTime),
                  slotText: order.deliverySlot,
                  itemName: order.summary,
                  address: order.deliveryAddress || linkedCustomer?.address,
                  invoiceCode: order.invoiceCode,
                  deliveryCode: order.deliveryCode,
                })
              }
            >
              <MessageCircle size={13} /> Nhắn Zalo mẫu
            </button>
            {order.collectAmount > 0 && (
              <button
                className="btn btn-sm"
                onClick={() => onOpenChangeCalc(order.collectAmount, `Thối tiền — ${custName}`)}
              >
                <Calculator size={13} /> Tính tiền thối
              </button>
            )}
            {mapsUrl && (
              <a className="btn btn-sm" href={mapsUrl} target="_blank" rel="noopener noreferrer">
                <MapPin size={13} /> Google Maps
              </a>
            )}
            {needsCashHandover(order) && (
              <button className="btn btn-sm btn-primary" onClick={() => onOpenHandover([order.id])}>
                <Wallet size={13} /> Nộp tiền đơn này
              </button>
            )}
          </div>

          {/* Money Summary Card */}
          <div
            className="card"
            style={{
              padding: 14,
              background: moneyCheck.isMatched ? 'var(--bg)' : 'var(--amber-soft)',
              borderColor: moneyCheck.isMatched ? 'var(--border)' : 'var(--amber-border)',
            }}
          >
            <div className="grid-2" style={{ gap: 10 }}>
              <div>
                <div className="field-hint">Tổng đơn hàng</div>
                <div className="mono" style={{ fontSize: 16, fontWeight: 700 }}>
                  {formatVND(order.totalAmount)}
                </div>
              </div>
              <div>
                <div className="field-hint">Cần thu khách</div>
                <div className="mono" style={{ fontSize: 20, fontWeight: 800, color: 'var(--brand)' }}>
                  {formatVND(order.collectAmount)}
                </div>
              </div>
              {order.pointsUsed > 0 && (
                <div>
                  <div className="field-hint">Trừ điểm / Quà Tặng VIP</div>
                  <div className="mono" style={{ fontWeight: 700, color: 'var(--teal)' }}>
                    -{formatVND(order.pointsUsed)}
                  </div>
                </div>
              )}
              {order.transferAmount > 0 && (
                <div>
                  <div className="field-hint">Đã chuyển khoản ST</div>
                  <div className="mono" style={{ fontWeight: 700, color: 'var(--blue)' }}>
                    -{formatVND(order.transferAmount)}
                  </div>
                </div>
              )}
            </div>
            <div className="field-hint" style={{ marginTop: 8 }}>
              {moneyCheck.isMatched ? '✓ ' : '⚠ '}
              {moneyCheck.explanation}
            </div>
          </div>

          {/* Customer Paid Switch */}
          {order.status !== 'HUY_HOAN' && (
            <div
              className="row-stack"
              style={{
                justifyContent: 'space-between',
                padding: '10px 14px',
                borderRadius: 12,
                border: '1px solid var(--border)',
                background: order.customerPaid ? 'var(--brand-soft)' : 'var(--red-soft)',
              }}
            >
              <div>
                <div style={{ fontWeight: 700, fontSize: 13 }}>
                  {order.customerPaid ? 'Khách đã thanh toán đủ' : 'Khách đang nợ tiền đơn này'}
                </div>
                <div className="field-hint">
                  {order.customerPaid
                    ? 'Đánh dấu nếu khách xin hẹn trả sau.'
                    : 'Bấm để đánh dấu khi khách đã trả tiền.'}
                </div>
              </div>
              <button className="btn btn-sm" onClick={() => toggleOrderCustomerPaid(order.id)}>
                {order.customerPaid ? 'Đánh dấu nợ' : 'Đã thu tiền'}
              </button>
            </div>
          )}

          {/* Receipt Cloud Image */}
          {order.cloudImageUrl && (
            <div className="field">
              <span className="field-label">Ảnh hóa đơn đồng bộ từ Cloud</span>
              <a href={order.cloudImageUrl} target="_blank" rel="noopener noreferrer">
                <img
                  src={order.cloudImageUrl}
                  alt="Ảnh hóa đơn"
                  style={{
                    width: '100%',
                    maxHeight: 260,
                    objectFit: 'contain',
                    borderRadius: 12,
                    border: '1px solid var(--border)',
                    background: 'var(--bg)',
                  }}
                />
              </a>
            </div>
          )}

          {/* Edit vs View Details */}
          {editing ? (
            <div className="col-stack">
              <div className="grid-2">
                <div className="field">
                  <label className="field-label">Mã OV</label>
                  <input
                    className="input mono"
                    value={form.invoiceCode || ''}
                    onChange={(e) => setForm({ ...form, invoiceCode: e.target.value })}
                  />
                </div>
                <div className="field">
                  <label className="field-label">Mã ĐGH</label>
                  <input
                    className="input mono"
                    value={form.deliveryCode || ''}
                    onChange={(e) => setForm({ ...form, deliveryCode: e.target.value })}
                  />
                </div>
              </div>

              <div className="grid-2">
                <div className="field">
                  <label className="field-label">Liên kết khách hàng</label>
                  <select
                    className="select"
                    value={form.customerId || ''}
                    onChange={(e) => {
                      const c = db.customers.find((x) => x.id === e.target.value)
                      setForm({
                        ...form,
                        customerId: c ? c.id : null,
                        customerPhone: c ? c.phone : null,
                        customerNameHint: c ? c.name : form.customerNameHint,
                      })
                    }}
                  >
                    <option value="">-- Không liên kết --</option>
                    {db.customers.map((c) => (
                      <option key={c.id} value={c.id}>
                        {c.name} {c.phone ? `(${c.phone})` : ''}
                      </option>
                    ))}
                  </select>
                </div>
                <div className="field">
                  <label className="field-label">Hình thức thanh toán</label>
                  <select
                    className="select"
                    value={form.paymentMethod || 'TIEN_MAT'}
                    onChange={(e) => setForm({ ...form, paymentMethod: e.target.value as PaymentMethod })}
                  >
                    <option value="TIEN_MAT">Tiền mặt</option>
                    <option value="CHUYEN_KHOAN_SHIPPER">CK Cá nhân Shipper (Đưa két)</option>
                    <option value="CHUYEN_KHOAN_ST">CK Siêu thị (App BHX)</option>
                  </select>
                </div>
              </div>

              <div className="grid-2">
                <div className="field">
                  <label className="field-label">Tổng đơn (VNĐ)</label>
                  <input
                    type="number"
                    className="input mono"
                    value={form.totalAmount ?? 0}
                    onChange={(e) => setForm({ ...form, totalAmount: Number(e.target.value) || 0 })}
                  />
                </div>
                <div className="field">
                  <label className="field-label">Cần thu khách (VNĐ)</label>
                  <input
                    type="number"
                    className="input mono"
                    value={form.collectAmount ?? 0}
                    onChange={(e) => setForm({ ...form, collectAmount: Number(e.target.value) || 0 })}
                  />
                </div>
                <div className="field">
                  <label className="field-label">Trừ điểm VIP / PMH (VNĐ)</label>
                  <input
                    type="number"
                    className="input mono"
                    value={form.pointsUsed ?? 0}
                    onChange={(e) => setForm({ ...form, pointsUsed: Number(e.target.value) || 0 })}
                  />
                </div>
                <div className="field">
                  <label className="field-label">Đã chuyển khoản ST (VNĐ)</label>
                  <input
                    type="number"
                    className="input mono"
                    value={form.transferAmount ?? 0}
                    onChange={(e) => setForm({ ...form, transferAmount: Number(e.target.value) || 0 })}
                  />
                </div>
              </div>

              <div className="field">
                <label className="field-label">Địa chỉ giao hàng</label>
                <input
                  className="input"
                  value={form.deliveryAddress || ''}
                  onChange={(e) => setForm({ ...form, deliveryAddress: e.target.value })}
                />
              </div>

              <div className="field">
                <label className="field-label">Tóm tắt hàng hóa</label>
                <input
                  className="input"
                  value={form.summary || ''}
                  onChange={(e) => setForm({ ...form, summary: e.target.value })}
                />
              </div>

              <div className="field">
                <label className="field-label">Ghi chú</label>
                <textarea
                  className="textarea"
                  rows={2}
                  value={form.note || ''}
                  onChange={(e) => setForm({ ...form, note: e.target.value })}
                />
              </div>
            </div>
          ) : (
            <div className="col-stack" style={{ fontSize: 13.5 }}>
              <div>
                <span className="field-hint">Mã ĐGH / Khung giờ: </span>
                <strong className="mono">{order.deliveryCode || '—'}</strong>
                {order.deliverySlot ? ` · ${order.deliverySlot}` : ''}
              </div>
              <div>
                <span className="field-hint">Địa chỉ: </span>
                <span>{order.deliveryAddress || linkedCustomer?.address || 'Chưa có địa chỉ'}</span>
              </div>
              <div>
                <span className="field-hint">Món hàng: </span>
                <span>{order.summary || '—'}</span>
              </div>
              {order.cashierName && (
                <div>
                  <span className="field-hint">Đã nộp cho: </span>
                  <strong>{order.cashierName}</strong>
                  {order.handoverTime ? ` (${shortDateTimeVN(order.handoverTime)})` : ''}
                </div>
              )}
              {order.note && (
                <div>
                  <span className="field-hint">Ghi chú: </span>
                  <span>{order.note}</span>
                </div>
              )}
            </div>
          )}

          <div className="divider" />

          {/* Order Promises / Missing Items */}
          <div className="col-stack">
            <span className="field-label">Nợ hàng / Giao bù gắn với đơn này ({orderPromises.length})</span>
            {orderPromises.map((p) => (
              <div
                key={p.id}
                className="row-stack"
                style={{
                  justifyContent: 'space-between',
                  padding: '7px 10px',
                  borderRadius: 8,
                  background: 'var(--bg)',
                  border: '1px solid var(--border)',
                }}
              >
                <span style={{ textDecoration: p.isCompleted ? 'line-through' : 'none' }}>{p.itemName}</span>
                <button className="btn btn-sm" onClick={() => togglePromiseCompleted(p.id)}>
                  <CheckCircle2 size={13} /> {p.isCompleted ? 'Mở lại' : 'Đã bù'}
                </button>
              </div>
            ))}
            <div className="row-stack">
              <input
                className="input"
                style={{ flex: 1 }}
                placeholder="Ghi nhanh món thiếu / nợ hàng..."
                value={newPromiseItem}
                onChange={(e) => setNewPromiseItem(e.target.value)}
                onKeyDown={(e) => e.key === 'Enter' && handleAddPromise()}
              />
              <button className="btn btn-sm" onClick={handleAddPromise} disabled={!newPromiseItem.trim()}>
                <Plus size={13} /> Thêm
              </button>
            </div>
          </div>
        </div>

        <div className="modal-footer" style={{ justifyContent: 'space-between' }}>
          <div className="row-stack">
            <button className="btn btn-sm" onClick={() => cancelOrRestoreOrder(order.id)}>
              <RotateCcw size={13} /> {order.status === 'HUY_HOAN' ? 'Khôi phục đơn' : 'Hủy / Hoàn'}
            </button>
            <button
              className="btn btn-sm btn-danger"
              onClick={() => {
                if (window.confirm('Xóa vĩnh viễn đơn hàng này?')) {
                  deleteOrder(order.id)
                  onClose()
                }
              }}
            >
              <Trash2 size={13} /> Xóa
            </button>
          </div>
          <div className="row-stack">
            {editing ? (
              <>
                <button className="btn" onClick={() => setEditing(false)}>
                  Hủy sửa
                </button>
                <button className="btn btn-primary" onClick={saveEdit}>
                  <Check size={14} /> Lưu thay đổi
                </button>
              </>
            ) : (
              <button className="btn btn-primary" onClick={() => setEditing(true)}>
                Chỉnh sửa đơn
              </button>
            )}
          </div>
        </div>
      </div>
    </div>
  )
}

// ============================================================
// 6. QUICK SEARCH MODAL (Ctrl+K / Cmd+K)
// ============================================================
export const QuickSearchModal: React.FC<{
  open: boolean
  onClose: () => void
  onSelectOrder: (orderId: string) => void
  onSelectCustomer: (customerId: string) => void
}> = ({ open, onClose, onSelectOrder, onSelectCustomer }) => {
  const { db, resolveOrderCustomerName } = useShipperStore()
  const [query, setQuery] = useState('')

  useEffect(() => {
    if (open) setQuery('')
  }, [open])

  const results = useMemo(() => {
    const q = vietnameseNormalized(query)
    if (!q) {
      return {
        orders: db.orders.slice(0, 6),
        customers: db.customers.slice(0, 5),
      }
    }
    const orders = db.orders
      .filter((o) => {
        const hay = vietnameseNormalized(
          `${o.invoiceCode} ${o.deliveryCode} ${resolveOrderCustomerName(o)} ${o.customerPhone || ''} ${o.customerPhoneLast4} ${o.deliveryAddress} ${o.summary}`
        )
        return hay.includes(q)
      })
      .slice(0, 8)
    const customers = db.customers
      .filter((c) => vietnameseNormalized(`${c.name} ${c.phone} ${c.address} ${c.note}`).includes(q))
      .slice(0, 6)
    return { orders, customers }
  }, [db.customers, db.orders, query, resolveOrderCustomerName])

  if (!open) return null

  return (
    <div className="modal-backdrop" onClick={onClose}>
      <div className="modal-dialog" onClick={(e) => e.stopPropagation()}>
        <div className="modal-header" style={{ padding: '12px 16px' }}>
          <div className="row-stack" style={{ flex: 1 }}>
            <Search size={16} color="var(--text-muted)" />
            <input
              autoFocus
              className="input"
              style={{ border: 'none', background: 'transparent', padding: '4px 6px' }}
              placeholder="Tìm mã OV, mã ĐGH, tên khách, SĐT, địa chỉ, món hàng..."
              value={query}
              onChange={(e) => setQuery(e.target.value)}
            />
          </div>
          <button className="btn btn-icon" onClick={onClose}>
            <X size={16} />
          </button>
        </div>

        <div className="modal-body" style={{ maxHeight: 460 }}>
          <div>
            <div className="nav-section-label" style={{ paddingLeft: 0 }}>
              Đơn hàng ({results.orders.length})
            </div>
            {results.orders.length === 0 ? (
              <div className="field-hint">Không tìm thấy đơn hàng khớp.</div>
            ) : (
              <div className="col-stack" style={{ gap: 6 }}>
                {results.orders.map((o) => (
                  <div key={o.id} className="row-stack" style={{ gap: 6, flexWrap: 'nowrap' }}>
                    <button
                      className="btn"
                      style={{ justifyContent: 'space-between', flex: 1, minWidth: 0, padding: '9px 12px' }}
                      onClick={() => {
                        onSelectOrder(o.id)
                        onClose()
                      }}
                    >
                      <span style={{ textAlign: 'left', overflow: 'hidden', textOverflow: 'ellipsis' }}>
                        <strong>{resolveOrderCustomerName(o)}</strong> ·{' '}
                        <span className="mono" style={{ color: 'var(--text-muted)' }}>
                          {o.invoiceCode || o.deliveryCode || 'Đơn tay'}
                        </span>
                      </span>
                      <span className="mono" style={{ color: 'var(--brand)', fontWeight: 700 }}>
                        {formatVND(o.collectAmount)}
                      </span>
                    </button>
                    {o.invoiceCode && <CopyOVButton code={o.invoiceCode} variant="icon" title={`Copy nhanh ${o.invoiceCode}`} />}
                  </div>
                ))}
              </div>
            )}
          </div>

          <div>
            <div className="nav-section-label" style={{ paddingLeft: 0 }}>
              Khách hàng ({results.customers.length})
            </div>
            {results.customers.length === 0 ? (
              <div className="field-hint">Không tìm thấy khách hàng khớp.</div>
            ) : (
              <div className="col-stack" style={{ gap: 6 }}>
                {results.customers.map((c) => (
                  <button
                    key={c.id}
                    className="btn"
                    style={{ justifyContent: 'space-between', width: '100%', padding: '9px 12px' }}
                    onClick={() => {
                      onSelectCustomer(c.id)
                      onClose()
                    }}
                  >
                    <span className="row-stack">
                      <User size={14} /> <strong>{c.name}</strong>
                    </span>
                    <span className="mono" style={{ color: 'var(--text-muted)' }}>
                      {c.phone || 'Chưa có SĐT'}
                    </span>
                  </button>
                ))}
              </div>
            )}
          </div>
        </div>
      </div>
    </div>
  )
}
