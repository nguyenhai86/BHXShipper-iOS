import React, { useDeferredValue, useMemo, useState } from 'react'
import {
  Check,
  CloudDownload,
  Copy,
  Download,
  Flag,
  Loader2,
  MapPin,
  MessageCircle,
  Navigation,
  Plus,
  Search,
  Wallet,
  X,
} from 'lucide-react'
import { useShipperStore } from '../store/useShipperStore'
import { CopyOVButton, copyTextReliable } from '../components/common/CopyOVButton'
import type { Order, OrderStatus, OrderType, PaymentMethod } from '../domain'
import { isCustomerOwing, needsCashHandover } from '../domain'
import {
  buildGoogleMapsURL,
  buildMultiStopGoogleMapsURL,
  exportOrdersToCSV,
  formatVND,
  isToday,
  isYesterday,
  paymentMeta,
  shortDateTimeVN,
  shortDateVN,
  statusMeta,
  vietnameseNormalized,
} from '../utils/format'
import type { ZaloModalContext } from '../components/modals'

interface OrdersPageProps {
  onOpenOrder: (orderId: string) => void
  onOpenHandover: (orderIds: string[]) => void
  onOpenZalo: (ctx: ZaloModalContext) => void
}

type DateFilter = 'today' | 'yesterday' | '7d' | 'month' | 'all'
const ORDERS_PAGE_SIZE = 60

