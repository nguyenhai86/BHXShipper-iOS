import React, { useMemo, useState } from 'react'
import {
  Barcode,
  CalendarClock,
  CheckCircle2,
  Edit3,
  MapPin,
  MessageCircle,
  Phone,
  Plus,
  Search,
  Sparkles,
  Trash2,
  UserPlus,
} from 'lucide-react'
import { useShipperStore } from '../store/useShipperStore'
import { CopyOVButton } from '../components/CopyOVButton'
import type { Customer, CustomerSeverity } from '../types/models'
import { customerOwedAmount, isCustomerOwing } from '../types/models'
import {
  buildGoogleMapsURL,
  formatVND,
  severityMeta,
  shortDateTimeVN,
  statusMeta,
  vietnameseNormalized,
} from '../utils/format'
import type { ZaloModalContext } from '../components/Modals'

interface CustomersPageProps {
  selectedCustomerId: string | null
  onSelectCustomerId: (id: string | null) => void
  onOpenCustomerForm: (c: Partial<Customer>) => void
  onOpenOrder: (orderId: string) => void
  onOpenZalo: (ctx: ZaloModalContext) => void
}

export const CustomersPage: React.FC<CustomersPageProps> = ({
  selectedCustomerId,
  onSelectCustomerId,
  onOpenCustomerForm,
  onOpenOrder,
  onOpenZalo,
}) => {
  const {
    db,
    deleteCustomer,
    upsertPromise,
    togglePromiseCompleted,
    upsertInterest,
    notify,
  } = useShipperStore()

  const [query, setQuery] = useState('')
  const [sevFilter, setSevFilter] = useState<'all' | CustomerSeverity>('all')
  const [detailTab, setDetailTab] = useState<'orders' | 'promises' | 'interests'>('orders')
  const [quickPromise, setQuickPromise] = useState('')
  const [quickInterest, setQuickInterest] = useState('')

  const customerStats = useMemo(() => {
    const map = new Map<string, { orderCount: number; spent: number; debt: number }>()
    for (const o of db.orders) {
      if (!o.customerId || o.status === 'HUY_HOAN') continue
      const cur = map.get(o.customerId) || { orderCount: 0, spent: 0, debt: 0 }
      cur.orderCount += 1
      cur.spent += o.totalAmount
      if (isCustomerOwing(o)) cur.debt += customerOwedAmount(o)
      map.set(o.customerId, cur)
    }
    return map
  }, [db.orders])

  const filtered = useMemo(() => {
    const q = vietnameseNormalized(query)
    return db.customers.filter((c) => {
      if (sevFilter !== 'all' && c.severity !== sevFilter) return false
      if (q) {
        const hay = vietnameseNormalized(`${c.name} ${c.phone} ${c.address} ${c.note} ${c.tags.join(' ')}`)
        if (!hay.includes(q)) return false
      }
      return true
    })
  }, [db.customers, query, sevFilter])

  const activeCustomer = useMemo(() => {
    if (selectedCustomerId) {
      const found = db.customers.find((c) => c.id === selectedCustomerId)
      if (found) return found
    }
    return filtered[0] || null
  }, [db.customers, filtered, selectedCustomerId])

  const activeOrders = useMemo(
    () => (activeCustomer ? db.orders.filter((o) => o.customerId === activeCustomer.id) : []),
    [activeCustomer, db.orders]
  )
  const activePhotos = useMemo(
    () =>
      activeCustomer
        ? db.customerPhotos
            .filter((p) => p.customerId === activeCustomer.id && p.cloudUrl)
            .sort((a, b) => a.sortOrder - b.sortOrder)
        : [],
    [activeCustomer, db.customerPhotos]
  )
  const activePromises = useMemo(
    () => (activeCustomer ? db.customerPromises.filter((p) => p.customerId === activeCustomer.id) : []),
    [activeCustomer, db.customerPromises]
  )
  const activeInterests = useMemo(
    () => (activeCustomer ? db.customerInterests.filter((i) => i.customerId === activeCustomer.id) : []),
    [activeCustomer, db.customerInterests]
  )

  const handleAddPromise = () => {
    if (!activeCustomer || !quickPromise.trim()) return
    upsertPromise({
      customerId: activeCustomer.id,
      customerPhone: activeCustomer.phone || null,
      customerNameSnapshot: activeCustomer.name,
      kind: 'HEN_CO_HANG',
      itemName: quickPromise.trim(),
    })
    setQuickPromise('')
    notify('Đã thêm lời hẹn có hàng cho khách.', 'success')
  }

  const handleAddInterest = () => {
    if (!activeCustomer || !quickInterest.trim()) return
    upsertInterest({
      customerId: activeCustomer.id,
      customerPhone: activeCustomer.phone || null,
      customerNameSnapshot: activeCustomer.name,
      productName: quickInterest.trim(),
    })
    setQuickInterest('')
    notify('Đã thêm món khách quan tâm vào danh sách chào hàng.', 'success')
  }

  return (
    <div className="grid-crm">
      {/* Left Master List */}
      <div className="card" style={{ padding: 14 }}>
        <div className="row-stack" style={{ marginBottom: 10 }}>
          <div style={{ position: 'relative', flex: 1 }}>
            <Search
              size={14}
              style={{ position: 'absolute', left: 10, top: '50%', transform: 'translateY(-50%)', color: 'var(--text-muted)' }}
            />
            <input
              className="input"
              style={{ paddingLeft: 32 }}
              placeholder="Tìm tên, SĐT, địa chỉ, thẻ..."
              value={query}
              onChange={(e) => setQuery(e.target.value)}
            />
          </div>
          <button className="btn btn-primary btn-sm" onClick={() => onOpenCustomerForm({})}>
            <UserPlus size={14} /> Thêm
          </button>
        </div>

        <div className="row-stack" style={{ marginBottom: 12 }}>
          {(
            [
              ['all', `Tất cả (${db.customers.length})`],
              ['red', 'Rủi ro'],
              ['amber', 'Lưu ý'],
              ['green', 'Thân thiện'],
            ] as Array<['all' | CustomerSeverity, string]>
          ).map(([k, label]) => (
            <button key={k} className={`chip ${sevFilter === k ? 'active' : ''}`} onClick={() => setSevFilter(k)}>
              {label}
            </button>
          ))}
        </div>

        <div className="col-stack" style={{ gap: 6, maxHeight: 'calc(100vh - 250px)', overflowY: 'auto' }}>
          {filtered.length === 0 ? (
            <div className="empty-state" style={{ padding: '24px 10px' }}>
              <div>Chưa có khách hàng nào.</div>
            </div>
          ) : (
            filtered.map((c) => {
              const sev = severityMeta(c.severity)
              const stat = customerStats.get(c.id) || { orderCount: 0, spent: 0, debt: 0 }
              const isSelected = activeCustomer?.id === c.id
              return (
                <button
                  key={c.id}
                  onClick={() => onSelectCustomerId(c.id)}
                  style={{
                    textAlign: 'left',
                    padding: '11px 12px',
                    borderRadius: 11,
                    border: `1px solid ${isSelected ? 'var(--brand)' : 'var(--border)'}`,
                    background: isSelected ? 'var(--brand-soft)' : 'var(--bg)',
                    cursor: 'pointer',
                  }}
                >
                  <div className="row-stack" style={{ justifyContent: 'space-between' }}>
                    <strong style={{ fontSize: 13.5 }}>{c.name}</strong>
                    <div className="row-stack" style={{ gap: 4 }}>
                      {stat.debt > 0 && <span className="badge red">Nợ {formatVND(stat.debt)}</span>}
                      {c.severity !== 'neutral' && <span className={`badge ${sev.tone}`}>{sev.shortLabel}</span>}
                    </div>
                  </div>
                  <div className="row-stack" style={{ justifyContent: 'space-between', marginTop: 3 }}>
                    <span className="mono field-hint">{c.phone || 'Chưa có SĐT'}</span>
                    <span className="field-hint">{stat.orderCount} đơn</span>
                  </div>
                  {c.address && (
                    <div
                      className="field-hint"
                      style={{ marginTop: 2, whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}
                    >
                      {c.address}
                    </div>
                  )}
                </button>
              )
            })
          )}
        </div>
      </div>

      {/* Right Detail Dossier */}
      <div className="card">
        {!activeCustomer ? (
          <div className="empty-state">
            <div>Chọn một khách hàng bên trái để xem hồ sơ chi tiết, ảnh nhà và lịch sử đơn.</div>
          </div>
        ) : (
          <div className="col-stack" style={{ gap: 16 }}>
            <div className="row-stack" style={{ justifyContent: 'space-between', alignItems: 'flex-start' }}>
              <div>
                <div className="row-stack">
                  <h2 style={{ margin: 0, fontSize: 20, fontWeight: 800 }}>{activeCustomer.name}</h2>
                  <span className={`badge ${severityMeta(activeCustomer.severity).tone}`}>
                    {severityMeta(activeCustomer.severity).label}
                  </span>
                </div>
                <div className="row-stack" style={{ marginTop: 4, color: 'var(--text-secondary)', fontSize: 13 }}>
                  <Phone size={13} />
                  <span className="mono">{activeCustomer.phone || 'Chưa có SĐT'}</span>
                  {activeCustomer.zaloName && <span>· Zalo: {activeCustomer.zaloName}</span>}
                </div>
              </div>

              <div className="row-stack">
                {!activeCustomer.hasNoZalo && (
                  <button
                    className="btn btn-sm btn-primary"
                    onClick={() =>
                      onOpenZalo({
                        customerName: activeCustomer.name,
                        phone: activeCustomer.phone,
                        zaloLink: activeCustomer.zaloLink,
                        address: activeCustomer.address,
                      })
                    }
                  >
                    <MessageCircle size={13} /> Nhắn Zalo
                  </button>
                )}
                {buildGoogleMapsURL(activeCustomer.latitude, activeCustomer.longitude, activeCustomer.address) && (
                  <a
                    className="btn btn-sm"
                    href={
                      buildGoogleMapsURL(
                        activeCustomer.latitude,
                        activeCustomer.longitude,
                        activeCustomer.address
                      ) || '#'
                    }
                    target="_blank"
                    rel="noopener noreferrer"
                  >
                    <MapPin size={13} /> Chỉ đường
                  </a>
                )}
                <button className="btn btn-sm" onClick={() => onOpenCustomerForm(activeCustomer)}>
                  <Edit3 size={13} /> Sửa
                </button>
                <button
                  className="btn btn-sm btn-danger"
                  onClick={() => {
                    if (window.confirm(`Xóa hồ sơ khách "${activeCustomer.name}"?`)) {
                      deleteCustomer(activeCustomer.id)
                      onSelectCustomerId(null)
                    }
                  }}
                >
                  <Trash2 size={13} />
                </button>
              </div>
            </div>

            {activeCustomer.tags.length > 0 && (
              <div className="row-stack">
                {activeCustomer.tags.map((t) => (
                  <span key={t} className="badge neutral">
                    {t}
                  </span>
                ))}
              </div>
            )}

            <div className="grid-2" style={{ gap: 10 }}>
              <div className="kpi-card" style={{ padding: 12 }}>
                <div className="field-hint">Địa chỉ &amp; GPS</div>
                <div style={{ fontWeight: 600, fontSize: 13 }}>
                  {activeCustomer.address || 'Chưa cập nhật địa chỉ'}
                </div>
                {activeCustomer.latitude != null && activeCustomer.longitude != null && (
                  <div className="mono field-hint">
                    {activeCustomer.latitude.toFixed(5)}, {activeCustomer.longitude.toFixed(5)}
                  </div>
                )}
              </div>

              <div className="kpi-card" style={{ padding: 12 }}>
                <div className="field-hint">Tổng quan giao dịch</div>
                <div className="mono" style={{ fontSize: 16, fontWeight: 800 }}>
                  {activeOrders.length} đơn ·{' '}
                  {formatVND(
                    activeOrders
                      .filter((o) => o.status !== 'HUY_HOAN')
                      .reduce((s, o) => s + o.totalAmount, 0)
                  )}
                </div>
                {activeCustomer.loyaltyBarcode && (
                  <div className="row-stack field-hint" style={{ marginTop: 2 }}>
                    <Barcode size={13} /> <span className="mono">{activeCustomer.loyaltyBarcode}</span>
                  </div>
                )}
              </div>
            </div>

            {activeCustomer.note && (
              <div
                style={{
                  padding: '10px 14px',
                  borderRadius: 10,
                  background: 'var(--bg)',
                  border: '1px solid var(--border)',
                  fontSize: 13.5,
                }}
              >
                <strong>Ghi chú: </strong>
                {activeCustomer.note}
              </div>
            )}

            {activePhotos.length > 0 && (
              <div>
                <div className="field-label" style={{ marginBottom: 8 }}>
                  Ảnh nhà khách đồng bộ từ iPhone ({activePhotos.length})
                </div>
                <div className="row-stack">
                  {activePhotos.map((p) => (
                    <a key={p.id} href={p.cloudUrl || '#'} target="_blank" rel="noopener noreferrer">
                      <img
                        src={p.cloudUrl || ''}
                        alt="Ảnh nhà khách"
                        style={{
                          width: 112,
                          height: 84,
                          objectFit: 'cover',
                          borderRadius: 10,
                          border: '1px solid var(--border)',
                        }}
                      />
                    </a>
                  ))}
                </div>
              </div>
            )}

            {/* Sub-tabs */}
            <div className="row-stack">
              <button
                className={`chip ${detailTab === 'orders' ? 'active' : ''}`}
                onClick={() => setDetailTab('orders')}
              >
                Lịch sử đơn ({activeOrders.length})
              </button>
              <button
                className={`chip ${detailTab === 'promises' ? 'active' : ''}`}
                onClick={() => setDetailTab('promises')}
              >
                <CalendarClock size={13} /> Hẹn / Nợ hàng ({activePromises.length})
              </button>
              <button
                className={`chip ${detailTab === 'interests' ? 'active' : ''}`}
                onClick={() => setDetailTab('interests')}
              >
                <Sparkles size={13} /> Món chào hàng ({activeInterests.length})
              </button>
            </div>

            {detailTab === 'orders' && (
              <div className="col-stack" style={{ gap: 8 }}>
                {activeOrders.length === 0 ? (
                  <div className="field-hint">Chưa có đơn hàng nào gắn với khách này.</div>
                ) : (
                  activeOrders.map((o) => {
                    const st = statusMeta(o.status)
                    return (
                      <div
                        key={o.id}
                        onClick={() => onOpenOrder(o.id)}
                        className="row-stack"
                        style={{
                          justifyContent: 'space-between',
                          padding: '10px 12px',
                          borderRadius: 10,
                          border: '1px solid var(--border)',
                          background: 'var(--bg)',
                          cursor: 'pointer',
                        }}
                      >
                        <div>
                          <div className="row-stack">
                            {o.invoiceCode ? (
                              <CopyOVButton code={o.invoiceCode} />
                            ) : (
                              <strong className="mono">{o.deliveryCode || 'Đơn tay'}</strong>
                            )}
                            <span className={`badge ${st.tone}`}>{st.label}</span>
                            {!o.customerPaid && <span className="badge red">Chưa trả</span>}
                          </div>
                          <div className="field-hint">
                            {shortDateTimeVN(o.deliveryTime)} {o.summary ? `· ${o.summary}` : ''}
                          </div>
                        </div>
                        <span className="mono" style={{ fontWeight: 800 }}>
                          {formatVND(o.collectAmount)}
                        </span>
                      </div>
                    )
                  })
                )}
              </div>
            )}

            {detailTab === 'promises' && (
              <div className="col-stack" style={{ gap: 8 }}>
                <div className="row-stack">
                  <input
                    className="input"
                    style={{ flex: 1 }}
                    placeholder="Thêm món khách dặn khi có hàng..."
                    value={quickPromise}
                    onChange={(e) => setQuickPromise(e.target.value)}
                    onKeyDown={(e) => e.key === 'Enter' && handleAddPromise()}
                  />
                  <button className="btn btn-sm btn-primary" onClick={handleAddPromise}>
                    <Plus size={13} /> Thêm hẹn
                  </button>
                </div>
                {activePromises.map((p) => (
                  <div
                    key={p.id}
                    className="row-stack"
                    style={{
                      justifyContent: 'space-between',
                      padding: '9px 12px',
                      borderRadius: 10,
                      border: '1px solid var(--border)',
                      background: 'var(--bg)',
                    }}
                  >
                    <span style={{ textDecoration: p.isCompleted ? 'line-through' : 'none' }}>{p.itemName}</span>
                    <button className="btn btn-sm" onClick={() => togglePromiseCompleted(p.id)}>
                      <CheckCircle2 size={13} /> {p.isCompleted ? 'Mở lại' : 'Xong'}
                    </button>
                  </div>
                ))}
              </div>
            )}

            {detailTab === 'interests' && (
              <div className="col-stack" style={{ gap: 8 }}>
                <div className="row-stack">
                  <input
                    className="input"
                    style={{ flex: 1 }}
                    placeholder="Thêm món khách hay mua để chào hàng..."
                    value={quickInterest}
                    onChange={(e) => setQuickInterest(e.target.value)}
                    onKeyDown={(e) => e.key === 'Enter' && handleAddInterest()}
                  />
                  <button className="btn btn-sm btn-primary" onClick={handleAddInterest}>
                    <Plus size={13} /> Thêm món
                  </button>
                </div>
                {activeInterests.map((i) => (
                  <div
                    key={i.id}
                    className="row-stack"
                    style={{
                      justifyContent: 'space-between',
                      padding: '9px 12px',
                      borderRadius: 10,
                      border: '1px solid var(--border)',
                      background: 'var(--bg)',
                    }}
                  >
                    <strong>{i.productName}</strong>
                    <button
                      className="btn btn-sm"
                      onClick={() =>
                        onOpenZalo({
                          customerName: activeCustomer.name,
                          phone: activeCustomer.phone,
                          zaloLink: activeCustomer.zaloLink,
                          itemName: i.productName,
                          address: activeCustomer.address,
                        })
                      }
                    >
                      <MessageCircle size={13} /> Chào hàng Zalo
                    </button>
                  </div>
                ))}
              </div>
            )}
          </div>
        )}
      </div>
    </div>
  )
}
