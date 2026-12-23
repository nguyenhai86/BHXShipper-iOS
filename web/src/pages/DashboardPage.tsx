import React, { useMemo, useState } from 'react'
import {
  AlertTriangle,
  ArrowRight,
  Banknote,
  Calculator,
  CalendarClock,
  CheckCircle2,
  Clock,
  Cloud,
  Database,
  Landmark,
  MessageCircle,
  ScanLine,
  Target,
  TrendingUp,
  Upload,
  Wallet,
} from 'lucide-react'
import { useShipperStore } from '../store/useShipperStore'
import { CopyOVButton } from '../components/common/CopyOVButton'
import { customerOwedAmount, isCustomerOwing, needsCashHandover } from '../domain'
import {
  compactVND,
  formatVND,
  isToday,
  shiftGreeting,
  shortDateTimeVN,
  shortDateVN,
  toLocalDateKey,
} from '../utils/format'
import type { ZaloModalContext } from '../components/modals'

interface DashboardPageProps {
  onNavigate: (tab: string) => void
  onOpenOrder: (orderId: string) => void
  onOpenHandover: (orderIds: string[]) => void
  onOpenChangeCalc: (amount: number, title: string) => void
  onOpenZalo: (ctx: ZaloModalContext) => void
}

const SHIFT_BAR_CLASSES = ['shift-morning', 'shift-noon', 'shift-afternoon', 'shift-evening'] as const

