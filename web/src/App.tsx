import React, { useEffect, useMemo, useState } from 'react'
import {
  Banknote,
  CalendarClock,
  ClipboardList,
  Cloud,
  LayoutDashboard,
  Link2,
  Loader2,
  Menu,
  Moon,
  RefreshCw,
  ScanLine,
  Search,
  Settings,
  Sun,
  Truck,
  Users,
  X,
} from 'lucide-react'
import { ShipperStoreProvider, useShipperStore } from './store/useShipperStore'
import type { Customer } from './types/models'
import { isCustomerOwing, needsCashHandover } from './types/models'
import { DashboardPage } from './pages/DashboardPage'
import { OrdersPage } from './pages/OrdersPage'
import { ScanAIPage } from './pages/ScanAIPage'
import { CustomersPage } from './pages/CustomersPage'
import { SalesAndPromisesPage } from './pages/SalesAndPromisesPage'
import { ReconcilePage } from './pages/ReconcilePage'
import { SettingsPage } from './pages/SettingsPage'
import {
  ChangeCalculatorModal,
  CustomerFormModal,
  HandoverModal,
  OrderDetailDrawer,
  QuickSearchModal,
  ZaloTemplateModal,
} from './components/Modals'
import type { ZaloModalContext } from './components/Modals'
import { buildMagicSetupLink } from './utils/configTransfer'
import { copyTextReliable } from './components/CopyOVButton'

type TabKey = 'dashboard' | 'orders' | 'scan' | 'customers' | 'sales' | 'reconcile' | 'settings'

const PAGE_TITLES: Record<TabKey, string> = {
  dashboard: 'Tổng quan ca giao hàng',
  orders: 'Quản lý đơn hàng',
  scan: 'Quét AI hóa đơn hàng loạt',
  customers: 'Danh bạ khách hàng (CRM)',
  sales: 'Hẹn hàng & Khách chào hàng',
  reconcile: 'Đối soát ca & Đếm tiền mặt',
  settings: 'Cài đặt & Đồng bộ',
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
    toasts,
    isSyncing,
    pendingSyncCount,
    dismissToast,
    toggleTheme,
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
    const pendingCash = db.orders.filter(needsCashHandover).length
    const unpaid = db.orders.filter(isCustomerOwing).length
    const openPromises = db.customerPromises.filter((p) => !p.isCompleted).length
    return { pendingCash, unpaid, openPromises }
  }, [db.customerPromises, db.orders])

  const hasSupabase = Boolean(settings.supabaseUrl.trim() && settings.supabaseAnonKey.trim())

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
    <div className="app-shell">
      {mobileMenuOpen && <div className="sidebar-scrim" onClick={() => setMobileMenuOpen(false)} />}

      {/* Sidebar */}
      <aside className={`sidebar ${mobileMenuOpen ? 'open' : ''}`}>
        <div className="sidebar-brand">
          <div className="brand-mark">
            <Truck size={20} />
          </div>
          <div>
            <div className="brand-title">BHX Shipper</div>
            <div className="brand-sub">Web Laptop V6.0</div>
          </div>
        </div>

        <nav className="sidebar-nav">
          <div className="nav-section-label">Điều hành ca</div>
          <button
            className={`nav-item ${activeTab === 'dashboard' ? 'active' : ''}`}
            onClick={() => navigateTo('dashboard')}
          >
            <LayoutDashboard size={17} />
            <span>Tổng quan</span>
          </button>

          <button
            className={`nav-item ${activeTab === 'orders' ? 'active' : ''}`}
            onClick={() => navigateTo('orders')}
          >
            <ClipboardList size={17} />
            <span>Đơn hàng</span>
            {badges.unpaid > 0 ? (
              <span className="nav-badge danger">{badges.unpaid} nợ</span>
            ) : (
              <span className="nav-badge">{db.orders.length}</span>
            )}
          </button>

          <button
            className={`nav-item ${activeTab === 'scan' ? 'active' : ''}`}
            onClick={() => navigateTo('scan')}
          >
            <ScanLine size={17} />
            <span>Quét AI hóa đơn</span>
          </button>

          <button
            className={`nav-item ${activeTab === 'reconcile' ? 'active' : ''}`}
            onClick={() => navigateTo('reconcile')}
          >
            <Banknote size={17} />
            <span>Đối soát &amp; Đếm tiền</span>
            {badges.pendingCash > 0 && <span className="nav-badge warn">{badges.pendingCash}</span>}
          </button>

          <div className="nav-section-label">Khách hàng &amp; Bán thêm</div>
          <button
            className={`nav-item ${activeTab === 'customers' ? 'active' : ''}`}
            onClick={() => navigateTo('customers')}
          >
            <Users size={17} />
            <span>Khách hàng</span>
            <span className="nav-badge">{db.customers.length}</span>
          </button>

          <button
            className={`nav-item ${activeTab === 'sales' ? 'active' : ''}`}
            onClick={() => navigateTo('sales')}
          >
            <CalendarClock size={17} />
            <span>Hẹn &amp; Chào hàng</span>
            {badges.openPromises > 0 && <span className="nav-badge warn">{badges.openPromises}</span>}
          </button>

          <div className="nav-section-label">Hệ thống</div>
          <button
            className={`nav-item ${activeTab === 'settings' ? 'active' : ''}`}
            onClick={() => navigateTo('settings')}
          >
            <Settings size={17} />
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
                    : 'Đã đồng bộ Cloud'}
              </div>
              <div className="field-hint" style={{ fontSize: 11 }}>
                {hasSupabase ? 'iPhone ↔ Laptop 2 chiều' : 'Nhấn Cài đặt để kết nối'}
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
            <div>
              <h1 className="topbar-title">{PAGE_TITLES[activeTab]}</h1>
              <div className="topbar-date">{formatTodayVN()}</div>
            </div>
          </div>

          <div className="topbar-right">
            <button className="search-trigger" onClick={() => setQuickSearchOpen(true)}>
              <Search size={14} />
              <span>Tìm nhanh đơn, khách...</span>
              <span className="kbd">Ctrl K</span>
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

            <button className="btn btn-icon" onClick={toggleTheme} title="Đổi giao diện Sáng/Tối">
              {settings.theme === 'dark' ? <Sun size={16} /> : <Moon size={16} />}
            </button>
          </div>
        </header>

        <main className="page-body">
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
          {activeTab === 'sales' && <SalesAndPromisesPage onOpenZalo={setZaloContext} />}
          {activeTab === 'reconcile' && (
            <ReconcilePage
              onOpenHandover={setHandoverOrderIds}
              onOpenChangeCalc={(amount, title) => setChangeCalc({ amount, title })}
            />
          )}
          {activeTab === 'settings' && <SettingsPage focusSection={settingsFocus} />}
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

      {/* Toast Notifications */}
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
    </div>
  )
}

export default function App() {
  return (
    <ShipperStoreProvider>
      <AppShell />
    </ShipperStoreProvider>
  )
}