export const OrdersPage: React.FC<OrdersPageProps> = ({ onOpenOrder, onOpenHandover, onOpenZalo }) => {
  const {
    db,
    settings,
    isLoadingOlderOrders,
    hasMoreOlderOrdersOnCloud,
    loadOlderOrdersFromCloud,
    createOrder,
    getCustomerById,
    resolveOrderCustomerName,
    toggleOrderCustomerPaid,
    toggleOrderDistanceComplaint,
    markOrdersCustomerPaid,
    notify,
  } = useShipperStore()

  const hasSupabase = Boolean(settings.supabaseUrl.trim() && settings.supabaseAnonKey.trim())

  const [query, setQuery] = useState('')
  const deferredQuery = useDeferredValue(query)
  const [dateFilter, setDateFilter] = useState<DateFilter>('today')
  const [statusFilter, setStatusFilter] = useState<'ALL' | OrderStatus>('ALL')
  const [paymentFilter, setPaymentFilter] = useState<'ALL' | PaymentMethod>('ALL')
  const [onlyUnpaid, setOnlyUnpaid] = useState(false)
  const [onlyComplaints, setOnlyComplaints] = useState(false)
  const filterKey = `${deferredQuery}|${dateFilter}|${statusFilter}|${paymentFilter}|${onlyUnpaid}|${onlyComplaints}`
  const [paging, setPaging] = useState<{ key: string; limit: number }>({ key: filterKey, limit: ORDERS_PAGE_SIZE })
  const visibleLimit = paging.key === filterKey ? paging.limit : ORDERS_PAGE_SIZE
  const setVisibleLimit = (updater: number | ((prev: number) => number)) => {
    setPaging((prev) => {
      const base = prev.key === filterKey ? prev.limit : ORDERS_PAGE_SIZE
      const next = typeof updater === 'function' ? updater(base) : updater
      return { key: filterKey, limit: next }
    })
  }
  const [selectedIds, setSelectedIds] = useState<Set<string>>(new Set())
  const [showAddModal, setShowAddModal] = useState(false)

  // Manual order form state
  const [mCustomerId, setMCustomerId] = useState('')
  const [mCustomerName, setMCustomerName] = useState('')
  const [mPhone, setMPhone] = useState('')
  const [mAddress, setMAddress] = useState('')
  const [mInvoiceCode, setMInvoiceCode] = useState('')
  const [mDeliveryCode, setMDeliveryCode] = useState('')
  const [mOrderType, setMOrderType] = useState<OrderType>('GIAO_HANG')
  const [mPayment, setMPayment] = useState<PaymentMethod>('TIEN_MAT')
  const [mTotal, setMTotal] = useState('')
  const [mPoints, setMPoints] = useState('')
  const [mTransfer, setMTransfer] = useState('')
  const [mCollect, setMCollect] = useState('')
  const [mSummary, setMSummary] = useState('')
  const [mNote, setMNote] = useState('')
  const [mPaid, setMPaid] = useState(true)

  const filteredOrders = useMemo(() => {
    const q = vietnameseNormalized(deferredQuery)
    const now = Date.now()
    const startOfMonth = new Date()
    startOfMonth.setDate(1)
    startOfMonth.setHours(0, 0, 0, 0)

    return db.orders.filter((o) => {
      if (dateFilter === 'today' && !isToday(o.deliveryTime)) return false
      if (dateFilter === 'yesterday' && !isYesterday(o.deliveryTime)) return false
      if (dateFilter === '7d' && now - Date.parse(o.deliveryTime) > 7 * 86400_000) return false
      if (dateFilter === 'month' && Date.parse(o.deliveryTime) < startOfMonth.getTime()) return false
      if (statusFilter !== 'ALL' && o.status !== statusFilter) return false
      if (paymentFilter !== 'ALL' && o.paymentMethod !== paymentFilter) return false
      if (onlyUnpaid && !isCustomerOwing(o)) return false
      if (onlyComplaints && !o.needsDistanceComplaint) return false
      if (q) {
        const hay = vietnameseNormalized(
          `${o.invoiceCode} ${o.deliveryCode} ${resolveOrderCustomerName(o)} ${o.customerPhone || ''} ${o.customerPhoneHint} ${o.customerPhoneLast4} ${o.deliveryAddress} ${o.summary} ${o.note} ${o.cashierName}`
        )
        if (!hay.includes(q)) return false
      }
      return true
    })
  }, [dateFilter, db.orders, deferredQuery, onlyComplaints, onlyUnpaid, paymentFilter, resolveOrderCustomerName, statusFilter])

  const visibleOrders = useMemo(
    () => filteredOrders.slice(0, visibleLimit),
    [filteredOrders, visibleLimit]
  )

  const filteredSummary = useMemo(() => {
    let total = 0
    let collect = 0
    let pending = 0
    for (const o of filteredOrders) {
      if (o.status === 'HUY_HOAN') continue
      total += o.totalAmount
      collect += o.collectAmount
      if (needsCashHandover(o)) pending += o.collectAmount
    }
    return {
      count: filteredOrders.length,
      total,
      collect,
      pending,
    }
  }, [filteredOrders])

  const selectedOrders = useMemo(
    () => filteredOrders.filter((o) => selectedIds.has(o.id)),
    [filteredOrders, selectedIds]
  )

  const toggleSelectAll = () => {
    if (selectedOrders.length === filteredOrders.length && filteredOrders.length > 0) {
      setSelectedIds(new Set())
    } else {
      setSelectedIds(new Set(filteredOrders.map((o) => o.id)))
    }
  }

  const toggleOne = (id: string) => {
    setSelectedIds((prev) => {
      const next = new Set(prev)
      if (next.has(id)) next.delete(id)
      else next.add(id)
      return next
    })
  }

  const handleMultiRoute = () => {
    const stops = selectedOrders.map((o) => {
      const c = getCustomerById(o.customerId)
      return {
        lat: c?.latitude ?? null,
        lng: c?.longitude ?? null,
        address: o.deliveryAddress || c?.address || '',
      }
    })
    const { url, count } = buildMultiStopGoogleMapsURL(stops)
    if (!url) {
      notify('Các đơn đã chọn chưa có địa chỉ hoặc tọa độ GPS.', 'warning')
      return
    }
    window.open(url, '_blank', 'noopener,noreferrer')
    notify(`Đã mở lộ trình Google Maps cho ${count} điểm giao!`, 'success')
  }

  const handleSaveManualOrder = () => {
    const total = Math.max(0, Math.round(Number(mTotal) || 0))
    const points = Math.max(0, Math.round(Number(mPoints) || 0))
    const transfer = Math.max(0, Math.round(Number(mTransfer) || 0))
    const collect =
      mCollect.trim() !== ''
        ? Math.max(0, Math.round(Number(mCollect) || 0))
        : Math.max(0, total - points - transfer)

    const linked = getCustomerById(mCustomerId || null)

    createOrder({
      customerId: linked?.id ?? null,
      customerPhone: linked?.phone || mPhone.trim() || null,
      customerNameHint: mCustomerName.trim() || linked?.name || '',
      customerPhoneHint: mPhone.trim() || linked?.phone || '',
      deliveryAddress: mAddress.trim() || linked?.address || '',
      invoiceCode: mInvoiceCode.trim().toUpperCase(),
      deliveryCode: mDeliveryCode.trim(),
      orderType: mOrderType,
      paymentMethod: mPayment,
      totalAmount: total || collect,
      pointsUsed: points,
      transferAmount: transfer,
      collectAmount: collect,
      summary: mSummary.trim(),
      note: mNote.trim(),
      customerPaid: mPaid,
      ocrStatus: 'MANUAL',
    })

    setShowAddModal(false)
    setMCustomerId('')
    setMCustomerName('')
    setMPhone('')
    setMAddress('')
    setMInvoiceCode('')
    setMDeliveryCode('')
    setMTotal('')
    setMPoints('')
    setMTransfer('')
    setMCollect('')
    setMSummary('')
    setMNote('')
    setMPaid(true)
    notify('Đã tạo đơn hàng mới!', 'success')
  }

  const openOrderZalo = (o: Order) => {
    const c = getCustomerById(o.customerId)
    onOpenZalo({
      customerName: resolveOrderCustomerName(o),
      phone: c?.phone || o.customerPhone || o.customerPhoneHint,
      zaloLink: c?.zaloLink,
      amountText: formatVND(o.collectAmount),
      totalAmountText: formatVND(o.totalAmount),
      dateText: shortDateVN(o.deliveryTime),
      slotText: o.deliverySlot,
      itemName: o.summary,
      address: o.deliveryAddress || c?.address,
      invoiceCode: o.invoiceCode,
      deliveryCode: o.deliveryCode,
    })
  }

  return (
    <div className="col-stack" style={{ gap: 18 }}>
      {/* Holographic Orders Command Banner */}
      <div className="page-hero-banner banner-blue">
        <div style={{ display: 'flex', alignItems: 'center', gap: 14 }}>
          <div className="banner-orb">
            <Wallet size={23} />
          </div>
          <div>
            <div className="banner-kicker">Trung tâm điều phối đơn hàng</div>
            <h2 className="banner-title">
              {dateFilter === 'today'
                ? 'Đơn giao hôm nay'
                : dateFilter === 'yesterday'
                  ? 'Đơn giao hôm qua'
                  : dateFilter === '7d'
                    ? 'Đơn trong 7 ngày qua'
                    : dateFilter === 'month'
                      ? 'Đơn trong tháng này'
                      : 'Toàn bộ sổ đơn hàng'}
            </h2>
            <div className="banner-sub">Bấm vào mã OV để sao chép siêu tốc · Bấm dòng bất kỳ để mở chi tiết</div>
          </div>
        </div>
        <div className="banner-metrics">
          <div className="banner-metric-chip">
            <span className="banner-metric-label">Số đơn lọc</span>
            <span className="banner-metric-val">{filteredSummary.count} đơn</span>
          </div>
          <div className="banner-metric-chip">
            <span className="banner-metric-label">Tổng cần thu</span>
            <span className="banner-metric-val" style={{ color: '#6ee7b7' }}>
              {formatVND(filteredSummary.collect)}
            </span>
          </div>
          <div className="banner-metric-chip">
            <span className="banner-metric-label">Đang chờ nộp</span>
            <span className="banner-metric-val" style={{ color: '#fde68a' }}>
              {formatVND(filteredSummary.pending)}
            </span>
          </div>
        </div>
      </div>

      {/* Filter & Search Card */}
      <div className="card" style={{ padding: '16px 18px' }}>
        <div className="toolbar" style={{ justifyContent: 'space-between', marginBottom: 12 }}>
          <div className="row-stack" style={{ flex: 1, minWidth: 260 }}>
            <div style={{ position: 'relative', flex: 1, maxWidth: 420 }}>
              <Search
                size={15}
                style={{ position: 'absolute', left: 11, top: '50%', transform: 'translateY(-50%)', color: 'var(--text-muted)' }}
              />
              <input
                className="input"
                style={{ paddingLeft: 34 }}
                placeholder="Tìm mã OV, tên khách, SĐT, địa chỉ..."
                value={query}
                onChange={(e) => setQuery(e.target.value)}
              />
            </div>
            <select
              className="select"
              style={{ width: 170 }}
              value={statusFilter}
              onChange={(e) => setStatusFilter(e.target.value as 'ALL' | OrderStatus)}
            >
              <option value="ALL">Mọi trạng thái</option>
              <option value="CHO_NOP_TIEN">Chờ nộp tiền</option>
              <option value="DA_GIAO_THU_NGAN">Đã nộp thu ngân</option>
              <option value="DA_THANH_TOAN_CK">Đã CK siêu thị</option>
              <option value="LUU_VET_SIEU_THI">Nhận tại siêu thị</option>
              <option value="HUY_HOAN">Đã hủy / hoàn</option>
            </select>
            <select
              className="select"
              style={{ width: 175 }}
              value={paymentFilter}
              onChange={(e) => setPaymentFilter(e.target.value as 'ALL' | PaymentMethod)}
            >
              <option value="ALL">Mọi thanh toán</option>
              <option value="TIEN_MAT">Tiền mặt</option>
              <option value="CHUYEN_KHOAN_SHIPPER">CK Cá nhân Shipper</option>
              <option value="CHUYEN_KHOAN_ST">CK Siêu thị</option>
            </select>
          </div>

          <div className="row-stack">
            <button
              className="btn"
              onClick={async () => {
                const codes = filteredOrders.map((o) => o.invoiceCode.trim()).filter(Boolean)
                if (codes.length === 0) {
                  notify('Không có đơn nào có mã OV trong danh sách đang lọc.', 'warning')
                  return
                }
                const ok = await copyTextReliable(codes.join('\n'))
                notify(
                  ok ? `Đã copy ${codes.length} mã OV (mỗi mã 1 dòng)!` : 'Không thể tự sao chép.',
                  ok ? 'success' : 'warning'
                )
              }}
              disabled={filteredOrders.length === 0}
              title="Copy toàn bộ mã OV trong danh sách đang lọc (mỗi mã 1 dòng)"
            >
              <Copy size={14} /> Copy mã OV
            </button>
            <button
              className="btn"
              onClick={() => exportOrdersToCSV(filteredOrders, resolveOrderCustomerName)}
              disabled={filteredOrders.length === 0}
            >
              <Download size={14} /> Xuất CSV
            </button>
            <button className="btn btn-primary" onClick={() => setShowAddModal(true)}>
              <Plus size={14} /> Thêm đơn tay
            </button>
          </div>
        </div>

        <div className="row-stack" style={{ justifyContent: 'space-between', gap: 12 }}>
          <div className="row-stack">
            {(
              [
                ['today', 'Hôm nay'],
                ['yesterday', 'Hôm qua'],
                ['7d', '7 ngày'],
                ['month', 'Tháng này'],
                ['all', 'Tất cả'],
              ] as Array<[DateFilter, string]>
            ).map(([k, label]) => (
              <button key={k} className={`chip ${dateFilter === k ? 'active' : ''}`} onClick={() => setDateFilter(k)}>
                {label}
              </button>
            ))}
            <button
              className={`chip danger-chip ${onlyUnpaid ? 'active' : ''}`}
              onClick={() => setOnlyUnpaid((v) => !v)}
            >
              Chỉ đơn khách nợ
            </button>
            <button
              className={`chip ${onlyComplaints ? 'active' : ''}`}
              style={
                onlyComplaints
                  ? undefined
                  : { borderColor: 'rgba(245, 158, 11, 0.45)', color: 'var(--amber)' }
              }
              onClick={() => setOnlyComplaints((v) => !v)}
            >
              <Flag size={12} /> Phản ánh km
            </button>
          </div>

          <div className="row-stack" style={{ gap: 7 }}>
            <span className="stat-pill blue">
              <strong className="mono">{filteredSummary.count}</strong> đơn
            </span>
            <span className="stat-pill emerald">
              Thu: <strong className="mono">{formatVND(filteredSummary.collect)}</strong>
            </span>
            <span className="stat-pill amber">
              Chờ nộp: <strong className="mono">{formatVND(filteredSummary.pending)}</strong>
            </span>
          </div>
        </div>
      </div>

      {/* Batch Action Bar */}
      {selectedOrders.length > 0 && (
        <div className="batch-bar">
          <div className="row-stack">
            <strong>Đã chọn {selectedOrders.length} đơn</strong>
            <span className="mono" style={{ color: 'var(--brand)', fontWeight: 700 }}>
              ({formatVND(selectedOrders.reduce((s, o) => s + o.collectAmount, 0))})
            </span>
          </div>
          <div className="row-stack">
            <button
              className="btn btn-sm btn-primary"
              onClick={() => onOpenHandover(selectedOrders.map((o) => o.id))}
            >
              <Wallet size={13} /> Nộp tiền các đơn chờ nộp
            </button>
            <button
              className="btn btn-sm"
              onClick={async () => {
                const codes = selectedOrders.map((o) => o.invoiceCode.trim()).filter(Boolean)
                if (codes.length === 0) {
                  notify('Các đơn đã chọn chưa có mã OV.', 'warning')
                  return
                }
                const ok = await copyTextReliable(codes.join('\n'))
                notify(
                  ok ? `Đã copy ${codes.length} mã OV đã chọn!` : 'Không thể tự sao chép.',
                  ok ? 'success' : 'warning'
                )
              }}
            >
              <Copy size={13} /> Copy {selectedOrders.filter((o) => o.invoiceCode.trim()).length} mã OV
            </button>
            <button className="btn btn-sm" onClick={handleMultiRoute}>
              <Navigation size={13} /> Lộ trình Google Maps
            </button>
            <button
              className="btn btn-sm"
              onClick={() => {
                markOrdersCustomerPaid(
                  selectedOrders.map((o) => o.id),
                  true
                )
                notify('Đã đánh dấu khách đã trả cho các đơn chọn.', 'success')
              }}
            >
              <Check size={13} /> Đánh dấu đã thu
            </button>
            <button
              className="btn btn-sm"
              onClick={() => exportOrdersToCSV(selectedOrders, resolveOrderCustomerName)}
            >
              <Download size={13} /> Xuất CSV ({selectedOrders.length})
            </button>
            <button className="btn btn-sm" onClick={() => setSelectedIds(new Set())}>
              Bỏ chọn
            </button>
          </div>
        </div>
      )}

      {/* Orders Table */}
      <div className="card" style={{ padding: 0, overflow: 'hidden' }}>
        {filteredOrders.length === 0 ? (
          <div className="empty-state" style={{ display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 10 }}>
            <div>
              {dateFilter === 'today' && !query && statusFilter === 'ALL' && paymentFilter === 'ALL' && !onlyUnpaid
                ? 'Hôm nay chưa có đơn hàng nào.'
                : 'Không có đơn hàng nào khớp bộ lọc hiện tại.'}
            </div>
            {dateFilter !== 'all' && db.orders.length > 0 && (
              <button className="btn btn-sm" onClick={() => setDateFilter('all')}>
                Xem tất cả ({db.orders.length} đơn)
              </button>
            )}
          </div>
        ) : (
          <div className="table-wrap">
            <table className="data-table">
              <thead>
                <tr>
                  <th style={{ width: 38 }}>
                    <input
                      type="checkbox"
                      checked={selectedOrders.length === filteredOrders.length && filteredOrders.length > 0}
                      onChange={toggleSelectAll}
                    />
                  </th>
                  <th>Thời gian / Mã OV (bấm để copy)</th>
                  <th>Khách hàng &amp; Địa chỉ</th>
                  <th>Thanh toán</th>
                  <th>Trạng thái</th>
                  <th style={{ textAlign: 'right' }}>Cần thu</th>
                  <th style={{ textAlign: 'right' }}>Thao tác</th>
                </tr>
              </thead>
              <tbody>
                {visibleOrders.map((o) => {
                  const st = statusMeta(o.status)
                  const pm = paymentMeta(o.paymentMethod)
                  const custName = resolveOrderCustomerName(o)
                  const c = getCustomerById(o.customerId)
                  const mapsUrl = buildGoogleMapsURL(
                    c?.latitude ?? null,
                    c?.longitude ?? null,
                    o.deliveryAddress || c?.address || ''
                  )
                  const isSel = selectedIds.has(o.id)
                  return (
                    <tr
                      key={o.id}
                      className={`clickable ${isSel ? 'selected-row' : ''}`}
                      onClick={() => onOpenOrder(o.id)}
                    >
                      <td onClick={(e) => e.stopPropagation()}>
                        <input type="checkbox" checked={isSel} onChange={() => toggleOne(o.id)} />
                      </td>
                      <td>
                        <div style={{ fontWeight: 700, fontSize: 13 }}>{shortDateTimeVN(o.deliveryTime)}</div>
                        {o.invoiceCode ? (
                          <CopyOVButton code={o.invoiceCode} />
                        ) : (
                          <div className="mono" style={{ fontSize: 11.5, color: 'var(--text-muted)' }}>
                            {o.deliveryCode || 'Đơn tay'}
                          </div>
                        )}
                      </td>
                      <td style={{ maxWidth: 320 }}>
                        <div className="row-stack" style={{ gap: 6, flexWrap: 'wrap' }}>
                          <strong>{custName}</strong>
                          {!o.customerPaid && o.status !== 'HUY_HOAN' && (
                            <span className="badge red">Chưa trả</span>
                          )}
                          {o.pointsUsed > 0 && (
                            <span className="badge teal">-{formatVND(o.pointsUsed)} điểm</span>
                          )}
                          {o.needsDistanceComplaint && (
                            <span
                              className={`badge ${o.distanceComplaintResolved ? 'green' : 'amber'}`}
                              title={o.distanceComplaintNote || 'Đơn đánh dấu phản ánh lệch km cuối tháng'}
                            >
                              <Flag size={10} />{' '}
                              {o.systemDistanceKm != null && o.actualDistanceKm != null
                                ? `${o.systemDistanceKm}→${o.actualDistanceKm}km`
                                : o.distanceComplaintResolved
                                  ? 'Đã phản ánh km'
                                  : 'Phản ánh km'}
                            </span>
                          )}
                        </div>
                        <div
                          className="field-hint"
                          style={{ whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}
                        >
                          {o.deliveryAddress || c?.address || o.summary || '—'}
                        </div>
                      </td>
                      <td>
                        <span className={`badge ${pm.tone}`}>{pm.shortLabel}</span>
                      </td>
                      <td>
                        <span className={`badge ${st.tone}`}>{st.label}</span>
                        {o.cashierName && (
                          <div className="field-hint" style={{ marginTop: 2 }}>
                            {o.cashierName}
                          </div>
                        )}
                      </td>
                      <td className="num-col">
                        <div
                          style={{
                            color:
                              o.collectAmount <= 0
                                ? 'var(--text-muted)'
                                : !o.customerPaid && o.status !== 'HUY_HOAN'
                                  ? 'var(--red)'
                                  : o.status === 'CHO_NOP_TIEN'
                                    ? 'var(--amber)'
                                    : 'var(--brand)',
                          }}
                        >
                          {formatVND(o.collectAmount)}
                        </div>
                        {o.totalAmount !== o.collectAmount && (
                          <div className="field-hint">Tổng {formatVND(o.totalAmount)}</div>
                        )}
                      </td>
                      <td onClick={(e) => e.stopPropagation()} style={{ textAlign: 'right', whiteSpace: 'nowrap' }}>
                        <div className="row-stack" style={{ justifyContent: 'flex-end', gap: 5 }}>
                          {o.invoiceCode && <CopyOVButton code={o.invoiceCode} variant="icon" />}
                          <button
                            className={`btn btn-sm ${o.needsDistanceComplaint && o.distanceComplaintResolved ? 'btn-primary' : ''}`}
                            style={
                              o.needsDistanceComplaint && !o.distanceComplaintResolved
                                ? {
                                    borderColor: 'rgba(245, 158, 11, 0.72)',
                                    background: 'rgba(245, 158, 11, 0.16)',
                                    color: 'var(--amber)',
                                  }
                                : undefined
                            }
                            title={
                              o.needsDistanceComplaint
                                ? 'Bỏ tích phản ánh lệch km'
                                : 'Tích phản ánh lệch km cuối tháng'
                            }
                            onClick={() => {
                              const wasFlagged = !!o.needsDistanceComplaint
                              toggleOrderDistanceComplaint(o.id)
                              notify(
                                wasFlagged
                                  ? 'Đã bỏ tích phản ánh lệch km.'
                                  : 'Đã tích phản ánh lệch km (xem trong tab Phản ánh cuối tháng)!',
                                wasFlagged ? 'info' : 'success'
                              )
                            }}
                          >
                            <Flag size={13} />
                          </button>
                          <button
                            className="btn btn-sm"
                            title="Nhắn Zalo mẫu"
                            onClick={() => openOrderZalo(o)}
                          >
                            <MessageCircle size={13} />
                          </button>
                          {mapsUrl && (
                            <a
                              className="btn btn-sm"
                              href={mapsUrl}
                              target="_blank"
                              rel="noopener noreferrer"
                              title="Mở Google Maps"
                            >
                              <MapPin size={13} />
                            </a>
                          )}
                          {o.status !== 'HUY_HOAN' && (
                            <button
                              className={`btn btn-sm ${o.customerPaid ? '' : 'btn-danger'}`}
                              onClick={() => toggleOrderCustomerPaid(o.id)}
                            >
                              {o.customerPaid ? 'Đã trả' : 'Đang nợ'}
                            </button>
                          )}
                        </div>
                      </td>
                    </tr>
                  )
                })}
              </tbody>
            </table>
            {filteredOrders.length > visibleOrders.length && (
              <div
                className="row-stack"
                style={{
                  justifyContent: 'space-between',
                  padding: '12px 16px',
                  borderTop: '1px solid var(--border)',
                  background: 'color-mix(in srgb, var(--bg-subtle) 55%, var(--surface))',
                }}
              >
                <span className="field-hint">
                  Đang hiển thị <strong className="mono">{visibleOrders.length}</strong> /{' '}
                  <strong className="mono">{filteredOrders.length}</strong> đơn hàng
                </span>
                <div className="row-stack" style={{ gap: 8 }}>
                  <button
                    className="btn btn-sm btn-primary"
                    onClick={() => setVisibleLimit((n) => n + ORDERS_PAGE_SIZE)}
                  >
                    Xem thêm {Math.min(ORDERS_PAGE_SIZE, filteredOrders.length - visibleOrders.length)} đơn
                  </button>
                  <button className="btn btn-sm" onClick={() => setVisibleLimit(filteredOrders.length)}>
                    Hiện tất cả ({filteredOrders.length})
                  </button>
                </div>
              </div>
            )}
          </div>
        )}
        {hasSupabase && (dateFilter === 'all' || dateFilter === 'month' || dateFilter === '7d') && (
          <div
            className="row-stack"
            style={{
              justifyContent: 'space-between',
              padding: '12px 16px',
              borderTop: '1px solid var(--border)',
              background: 'color-mix(in srgb, var(--bg-subtle) 42%, var(--surface))',
            }}
          >
            <span className="field-hint">
              Mặc định đồng bộ <strong>7 ngày gần nhất</strong> để web chạy siêu nhẹ · Cần xem cũ hơn hãy bấm tải thêm
            </span>
            {hasMoreOlderOrdersOnCloud ? (
              <button
                className="btn btn-sm btn-primary"
                disabled={isLoadingOlderOrders}
                onClick={() => void loadOlderOrdersFromCloud(80)}
              >
                {isLoadingOlderOrders ? <Loader2 size={13} className="spin" /> : <CloudDownload size={13} />}
                {isLoadingOlderOrders ? 'Đang tải thêm đơn cũ...' : 'Tải thêm đơn cũ từ Cloud (+80 đơn)'}
              </button>
            ) : (
              <span className="badge emerald">Đã tải hết lịch sử Cloud</span>
            )}
          </div>
        )}
      </div>

      {/* Add Manual Order Modal */}
      {showAddModal && (
        <div className="modal-backdrop" onClick={() => setShowAddModal(false)}>
          <div className="modal-dialog wide" onClick={(e) => e.stopPropagation()}>
            <div className="modal-header">
              <h3 className="modal-title">Thêm đơn hàng thủ công</h3>
              <button className="btn btn-icon" onClick={() => setShowAddModal(false)}>
                <X size={16} />
              </button>
            </div>
            <div className="modal-body">
              <div className="grid-2">
                <div className="field">
                  <label className="field-label">Chọn từ danh bạ khách (tuỳ chọn)</label>
                  <select
                    className="select"
                    value={mCustomerId}
                    onChange={(e) => {
                      const id = e.target.value
                      setMCustomerId(id)
                      const c = getCustomerById(id || null)
                      if (c) {
                        setMCustomerName(c.name)
                        setMPhone(c.phone)
                        setMAddress(c.address)
                      }
                    }}
                  >
                    <option value="">-- Khách lẻ / Tự nhập --</option>
                    {db.customers.map((c) => (
                      <option key={c.id} value={c.id}>
                        {c.name} {c.phone ? `(${c.phone})` : ''}
                      </option>
                    ))}
                  </select>
                </div>
                <div className="field">
                  <label className="field-label">Tên khách hàng</label>
                  <input
                    className="input"
                    value={mCustomerName}
                    onChange={(e) => setMCustomerName(e.target.value)}
                    placeholder="VD: Chị Lan"
                  />
                </div>
              </div>

              <div className="grid-2">
                <div className="field">
                  <label className="field-label">SĐT khách</label>
                  <input
                    className="input mono"
                    value={mPhone}
                    onChange={(e) => setMPhone(e.target.value)}
                    placeholder="0909..."
                  />
                </div>
                <div className="field">
                  <label className="field-label">Địa chỉ giao</label>
                  <input
                    className="input"
                    value={mAddress}
                    onChange={(e) => setMAddress(e.target.value)}
                    placeholder="Số nhà, đường..."
                  />
                </div>
              </div>

              <div className="grid-2">
                <div className="field">
                  <label className="field-label">Mã hóa đơn OV (17 ký tự)</label>
                  <input
                    className="input mono"
                    value={mInvoiceCode}
                    onChange={(e) => setMInvoiceCode(e.target.value)}
                    placeholder="OV..."
                  />
                </div>
                <div className="field">
                  <label className="field-label">Mã ĐGH (12 số)</label>
                  <input
                    className="input mono"
                    value={mDeliveryCode}
                    onChange={(e) => setMDeliveryCode(e.target.value)}
                    placeholder="127..."
                  />
                </div>
              </div>

              <div className="grid-2">
                <div className="field">
                  <label className="field-label">Loại đơn</label>
                  <select
                    className="select"
                    value={mOrderType}
                    onChange={(e) => setMOrderType(e.target.value as OrderType)}
                  >
                    <option value="GIAO_HANG">Giao hàng tận nhà</option>
                    <option value="NHAN_TAI_SIEU_THI">Nhận tại siêu thị</option>
                  </select>
                </div>
                <div className="field">
                  <label className="field-label">Thanh toán</label>
                  <select
                    className="select"
                    value={mPayment}
                    onChange={(e) => setMPayment(e.target.value as PaymentMethod)}
                  >
                    <option value="TIEN_MAT">Tiền mặt</option>
                    <option value="CHUYEN_KHOAN_SHIPPER">CK Cá nhân Shipper (Đưa két)</option>
                    <option value="CHUYEN_KHOAN_ST">CK Siêu thị (App BHX)</option>
                  </select>
                </div>
              </div>

              <div className="grid-2">
                <div className="field">
                  <label className="field-label">Tổng tiền hàng (VNĐ)</label>
                  <input
                    type="number"
                    className="input mono"
                    value={mTotal}
                    onChange={(e) => setMTotal(e.target.value)}
                    placeholder="250000"
                  />
                </div>
                <div className="field">
                  <label className="field-label">Cần thu khách (để trống tự tính)</label>
                  <input
                    type="number"
                    className="input mono"
                    value={mCollect}
                    onChange={(e) => setMCollect(e.target.value)}
                    placeholder="Tự tính = Tổng - Điểm - CK"
                  />
                </div>
                <div className="field">
                  <label className="field-label">Trừ điểm VIP / PMH (VNĐ)</label>
                  <input
                    type="number"
                    className="input mono"
                    value={mPoints}
                    onChange={(e) => setMPoints(e.target.value)}
                    placeholder="0"
                  />
                </div>
                <div className="field">
                  <label className="field-label">Đã CK siêu thị (VNĐ)</label>
                  <input
                    type="number"
                    className="input mono"
                    value={mTransfer}
                    onChange={(e) => setMTransfer(e.target.value)}
                    placeholder="0"
                  />
                </div>
              </div>

              <div className="field">
                <label className="field-label">Tóm tắt hàng hóa</label>
                <input
                  className="input"
                  value={mSummary}
                  onChange={(e) => setMSummary(e.target.value)}
                  placeholder="Sữa, trứng, rau..."
                />
              </div>

              <div className="field">
                <label className="field-label">Ghi chú</label>
                <input className="input" value={mNote} onChange={(e) => setMNote(e.target.value)} />
              </div>

              <label className="row-stack" style={{ cursor: 'pointer', fontSize: 13 }}>
                <input type="checkbox" checked={mPaid} onChange={(e) => setMPaid(e.target.checked)} />
                <span>Khách đã thanh toán (bỏ tích nếu khách đang nợ tiền)</span>
              </label>
            </div>
            <div className="modal-footer">
              <button className="btn" onClick={() => setShowAddModal(false)}>
                Hủy
              </button>
              <button className="btn btn-primary" onClick={handleSaveManualOrder}>
                <Check size={14} /> Lưu đơn hàng
              </button>
            </div>
          </div>
        </div>
      )}
    </div>
  )
}
