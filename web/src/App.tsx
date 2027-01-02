import React, { Suspense, lazy, useEffect, useMemo, useState } from 'react'
import {
  Banknote,
  BatteryCharging,
  CalendarClock,
  ClipboardList,
  Cloud,
  Download,
  Flag,
  LayoutDashboard,
  Link2,
  Loader2,
  Menu,
  Moon,
  RefreshCw,
  ScanLine,
  Search,
  Settings,
  Sparkles,
  Sun,
  Truck,
  Users,
  X,
  Zap,
} from 'lucide-react'
import { ShipperStoreProvider, useShipperStore, useShipperToasts } from './store/useShipperStore'
import type { Customer, VisualVibe } from './domain'
import { isCustomerOwing, needsCashHandover } from './domain'
import { DashboardPage } from './pages/DashboardPage'
import {
  ChangeCalculatorModal,
  CustomerFormModal,
  HandoverModal,
  OrderDetailDrawer,
  QuickSearchModal,
  ZaloTemplateModal,
} from './components/modals'
import type { ZaloModalContext } from './components/modals'
import { buildMagicSetupLink } from './utils/configTransfer'
import { copyTextReliable } from './components/common/CopyOVButton'
import { AuroraStage } from './components/common/AuroraStage'

// Tách chunk các trang phụ để rút gọn bundle ban đầu và khởi động web siêu nhanh
const OrdersPage = lazy(() => import('./pages/OrdersPage').then((m) => ({ default: m.OrdersPage })))
const ScanAIPage = lazy(() => import('./pages/ScanAIPage').then((m) => ({ default: m.ScanAIPage })))
const CustomersPage = lazy(() => import('./pages/CustomersPage').then((m) => ({ default: m.CustomersPage })))
const SalesAndPromisesPage = lazy(() =>
  import('./pages/SalesAndPromisesPage').then((m) => ({ default: m.SalesAndPromisesPage }))
)
const ReconcilePage = lazy(() => import('./pages/ReconcilePage').then((m) => ({ default: m.ReconcilePage })))
const ComplaintsPage = lazy(() => import('./pages/ComplaintsPage').then((m) => ({ default: m.ComplaintsPage })))
const SettingsPage = lazy(() => import('./pages/SettingsPage').then((m) => ({ default: m.SettingsPage })))

const PageLoadingFallback: React.FC = () => (
  <div className="card" style={{ padding: 36, display: 'flex', alignItems: 'center', justifyContent: 'center', gap: 10 }}>
    <Loader2 size={18} className="spin" color="var(--cyan)" />
    <span style={{ color: 'var(--text-secondary)', fontWeight: 700 }}>Đang tải trang...</span>
  </div>
)

const ToastHost: React.FC = () => {
  const { toasts, dismissToast } = useShipperToasts()
  if (toasts.length === 0) return null
  return (
    <div className="toast-stack">
      {toasts.map((t) => (
        <div key={t.id} className={`toast ${t.tone}`}>
          <span style={{ flex: 1 }}>{t.text}</span>
          <button
            onClick={() => dismissToast(t.id)}
            style={{ border: 'none', background: 'transparent', cursor: 'pointer', padding: 2 }}
            aria-label="Đóng thông báo"
          >
            <X size={14} />
          </button>
        </div>
      ))}
    </div>
  )
}

interface BeforeInstallPromptEvent extends Event {
  prompt: () => Promise<void>
  userChoice: Promise<{ outcome: 'accepted' | 'dismissed' }>
}

type TabKey = 'dashboard' | 'orders' | 'scan' | 'customers' | 'sales' | 'reconcile' | 'complaints' | 'settings'
type NavAccent = 'emerald' | 'blue' | 'teal' | 'amber' | 'sky' | 'orange' | 'slate'

const VIBE_LABELS: Record<VisualVibe, { label: string; color: string }> = {
  cyber: { label: 'Cyber Ảo Ma', color: '#22d3ee' },
  hyper: { label: 'Hyper Neon', color: '#00ffb3' },
  aurora: { label: 'Pha Lê Sáng', color: '#0ea5e9' },
}

const PAGE_META: Record<
  TabKey,
  { title: string; accent: NavAccent; icon: React.ComponentType<{ size?: number }> }