export const DashboardPage: React.FC<DashboardPageProps> = ({
  onNavigate,
  onOpenOrder,
  onOpenHandover,
  onOpenChangeCalc,
  onOpenZalo,
}) => {
  const {
    db,
    settings,
    reconciliation,
    isSyncing,
    kvLoading,
    resolveOrderCustomerName,
    toggleOrderCustomerPaid,
    togglePromiseCompleted,
    loadSampleData,
    importIPhoneBackupJSON,
    notify,
  } = useShipperStore()

  const [chartDays, setChartDays] = useState<7 | 14>(7)

  const todayOrders = useMemo(
    () => db.orders.filter((o) => isToday(o.deliveryTime) && o.status !== 'HUY_HOAN'),
    [db.orders]
  )
  const todayHandedOverAmount = useMemo(
    () =>
      db.handoverBatches
        .filter((b) => isToday(b.handoverTime))
        .reduce((s, b) => s + b.totalAmount, 0),
    [db.handoverBatches]
  )
  const pendingOrders = useMemo(() => db.orders.filter(needsCashHandover), [db.orders])
  const unpaidOrders = useMemo(() => db.orders.filter(isCustomerOwing), [db.orders])
  const openPromises = useMemo(() => db.customerPromises.filter((p) => !p.isCompleted), [db.customerPromises])

  const totalCashTodayFlow = todayHandedOverAmount + reconciliation.totalPendingToShop
  const handoverProgressPct =
    totalCashTodayFlow > 0 ? Math.min(100, Math.round((todayHandedOverAmount / totalCashTodayFlow) * 100)) : 100

  const goalPct =
    settings.dailyOrderGoal > 0 ? Math.min(100, Math.round((todayOrders.length / settings.dailyOrderGoal) * 100)) : 0
  const estimatedBonus = todayOrders.length * settings.estimatedBonusPerOrder

  // Daily Bar Chart data
  const dailySeries = useMemo(() => {
    const countsByKey = new Map<string, { count: number; money: number }>()
    for (const o of db.orders) {
      if (o.status === 'HUY_HOAN') continue
      const k = toLocalDateKey(o.deliveryTime)
      const prev = countsByKey.get(k) || { count: 0, money: 0 }
      prev.count += 1
      prev.money += o.totalAmount
      countsByKey.set(k, prev)
    }
    const list: Array<{ key: string; label: string; count: number; money: number; isToday: boolean }> = []
    const now = new Date()
    for (let i = chartDays - 1; i >= 0; i--) {
      const d = new Date(now)
      d.setDate(now.getDate() - i)
      const key = toLocalDateKey(d)
      const val = countsByKey.get(key) || { count: 0, money: 0 }
      list.push({
        key,
        label: `${String(d.getDate()).padStart(2, '0')}/${String(d.getMonth() + 1).padStart(2, '0')}`,
        count: val.count,
        money: val.money,
        isToday: i === 0,
      })
    }
    return list
  }, [chartDays, db.orders])

  const maxDayCount = Math.max(...dailySeries.map((d) => d.count), 5)

  // Shift distribution (Sáng / Trưa / Chiều / Tối)
  const shiftStats = useMemo(() => {
    const buckets = [
      { label: 'Sáng (5h–11h)', count: 0 },
      { label: 'Trưa (11h–14h)', count: 0 },
      { label: 'Chiều (14h–18h)', count: 0 },
      { label: 'Tối (18h–23h)', count: 0 },
    ]
    const target = todayOrders.length > 0 ? todayOrders : db.orders.filter((o) => o.status !== 'HUY_HOAN').slice(0, 60)
    for (const o of target) {
      const h = new Date(o.deliveryTime).getHours()
      if (h < 11) buckets[0].count++
      else if (h < 14) buckets[1].count++
      else if (h < 18) buckets[2].count++
      else buckets[3].count++
    }
    const total = Math.max(1, target.length)
    return { buckets, total, isTodayOnly: todayOrders.length > 0 }
  }, [db.orders, todayOrders])

  // Today cashier breakdown
  const todayBatches = useMemo(
    () => db.handoverBatches.filter((b) => isToday(b.handoverTime)),
    [db.handoverBatches]
  )

  const handleQuickJsonImport = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0]
    if (!file) return
    try {
      const text = await file.text()
      importIPhoneBackupJSON(text)
    } catch (err) {
      notify(`Lỗi đọc file backup: ${err instanceof Error ? err.message : String(err)}`, 'error')
    }
    e.target.value = ''
  }

  const isEmptyState = db.orders.length === 0 && db.customers.length === 0

  return (
    <div className="col-stack" style={{ gap: 20 }}>
      {/* Onboarding / auto-syncing banner when empty */}
      {isEmptyState && (
        <div className="welcome-banner">
          {kvLoading || isSyncing ? (
            <div>
              <div style={{ fontWeight: 800, fontSize: 15, color: 'var(--brand)' }}>
                Đang tự động nạp Key từ Cloudflare &amp; kéo dữ liệu từ iPhone...
              </div>
              <div style={{ fontSize: 13, color: 'var(--text-secondary)', marginTop: 3 }}>
                Không cần đăng nhập, không cần nhập lại Key — vui lòng chờ vài giây để hệ thống đồng bộ đơn hàng mới nhất.
              </div>
            </div>
          ) : (
            <>
              <div>
                <div style={{ fontWeight: 800, fontSize: 15, color: 'var(--brand)' }}>
                  Chào mừng đến BHX Shipper bản Web Laptop!
                </div>
                <div style={{ fontSize: 13, color: 'var(--text-secondary)', marginTop: 3 }}>
                  Bạn chưa có dữ liệu trên máy này. Hãy kết nối Supabase để đồng bộ 2 chiều trực tiếp từ iPhone, nhập file JSON backup từ iPhone, hoặc nạp dữ liệu mẫu để trải nghiệm ngay.
                </div>
              </div>
              <div className="row-stack">
                <button className="btn btn-primary" onClick={() => onNavigate('settings')}>
                  <Cloud size={14} /> Nhập Key / Dán Link 1 chạm
                </button>
                <label className="btn" style={{ cursor: 'pointer' }}>
                  <Upload size={14} /> Nhập Backup iPhone (.json)
                  <input type="file" accept=".json,application/json" hidden onChange={handleQuickJsonImport} />
                </label>
                <button className="btn" onClick={loadSampleData}>
                  <Database size={14} /> Nạp dữ liệu mẫu
                </button>
              </div>
            </>
          )}
        </div>
      )}

      {/* Dual-Layer Hero Cash Command Card */}
      <div className="hero-cash-card">
        <div className="hero-top">
          <div>
            <div className="hero-label">
              {shiftGreeting()} · Tiền cần bàn giao siêu thị ({reconciliation.pendingOrderCount} đơn)
            </div>
            <div className="hero-amount">{formatVND(reconciliation.totalPendingToShop)}</div>
          </div>
          <div className="row-stack">
            <button
              className="btn btn-white"
              disabled={pendingOrders.length === 0}
              onClick={() => onOpenHandover(pendingOrders.map((o) => o.id))}
            >
              <Wallet size={15} /> Nộp tiền ({pendingOrders.length} đơn)
            </button>
            <button className="btn btn-glass" onClick={() => onOpenChangeCalc(0, 'Máy tính tiền thối nhanh')}>
              <Calculator size={15} /> Tính tiền thối
            </button>
            <button className="btn btn-glass" onClick={() => onNavigate('scan')}>
              <ScanLine size={15} /> Quét AI hóa đơn
            </button>
          </div>
        </div>

        <div className="hero-pills">
          <div className="hero-pill">
            <div className="hero-pill-icon cash">
              <Banknote size={18} />
            </div>
            <div style={{ minWidth: 0 }}>
              <div className="hero-pill-label">Tiền mặt đang cầm ({reconciliation.cashInPocketOrderCount} đơn)</div>
              <div className="hero-pill-val">{formatVND(reconciliation.cashInPocketExpected)}</div>
            </div>
          </div>
          <div className="hero-pill">
            <div className="hero-pill-icon bank">
              <Landmark size={18} />
            </div>
            <div style={{ minWidth: 0 }}>
              <div className="hero-pill-label">CK cá nhân Shipper ({reconciliation.personalBankOrderCount} đơn)</div>
              <div className="hero-pill-val">{formatVND(reconciliation.personalBankExpected)}</div>
            </div>
          </div>
          <div className="hero-pill">
            <div className="hero-pill-icon debt">
              <AlertTriangle size={18} />
            </div>
            <div style={{ minWidth: 0 }}>
              <div className="hero-pill-label">Khách nợ chờ nộp ({reconciliation.unpaidInsidePendingCount} đơn)</div>
              <div className="hero-pill-val">{formatVND(reconciliation.unpaidInsidePending)}</div>
            </div>
          </div>
        </div>

        <div className="hero-progress-wrap">
          <div
            className="row-stack"
            style={{ justifyContent: 'space-between', fontSize: 12.5, fontWeight: 600, opacity: 0.94, marginBottom: 7 }}
          >
            <span>Tiến độ bàn giao thu ngân hôm nay</span>
            <span className="mono">
              Đã nộp {formatVND(todayHandedOverAmount)} ({handoverProgressPct}%)
            </span>
          </div>
          <div className="hero-progress-track">
            <div className="hero-progress-fill" style={{ width: `${handoverProgressPct}%` }} />
          </div>
        </div>
      </div>

      {/* 4 Vibrant Color-Coded KPI Cards */}
      <div className="kpi-grid">
        <div className="kpi-card tone-emerald">
          <div className="kpi-label">
            <span>Đơn giao hôm nay</span>
            <span className="icon-badge sm emerald">
              <Target size={15} />
            </span>
          </div>
          <div className="kpi-value" style={{ color: 'var(--brand)' }}>
            {todayOrders.length}{' '}
            <span style={{ fontSize: 14, color: 'var(--text-muted)', fontWeight: 700 }}>
              / {settings.dailyOrderGoal}
            </span>
          </div>
          <div className="progress-track">
            <div className="progress-fill" style={{ width: `${goalPct}%` }} />
          </div>
          <div className="kpi-sub">
            Thưởng dự kiến: <strong className="mono" style={{ color: 'var(--brand)' }}>{formatVND(estimatedBonus)}</strong>
          </div>
        </div>

        <div className="kpi-card tone-blue">
          <div className="kpi-label">
            <span>Đã bàn giao hôm nay</span>
            <span className="icon-badge sm blue">
              <CheckCircle2 size={15} />
            </span>
          </div>
          <div className="kpi-value" style={{ color: 'var(--blue)' }}>
            {formatVND(todayHandedOverAmount)}
          </div>
          <div className="kpi-sub">{todayBatches.length} đợt nộp thu ngân / đưa két</div>
        </div>

        <div className="kpi-card tone-red">
          <div className="kpi-label">
            <span>Tổng khách đang nợ</span>
            <span className="icon-badge sm red">
              <AlertTriangle size={15} />
            </span>
          </div>
          <div className="kpi-value" style={{ color: unpaidOrders.length > 0 ? 'var(--red)' : 'var(--text)' }}>
            {formatVND(reconciliation.totalCustomerDebtAll)}
          </div>
          <div className="kpi-sub">
            {unpaidOrders.length} đơn · Ứng nộp trước: <strong className="mono">{compactVND(reconciliation.advancedForHandedOverDebts)}</strong>
          </div>
        </div>

        <div className="kpi-card tone-amber">
          <div className="kpi-label">
            <span>Hẹn hàng &amp; Chào hàng</span>
            <span className="icon-badge sm amber">
              <CalendarClock size={15} />
            </span>
          </div>
          <div className="kpi-value" style={{ color: 'var(--amber)' }}>
            {openPromises.length}
          </div>
          <div className="kpi-sub">{db.customerInterests.length} khách tiềm năng theo món</div>
        </div>
      </div>

      {/* Charts & Shift Analytics */}
      <div className="grid-asymmetric">
        <div className="card">
          <div className="card-header">
            <div style={{ display: 'flex', alignItems: 'center', gap: 11 }}>
              <span className="icon-badge emerald">
                <TrendingUp size={17} />
              </span>
              <div>
                <h3 className="card-title">Biểu đồ sản lượng đơn hàng</h3>
                <div className="card-subtitle">
                  Mục tiêu ngày: <span className="mono">{settings.dailyOrderGoal}</span> đơn · Tổng {chartDays} ngày:{' '}
                  <strong className="mono" style={{ color: 'var(--brand)' }}>
                    {dailySeries.reduce((s, x) => s + x.count, 0)} đơn
                  </strong>
                </div>
              </div>
            </div>
            <div className="row-stack">
              <button className={`chip ${chartDays === 7 ? 'active' : ''}`} onClick={() => setChartDays(7)}>
                7 ngày
              </button>
              <button className={`chip ${chartDays === 14 ? 'active' : ''}`} onClick={() => setChartDays(14)}>
                14 ngày
              </button>
            </div>
          </div>

          <div className="bar-chart" key={chartDays}>
            {dailySeries.map((d, idx) => {
              const hPct = d.count > 0 ? Math.max(14, Math.round((d.count / maxDayCount) * 84)) : 0
              const fillClass = d.count === 0 ? 'zero' : d.isToday ? '' : 'past'
              return (
                <div className="bar-col" key={d.key} title={`${d.label}: ${d.count} đơn (${formatVND(d.money)})`}>
                  <div className="bar-track">
                    {d.count > 0 && <div className="bar-val">{d.count}</div>}
                    <div
                      className={`bar-fill ${fillClass}`}
                      style={{ height: `${hPct}%`, animationDelay: `${idx * 35}ms` }}
                    />
                  </div>
                  <div className={`bar-label ${d.isToday ? 'today' : ''}`}>{d.label}</div>
                </div>
              )
            })}
          </div>
        </div>

        <div className="card">
          <div className="card-header">
            <div style={{ display: 'flex', alignItems: 'center', gap: 11 }}>
              <span className="icon-badge amber">
                <Clock size={17} />
              </span>
              <div>
                <h3 className="card-title">Phân bổ theo khung giờ ca</h3>
                <div className="card-subtitle">
                  {shiftStats.isTodayOnly ? 'Dữ liệu hôm nay' : 'Dữ liệu 60 đơn gần nhất'}
                </div>
              </div>
            </div>
          </div>

          <div className="col-stack" style={{ gap: 13 }}>
            {shiftStats.buckets.map((b, idx) => {
              const pct = Math.round((b.count / shiftStats.total) * 100)
              return (
                <div key={b.label}>
                  <div className="row-stack" style={{ justifyContent: 'space-between', marginBottom: 5, fontSize: 13 }}>
                    <span style={{ fontWeight: 600 }}>{b.label}</span>
                    <span className="mono" style={{ fontWeight: 800 }}>
                      {b.count} đơn <span style={{ color: 'var(--text-muted)', fontWeight: 600 }}>({pct}%)</span>
                    </span>
                  </div>
                  <div className="progress-track">
                    <div className={`progress-fill ${SHIFT_BAR_CLASSES[idx]}`} style={{ width: `${pct}%` }} />
                  </div>
                </div>
              )
            })}
          </div>

          {todayBatches.length > 0 && (
            <>
              <div className="divider" style={{ margin: '15px 0 11px' }} />
              <div className="field-label" style={{ marginBottom: 8 }}>
                Đợt nộp tiền hôm nay
              </div>
              <div className="col-stack" style={{ gap: 7 }}>
                {todayBatches.map((b) => (
                  <div key={b.id} className="interactive-row" style={{ padding: '8px 12px', fontSize: 13 }}>
                    <span>
                      <strong>{b.cashierName}</strong> · <span className="badge emerald">{b.orderCount} đơn</span>
                    </span>
                    <span className="mono" style={{ fontWeight: 800, color: 'var(--brand)' }}>
                      {formatVND(b.totalAmount)}
                    </span>
                  </div>
                ))}
              </div>
            </>
          )}
        </div>
      </div>

      {/* Actionable Panels: Unpaid Debts + Open Promises */}
      <div className="grid-2">
        <div className="card">
          <div className="card-header">
            <div style={{ display: 'flex', alignItems: 'center', gap: 11 }}>
              <span className="icon-badge red">
                <AlertTriangle size={17} />
              </span>
              <div>
                <h3 className="card-title">Khách đang nợ tiền ({unpaidOrders.length})</h3>
                <div className="card-subtitle">Bấm nhắn Zalo nhắc nợ hoặc đánh dấu đã thu ngay</div>
              </div>
            </div>
            <button className="btn btn-sm" onClick={() => onNavigate('orders')}>
              Xem tất cả <ArrowRight size={13} />
            </button>
          </div>

          {unpaidOrders.length === 0 ? (
            <div className="empty-state" style={{ padding: '24px 12px' }}>
              <span className="icon-badge emerald">
                <CheckCircle2 size={18} />
              </span>
              <div style={{ fontWeight: 600 }}>Tuyệt vời! Không có đơn nào khách đang nợ tiền.</div>
            </div>
          ) : (
            <div className="col-stack" style={{ gap: 8 }}>
              {unpaidOrders.slice(0, 6).map((o) => {
                const name = resolveOrderCustomerName(o)
                const linked = o.customerId ? db.customers.find((c) => c.id === o.customerId) : null
                return (
                  <div key={o.id} className="interactive-row">
                    <div style={{ cursor: 'pointer', minWidth: 0, flex: 1 }} onClick={() => onOpenOrder(o.id)}>
                      <div className="row-stack" style={{ gap: 6 }}>
                        <strong style={{ fontWeight: 700 }}>{name}</strong>
                        {o.invoiceCode && <CopyOVButton code={o.invoiceCode} />}
                      </div>
                      <div className="field-hint" style={{ marginTop: 2 }}>
                        {shortDateTimeVN(o.deliveryTime)} ·{' '}
                        <span className="mono" style={{ color: 'var(--red)', fontWeight: 800 }}>
                          {formatVND(customerOwedAmount(o))}
                        </span>
                      </div>
                    </div>
                    <div className="row-stack">
                      <button
                        className="btn btn-sm btn-blue"
                        onClick={() =>
                          onOpenZalo({
                            customerName: name,
                            phone: linked?.phone || o.customerPhone || o.customerPhoneHint,
                            zaloLink: linked?.zaloLink,
                            amountText: formatVND(customerOwedAmount(o)),
                            totalAmountText: formatVND(o.totalAmount),
                            dateText: shortDateVN(o.deliveryTime),
                            address: o.deliveryAddress || linked?.address,
                            invoiceCode: o.invoiceCode,
                            deliveryCode: o.deliveryCode,
                          })
                        }
                      >
                        <MessageCircle size={13} /> Nhắc Zalo
                      </button>
                      <button className="btn btn-sm btn-primary" onClick={() => toggleOrderCustomerPaid(o.id)}>
                        Đã thu
                      </button>
                    </div>
                  </div>
                )
              })}
            </div>
          )}
        </div>

        <div className="card">
          <div className="card-header">
            <div style={{ display: 'flex', alignItems: 'center', gap: 11 }}>
              <span className="icon-badge orange">
                <CalendarClock size={17} />
              </span>
              <div>
                <h3 className="card-title">Hẹn có hàng &amp; Nợ hàng mở ({openPromises.length})</h3>
                <div className="card-subtitle">Theo dõi các món đã hứa báo khách hoặc giao bù</div>
              </div>
            </div>
            <button className="btn btn-sm" onClick={() => onNavigate('sales')}>
              Quản lý <ArrowRight size={13} />
            </button>
          </div>

          {openPromises.length === 0 ? (
            <div className="empty-state" style={{ padding: '24px 12px' }}>
              <span className="icon-badge amber">
                <CalendarClock size={18} />
              </span>
              <div style={{ fontWeight: 600 }}>Chưa có lời hẹn hoặc món nợ hàng nào đang mở.</div>
            </div>
          ) : (
            <div className="col-stack" style={{ gap: 8 }}>
              {openPromises.slice(0, 6).map((p) => (
                <div key={p.id} className="interactive-row">
                  <div style={{ minWidth: 0, flex: 1 }}>
                    <div className="row-stack">
                      <span className={`badge ${p.kind === 'NO_HANG' ? 'red' : 'amber'}`}>
                        {p.kind === 'NO_HANG' ? 'Nợ hàng' : 'Hẹn có hàng'}
                      </span>
                      <strong>{p.itemName}</strong>
                    </div>
                    <div className="field-hint" style={{ marginTop: 3 }}>
                      {p.customerNameSnapshot || 'Khách hàng'}
                      {p.note ? ` · ${p.note}` : ''}
                    </div>
                  </div>
                  <button className="btn btn-sm btn-primary" onClick={() => togglePromiseCompleted(p.id)}>
                    <CheckCircle2 size={13} /> Xong
                  </button>
                </div>
              ))}
            </div>
          )}
        </div>
      </div>
    </div>
  )
}

