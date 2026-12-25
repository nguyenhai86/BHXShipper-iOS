import React, { useEffect, useMemo, useState } from 'react'
import {
  CheckCircle2,
  ClipboardCopy,
  Copy,
  Download,
  Flag,
  MapPin,
  Search,
  Trash2,
} from 'lucide-react'
import { useShipperStore } from '../store/useShipperStore'
import { CopyOVButton, copyTextReliable } from '../components/common/CopyOVButton'
import type { Order } from '../domain'
import { formatVND, isToday, shortDateTimeVN, shortDateVN, vietnameseNormalized } from '../utils/format'

interface ComplaintsPageProps {
  onOpenOrder: (orderId: string) => void
}

function monthKeyFromIso(iso: string): string {
  const d = new Date(iso)
  if (Number.isNaN(d.getTime())) return ''
  const y = d.getFullYear()
  const m = String(d.getMonth() + 1).padStart(2, '0')
  return `${y}-${m}`
}

function formatMonthLabel(key: string): string {
  if (key === 'TODAY') return 'Hôm nay'
  if (key === 'ALL') return 'Tất cả các tháng'
  const [y, m] = key.split('-')
  return `Tháng ${Number(m)}/${y}`
}

function fmtKm(v?: number | null): string {
  if (v === undefined || v === null || !Number.isFinite(v)) return '—'
  return Number.isInteger(v) ? `${v}` : v.toFixed(1)
}

function gapKm(o: Order): number {
  if (
    o.systemDistanceKm !== undefined &&
    o.systemDistanceKm !== null &&
    o.actualDistanceKm !== undefined &&
    o.actualDistanceKm !== null &&
    o.actualDistanceKm > o.systemDistanceKm
  ) {
    return Number((o.actualDistanceKm - o.systemDistanceKm).toFixed(1))
  }
  return 0
}

