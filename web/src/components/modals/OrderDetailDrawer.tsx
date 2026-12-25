import React, { useEffect, useMemo, useState } from 'react'
import { Calculator, Check, CheckCircle2, Flag, Image as ImageIcon, MapPin, MessageCircle, Plus, RotateCcw, Trash2, Wallet, X } from 'lucide-react'
import type { Order, OrderType, PaymentMethod } from '../../domain'
import { needsCashHandover } from '../../domain'
import { useShipperStore } from '../../store/useShipperStore'
import { buildGoogleMapsURL, formatVND, isToday, shortDateTimeVN, shortDateVN, statusMeta } from '../../utils/format'
import { evaluateOrderMoneyCheck } from '../../services/geminiService'
import { CopyOVButton } from '../common/CopyOVButton'
import type { ZaloModalContext } from './ZaloTemplateModal'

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
    toggleOrderDistanceComplaint,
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
  const [sysKmInput, setSysKmInput] = useState('')
  const [actKmInput, setActKmInput] = useState('')
  const [complaintNoteInput, setComplaintNoteInput] = useState('')
  const [revealedImageOrderId, setRevealedImageOrderId] = useState<string | null>(null)

  useEffect(() => {
    if (order) {
      setForm(order)
      setEditing(false)
      setNewPromiseItem('')
      setSysKmInput(order.systemDistanceKm != null ? String(order.systemDistanceKm) : '')
      setActKmInput(order.actualDistanceKm != null ? String(order.actualDistanceKm) : '')
      setComplaintNoteInput(order.distanceComplaintNote || '')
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

  const saveDistanceComplaintDetails = () => {
    const parsedSys = sysKmInput.trim() === '' ? null : Number(sysKmInput.replace(',', '.'))
    const parsedAct = actKmInput.trim() === '' ? null : Number(actKmInput.replace(',', '.'))
    updateOrder(order.id, {
      needsDistanceComplaint: true,
      systemDistanceKm: parsedSys !== null && Number.isFinite(parsedSys) && parsedSys >= 0 ? parsedSys : null,
      actualDistanceKm: parsedAct !== null && Number.isFinite(parsedAct) && parsedAct >= 0 ? parsedAct : null,
      distanceComplaintNote: complaintNoteInput.trim(),
    })
    notify('Đã lưu chi tiết phản ánh lệch km!', 'success')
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

  const previewSys = sysKmInput.trim() === '' ? null : Number(sysKmInput.replace(',', '.'))
  const previewAct = actKmInput.trim() === '' ? null : Number(actKmInput.replace(',', '.'))
  const previewGap =
    previewSys != null && previewAct != null && Number.isFinite(previewSys) && Number.isFinite(previewAct) && previewAct > previewSys
      ? Number((previewAct - previewSys).toFixed(1))
      : null

  return (
    <div className="drawer-backdrop" onClick={onClose}>
      <div className="drawer-panel" onClick={(e) => e.stopPropagation()}>
        <div className="modal-header">
          <div>
            <div className="row-stack">
              <h3 className="modal-title">{custName}</h3>
              <span className={`badge ${st.tone}`}>{st.label}</span>
              {!order.customerPaid && order.status !== 'HUY_HOAN' && <span className="badge red">Khách chưa trả</span>}
              {order.needsDistanceComplaint && (
                <span className={`badge ${order.distanceComplaintResolved ? 'emerald' : 'amber'}`}>
                  <Flag size={11} /> {order.distanceComplaintResolved ? 'Đã phản ánh km' : 'Phản ánh lệch km'}
                </span>
              )}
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

          {/* Distance Complaint Toggle & Details Card (Phản ánh lệch km cuối tháng) */}
          <div
            className="col-stack"
            style={{
              padding: '12px 14px',
              borderRadius: 13,
              border: `1.5px solid ${order.needsDistanceComplaint ? 'var(--amber-border)' : 'var(--border)'}`,
              background: order.needsDistanceComplaint ? 'var(--amber-soft)' : 'var(--bg)',
              gap: 10,
            }}
          >
            <label
              className="row-stack"
              style={{ justifyContent: 'space-between', cursor: 'pointer', flexWrap: 'nowrap' }}
            >
              <div className="row-stack" style={{ gap: 9 }}>
                <input
                  type="checkbox"
                  checked={Boolean(order.needsDistanceComplaint)}
                  onChange={() => toggleOrderDistanceComplaint(order.id)}
                  style={{ width: 18, height: 18, accentColor: '#f59e0b', cursor: 'pointer' }}
                />
                <div>
                  <div style={{ fontWeight: 800, fontSize: 13.5, display: 'flex', alignItems: 'center', gap: 6 }}>
                    <Flag size={14} color="var(--amber)" /> Phản ánh lệch km cuối tháng
                  </div>
                  <div className="field-hint">
                    Tích nếu giao xa hơn hệ thống tính (VD giao 7km nhưng app tính 4km)
                  </div>
                </div>
              </div>
              {previewGap != null && order.needsDistanceComplaint && (
                <span className="badge red">Thiếu +{previewGap} km</span>
              )}
            </label>

            {order.needsDistanceComplaint && (
              <div className="col-stack" style={{ gap: 8, paddingTop: 4 }}>
                <div className="grid-2" style={{ gap: 8 }}>
                  <div className="field">
                    <label className="field-label">App tính (km)</label>
                    <input
                      className="input mono"
                      type="number"
                      step="0.1"
                      min="0"
                      placeholder="VD: 4"
                      value={sysKmInput}
                      onChange={(e) => setSysKmInput(e.target.value)}
                    />
                  </div>
                  <div className="field">
                    <label className="field-label">Thực tế giao (km)</label>
                    <input
                      className="input mono"
                      type="number"
                      step="0.1"
                      min="0"
                      placeholder="VD: 7"
                      value={actKmInput}
                      onChange={(e) => setActKmInput(e.target.value)}
                    />
                  </div>
                </div>
                <div className="field">
                  <label className="field-label">Ghi chú lý do lệch km (tùy chọn)</label>
                  <input
                    className="input"
                    placeholder="VD: Đường vòng qua cầu, định vị sai vị trí..."
                    value={complaintNoteInput}
                    onChange={(e) => setComplaintNoteInput(e.target.value)}
                  />
                </div>
                <div className="row-stack" style={{ justifyContent: 'space-between' }}>
                  <label className="row-stack" style={{ fontSize: 12.5, cursor: 'pointer' }}>
                    <input
                      type="checkbox"
                      checked={Boolean(order.distanceComplaintResolved)}
                      onChange={(e) => updateOrder(order.id, { distanceComplaintResolved: e.target.checked })}
                    />
                    Đã gửi phản ánh / xử lý xong
                  </label>
                  <button className="btn btn-sm btn-primary" onClick={saveDistanceComplaintDetails}>
                    <Check size={13} /> Lưu thông tin km
                  </button>
                </div>
              </div>
            )}
          </div>

          {/* Receipt Cloud Image: Tự hiển thị với đơn HÔM NAY; đơn ngày cũ bấm mới tải để tiết kiệm băng thông & siêu nhanh */}
          {order.cloudImageUrl && (
            <div className="field">
              <span className="field-label">Ảnh hóa đơn đồng bộ từ Cloud</span>
              {isToday(order.deliveryTime) || revealedImageOrderId === order.id ? (
                <a href={order.cloudImageUrl} target="_blank" rel="noopener noreferrer">
                  <img
                    src={order.cloudImageUrl}
                    alt="Ảnh hóa đơn"
                    loading="lazy"
                    decoding="async"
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
              ) : (
                <button
                  type="button"
                  className="btn btn-sm"
                  style={{ justifyContent: 'center', padding: '10px 14px' }}
                  onClick={() => setRevealedImageOrderId(order.id)}
                >
                  <ImageIcon size={14} /> Xem ảnh hóa đơn (ngày cũ — bấm mới tải)
                </button>
              )}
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