> = {
  dashboard: { title: 'Tổng quan ca giao hàng', accent: 'emerald', icon: LayoutDashboard },
  orders: { title: 'Quản lý đơn hàng', accent: 'blue', icon: ClipboardList },
  scan: { title: 'Quét AI hóa đơn hàng loạt', accent: 'teal', icon: ScanLine },
  customers: { title: 'Danh bạ khách hàng (CRM)', accent: 'sky', icon: Users },
  sales: { title: 'Hẹn hàng & Khách chào hàng', accent: 'orange', icon: CalendarClock },
  reconcile: { title: 'Đối soát ca & Đếm tiền mặt', accent: 'amber', icon: Banknote },
  complaints: { title: 'Phản ánh lệch km cuối tháng', accent: 'orange', icon: Flag },
  settings: { title: 'Cài đặt & Đồng bộ', accent: 'slate', icon: Settings },
}

function formatTodayVN(): string {
  return new Intl.DateTimeFormat('vi-VN', {
    weekday: 'long',
    day: '2-digit',
    month: '2-digit',
    year: 'numeric',
  }).format(new Date())
}

const AppShell: React.FC = () => {
  const {
    db,
    settings,
    activeVibe,
    liteMode,
    isSyncing,
    pendingSyncCount,
    toggleTheme,
    cycleVibe,
    toggleLiteMode,
    syncTwoWay,
    notify,
  } = useShipperStore()

  const [activeTab, setActiveTab] = useState<TabKey>('dashboard')
  const [settingsFocus, setSettingsFocus] = useState<string | null>(null)
  const [mobileMenuOpen, setMobileMenuOpen] = useState(false)

  // Shared interactive overlays
  const [selectedOrderId, setSelectedOrderId] = useState<string | null>(null)
  const [selectedCustomerId, setSelectedCustomerId] = useState<string | null>(null)
  const [handoverOrderIds, setHandoverOrderIds] = useState<string[] | null>(null)
  const [zaloContext, setZaloContext] = useState<ZaloModalContext | null>(null)
  const [changeCalc, setChangeCalc] = useState<{ amount: number; title: string } | null>(null)
  const [customerFormTarget, setCustomerFormTarget] = useState<Partial<Customer> | null>(null)
  const [quickSearchOpen, setQuickSearchOpen] = useState(false)
  const [installPrompt, setInstallPrompt] = useState<BeforeInstallPromptEvent | null>(null)

  // Bắt sự kiện cài PWA thành phần mềm Desktop (Chrome / Edge)
  useEffect(() => {
    const onBeforeInstall = (e: Event) => {
      e.preventDefault()
      setInstallPrompt(e as BeforeInstallPromptEvent)
    }
    const onInstalled = () => setInstallPrompt(null)
    window.addEventListener('beforeinstallprompt', onBeforeInstall)
    window.addEventListener('appinstalled', onInstalled)
    return () => {
      window.removeEventListener('beforeinstallprompt', onBeforeInstall)
      window.removeEventListener('appinstalled', onInstalled)
    }
  }, [])

  // Ctrl+K / Cmd+K global shortcut
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'k') {
        e.preventDefault()
        setQuickSearchOpen((v) => !v)
      }
      if (e.key === 'Escape') {
        setQuickSearchOpen(false)
      }
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [])

  const badges = useMemo(() => {
    let pendingCash = 0
    let unpaid = 0
    let openComplaints = 0
    for (const o of db.orders) {
      if (needsCashHandover(o)) pendingCash++
      if (isCustomerOwing(o)) unpaid++
      if (o.needsDistanceComplaint && !o.distanceComplaintResolved) openComplaints++
    }
    let openPromises = 0
    for (const p of db.customerPromises) {
      if (!p.isCompleted) openPromises++
    }
    return { pendingCash, unpaid, openPromises, openComplaints }
  }, [db.customerPromises, db.orders])

  const todayLabel = useMemo(() => formatTodayVN(), [])

  const hasSupabase = Boolean(settings.supabaseUrl.trim() && settings.supabaseAnonKey.trim())
  const currentMeta = PAGE_META[activeTab]
  const TopbarIcon = currentMeta.icon
  const vibeMeta = VIBE_LABELS[activeVibe]

  const navigateTo = (tab: string) => {
    setActiveTab(tab as TabKey)
    setSettingsFocus(null)
    setMobileMenuOpen(false)
  }

  const handleCopyQuickLink = async () => {
    const link = await buildMagicSetupLink(settings)
    const ok = await copyTextReliable(link)
    notify(
      ok
        ? 'Đã copy Link Riêng 1 chạm! Gửi vào "Cloud của tôi" trên Zalo — sang máy nào bấm mở là có sẵn Key, không cần đăng nhập.'
        : 'Không thể tự sao chép link.',
      ok ? 'success' : 'warning'
    )
  }

  return (
    <>
      {!liteMode && <AuroraStage vibe={activeVibe} />}
      <div className="app-shell">
        {mobileMenuOpen && <div className="sidebar-scrim" onClick={() => setMobileMenuOpen(false)} />}

        {/* Command Center Sidebar */}
        <aside className={`sidebar ${mobileMenuOpen ? 'open' : ''}`}>
          <div className="sidebar-brand">
            <div className="brand-mark">
              <Truck size={21} />
            </div>
            <div>
              <div className="brand-title">BHX Shipper</div>
              <div className="brand-sub">Hyper-Aurora V8.0</div>
            </div>
          </div>

          <nav className="sidebar-nav">
            <div className="nav-section-label">Điều hành ca</div>
            <button
              className={`nav-item ${activeTab === 'dashboard' ? 'active' : ''}`}
              data-accent="emerald"
              onClick={() => navigateTo('dashboard')}
            >
              <span className="nav-icon-box">
                <LayoutDashboard size={16} />
              </span>
              <span>Tổng quan</span>
            </button>

            <button
              className={`nav-item ${activeTab === 'orders' ? 'active' : ''}`}
              data-accent="blue"
              onClick={() => navigateTo('orders')}
            >
              <span className="nav-icon-box">
                <ClipboardList size={16} />
              </span>
              <span>Đơn hàng</span>
              {badges.unpaid > 0 ? (
                <span className="nav-badge danger">{badges.unpaid} nợ</span>
              ) : (
                <span className="nav-badge">{db.orders.length}</span>
              )}
            </button>

            <button
              className={`nav-item ${activeTab === 'scan' ? 'active' : ''}`}
              data-accent="teal"
              onClick={() => navigateTo('scan')}
            >
              <span className="nav-icon-box">
                <ScanLine size={16} />
              </span>
              <span>Quét AI hóa đơn</span>
            </button>

            <button
              className={`nav-item ${activeTab === 'reconcile' ? 'active' : ''}`}
              data-accent="amber"
              onClick={() => navigateTo('reconcile')}
            >
              <span className="nav-icon-box">
                <Banknote size={16} />
              </span>
              <span>Đối soát &amp; Đếm tiền</span>
              {badges.pendingCash > 0 && <span className="nav-badge warn">{badges.pendingCash}</span>}
            </button>

            <button
              className={`nav-item ${activeTab === 'complaints' ? 'active' : ''}`}
              data-accent="orange"
              onClick={() => navigateTo('complaints')}
            >
              <span className="nav-icon-box">
                <Flag size={16} />
              </span>
              <span>Phản ánh cuối tháng</span>
              {badges.openComplaints > 0 && <span className="nav-badge danger">{badges.openComplaints}</span>}
            </button>

            <div className="nav-section-label">Khách hàng &amp; Bán thêm</div>
            <button
              className={`nav-item ${activeTab === 'customers' ? 'active' : ''}`}
              data-accent="sky"
              onClick={() => navigateTo('customers')}
            >
              <span className="nav-icon-box">
                <Users size={16} />
              </span>
              <span>Khách hàng</span>
              <span className="nav-badge">{db.customers.length}</span>
            </button>

            <button
              className={`nav-item ${activeTab === 'sales' ? 'active' : ''}`}
              data-accent="orange"
              onClick={() => navigateTo('sales')}
            >
              <span className="nav-icon-box">
                <CalendarClock size={16} />
              </span>
              <span>Hẹn &amp; Chào hàng</span>
              {badges.openPromises > 0 && <span className="nav-badge warn">{badges.openPromises}</span>}
            </button>

            <div className="nav-section-label">Hệ thống</div>
            <button
              className={`nav-item ${activeTab === 'settings' ? 'active' : ''}`}
              data-accent="slate"
              onClick={() => navigateTo('settings')}
            >
              <span className="nav-icon-box">
                <Settings size={16} />
              </span>
              <span>Cài đặt &amp; Đồng bộ</span>
            </button>
          </nav>

          <div className="sidebar-footer">
            <div className="sync-pill">
              <span
                className={`sync-dot ${!hasSupabase ? '' : pendingSyncCount > 0 ? 'pending' : 'online'}`}
              />
              <div style={{ minWidth: 0, flex: 1 }}>
                <div style={{ fontWeight: 700, fontSize: 12 }}>
                  {!hasSupabase
                    ? 'Chưa kết nối Supabase'
                    : pendingSyncCount > 0
                      ? `${pendingSyncCount} thay đổi chờ đồng bộ`
                      : 'Tự đồng bộ Cloud đang bật'}
                </div>
                <div className="field-hint" style={{ fontSize: 11 }}>
                  {hasSupabase ? 'Auto-Sync iPhone ↔ Laptop' : 'Nhấn Cài đặt để kết nối'}
                </div>
              </div>
            </div>
            {hasSupabase ? (
              <button
                className="btn btn-primary btn-sm"
                style={{ width: '100%' }}
                disabled={isSyncing}
                onClick={() => void syncTwoWay()}
              >
                {isSyncing ? <Loader2 size={13} className="spin" /> : <RefreshCw size={13} />}
                Đồng bộ ngay
              </button>
            ) : (
              <button className="btn btn-sm" style={{ width: '100%' }} onClick={() => navigateTo('settings')}>
                <Cloud size={13} /> Nhập Key kết nối iPhone
              </button>
            )}
            {installPrompt && (
              <button
                className="btn btn-sm"
                style={{ width: '100%' }}
                onClick={async () => {
                  try {
                    await installPrompt.prompt()
                    const res = await installPrompt.userChoice
                    if (res.outcome === 'accepted') {
                      setInstallPrompt(null)
                      notify('Đang cài BHX Shipper thành App riêng trên máy tính!', 'success')
                    }
                  } catch {
                    // ignore
                  }
                }}
              >
                <Download size={13} /> Cài App ra Desktop
              </button>
            )}
          </div>
        </aside>

        {/* Main Column */}
        <div className="main-col">
          <header className="topbar">
            <div className="topbar-left">
              <button
                className="btn btn-icon mobile-menu-btn"
                onClick={() => setMobileMenuOpen(true)}
                aria-label="Mở menu"
              >
                <Menu size={18} />
              </button>
              <div className={`topbar-page-badge accent-${currentMeta.accent}`}>
                <TopbarIcon size={18} />
              </div>
              <div style={{ minWidth: 0 }}>
                <h1 className="topbar-title">{currentMeta.title}</h1>
                <div className="topbar-date">{todayLabel}</div>
              </div>
            </div>

            <div className="topbar-right">
              <button className="search-trigger" onClick={() => setQuickSearchOpen(true)}>
                <Search size={14} />
                <span>Tìm nhanh đơn, khách...</span>
                <span className="kbd">Ctrl K</span>
              </button>

              <button
                className="vibe-pill"
                onClick={cycleVibe}
                title="Đổi chế độ Ảo Ma: Cyber Ảo Ma → Hyper Neon → Pha Lê Sáng"
              >
                {activeVibe === 'hyper' ? (
                  <Zap size={14} color={vibeMeta.color} />
                ) : (
                  <Sparkles size={14} color={vibeMeta.color} />
                )}
                <span className="vibe-label-text">{vibeMeta.label}</span>
              </button>

              <button
                className={`btn btn-sm ${liteMode ? 'btn-primary' : ''}`}
                onClick={() => {
                  toggleLiteMode()
                  notify(
                    !liteMode
                      ? 'Đã bật Chế độ Siêu Nhẹ (tắt nền cực quang & blur để siêu mượt, tiết kiệm pin)!'
                      : 'Đã tắt Siêu Nhẹ — khôi phục hiệu ứng Hyper-Aurora V8!',
                    'info'
                  )
                }}
                title="Bật/tắt Chế độ Siêu Nhẹ (tắt nền cực quang & blur cho laptop yếu / tiết kiệm pin)"
              >
                <BatteryCharging size={14} />
                <span className="vibe-label-text">{liteMode ? 'Siêu nhẹ: Bật' : 'Siêu nhẹ'}</span>
              </button>

              {hasSupabase && (
                <>
                  <button
                    className="btn btn-sm"
                    onClick={() => void handleCopyQuickLink()}
                    title="Copy Link Riêng mở trên mọi máy không cần đăng nhập hay nhập lại Key"
                  >
                    <Link2 size={14} />
                    <span>Link 1 chạm</span>
                  </button>
                  <button
                    className="btn btn-sm btn-primary"
                    disabled={isSyncing}
                    onClick={() => void syncTwoWay()}
                    title="Đồng bộ 2 chiều với Supabase"
                  >
                    {isSyncing ? <Loader2 size={14} className="spin" /> : <RefreshCw size={14} />}
                    <span>Sync</span>
                  </button>
                </>
              )}

              <button
                className="btn btn-icon"
                onClick={toggleTheme}
                title={activeVibe === 'aurora' ? 'Chuyển sang Cyber Ảo Ma (Tối)' : 'Chuyển sang Pha Lê Sáng'}
              >
                {activeVibe === 'aurora' ? (
                  <Moon size={16} color="#0284c7" />
                ) : (
                  <Sun size={16} color="#fbbf24" />
                )}
              </button>
            </div>
          </header>

        <main className="page-body">
          <div key={activeTab} className="page-stage">
            <Suspense fallback={<PageLoadingFallback />}>
              {activeTab === 'dashboard' && (
                <DashboardPage
                  onNavigate={navigateTo}
                  onOpenOrder={setSelectedOrderId}
                  onOpenHandover={setHandoverOrderIds}
                  onOpenChangeCalc={(amount, title) => setChangeCalc({ amount, title })}
                  onOpenZalo={setZaloContext}
                />
              )}
              {activeTab === 'orders' && (
                <OrdersPage
                  onOpenOrder={setSelectedOrderId}
                  onOpenHandover={setHandoverOrderIds}
                  onOpenZalo={setZaloContext}
                />
              )}
              {activeTab === 'scan' && <ScanAIPage onNavigate={navigateTo} />}
              {activeTab === 'customers' && (
                <CustomersPage
                  selectedCustomerId={selectedCustomerId}
                  onSelectCustomerId={setSelectedCustomerId}
                  onOpenCustomerForm={setCustomerFormTarget}
                  onOpenOrder={setSelectedOrderId}
                  onOpenZalo={setZaloContext}
                />
              )}
              {activeTab === 'sales' && (
                <SalesAndPromisesPage onOpenZalo={setZaloContext} onOpenOrder={setSelectedOrderId} />
              )}
              {activeTab === 'reconcile' && (
                <ReconcilePage
                  onOpenHandover={setHandoverOrderIds}
                  onOpenChangeCalc={(amount, title) => setChangeCalc({ amount, title })}
                />
              )}
              {activeTab === 'complaints' && <ComplaintsPage onOpenOrder={setSelectedOrderId} />}
              {activeTab === 'settings' && <SettingsPage focusSection={settingsFocus} />}
            </Suspense>
          </div>
        </main>
      </div>

      {/* Shared Modals & Drawers */}
      <OrderDetailDrawer
        orderId={selectedOrderId}
        onClose={() => setSelectedOrderId(null)}
        onOpenZalo={setZaloContext}
        onOpenChangeCalc={(amount, title) => setChangeCalc({ amount, title })}
        onOpenHandover={setHandoverOrderIds}
      />

      <HandoverModal orderIds={handoverOrderIds} onClose={() => setHandoverOrderIds(null)} />

      <ZaloTemplateModal
        context={zaloContext}
        onClose={() => setZaloContext(null)}
        onOpenSettingsTemplates={() => {
          setActiveTab('settings')
          setSettingsFocus('zalo')
        }}
      />

      <ChangeCalculatorModal
        collectAmount={changeCalc?.amount ?? null}
        title={changeCalc?.title}
        onClose={() => setChangeCalc(null)}
      />

      <CustomerFormModal
        customer={customerFormTarget}
        onClose={() => setCustomerFormTarget(null)}
        onSaved={(c) => setSelectedCustomerId(c.id)}
      />

      <QuickSearchModal
        open={quickSearchOpen}
        onClose={() => setQuickSearchOpen(false)}
        onSelectOrder={(id) => setSelectedOrderId(id)}
        onSelectCustomer={(id) => {
          setSelectedCustomerId(id)
          setActiveTab('customers')
        }}
      />

    </div>
    </>
  )
}

export default function App() {
  return (
    <ShipperStoreProvider>
      <AppShell />
      <ToastHost />
    </ShipperStoreProvider>
  )
}
