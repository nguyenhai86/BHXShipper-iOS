import React, { useMemo, useState } from 'react'
import {
  CalendarClock,
  CheckCircle2,
  FileText,
  MessageCircle,
  Plus,
  Sparkles,
  Star,
  Trash2,
} from 'lucide-react'
import { useShipperStore } from '../store/useShipperStore'
import type { CustomerPromiseKind } from '../domain'
import { isToday, shortDateTimeVN, vietnameseNormalized } from '../utils/format'
import type { ZaloModalContext } from '../components/modals'

interface SalesAndPromisesPageProps {
  onOpenZalo: (ctx: ZaloModalContext) => void
  onOpenOrder: (orderId: string) => void
}

export const SalesAndPromisesPage: React.FC<SalesAndPromisesPageProps> = ({ onOpenZalo, onOpenOrder }) => {
  const {
    db,
    upsertPromise,
    togglePromiseCompleted,
    deletePromise,
    upsertInterest,
    markInterestContacted,
    toggleInterestPriority,
    deleteInterest,
    notify,
  } = useShipperStore()

  // Promises state
  const [showCompleted, setShowCompleted] = useState(false)
  const [pCustomerId, setPCustomerId] = useState('')
  const [pCustomerName, setPCustomerName] = useState('')
  const [pKind, setPKind] = useState<CustomerPromiseKind>('HEN_CO_HANG')
  const [pItem, setPItem] = useState('')
  const [pNote, setPNote] = useState('')

  // Interests state
  const [productFilter, setProductFilter] = useState<string>('ALL')
  const [interestSearch, setInterestSearch] = useState('')
  const [iCustomerId, setICustomerId] = useState('')
  const [iCustomerName, setICustomerName] = useState('')
  const [iProduct, setIProduct] = useState('')
  const [iNote, setINote] = useState('')
  const [iPriority, setIPriority] = useState(false)

  const filteredPromises = useMemo(() => {
    return db.customerPromises
      .filter((p) => (showCompleted ? p.isCompleted : !p.isCompleted))
      .sort((a, b) => Date.parse(b.createdAt) - Date.parse(a.createdAt))
  }, [db.customerPromises, showCompleted])

  const productChips = useMemo(() => {
    const map = new Map<string, { key: string; label: string; count: number }>()
    for (const item of db.customerInterests) {
      const existing = map.get(item.productKey)
      if (existing) existing.count += 1
      else map.set(item.productKey, { key: item.productKey, label: item.productName, count: 1 })
    }
    return Array.from(map.values()).sort((a, b) => b.count - a.count)
  }, [db.customerInterests])

  const filteredInterests = useMemo(() => {
    const q = vietnameseNormalized(interestSearch)
    return db.customerInterests
      .filter((i) => {
        if (productFilter !== 'ALL' && i.productKey !== productFilter) return false
        if (q) {
          const hay = vietnameseNormalized(`${i.productName} ${i.customerNameSnapshot} ${i.note}`)
          if (!hay.includes(q)) return false
        }
        return true
      })
      .sort((a, b) => Number(b.isHighPriority) - Number(a.isHighPriority))
  }, [db.customerInterests, interestSearch, productFilter])

  const handleAddPromise = () => {
    if (!pItem.trim()) {
      notify('Vui lòng nhập tên món hẹn / nợ hàng.', 'warning')
      return
    }
    const c = pCustomerId ? db.customers.find((x) => x.id === pCustomerId) : null
    upsertPromise({
      customerId: c?.id ?? null,
      customerPhone: c?.phone || null,
      customerNameSnapshot: c?.name || pCustomerName.trim() || 'Khách lẻ',
      kind: pKind,
      itemName: pItem.trim(),
      note: pNote.trim(),
    })
    setPItem('')
    setPNote('')
    setPCustomerName('')
    setPCustomerId('')
    notify('Đã lưu lời hẹn khách hàng!', 'success')
  }

  const handleAddInterest = () => {
    if (!iProduct.trim()) {
      notify('Vui lòng nhập tên món hàng cần chào.', 'warning')
      return
    }
    const c = iCustomerId ? db.customers.find((x) => x.id === iCustomerId) : null
    upsertInterest({
      customerId: c?.id ?? null,
      customerPhone: c?.phone || null,
      customerNameSnapshot: c?.name || iCustomerName.trim() || 'Khách lẻ',
      productName: iProduct.trim(),
      note: iNote.trim(),
      isHighPriority: iPriority,
    })
    setIProduct('')
    setINote('')
    setICustomerName('')
    setICustomerId('')
    setIPriority(false)
    notify('Đã thêm khách vào danh sách chào hàng!', 'success')
  }

  return (
    <div className="col-stack" style={{ gap: 18 }}>
      {/* Holographic Sales Radar Banner */}
      <div className="page-hero-banner banner-orange">
        <div style={{ display: 'flex', alignItems: 'center', gap: 14 }}>
          <div className="banner-orb">
            <Sparkles size={23} />
          </div>
          <div>
            <div className="banner-kicker">Radar chăm sóc &amp; bán thêm</div>
            <h2 className="banner-title">Hẹn có hàng, nợ hàng &amp; chào hàng Zalo</h2>
            <div className="banner-sub">Không bỏ sót lời hứa giao bù — gom nhóm khách theo món khuyến mãi để nhắn 1 chạm</div>
          </div>
        </div>
        <div className="banner-metrics">
          <div className="banner-metric-chip">
            <span className="banner-metric-label">Lời hẹn đang mở</span>
            <span className="banner-metric-val" style={{ color: '#fde68a' }}>
              {db.customerPromises.filter((p) => !p.isCompleted).length} việc
            </span>
          </div>
          <div className="banner-metric-chip">
            <span className="banner-metric-label">Khách chào hàng</span>
            <span className="banner-metric-val" style={{ color: '#6ee7b7' }}>
              {db.customerInterests.length} khách
            </span>
          </div>
        </div>
      </div>

      <div className="grid-2" style={{ alignItems: 'start' }}>
      {/* LEFT: PROMISES */}
      <div className="card col-stack" style={{ gap: 14 }}>
        <div className="card-header" style={{ marginBottom: 0 }}>
          <div style={{ display: 'flex', alignItems: 'center', gap: 11 }}>
            <span className="icon-badge orange">
              <CalendarClock size={17} />
            </span>
            <div>
              <h3 className="card-title">Hẹn có hàng &amp; Nợ hàng</h3>
              <div className="card-subtitle">
                Đang mở: <strong>{db.customerPromises.filter((p) => !p.isCompleted).length}</strong> · Đã xong:{' '}
                <strong>{db.customerPromises.filter((p) => p.isCompleted).length}</strong>
              </div>
            </div>
          </div>
          <div className="row-stack">
            <button className={`chip ${!showCompleted ? 'active' : ''}`} onClick={() => setShowCompleted(false)}>
              Đang mở
            </button>
            <button className={`chip ${showCompleted ? 'active' : ''}`} onClick={() => setShowCompleted(true)}>
              Đã xong
            </button>
          </div>
        </div>

        {/* Add Promise Form */}
        <div
          className="col-stack"
          style={{
            padding: 12,
            borderRadius: 12,
            background: 'var(--bg)',
            border: '1px solid var(--border)',
            gap: 8,
          }}
        >
          <div className="grid-2" style={{ gap: 8 }}>
            <select
              className="select"
              value={pCustomerId}
              onChange={(e) => {
                setPCustomerId(e.target.value)
                const found = db.customers.find((c) => c.id === e.target.value)
                if (found) setPCustomerName(found.name)
              }}
            >
              <option value="">-- Chọn khách hàng --</option>
              {db.customers.map((c) => (
                <option key={c.id} value={c.id}>
                  {c.name} {c.phone ? `(${c.phone})` : ''}
                </option>
              ))}
            </select>
            <select
              className="select"
              value={pKind}
              onChange={(e) => setPKind(e.target.value as CustomerPromiseKind)}
            >
              <option value="HEN_CO_HANG">Hẹn khi có hàng</option>
              <option value="NO_HANG">Nợ hàng (Giao bù)</option>
            </select>
          </div>
          {!pCustomerId && (
            <input
              className="input"
              placeholder="Hoặc gõ tên khách lẻ..."
              value={pCustomerName}
              onChange={(e) => setPCustomerName(e.target.value)}
            />
          )}
          <input
            className="input"
            placeholder="Tên món hàng (VD: Sầu riêng Ri6, Thịt heo sạch...)"
            value={pItem}
            onChange={(e) => setPItem(e.target.value)}
          />
          <div className="row-stack">
            <input
              className="input"
              style={{ flex: 1 }}
              placeholder="Ghi chú thêm (tuỳ chọn)..."
              value={pNote}
              onChange={(e) => setPNote(e.target.value)}
              onKeyDown={(e) => e.key === 'Enter' && handleAddPromise()}
            />
            <button className="btn btn-primary" onClick={handleAddPromise}>
              <Plus size={14} /> Thêm hẹn
            </button>
          </div>
        </div>

        {/* Promise List */}
        {filteredPromises.length === 0 ? (
          <div className="empty-state" style={{ padding: '24px 12px' }}>
            <div>{showCompleted ? 'Chưa có lời hẹn nào đã hoàn thành.' : 'Không có lời hẹn nào đang mở.'}</div>
          </div>
        ) : (
          <div className="col-stack" style={{ gap: 8 }}>
            {filteredPromises.map((p) => {
              const c = p.customerId ? db.customers.find((x) => x.id === p.customerId) : null
              const linkedOrder = p.orderId ? db.orders.find((o) => o.id === p.orderId) : null
              const linkedCode = linkedOrder
                ? linkedOrder.invoiceCode || linkedOrder.deliveryCode || linkedOrder.id.slice(0, 8)
                : null
              return (
                <div
                  key={p.id}
                  style={{
                    padding: '11px 13px',
                    borderRadius: 11,
                    border: '1px solid var(--border)',
                    background: 'var(--bg)',
                  }}
                >
                  <div className="row-stack" style={{ justifyContent: 'space-between', flexWrap: 'wrap', gap: 6 }}>
                    <div className="row-stack" style={{ flexWrap: 'wrap', gap: 6 }}>
                      <span className={`badge ${p.kind === 'NO_HANG' ? 'red' : 'amber'}`}>
                        {p.kind === 'NO_HANG' ? 'Nợ hàng' : 'Hẹn có hàng'}
                      </span>
                      <strong style={{ textDecoration: p.isCompleted ? 'line-through' : 'none' }}>
                        {p.itemName}
                      </strong>
                    </div>
                    <div className="row-stack" style={{ gap: 5 }}>
                      {linkedOrder && linkedCode && (
                        <button
                          className="btn btn-sm"
                          title={`Mở chi tiết hóa đơn ${linkedCode}`}
                          style={{ color: 'var(--emerald)', borderColor: 'rgba(16, 185, 129, 0.35)' }}
                          onClick={() => onOpenOrder(linkedOrder.id)}
                        >
                          <FileText size={13} /> Xem đơn <span className="mono">{linkedCode}</span>
                        </button>
                      )}
                      <button
                        className="btn btn-sm"
                        title="Báo khách qua Zalo"
                        onClick={() =>
                          onOpenZalo({
                            customerName: c?.name || p.customerNameSnapshot,
                            phone: c?.phone || p.customerPhone || '',
                            zaloLink: c?.zaloLink,
                            itemName: p.itemName,
                            address: c?.address,
                          })
                        }
                      >
                        <MessageCircle size={13} />
                      </button>
                      <button className="btn btn-sm" onClick={() => togglePromiseCompleted(p.id)}>
                        <CheckCircle2 size={13} /> {p.isCompleted ? 'Mở lại' : 'Xong'}
                      </button>
                      <button className="btn btn-sm btn-danger" onClick={() => deletePromise(p.id)}>
                        <Trash2 size={13} />
                      </button>
                    </div>
                  </div>
                  <div className="field-hint" style={{ marginTop: 4 }}>
                    <strong>{c?.name || p.customerNameSnapshot}</strong> · {shortDateTimeVN(p.createdAt)}
                    {p.note ? ` · ${p.note}` : ''}
                  </div>
                </div>
              )
            })}
          </div>
        )}
      </div>

      {/* RIGHT: SALES INTERESTS */}
      <div className="card col-stack" style={{ gap: 14 }}>
        <div className="card-header" style={{ marginBottom: 0 }}>
          <div style={{ display: 'flex', alignItems: 'center', gap: 11 }}>
            <span className="icon-badge teal">
              <Sparkles size={17} />
            </span>
            <div>
              <h3 className="card-title">Khách chào hàng tiềm năng</h3>
              <div className="card-subtitle">
                Lọc theo món đang khuyến mãi / mới về để chào Zalo 1 chạm
              </div>
            </div>
          </div>
        </div>

        {/* Add Interest Form */}
        <div
          className="col-stack"
          style={{
            padding: 12,
            borderRadius: 12,
            background: 'var(--bg)',
            border: '1px solid var(--border)',
            gap: 8,
          }}
        >
          <div className="grid-2" style={{ gap: 8 }}>
            <select
              className="select"
              value={iCustomerId}
              onChange={(e) => {
                setICustomerId(e.target.value)
                const found = db.customers.find((c) => c.id === e.target.value)
                if (found) setICustomerName(found.name)
              }}
            >
              <option value="">-- Chọn khách hàng --</option>
              {db.customers.map((c) => (
                <option key={c.id} value={c.id}>
                  {c.name} {c.phone ? `(${c.phone})` : ''}
                </option>
              ))}
            </select>
            <input
              className="input"
              placeholder="Tên món khách hay mua..."
              value={iProduct}
              onChange={(e) => setIProduct(e.target.value)}
            />
          </div>
          {!iCustomerId && (
            <input
              className="input"
              placeholder="Hoặc gõ tên khách..."
              value={iCustomerName}
              onChange={(e) => setICustomerName(e.target.value)}
            />
          )}
          <div className="row-stack">
            <input
              className="input"
              style={{ flex: 1 }}
              placeholder="Ghi chú khẩu vị / số lượng..."
              value={iNote}
              onChange={(e) => setINote(e.target.value)}
              onKeyDown={(e) => e.key === 'Enter' && handleAddInterest()}
            />
            <label className="row-stack" style={{ fontSize: 12.5, cursor: 'pointer' }}>
              <input type="checkbox" checked={iPriority} onChange={(e) => setIPriority(e.target.checked)} />
              <span>Ưu tiên</span>
            </label>
            <button className="btn btn-primary" onClick={handleAddInterest}>
              <Plus size={14} /> Lưu
            </button>
          </div>
        </div>

        {/* Product Filter Chips */}
        {productChips.length > 0 && (
          <div className="row-stack">
            <button
              className={`chip ${productFilter === 'ALL' ? 'active' : ''}`}
              onClick={() => setProductFilter('ALL')}
            >
              Tất cả ({db.customerInterests.length})
            </button>
            {productChips.map((ch) => (
              <button
                key={ch.key}
                className={`chip ${productFilter === ch.key ? 'active' : ''}`}
                onClick={() => setProductFilter(ch.key)}
              >
                {ch.label} ({ch.count})
              </button>
            ))}
          </div>
        )}

        <input
          className="input"
          placeholder="Tìm nhanh theo món hoặc tên khách..."
          value={interestSearch}
          onChange={(e) => setInterestSearch(e.target.value)}
        />

        {/* Interests List */}
        {filteredInterests.length === 0 ? (
          <div className="empty-state" style={{ padding: '24px 12px' }}>
            <div>Chưa có khách chào hàng nào khớp.</div>
          </div>
        ) : (
          <div className="col-stack" style={{ gap: 8 }}>
            {filteredInterests.map((item) => {
              const c = item.customerId ? db.customers.find((x) => x.id === item.customerId) : null
              const contactedToday = isToday(item.lastContactedAt)
              return (
                <div
                  key={item.id}
                  style={{
                    padding: '11px 13px',
                    borderRadius: 11,
                    border: '1px solid var(--border)',
                    background: 'var(--bg)',
                  }}
                >
                  <div className="row-stack" style={{ justifyContent: 'space-between' }}>
                    <div className="row-stack">
                      <button
                        className="btn btn-icon btn-sm"
                        style={{ width: 28, height: 28 }}
                        title="Ưu tiên"
                        onClick={() => toggleInterestPriority(item.id)}
                      >
                        <Star
                          size={14}
                          color={item.isHighPriority ? 'var(--amber)' : 'var(--text-muted)'}
                          fill={item.isHighPriority ? 'var(--amber)' : 'none'}
                        />
                      </button>
                      <div>
                        <strong>{c?.name || item.customerNameSnapshot}</strong>
                        <span style={{ color: 'var(--brand)', fontWeight: 700, marginLeft: 8 }}>
                          {item.productName}
                        </span>
                      </div>
                      {contactedToday && <span className="badge emerald">Đã chào hôm nay</span>}
                    </div>
                    <div className="row-stack" style={{ gap: 5 }}>
                      <button
                        className="btn btn-sm btn-primary"
                        onClick={() =>
                          onOpenZalo({
                            customerName: c?.name || item.customerNameSnapshot,
                            phone: c?.phone || item.customerPhone || '',
                            zaloLink: c?.zaloLink,
                            itemName: item.productName,
                            address: c?.address,
                            onSent: () => markInterestContacted(item.id),
                          })
                        }
                      >
                        <MessageCircle size={13} /> Chào Zalo
                      </button>
                      <button className="btn btn-sm btn-danger" onClick={() => deleteInterest(item.id)}>
                        <Trash2 size={13} />
                      </button>
                    </div>
                  </div>
                  {item.note && (
                    <div className="field-hint" style={{ marginTop: 4, marginLeft: 36 }}>
                      {item.note}
                    </div>
                  )}
                </div>
              )
            })}
          </div>
        )}
      </div>
    </div>
    </div>
  )
}