export const ComplaintsPage: React.FC<ComplaintsPageProps> = ({ onOpenOrder }) => {
  const {
    db,
    resolveOrderCustomerName,
    toggleOrderDistanceComplaint,
    markDistanceComplaintsResolved,
    loadComplaintsHistoryFromCloud,
    notify,
  } = useShipperStore()

  useEffect(() => {
    void loadComplaintsHistoryFromCloud()
  }, [loadComplaintsHistoryFromCloud])

  const currentMonthKey = useMemo(() => {
    const now = new Date()
    return `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}`
  }, [])

  const [monthFilter, setMonthFilter] = useState<string>(currentMonthKey)
  const [statusFilter, setStatusFilter] = useState<'PENDING' | 'RESOLVED' | 'ALL'>('ALL')
  const [query, setQuery] = useState('')

  const allFlagged = useMemo(
    () =>
      db.orders
        .filter((o) => Boolean(o.needsDistanceComplaint))
        .sort((a, b) => Date.parse(b.deliveryTime) - Date.parse(a.deliveryTime)),
    [db.orders]
  )

  const todayFlaggedCount = useMemo(
    () => allFlagged.filter((o) => isToday(o.deliveryTime)).length,
    [allFlagged]
  )

  const availableMonths = useMemo(() => {
    const set = new Set<string>([currentMonthKey])
    for (const o of allFlagged) {
      const k = monthKeyFromIso(o.deliveryTime)
      if (k) set.add(k)
    }
    return Array.from(set).sort((a, b) => b.localeCompare(a))
  }, [allFlagged, currentMonthKey])

  const filtered = useMemo(() => {
    const q = vietnameseNormalized(query)
    return allFlagged.filter((o) => {
      if (monthFilter === 'TODAY') {
        if (!isToday(o.deliveryTime)) return false
      } else if (monthFilter !== 'ALL' && monthKeyFromIso(o.deliveryTime) !== monthFilter) {
        return false
      }
      if (statusFilter === 'PENDING' && o.distanceComplaintResolved) return false
      if (statusFilter === 'RESOLVED' && !o.distanceComplaintResolved) return false
      if (q) {
        const hay = vietnameseNormalized(
          `${o.invoiceCode} ${o.deliveryCode} ${resolveOrderCustomerName(o)} ${o.deliveryAddress} ${o.distanceComplaintNote || ''}`
        )
        if (!hay.includes(q)) return false
      }
      return true
    })
  }, [allFlagged, monthFilter, query, resolveOrderCustomerName, statusFilter])

  const stats = useMemo(() => {
    const unresolved = filtered.filter((o) => !o.distanceComplaintResolved).length
    const resolved = filtered.filter((o) => Boolean(o.distanceComplaintResolved)).length
    const totalMissingKm = Number(filtered.reduce((s, o) => s + gapKm(o), 0).toFixed(1))
    return { total: filtered.length, unresolved, resolved, totalMissingKm }
  }, [filtered])

  const buildReportText = () => {
    const headerTitle = `BÁO CÁO PHẢN ÁNH ĐƠN LỆCH KM - ${formatMonthLabel(monthFilter).toUpperCase()} (${filtered.length} đơn)`
    const lines = filtered.map((o, idx) => {
      const custName = resolveOrderCustomerName(o)
      const ov = o.invoiceCode || '(Chưa có mã OV)'
      const dgh = o.deliveryCode || '(Chưa có ĐGH)'
      const g = gapKm(o)
      const kmPart =
        o.systemDistanceKm != null || o.actualDistanceKm != null
          ? ` | Hệ thống: ${fmtKm(o.systemDistanceKm)}km → Thực tế: ${fmtKm(o.actualDistanceKm)}km${g > 0 ? ` (lệch +${fmtKm(g)}km)` : ''}`
          : ''
      const notePart = o.distanceComplaintNote?.trim() ? ` | Ghi chú: ${o.distanceComplaintNote.trim()}` : ''
      return `${idx + 1}. Mã OV: ${ov} | Mã ĐGH: ${dgh} | Khách: ${custName} | Ngày: ${shortDateVN(o.deliveryTime)}${kmPart}${notePart}`
    })
    const footer =
      stats.totalMissingKm > 0
        ? `\nTổng cộng: ${filtered.length} đơn lệch km (Tổng thiếu +${fmtKm(stats.totalMissingKm)} km). Nhờ anh/chị kiểm tra hỗ trợ điều chỉnh giúp em ạ!`
        : `\nTổng cộng: ${filtered.length} đơn lệch km. Nhờ anh/chị kiểm tra hỗ trợ điều chỉnh giúp em ạ!`
    return `${headerTitle}\n${lines.join('\n')}${footer}`
  }

  const handleCopyReport = async () => {
    if (filtered.length === 0) {
      notify('Không có đơn phản ánh nào để tạo báo cáo.', 'warning')
      return
    }
    const ok = await copyTextReliable(buildReportText())
    notify(
      ok
        ? `Đã copy báo cáo phản ánh ${filtered.length} đơn! Dán thẳng vào Zalo gửi cấp trên.`
        : 'Không thể tự sao chép báo cáo.',
      ok ? 'success' : 'warning'
    )
  }

  const handleCopyColumn = async (kind: 'OV' | 'DGH') => {
    const vals = filtered
      .map((o) => (kind === 'OV' ? o.invoiceCode.trim() : o.deliveryCode.trim()))
      .filter(Boolean)
    if (vals.length === 0) {
      notify(`Danh sách hiện tại chưa có ${kind === 'OV' ? 'Mã OV' : 'Mã giao hàng'}.`, 'warning')
      return
    }
    const ok = await copyTextReliable(vals.join('\n'))
    notify(
      ok ? `Đã copy ${vals.length} ${kind === 'OV' ? 'Mã OV' : 'Mã giao hàng'}!` : 'Không thể tự sao chép.',
      ok ? 'success' : 'warning'
    )
  }

  const handleExportCSV = () => {
    if (filtered.length === 0) return
    const esc = (v: unknown) => `"${String(v ?? '').replace(/"/g, '""')}"`
    const header = [
      'STT',
      'Ngày giao',
      'Mã OV',
      'Mã giao hàng (ĐGH)',
      'Tên khách hàng',
      'Địa chỉ giao',
      'Km hệ thống',
      'Km thực tế',
      'Chênh lệch (+km)',
      'Ghi chú phản ánh',
      'Trạng thái phản ánh',
    ]
    const rows = filtered.map((o, idx) => [
      idx + 1,
      shortDateTimeVN(o.deliveryTime),
      o.invoiceCode,
      o.deliveryCode,
      resolveOrderCustomerName(o),
      o.deliveryAddress,
      o.systemDistanceKm ?? '',
      o.actualDistanceKm ?? '',
      gapKm(o) || '',
      o.distanceComplaintNote || '',
      o.distanceComplaintResolved ? 'Đã phản ánh' : 'Chờ phản ánh',
    ])
    const csv = '\uFEFF' + [header, ...rows].map((r) => r.map(esc).join(',')).join('\n')
    const blob = new Blob([csv], { type: 'text/csv;charset=utf-8;' })
    const url = URL.createObjectURL(blob)
    const a = document.createElement('a')
    a.href = url
    a.download = `phan_anh_lech_km_${monthFilter === 'ALL' ? 'tat_ca' : monthFilter === 'TODAY' ? 'hom_nay' : monthFilter}.csv`
    document.body.appendChild(a)
    a.click()
    a.remove()
    URL.revokeObjectURL(url)
    notify(`Đã xuất file Excel CSV (${filtered.length} đơn phản ánh)!`, 'success')
  }

  const unresolvedIdsInView = filtered.filter((o) => !o.distanceComplaintResolved).map((o) => o.id)

  return (
    <div className="col-stack" style={{ gap: 18 }}>
      {/* Holographic End-of-Month Distance Complaints Banner */}
      <div className="page-hero-banner banner-orange">
        <div style={{ display: 'flex', alignItems: 'center', gap: 14 }}>
          <div className="banner-orb">
            <Flag size={24} />
          </div>
          <div>
            <div className="banner-kicker">Tổng hợp phản ánh lệch km cuối tháng</div>
            <h2 className="banner-title">Danh sách đơn tính thiếu km — {formatMonthLabel(monthFilter)}</h2>
            <div className="banner-sub">
              Tập hợp đầy đủ Mã OV, Mã giao hàng (ĐGH), Tên khách &amp; số km chênh lệch để gửi cấp trên 1 chạm
            </div>
          </div>
        </div>
        <div className="banner-metrics">
          <div className="banner-metric-chip">
            <span className="banner-metric-label">Đơn phản ánh</span>
            <span className="banner-metric-val" style={{ color: '#fde68a' }}>
              {stats.total} đơn
            </span>
          </div>
          <div className="banner-metric-chip">
            <span className="banner-metric-label">Tổng km bị thiếu</span>
            <span className="banner-metric-val" style={{ color: '#fecdd3' }}>
              {stats.totalMissingKm > 0 ? `+${fmtKm(stats.totalMissingKm)} km` : 'Chưa nhập km'}
            </span>
          </div>
          <div className="banner-metric-chip">
            <span className="banner-metric-label">Chờ gửi / Đã xong</span>
            <span className="banner-metric-val" style={{ color: '#6ee7b7' }}>
              {stats.unresolved} / {stats.resolved}
            </span>
          </div>
        </div>
      </div>

      {/* Filter & Export Controls */}
      <div className="card" style={{ padding: '16px 18px' }}>
        <div
          style={{
            display: 'flex',
            flexWrap: 'wrap',
            alignItems: 'center',
            justifyContent: 'space-between',
            gap: 10,
            marginBottom: 12,
          }}
        >
          <div style={{ display: 'flex', flexWrap: 'wrap', alignItems: 'center', gap: 10, flex: '1 1 360px' }}>
            <div style={{ position: 'relative', flex: '1 1 240px', minWidth: 220, maxWidth: 400 }}>
              <Search
                size={15}
                style={{ position: 'absolute', left: 11, top: '50%', transform: 'translateY(-50%)', color: 'var(--text-muted)' }}
              />
              <input
                className="input"
                style={{ paddingLeft: 34 }}
                placeholder="Tìm mã OV, mã ĐGH, tên khách, lý do..."
                value={query}
                onChange={(e) => setQuery(e.target.value)}
              />
            </div>

            <select
              className="select"
              style={{ width: 185, flexShrink: 0 }}
              value={monthFilter}
              onChange={(e) => setMonthFilter(e.target.value)}
            >
              <option value="TODAY">Hôm nay ({todayFlaggedCount})</option>
              {availableMonths.map((m) => (
                <option key={m} value={m}>
                  {formatMonthLabel(m)}
                </option>
              ))}
              <option value="ALL">Tất cả các tháng ({allFlagged.length})</option>
            </select>
          </div>

          <div className="row-stack" style={{ flexWrap: 'wrap', gap: 8 }}>
            <button className="btn btn-primary btn-sm" disabled={filtered.length === 0} onClick={() => void handleCopyReport()}>
              <ClipboardCopy size={14} /> Copy báo cáo gửi cấp trên
            </button>
            <button className="btn btn-sm" disabled={filtered.length === 0} onClick={() => void handleCopyColumn('OV')}>
              <Copy size={13} /> Copy OV
            </button>
            <button className="btn btn-sm" disabled={filtered.length === 0} onClick={() => void handleCopyColumn('DGH')}>
              <Copy size={13} /> Copy ĐGH
            </button>
            <button className="btn btn-sm" disabled={filtered.length === 0} onClick={handleExportCSV}>
              <Download size={13} /> Excel CSV
            </button>
          </div>
        </div>

        <div className="row-stack" style={{ justifyContent: 'space-between', flexWrap: 'wrap', gap: 10 }}>
          <div className="row-stack" style={{ flexWrap: 'wrap' }}>
            <button
              className={`chip ${monthFilter === 'TODAY' ? 'active' : ''}`}
              onClick={() => setMonthFilter(monthFilter === 'TODAY' ? currentMonthKey : 'TODAY')}
            >
              Hôm nay ({todayFlaggedCount})
            </button>
            <button
              className={`chip ${monthFilter === currentMonthKey ? 'active' : ''}`}
              onClick={() => setMonthFilter(currentMonthKey)}
            >
              {formatMonthLabel(currentMonthKey)}
            </button>
            <span style={{ width: 1, height: 18, background: 'var(--border)', margin: '0 2px' }} />
            {(
              [
                ['ALL', `Tất cả (${stats.total})`],
                ['PENDING', `Chờ phản ánh (${stats.unresolved})`],
                ['RESOLVED', `Đã phản ánh (${stats.resolved})`],
              ] as Array<['ALL' | 'PENDING' | 'RESOLVED', string]>
            ).map(([k, label]) => (
              <button
                key={k}
                className={`chip ${statusFilter === k ? 'active' : ''}`}
                onClick={() => setStatusFilter(k)}
              >
                {label}
              </button>
            ))}
          </div>

          {unresolvedIdsInView.length > 0 && (
            <button
              className="btn btn-sm btn-blue"
              onClick={() => markDistanceComplaintsResolved(unresolvedIdsInView, true)}
            >
              <CheckCircle2 size={13} /> Đánh dấu tất cả ({unresolvedIdsInView.length} đơn) đã gửi xong
            </button>
          )}
        </div>
      </div>

      {/* Main Consolidated Complaints Table */}
      <div className="card" style={{ padding: 0, overflow: 'hidden' }}>
        {filtered.length === 0 ? (
          <div className="empty-state" style={{ padding: '44px 20px' }}>
            <span className="icon-badge orange">
              <Flag size={20} />
            </span>
            <div style={{ fontWeight: 700, fontSize: 15, color: 'var(--text)' }}>
              {allFlagged.length === 0
                ? 'Chưa có đơn hàng nào được tích phản ánh lệch km.'
                : `Không có đơn phản ánh nào trong ${formatMonthLabel(monthFilter)}.`}
            </div>
            <div className="field-hint" style={{ maxWidth: 460 }}>
              Khi giao đơn bị hệ thống tính thiếu km (VD giao 7km nhưng app tính 4km), bạn chỉ cần mở đơn đó hoặc bấm biểu tượng cờ trong mục <strong>Đơn hàng</strong> để tích <strong>Phản ánh lệch km</strong> — đơn sẽ tự tập hợp về đây!
            </div>
            {monthFilter !== 'ALL' && allFlagged.length > 0 && (
              <button className="btn btn-sm" onClick={() => setMonthFilter('ALL')}>
                Xem tất cả các tháng ({allFlagged.length} đơn)
              </button>
            )}
          </div>
        ) : (
          <div className="table-wrap">
            <table className="data-table">
              <thead>
                <tr>
                  <th style={{ width: 38 }}>#</th>
                  <th>Mã OV</th>
                  <th>Mã giao hàng (ĐGH)</th>
                  <th>Tên khách hàng &amp; Ngày giao</th>
                  <th>Chênh lệch km</th>
                  <th style={{ textAlign: 'right' }}>Trạng thái &amp; Thao tác</th>
                </tr>
              </thead>
              <tbody>
                {filtered.map((o, idx) => {
                  const custName = resolveOrderCustomerName(o)
                  const g = gapKm(o)
                  const isDone = Boolean(o.distanceComplaintResolved)
                  return (
                    <tr key={o.id} className="clickable" onClick={() => onOpenOrder(o.id)}>
                      <td className="mono" style={{ fontWeight: 800, color: 'var(--text-muted)' }}>
                        {idx + 1}
                      </td>
                      <td onClick={(e) => e.stopPropagation()} style={{ whiteSpace: 'nowrap' }}>
                        {o.invoiceCode ? (
                          <CopyOVButton code={o.invoiceCode} />
                        ) : (
                          <span className="field-hint">Chưa có OV</span>
                        )}
                      </td>
                      <td onClick={(e) => e.stopPropagation()} style={{ whiteSpace: 'nowrap' }}>
                        {o.deliveryCode ? (
                          <CopyOVButton code={o.deliveryCode} />
                        ) : (
                          <span className="field-hint">Chưa có ĐGH</span>
                        )}
                      </td>
                      <td style={{ maxWidth: 260 }}>
                        <div className="row-stack" style={{ gap: 6, flexWrap: 'wrap' }}>
                          <span style={{ fontWeight: 800, fontSize: 13.5 }}>{custName}</span>
                          <span className="field-hint mono">
                            · {shortDateVN(o.deliveryTime)} · {formatVND(o.totalAmount)}
                          </span>
                        </div>
                        {o.deliveryAddress && (
                          <div
                            className="field-hint"
                            style={{ whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis', marginTop: 2 }}
                          >
                            <MapPin size={11} style={{ verticalAlign: '-1px', marginRight: 3 }} />
                            {o.deliveryAddress}
                          </div>
                        )}
                        {o.distanceComplaintNote && (
                          <div style={{ fontSize: 12, color: 'var(--amber)', fontWeight: 600, marginTop: 3 }}>
                            “{o.distanceComplaintNote}”
                          </div>
                        )}
                      </td>
                      <td style={{ whiteSpace: 'nowrap' }}>
                        {o.systemDistanceKm != null || o.actualDistanceKm != null ? (
                          <div className="col-stack" style={{ gap: 3 }}>
                            <div className="mono" style={{ fontWeight: 800, fontSize: 13 }}>
                              <span style={{ color: 'var(--text-muted)' }}>{fmtKm(o.systemDistanceKm)}km</span>
                              {' → '}
                              <span style={{ color: 'var(--red)' }}>{fmtKm(o.actualDistanceKm)}km</span>
                            </div>
                            {g > 0 && <span className="badge red">Thiếu +{fmtKm(g)} km</span>}
                          </div>
                        ) : (
                          <span className="badge amber">Đã tích lệch km</span>
                        )}
                      </td>
                      <td onClick={(e) => e.stopPropagation()} style={{ textAlign: 'right', whiteSpace: 'nowrap' }}>
                        <div className="row-stack" style={{ justifyContent: 'flex-end', gap: 6 }}>
                          <span className={`badge ${isDone ? 'emerald' : 'amber'}`}>
                            {isDone ? 'Đã phản ánh' : 'Chờ gửi'}
                          </span>
                          <button
                            className={`btn btn-sm ${isDone ? '' : 'btn-primary'}`}
                            onClick={() => markDistanceComplaintsResolved([o.id], !isDone)}
                            title={isDone ? 'Mở lại chờ phản ánh' : 'Đánh dấu đã phản ánh'}
                          >
                            <CheckCircle2 size={13} /> {isDone ? 'Mở lại' : 'Đã gửi'}
                          </button>
                          <button
                            className="btn btn-sm btn-danger"
                            title="Bỏ tích phản ánh đơn này"
                            onClick={() => toggleOrderDistanceComplaint(o.id)}
                          >
                            <Trash2 size={13} />
                          </button>
                        </div>
                      </td>
                    </tr>
                  )
                })}
              </tbody>
            </table>
          </div>
        )}
      </div>
    </div>
  )
}
