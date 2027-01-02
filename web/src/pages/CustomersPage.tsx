import React, { useDeferredValue, useEffect, useMemo, useState } from 'react'
import {
  Barcode,
  CalendarClock,
  CheckCircle2,
  Edit3,
  FileText,
  Image as ImageIcon,
  Loader2,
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
import { CopyOVButton } from '../components/common/CopyOVButton'
import type { Customer, CustomerSeverity } from '../domain'
import { customerOwedAmount, isCustomerOwing } from '../domain'
import {
  buildGoogleMapsURL,
  formatVND,
  severityMeta,
  shortDateTimeVN,
  statusMeta,
  vietnameseNormalized,
} from '../utils/format'
import type { ZaloModalContext } from '../components/modals'

interface CustomersPageProps {
  selectedCustomerId: string | null
  onSelectCustomerId: (id: string | null) => void
  onOpenCustomerForm: (c: Partial<Customer>) => void
  onOpenOrder: (orderId: string) => void
  onOpenZalo: (ctx: ZaloModalContext) => void
}

const CUSTOMERS_PAGE_SIZE = 60

const AVATAR_GRADIENTS = [
  'linear-gradient(135deg, #10b981, #059669)',
  'linear-gradient(135deg, #0ea5e9, #0284c7)',
  'linear-gradient(135deg, #14b8a6, #0d9488)',
  'linear-gradient(135deg, #f59e0b, #d97706)',
  'linear-gradient(135deg, #fb923c, #ea580c)',
  'linear-gradient(135deg, #3b82f6, #1d4ed8)',
]

function customerAvatarStyle(name: string): { initials: string; background: string } {
  const cleaned = (name || 'KH')
    .replace(/^(A\/C|Anh|Chị|Chi|Cô|Co|Chú|Chu|Bác|Bac|Ông|Ong|Bà|Ba|Em)\s+/i, '')
    .trim()
  const parts = cleaned.split(/\s+/).filter(Boolean)
  const initials =
    parts.length >= 2
      ? `${parts[0][0]}${parts[parts.length - 1][0]}`.toUpperCase()
      : cleaned.slice(0, 2).toUpperCase() || 'KH'
  let hash = 0
  for (let i = 0; i < (name || '').length; i++) {
    hash = (hash * 31 + (name || '').charCodeAt(i)) | 0
  }
  const background = AVATAR_GRADIENTS[Math.abs(hash) % AVATAR_GRADIENTS.length]
  return { initials, background }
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
    settings,
    loadingPhotoCustomerId,
    fetchCustomerPhotosOnDemand,
    getCustomerById,
    deleteCustomer,
    upsertPromise,
    togglePromiseCompleted,
    upsertInterest,
    notify,
  } = useShipperStore()

  const hasSupabase = Boolean(settings.supabaseUrl.trim() && settings.supabaseAnonKey.trim())
  const [explicitlyOpenedIds, setExplicitlyOpenedIds] = useState<Set<string>>(new Set())

  useEffect(() => {
    if (!selectedCustomerId) return
    const target = getCustomerById(selectedCustomerId)
    if (!target) return
    void fetchCustomerPhotosOnDemand(target.id, target.phone)
  }, [fetchCustomerPhotosOnDemand, getCustomerById, selectedCustomerId])

  const [query, setQuery] = useState('')
  const deferredQuery = useDeferredValue(query)
  const [sevFilter, setSevFilter] = useState<'all' | CustomerSeverity>('all')
  const filterKey = `${deferredQuery}|${sevFilter}`
  const [paging, setPaging] = useState<{ key: string; limit: number }>({ key: filterKey, limit: CUSTOMERS_PAGE_SIZE })
  const visibleLimit = paging.key === filterKey ? paging.limit : CUSTOMERS_PAGE_SIZE
  const setVisibleLimit = (updater: number | ((prev: number) => number)) => {
    setPaging((prev) => {
      const base = prev.key === filterKey ? prev.limit : CUSTOMERS_PAGE_SIZE
      const next = typeof updater === 'function' ? updater(base) : updater
      return { key: filterKey, limit: next }
    })
  }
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

  const gpsCustomerCount = useMemo(
    () => db.customers.reduce((acc, c) => acc + (c.latitude != null && c.longitude != null ? 1 : 0), 0),
    [db.customers]
  )

  const filtered = useMemo(() => {
    const q = vietnameseNormalized(deferredQuery)
    return db.customers.filter((c) => {
      if (sevFilter !== 'all' && c.severity !== sevFilter) return false
      if (q) {
        const hay = vietnameseNormalized(`${c.name} ${c.phone} ${c.address} ${c.note} ${c.tags.join(' ')}`)
        if (!hay.includes(q)) return false
      }
      return true
    })
  }, [db.customers, deferredQuery, sevFilter])

  const visibleCustomers = useMemo(() => filtered.slice(0, visibleLimit), [filtered, visibleLimit])

  const activeCustomer = useMemo(() => {
    if (selectedCustomerId) {
      const found = getCustomerById(selectedCustomerId)
      if (found) return found
    }
    return filtered[0] || null
  }, [filtered, getCustomerById, selectedCustomerId])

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

  const activeAvatar = activeCustomer ? customerAvatarStyle(activeCustomer.name) : null

  return (
    <div className="col-stack" style={{ gap: 18 }}>
      {/* Holographic CRM Command Banner */}
      <div className="page-hero-banner banner-sky">
        <div style={{ display: 'flex', alignItems: 'center', gap: 14 }}>
          <div className="banner-orb">
            <UserPlus size={23} />
          </div>
          <div>
            <div className="banner-kicker">Hệ thống quản lý khách hàng CRM</div>
            <h2 className="banner-title">Danh bạ, định vị GPS &amp; lịch sử giao</h2>
            <div className="banner-sub">Tra cứu nhanh ảnh nhà, phân loại rủi ro, nhắc nợ Zalo &amp; lịch sử mua hàng</div>
          </div>
        </div>
        <div className="banner-metrics">
          <div className="banner-metric-chip">
            <span className="banner-metric-label">Tổng khách hàng</span>
            <span className="banner-metric-val">{db.customers.length} khách</span>
          </div>
          <div className="banner-metric-chip">
            <span className="banner-metric-label">Có tọa độ GPS</span>
            <span className="banner-metric-val" style={{ color: '#6ee7b7' }}>
              {gpsCustomerCount} nhà
            </span>
          </div>
          <button className="btn btn-white" onClick={() => onOpenCustomerForm({})}>
            <UserPlus size={15} /> Thêm khách mới
          </button>
        </div>
      </div>

      <div className="grid-crm">
      {/* Left Master List */}
      <div className="card" style={{ padding: 16 }}>
        <div className="row-stack" style={{ marginBottom: 11 }}>
          <div style={{ position: 'relative', flex: 1 }}>
            <Search
              size={14}
              style={{ position: 'absolute', left: 11, top: '50%', transform: 'translateY(-50%)', color: 'var(--text-muted)' }}
            />
            <input
              className="input"
              style={{ paddingLeft: 34 }}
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

        <div className="col-stack" style={{ gap: 7, maxHeight: 'calc(100vh - 255px)', overflowY: 'auto', paddingRight: 2 }}>
          {filtered.length === 0 ? (
            <div className="empty-state" style={{ padding: '24px 10px' }}>
              <div>Chưa có khách hàng nào.</div>
            </div>
          ) : (
            <>
              {visibleCustomers.map((c) => {
                const sev = severityMeta(c.severity)
                const stat = customerStats.get(c.id) || { orderCount: 0, spent: 0, debt: 0 }
                const isSelected = activeCustomer?.id === c.id
                const av = customerAvatarStyle(c.name)
                return (
                  <button
                    key={c.id}
                    onClick={() => {
                      setExplicitlyOpenedIds((prev) => {
                        if (prev.has(c.id)) return prev
                        const next = new Set(prev)
                        next.add(c.id)
                        return next
                      })
                      onSelectCustomerId(c.id)
                      void fetchCustomerPhotosOnDemand(c.id, c.phone)
                    }}
                    className="interactive-row"
                    style={{
                      textAlign: 'left',
                      width: '100%',
                      padding: '10px 12px',
                      flexWrap: 'nowrap',
                      alignItems: 'center',
                      borderColor: isSelected ? 'var(--brand-bright)' : undefined,
                      background: isSelected
                        ? 'linear-gradient(120deg, var(--brand-soft), color-mix(in srgb, var(--blue-soft) 35%, var(--surface)))'
                        : undefined,
                      cursor: 'pointer',
                    }}
                  >
                    <div className="customer-avatar" style={{ background: av.background }}>
                      {av.initials}
                    </div>
                    <div style={{ minWidth: 0, flex: 1 }}>
                      <div className="row-stack" style={{ justifyContent: 'space-between', flexWrap: 'nowrap' }}>
                        <strong
                          style={{
                            fontSize: 13.5,
                            whiteSpace: 'nowrap',
                            overflow: 'hidden',
                            textOverflow: 'ellipsis',
                          }}
                        >
                          {c.name}
                        </strong>
                        <div className="row-stack" style={{ gap: 4, flexShrink: 0 }}>
                          {stat.debt > 0 && <span className="badge red">Nợ {formatVND(stat.debt)}</span>}
                          {c.severity !== 'neutral' && <span className={`badge ${sev.tone}`}>{sev.shortLabel}</span>}
                        </div>
                      </div>
                      <div className="row-stack" style={{ justifyContent: 'space-between', marginTop: 3 }}>
                        <span className="mono field-hint">{c.phone || 'Chưa có SĐT'}</span>
                        <span className="badge neutral" style={{ padding: '1px 7px', fontSize: 11 }}>
                          {stat.orderCount} đơn
                        </span>
                      </div>
                      {c.address && (
                        <div
                          className="field-hint"
                          style={{ marginTop: 2, whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}
                        >
                          {c.address}
                        </div>
                      )}
                    </div>
                  </button>
                )
              })}
              {filtered.length > visibleCustomers.length && (
                <button
                  className="btn btn-sm"
                  style={{ width: '100%', marginTop: 4 }}
                  onClick={() => setVisibleLimit((n) => n + CUSTOMERS_PAGE_SIZE)}
                >
                  Xem thêm {Math.min(CUSTOMERS_PAGE_SIZE, filtered.length - visibleCustomers.length)} khách (còn{' '}
                  {filtered.length - visibleCustomers.length})
                </button>
              )}
            </>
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
              <div style={{ display: 'flex', alignItems: 'center', gap: 14 }}>
                {activeAvatar && (
                  <div className="customer-avatar lg" style={{ background: activeAvatar.background }}>
                    {activeAvatar.initials}
                  </div>
                )}
                <div>
                  <div className="row-stack">
                    <h2 style={{ margin: 0, fontSize: 21, fontWeight: 800, letterSpacing: '-0.02em' }}>
                      {activeCustomer.name}
                    </h2>
                    <span className={`badge ${severityMeta(activeCustomer.severity).tone}`}>
                      {severityMeta(activeCustomer.severity).label}
                    </span>
                  </div>
                  <div className="row-stack" style={{ marginTop: 4, color: 'var(--text-secondary)', fontSize: 13 }}>
                    <Phone size={13} color="var(--brand)" />
                    <span className="mono" style={{ fontWeight: 700 }}>
                      {activeCustomer.phone || 'Chưa có SĐT'}
                    </span>
                    {activeCustomer.zaloName && <span>· Zalo: {activeCustomer.zaloName}</span>}
                  </div>
                </div>
              </div>

              <div className="row-stack">
                {!activeCustomer.hasNoZalo && (
                  <button
                    className="btn btn-sm btn-blue"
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

            {/* Ảnh nhà khách: CHỈ tải từ Cloud khi người dùng bấm chọn đúng khách hàng đó! */}
            {(() => {
              const isCustomerOpened =
                selectedCustomerId === activeCustomer.id || explicitlyOpenedIds.has(activeCustomer.id)
              const isLoadingPhotos = loadingPhotoCustomerId === activeCustomer.id
              if (isLoadingPhotos) {
                return (
                  <div className="row-stack field-hint" style={{ gap: 8 }}>
                    <Loader2 size={14} className="spin" /> Đang tải ảnh nhà khách từ Cloud...
                  </div>
                )
              }
              if (isCustomerOpened && activePhotos.length > 0) {
                return (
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
                            loading="lazy"
                            decoding="async"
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
                )
              }
              if (!isCustomerOpened && hasSupabase) {
                return (
                  <div>
                    <button
                      type="button"
                      className="btn btn-sm"
                      onClick={() => {
                        setExplicitlyOpenedIds((prev) => {
                          const next = new Set(prev)
                          next.add(activeCustomer.id)
                          return next
                        })
                        onSelectCustomerId(activeCustomer.id)
                        void fetchCustomerPhotosOnDemand(activeCustomer.id, activeCustomer.phone)
                      }}
                    >
                      <ImageIcon size={13} /> Tải ảnh nhà khách này
                    </button>
                  </div>
                )
              }
              return null
            })()}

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
                {activePromises.map((p) => {
                  const linkedOrder = p.orderId ? db.orders.find((o) => o.id === p.orderId) : null
                  const linkedCode = linkedOrder
                    ? linkedOrder.invoiceCode || linkedOrder.deliveryCode || linkedOrder.id.slice(0, 8)
                    : null
                  return (
                    <div
                      key={p.id}
                      className="row-stack"
                      style={{
                        justifyContent: 'space-between',
                        flexWrap: 'wrap',
                        gap: 8,
                        padding: '9px 12px',
                        borderRadius: 10,
                        border: '1px solid var(--border)',
                        background: 'var(--bg)',
                      }}
                    >
                      <div className="row-stack" style={{ gap: 6, flexWrap: 'wrap' }}>
                        <span className={`badge ${p.kind === 'NO_HANG' ? 'red' : 'amber'}`}>
                          {p.kind === 'NO_HANG' ? 'Nợ hàng' : 'Hẹn hàng'}
                        </span>
                        <span style={{ textDecoration: p.isCompleted ? 'line-through' : 'none', fontWeight: 600 }}>
                          {p.itemName}
                        </span>
                      </div>
                      <div className="row-stack" style={{ gap: 6 }}>
                        {linkedOrder && linkedCode && (
                          <button
                            className="btn btn-sm"
                            style={{ color: 'var(--emerald)', borderColor: 'rgba(16, 185, 129, 0.35)' }}
                            onClick={() => onOpenOrder(linkedOrder.id)}
                          >
                            <FileText size={13} /> Xem đơn <span className="mono">{linkedCode}</span>
                          </button>
                        )}
                        <button className="btn btn-sm" onClick={() => togglePromiseCompleted(p.id)}>
                          <CheckCircle2 size={13} /> {p.isCompleted ? 'Mở lại' : 'Xong'}
                        </button>
                      </div>
                    </div>
                  )
                })}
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
    </div>
  )
}
