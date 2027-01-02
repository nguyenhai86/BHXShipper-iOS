import React, { useEffect, useRef, useState } from 'react'
import {
  AlertTriangle,
  ArrowDown,
  ArrowUp,
  Check,
  ChevronDown,
  ChevronUp,
  Cloud,
  Copy,
  Database,
  Download,
  Eye,
  EyeOff,
  FileText,
  KeyRound,
  Link2,
  Loader2,
  MessageSquareText,
  Moon,
  Plus,
  RefreshCw,
  RotateCcw,
  ShieldCheck,
  Sparkles,
  Sun,
  Trash2,
  Upload,
  Wallet,
  Zap,
} from 'lucide-react'
import { useShipperStore } from '../store/useShipperStore'
import type { GeminiAPIKeyEntry, VisualVibe, ZaloQuickTemplate, ZaloTemplateCategory } from '../domain'
import { GEMINI_MODEL_OPTIONS, SAFE_DEPOSIT_CASHIER_ID, ZALO_FORMULA_TOKENS } from '../domain'
import { detectAIProvider, providerDisplayLabel, resolveEffectiveModel, testGeminiKey } from '../services/geminiService'
import {
  buildWebDiagnosticReport,
  clearErrorLogs,
  downloadWebDiagnosticReport,
  getErrorLogs,
  subscribeErrorLogs,
  type WebLogCategory,
  type WebLogEntry,
} from '../services/errorLogger'
import { createUUID, samplePreviewZaloBody, shortDateTimeVN, zaloCategoryMeta } from '../utils/format'
import { SUPABASE_SCHEMA_SQL } from '../utils/supabaseSchema'
import { buildMagicSetupLink, encodeShortTransferCode } from '../utils/configTransfer'
import { cleanSupabaseKey, normalizeSupabaseUrl } from '../services/supabaseSync'
import { copyTextReliable } from '../components/common/CopyOVButton'

interface SettingsPageProps {
  focusSection?: string | null
}

export const SettingsPage: React.FC<SettingsPageProps> = ({ focusSection }) => {
  const {
    db,
    settings,
    activeVibe,
    liteMode,
    isSyncing,
    pendingSyncCount,
    hasEnvPreconfigured,
    kvAvailable,
    kvLocked,
    cloudSyncPin,
    kvSavedAt,
    isSavingKv,
    unlockCloudflareKV,
    saveConfigToCloudflareKV,
    clearCloudflareKV,
    applyTransferCode,
    updateSettings,
    toggleTheme,
    setVibe,
    toggleLiteMode,
    testSupabase,
    syncTwoWay,
    pullFromCloud,
    pushToCloud,
    saveGeminiKey,
    deleteGeminiKey,
    toggleGeminiKey,
    saveZaloTemplate,
    deleteZaloTemplate,
    moveZaloTemplate,
    resetZaloTemplates,
    addCashier,
    toggleCashierActive,
    deleteCashier,
    exportIPhoneBackupJSON,
    importIPhoneBackupJSON,
    loadSampleData,
    clearAllLocalData,
    notify,
  } = useShipperStore()

  const zaloSectionRef = useRef<HTMLDivElement | null>(null)
  const logsSectionRef = useRef<HTMLDivElement | null>(null)
  const [showSupaKey, setShowSupaKey] = useState(false)
  const [pinInput, setPinInput] = useState(() => cloudSyncPin)
  const [showSyncPin, setShowSyncPin] = useState(false)
  const [testingSupa, setTestingSupa] = useState(false)
  const [supaStatus, setSupaStatus] = useState<{ ok: boolean; message: string } | null>(null)
  const [transferCodeInput, setTransferCodeInput] = useState('')
  const [importingTransfer, setImportingTransfer] = useState(false)

  // AI Key Form (Gemini & ChatGPT)
  const [kName, setKName] = useState('')
  const [kKey, setKKey] = useState('')
  const [kModel, setKModel] = useState(GEMINI_MODEL_OPTIONS[0].id)
  const [testingKeyId, setTestingKeyId] = useState<string | null>(null)

  // App-wide Diagnostic Logs state
  const [errorLogs, setErrorLogs] = useState<WebLogEntry[]>(() => getErrorLogs())
  const [logLevelFilter, setLogLevelFilter] = useState<'ALL' | 'ERROR' | 'WARN'>('ALL')
  const [logCatFilter, setLogCatFilter] = useState<'ALL' | WebLogCategory>('ALL')
  const [expandedLogIds, setExpandedLogIds] = useState<Record<string, boolean>>({})

  // Zalo Template Editor State
  const [editingTpl, setEditingTpl] = useState<ZaloQuickTemplate | null>(null)
  const tplTextareaRef = useRef<HTMLTextAreaElement | null>(null)

  // Cashier Form
  const [newCashier, setNewCashier] = useState('')

  useEffect(() => {
    const unsub = subscribeErrorLogs(() => {
      setErrorLogs(getErrorLogs())
    })
    return unsub
  }, [])

  useEffect(() => {
    if (focusSection === 'zalo' && zaloSectionRef.current) {
      zaloSectionRef.current.scrollIntoView({ behavior: 'smooth', block: 'start' })
    }
  }, [focusSection])

  const handleTestSupabase = async () => {
    setTestingSupa(true)
    setSupaStatus(null)
    try {
      const normalized = normalizeSupabaseUrl(settings.supabaseUrl)
      const cleanedKey = cleanSupabaseKey(settings.supabaseAnonKey)
      const nextSettings = {
        ...settings,
        supabaseUrl: normalized,
        supabaseAnonKey: cleanedKey,
      }
      if (normalized !== settings.supabaseUrl || cleanedKey !== settings.supabaseAnonKey) {
        updateSettings({ supabaseUrl: normalized, supabaseAnonKey: cleanedKey })
      }
      const res = await testSupabase()
      if (res.normalizedUrl && res.normalizedUrl !== nextSettings.supabaseUrl) {
        nextSettings.supabaseUrl = res.normalizedUrl
        updateSettings({ supabaseUrl: res.normalizedUrl })
      }
      if (res.ok && kvAvailable) {
        void saveConfigToCloudflareKV(nextSettings, true)
      }
      setSupaStatus({ ok: res.ok, message: res.message })
      notify(res.message, res.ok ? 'success' : 'error')
    } finally {
      setTestingSupa(false)
    }
  }

  const handleCopySql = async () => {
    const ok = await copyTextReliable(SUPABASE_SCHEMA_SQL)
    notify(ok ? 'Đã sao chép toàn bộ Supabase SQL Schema!' : 'Không thể tự copy SQL.', ok ? 'success' : 'warning')
  }

  const handleApplyTransferCode = async () => {
    if (!transferCodeInput.trim()) return
    setImportingTransfer(true)
    try {
      const ok = await applyTransferCode(transferCodeInput)
      if (ok) setTransferCodeInput('')
    } finally {
      setImportingTransfer(false)
    }
  }

  const handleCopyTransferCode = async () => {
    const code = await encodeShortTransferCode(settings)
    const ok = await copyTextReliable(code)
    notify(ok ? 'Đã sao chép Mã chuyển máy (BHXCFG2)!' : 'Không thể sao chép mã chuyển máy.', ok ? 'success' : 'warning')
  }

  const handleCopyMagicLink = async () => {
    const link = await buildMagicSetupLink(settings)
    const ok = await copyTextReliable(link)
    notify(
      ok
        ? 'Đã copy Link Riêng 1 chạm! Hãy dán lưu vào "Cloud của tôi" trên Zalo — sang máy nào bấm link là tự có hết Key & đơn hàng!'
        : 'Không thể sao chép link cài nhanh.',
      ok ? 'success' : 'warning'
    )
  }

  const handleKeyInputChange = (val: string) => {
    setKKey(val)
    const cleaned = val.replace(/[\s"'`]+/g, '')
    const lower = cleaned.toLowerCase()
    if (lower.startsWith('sk-or-')) {
      if (!kModel.includes('/') && !kModel.endsWith(':free')) {
        setKModel('openrouter/free')
      }
      if (!kName.trim()) setKName('OpenRouter Free')
    } else if (lower.startsWith('gsk_')) {
      if (!kModel.toLowerCase().startsWith('qwen/')) {
        setKModel('qwen/qwen3.8-27b')
      }
      if (!kName.trim()) setKName('Groq Free')
    } else if (lower.startsWith('sk-')) {
      if (kModel.toLowerCase().includes('gemini') || kModel.includes('/')) {
        setKModel('gpt-4o-mini')
      }
      if (!kName.trim()) setKName('ChatGPT')
    } else if (cleaned.startsWith('AIza')) {
      if (kModel.includes('/') || /^(gpt-|o4-|o3-)/i.test(kModel)) {
        setKModel('gemini-3.5-flash-lite')
      }
    }
  }

  const handleAddGeminiKey = () => {
    const cleaned = kKey.replace(/[\s"'`]+/g, '')
    if (!cleaned) {
      notify('Vui lòng dán API Key (Gemini AIza..., OpenRouter sk-or-..., Groq gsk_..., hoặc ChatGPT sk-...).', 'warning')
      return
    }
    const provider = detectAIProvider(cleaned, kModel)
    const effectiveModel = resolveEffectiveModel({ apiKey: cleaned, model: kModel })
    const defaultName =
      provider === 'openrouter'
        ? 'OpenRouter Free'
        : provider === 'groq'
          ? 'Groq Free'
          : provider === 'openai'
            ? 'ChatGPT'
            : `Key #${settings.geminiKeyEntries.length + 1}`
    const entry: GeminiAPIKeyEntry = {
      id: createUUID(),
      name: kName.trim() || defaultName,
      apiKey: cleaned,
      model: effectiveModel,
      isEnabled: true,
    }
    saveGeminiKey(entry)
    setKName('')
    setKKey('')
    notify(`Đã thêm ${entry.name} (${effectiveModel})!`, 'success')
  }

  const errorOnlyCount = errorLogs.filter((l) => l.level === 'ERROR').length
  const warnOnlyCount = errorLogs.filter((l) => l.level === 'WARN').length
  const filteredErrorLogs = errorLogs.filter((l) => {
    if (logLevelFilter === 'ERROR' && l.level !== 'ERROR') return false
    if (logLevelFilter === 'WARN' && l.level !== 'WARN') return false
    if (logCatFilter !== 'ALL' && l.category !== logCatFilter) return false
    return true
  })

  const handleCopyDiagnosticLogs = async () => {
    const report = buildWebDiagnosticReport({
      settings,
      ordersCount: db.orders.length,
      customersCount: db.customers.length,
      kvAvailable,
    })
    const ok = await copyTextReliable(report)
    notify(
      ok ? 'Đã copy toàn bộ Nhật ký lỗi (đã tự che sạch API Key)!' : 'Không thể tự copy Nhật ký lỗi.',
      ok ? 'success' : 'warning'
    )
  }

  const handleDownloadDiagnosticLogs = () => {
    downloadWebDiagnosticReport({
      settings,
      ordersCount: db.orders.length,
      customersCount: db.customers.length,
      kvAvailable,
    })
    notify('Đã tải file Nhật ký lỗi (.txt)!', 'success')
  }

  const handleTestKey = async (entry: GeminiAPIKeyEntry) => {
    setTestingKeyId(entry.id)
    try {
      const res = await testGeminiKey(entry)
      notify(`${entry.name}: ${res.message}`, res.ok ? 'success' : 'error')
    } finally {
      setTestingKeyId(null)
    }
  }

  const insertTokenIntoTemplate = (token: string) => {
    if (!editingTpl) return
    const el = tplTextareaRef.current
    if (el) {
      const start = el.selectionStart ?? editingTpl.body.length
      const end = el.selectionEnd ?? editingTpl.body.length
      const nextBody = editingTpl.body.slice(0, start) + token + editingTpl.body.slice(end)
      setEditingTpl({ ...editingTpl, body: nextBody })
      window.setTimeout(() => {
        el.focus()
        el.setSelectionRange(start + token.length, start + token.length)
      }, 0)
    } else {
      setEditingTpl({ ...editingTpl, body: editingTpl.body + token })
    }
  }

  const handleSaveTemplate = () => {
    if (!editingTpl) return
    if (!editingTpl.title.trim() || !editingTpl.body.trim()) {
      notify('Vui lòng nhập đầy đủ Tên mẫu và Nội dung công thức.', 'warning')
      return
    }
    saveZaloTemplate({
      ...editingTpl,
      title: editingTpl.title.trim(),
      body: editingTpl.body.trim(),
    })
    setEditingTpl(null)
    notify('Đã lưu mẫu tin nhắn Zalo!', 'success')
  }

  const handleImportJson = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0]
    if (!file) return
    try {
      const txt = await file.text()
      importIPhoneBackupJSON(txt)
    } catch (err) {
      notify(`File backup không hợp lệ: ${err instanceof Error ? err.message : String(err)}`, 'error')
    }
    e.target.value = ''
  }

  return (
    <div className="col-stack" style={{ gap: 18 }}>
      {/* Holographic System Control Deck Banner */}
      <div className="page-hero-banner banner-pink">
        <div style={{ display: 'flex', alignItems: 'center', gap: 14 }}>
          <div className="banner-orb">
            <Sparkles size={24} />
          </div>
          <div>
            <div className="banner-kicker">Bảng điều khiển hệ thống &amp; giao diện</div>
            <h2 className="banner-title">Đồng bộ Cloud, API Key &amp; Giao diện Ảo Ma</h2>
            <div className="banner-sub">Tùy biến hiệu ứng Cực Quang Hologram, cấu hình Cloudflare KV, Supabase, Gemini/ChatGPT &amp; Nhật ký lỗi</div>
          </div>
        </div>
        <div className="banner-metrics">
          <div className="banner-metric-chip">
            <span className="banner-metric-label">Cloud Sync</span>
            <span className="banner-metric-val" style={{ color: kvAvailable ? '#6ee7b7' : '#fde68a' }}>
              {kvAvailable ? 'KV Online' : 'Cục bộ'}
            </span>
          </div>
          <div className="banner-metric-chip">
            <span className="banner-metric-label">AI Keys</span>
            <span className="banner-metric-val" style={{ color: '#67e8f9' }}>
              {settings.geminiKeyEntries.filter((k) => k.isEnabled).length} bật
            </span>
          </div>
          <button
            type="button"
            className="banner-metric-chip"
            style={{ cursor: 'pointer', border: 'none', textAlign: 'left' }}
            onClick={() => logsSectionRef.current?.scrollIntoView({ behavior: 'smooth', block: 'start' })}
          >
            <span className="banner-metric-label">Log lỗi</span>
            <span className="banner-metric-val" style={{ color: errorOnlyCount > 0 ? '#fca5a5' : '#6ee7b7' }}>
              {errorOnlyCount > 0 ? `${errorOnlyCount} lỗi` : 'Sạch'}
            </span>
          </button>
        </div>
      </div>

      {/* Interactive 3-Vibe Holographic Mode Selector */}
      <div className="card col-stack" style={{ gap: 14 }}>
        <div className="card-header" style={{ marginBottom: 0 }}>
          <div style={{ display: 'flex', alignItems: 'center', gap: 11 }}>
            <span className="icon-badge pink">
              <Sparkles size={17} />
            </span>
            <div>
              <h3 className="card-title">Chế độ giao diện Ảo Ma (Hyper-Aurora V8)</h3>
              <div className="card-subtitle">Nền cực quang sống 60fps + hạt sao tương tác theo chuột + viền Hologram xoay 360°</div>
            </div>
          </div>
        </div>

        <div className="vibe-grid">
          {(
            [
              {
                id: 'cyber' as VisualVibe,
                title: 'Cyber Ảo Ma',
                desc: 'Nền tối vũ trụ kính mờ + Cực quang Xanh Ngọc / Cyan / Hồng cực nét',
                swatch: 'linear-gradient(135deg, #031518 0%, #059669 45%, #06b6d4 75%, #ec4899 100%)',
                icon: <Sparkles size={15} color="#22d3ee" />,
              },
              {
                id: 'hyper' as VisualVibe,
                title: 'Hyper Neon (Max)',
                desc: 'Tăng tối đa độ rực rỡ Neon, tia sáng mạnh & hiệu ứng Hologram siêu ngầu',
                swatch: 'linear-gradient(135deg, #020814 0%, #00ffb3 36%, #00e5ff 64%, #ff2e93 100%)',
                icon: <Zap size={15} color="#00ffb3" />,
              },
              {
                id: 'aurora' as VisualVibe,
                title: 'Pha Lê Sáng',
                desc: 'Kính pha lê sáng trong veo nổi trên dải cực quang rực rỡ, chữ siêu rõ',
                swatch: 'linear-gradient(135deg, #ecfeff 0%, #6ee7b7 38%, #7dd3fc 70%, #f9a8d4 100%)',
                icon: <Sun size={15} color="#f59e0b" />,
              },
            ]
          ).map((item) => {
            const isSel = activeVibe === item.id
            return (
              <button
                key={item.id}
                type="button"
                className={`vibe-option-card ${isSel ? 'active' : ''}`}
                onClick={() => setVibe(item.id)}
              >
                <div className="vibe-swatch" style={{ background: item.swatch }} />
                <div className="row-stack" style={{ justifyContent: 'space-between' }}>
                  <span className="row-stack" style={{ gap: 6, fontWeight: 800, fontSize: 14 }}>
                    {item.icon} {item.title}
                  </span>
                  {isSel && <span className="badge emerald">Đang bật</span>}
                </div>
                <div className="field-hint" style={{ fontSize: 12 }}>
                  {item.desc}
                </div>
              </button>
            )
          })}
        </div>

        <div
          className="row-stack"
          style={{
            justifyContent: 'space-between',
            padding: '12px 14px',
            borderRadius: 12,
            border: `1px solid ${liteMode ? 'var(--brand-border)' : 'var(--border)'}`,
            background: liteMode ? 'var(--brand-soft)' : 'var(--bg)',
          }}
        >
          <div>
            <div style={{ fontWeight: 800, fontSize: 13.5 }}>
              Chế độ Siêu Nhẹ / Tiết kiệm pin {liteMode ? '(Đang bật)' : ''}
            </div>
            <div className="field-hint">
              Tắt hoàn toàn nền Canvas cực quang, hiệu ứng kính mờ &amp; chuyển động để laptop chạy mát và đạt tốc độ tối đa.
            </div>
          </div>
          <button
            type="button"
            className={`btn btn-sm ${liteMode ? 'btn-primary' : ''}`}
            onClick={toggleLiteMode}
          >
            {liteMode ? 'Đang bật — Tắt đi' : 'Bật Siêu Nhẹ'}
          </button>
        </div>
      </div>

      {/* 0. ZERO-LOGIN CLOUDFLARE KV AUTO-SYNC ACROSS ANY MACHINE */}
      <div className="card col-stack" style={{ gap: 14, borderColor: 'var(--brand-border)' }}>
        <div className="card-header" style={{ marginBottom: 0 }}>
          <div style={{ display: 'flex', alignItems: 'center', gap: 11 }}>
            <span className="icon-badge emerald">
              <ShieldCheck size={17} />
            </span>
            <div>
              <h3 className="card-title">Mở máy nào cũng có sẵn Key — Không cần đăng nhập</h3>
              <div className="card-subtitle">
                Chạy trực tiếp trên Cloudflare Edge (không dùng Google), tự động nạp Supabase + Gemini Key + Mẫu Zalo trên mọi máy tính.
              </div>
            </div>
          </div>
          {kvAvailable ? (
            kvLocked ? (
              <span className="badge amber">
                Đang khóa bằng mã PIN — Nhập PIN 1 lần để mở khóa
              </span>
            ) : (
              <span className="badge emerald">
                {kvSavedAt
                  ? `Cloudflare KV bảo vệ PIN · Lưu lúc ${shortDateTimeVN(kvSavedAt)}`
                  : 'Cloudflare KV đã mở khóa'}
              </span>
            )
          ) : hasEnvPreconfigured ? (
            <span className="badge emerald">Đã cài sẵn Key trên máy chủ</span>
          ) : null}
        </div>

        <div className="grid-2" style={{ alignItems: 'start' }}>
          {/* Primary: Cloudflare KV 1-Click Cloud Config */}
          <div
            className="col-stack"
            style={{
              padding: 14,
              borderRadius: 12,
              background: kvLocked ? 'var(--bg)' : kvAvailable ? 'var(--brand-soft)' : 'var(--bg)',
              border: `1px solid ${kvLocked ? 'var(--warning, #f59e0b)' : kvAvailable ? 'var(--brand-border)' : 'var(--border)'}`,
              gap: 10,
            }}
          >
            <div style={{ fontWeight: 800, fontSize: 13.5, color: kvLocked ? '#f59e0b' : kvAvailable ? 'var(--brand)' : 'var(--text)' }}>
              Đồng bộ tự động Web ↔ iPhone qua Cloudflare KV (Bảo vệ PIN)
            </div>
            <div className="field-hint">
              {kvLocked ? (
                <>
                  Kho cấu hình Cloudflare đang được <strong>khóa bảo mật bằng mã PIN riêng</strong> để bảo vệ tuyệt đối API Key &amp; Supabase. Nhập mã PIN của bạn <strong>1 lần duy nhất</strong> trên trình duyệt này để tự động tải toàn bộ cài đặt!
                </>
              ) : kvAvailable ? (
                <>
                  Mọi thay đổi <strong>Supabase, AI Key (Gemini / OpenRouter / ChatGPT), Mẫu Zalo</strong> được lưu bảo mật bằng mã PIN trên Cloudflare KV. Sang máy mới hoặc trên <strong>iPhone</strong> chỉ cần nhập mã PIN 1 lần rồi bấm <strong>Tải cài đặt</strong> là nạp hết!
                </>
              ) : (
                <>
                  Khi chạy trên <strong>Cloudflare Pages</strong> có gắn <code>BHX_CONFIG_KV</code>, bạn chỉ cần bấm nút lưu 1 lần duy nhất để cả Web lẫn iPhone tự nhận sẵn toàn bộ Key.
                </>
              )}
            </div>

            {kvAvailable && (
              <div className="row-stack" style={{ gap: 6 }}>
                <div style={{ position: 'relative', flex: 1, display: 'flex', alignItems: 'center' }}>
                  <input
                    className="input mono"
                    type={showSyncPin ? 'text' : 'password'}
                    style={{ width: '100%', paddingRight: 34 }}
                    placeholder="Nhập mã PIN đồng bộ Cloudflare..."
                    value={pinInput}
                    onChange={(e) => setPinInput(e.target.value)}
                    onKeyDown={(e) => {
                      if (e.key === 'Enter' && pinInput.trim()) {
                        void unlockCloudflareKV(pinInput)
                      }
                    }}
                  />
                  <button
                    type="button"
                    aria-label="Hiện hoặc ẩn mã PIN"
                    onClick={() => setShowSyncPin((v) => !v)}
                    style={{
                      position: 'absolute',
                      right: 8,
                      background: 'none',
                      border: 'none',
                      color: 'var(--muted)',
                      cursor: 'pointer',
                      padding: 2,
                      display: 'inline-flex',
                    }}
                  >
                    {showSyncPin ? <EyeOff size={14} /> : <Eye size={14} />}
                  </button>
                </div>
                <button
                  className={kvLocked ? 'btn btn-primary' : 'btn btn-sm'}
                  disabled={isSavingKv || !pinInput.trim()}
                  onClick={() => void unlockCloudflareKV(pinInput)}
                >
                  {isSavingKv ? <Loader2 size={14} className="spin" /> : <KeyRound size={14} />}
                  {kvLocked ? 'Mở khóa & Tải Key' : 'Đổi / Tải lại bằng PIN'}
                </button>
              </div>
            )}

            <div className="row-stack">
              <button
                className="btn btn-primary"
                disabled={!kvAvailable || kvLocked || isSavingKv}
                onClick={() => void saveConfigToCloudflareKV()}
              >
                {isSavingKv ? <Loader2 size={14} className="spin" /> : <Cloud size={14} />}
                Lưu toàn bộ Key &amp; Mẫu Zalo lên Cloudflare
              </button>
              {kvAvailable && !kvLocked && kvSavedAt && (
                <button
                  className="btn btn-sm btn-danger"
                  disabled={isSavingKv}
                  onClick={() => {
                    if (window.confirm('Xóa toàn bộ Key đang lưu trên Cloudflare KV? (Dữ liệu đơn hàng trên Supabase không bị ảnh hưởng)')) {
                      void clearCloudflareKV()
                    }
                  }}
                >
                  <Trash2 size={13} /> Xóa bản lưu KV
                </button>
              )}
            </div>
          </div>

          {/* Secondary: 1-Touch Magic Link & Code Web <-> iPhone */}
          <div
            className="col-stack"
            style={{
              padding: 14,
              borderRadius: 12,
              background: 'var(--bg)',
              border: '1px solid var(--border)',
              gap: 10,
            }}
          >
            <div style={{ fontWeight: 800, fontSize: 13.5 }}>
              Xuất / Nhập nhanh bằng mã BHXCFG (Web ↔ iPhone)
            </div>
            <div className="field-hint">
              Bấm <strong>Copy mã nén (BHXCFG2)</strong> hoặc <strong>Copy Link Riêng</strong> gửi qua Zalo sang iPhone rồi vào app iPhone → <em>Dán mã BHXCFG / Link từ Web</em>. Ngược lại có thể dán mã từ iPhone vào ô dưới.
            </div>

            <div className="row-stack">
              <button className="btn btn-sm" onClick={() => void handleCopyMagicLink()}>
                <Link2 size={13} /> Copy Link Riêng
              </button>
              <button className="btn btn-sm" onClick={() => void handleCopyTransferCode()}>
                <Copy size={13} /> Copy mã sang iPhone (BHXCFG2)
              </button>
            </div>

            <div className="row-stack" style={{ gap: 6 }}>
              <input
                className="input mono"
                style={{ flex: 1 }}
                placeholder="Dán mã BHXCFG1/2:... hoặc Link từ iPhone vào đây"
                value={transferCodeInput}
                onChange={(e) => setTransferCodeInput(e.target.value)}
              />
              <button
                className="btn"
                disabled={importingTransfer || !transferCodeInput.trim()}
                onClick={() => void handleApplyTransferCode()}
              >
                {importingTransfer ? <Loader2 size={14} className="spin" /> : <Check size={14} />}
                Nạp ngay
              </button>
            </div>
          </div>
        </div>
      </div>

      {/* 1. SUPABASE 2-WAY SYNC */}
      <div className="card col-stack" style={{ gap: 14 }}>
        <div className="card-header" style={{ marginBottom: 0 }}>
          <div>
            <h3 className="card-title">
              <Cloud size={17} color="var(--brand)" /> 1. Đồng bộ Supabase 2 chiều (iPhone ↔ Laptop)
            </h3>
            <div className="card-subtitle">
              Nhập đúng Supabase Project URL &amp; Publishable Key đang dùng trên app iPhone · Chờ đồng bộ:{' '}
              <strong className="mono">{pendingSyncCount}</strong>
              {settings.lastSyncDate ? ` · Lần cuối: ${shortDateTimeVN(settings.lastSyncDate)}` : ''}
            </div>
          </div>
          <button className="btn btn-sm" onClick={handleCopySql}>
            <Copy size={13} /> Copy SQL Schema
          </button>
        </div>

        <div className="grid-2">
          <div className="field">
            <label className="field-label">Supabase Project URL</label>
            <input
              className="input mono"
              placeholder="https://xxxxxxxxxxxx.supabase.co"
              value={settings.supabaseUrl}
              onChange={(e) => updateSettings({ supabaseUrl: e.target.value })}
              onBlur={() => {
                const n = normalizeSupabaseUrl(settings.supabaseUrl)
                if (n && n !== settings.supabaseUrl) updateSettings({ supabaseUrl: n })
              }}
            />
          </div>
          <div className="field">
            <label className="field-label">Publishable Key (sb_publishable_... hoặc Anon JWT eyJ...)</label>
            <div className="row-stack" style={{ gap: 6 }}>
              <input
                type={showSupaKey ? 'text' : 'password'}
                className="input mono"
                style={{ flex: 1 }}
                placeholder="sb_publishable_... hoặc eyJhbGci..."
                value={settings.supabaseAnonKey}
                onChange={(e) => updateSettings({ supabaseAnonKey: e.target.value })}
                onBlur={() => {
                  const k = cleanSupabaseKey(settings.supabaseAnonKey)
                  if (k !== settings.supabaseAnonKey) updateSettings({ supabaseAnonKey: k })
                }}
              />
              <button
                className="btn btn-icon"
                type="button"
                onClick={() => setShowSupaKey((v) => !v)}
                title="Hiện/Ẩn Key"
              >
                {showSupaKey ? <EyeOff size={15} /> : <Eye size={15} />}
              </button>
            </div>
          </div>
        </div>

        <div className="row-stack">
          <button className="btn" disabled={testingSupa} onClick={handleTestSupabase}>
            {testingSupa ? <Loader2 size={14} className="spin" /> : <Check size={14} />}
            Kiểm tra kết nối
          </button>
          <button className="btn btn-primary" disabled={isSyncing} onClick={() => void syncTwoWay()}>
            {isSyncing ? <Loader2 size={14} className="spin" /> : <RefreshCw size={14} />}
            Đồng bộ 2 chiều ngay
          </button>
          <button className="btn" disabled={isSyncing} onClick={() => void pullFromCloud()}>
            <Download size={14} /> Kéo sạch từ iPhone / Cloud
          </button>
          <button className="btn" disabled={isSyncing} onClick={() => void pushToCloud(false)}>
            <Upload size={14} /> Đẩy thay đổi lên Cloud
          </button>
        </div>

        {supaStatus && (
          <div
            role="alert"
            style={{
              padding: '10px 14px',
              borderRadius: 10,
              fontSize: 13,
              fontWeight: 600,
              background: supaStatus.ok ? 'var(--brand-soft)' : 'var(--red-soft)',
              border: `1px solid ${supaStatus.ok ? 'var(--brand-border)' : 'var(--red-border)'}`,
              color: supaStatus.ok ? 'var(--brand)' : 'var(--red)',
            }}
          >
            {supaStatus.message}
          </div>
        )}
      </div>

      {/* 2. MULTI AI API KEYS (GEMINI / OPENROUTER / GROQ / CHATGPT) */}
      <div className="card col-stack" style={{ gap: 14 }}>
        <div className="card-header" style={{ marginBottom: 0 }}>
          <div>
            <h3 className="card-title">
              <KeyRound size={17} color="var(--brand)" /> 2. Multi AI API Key — Gemini · OpenRouter · Groq · ChatGPT
            </h3>
            <div className="card-subtitle">
              Hỗ trợ cả <strong>Gemini miễn phí</strong> (<code>AIza...</code>), <strong>OpenRouter miễn phí</strong> (<code>sk-or-v1-...</code>), <strong>Groq miễn phí</strong> (<code>gsk_...</code>) và <strong>ChatGPT</strong> (<code>sk-...</code>). Xoay vòng đều 100%, lỗi 1 Key tự nhảy cứu đơn!
            </div>
          </div>
        </div>

        <div
          className="col-stack"
          style={{ padding: 12, borderRadius: 12, background: 'var(--bg)', border: '1px solid var(--border)', gap: 10 }}
        >
          <div style={{ display: 'grid', gridTemplateColumns: '180px 1fr 260px auto', gap: 8 }}>
            <input
              className="input"
              placeholder="Tên (Gmail 1, OpenRouter...)"
              value={kName}
              onChange={(e) => setKName(e.target.value)}
            />
            <input
              type="password"
              className="input mono"
              placeholder="Dán Key (AIza... / sk-or-v1-... / gsk_... / sk-...)"
              value={kKey}
              onChange={(e) => handleKeyInputChange(e.target.value)}
            />
            <select className="select" value={kModel} onChange={(e) => setKModel(e.target.value)}>
              {GEMINI_MODEL_OPTIONS.map((m) => (
                <option key={m.id} value={m.id}>
                  {m.label}
                </option>
              ))}
            </select>
            <button className="btn btn-primary" onClick={handleAddGeminiKey}>
              <Plus size={14} /> Thêm Key
            </button>
          </div>
        </div>

        {settings.geminiKeyEntries.length === 0 ? (
          <div className="field-hint">
            Chưa có AI API Key nào. Bạn có thể thêm Key miễn phí từ Gemini (<code>AIza...</code>), OpenRouter (<code>sk-or-v1-...</code>) hoặc Groq (<code>gsk_...</code>).
          </div>
        ) : (
          <div className="col-stack" style={{ gap: 8 }}>
            {settings.geminiKeyEntries.map((entry) => {
              const provider = detectAIProvider(entry.apiKey, entry.model)
              const badgeCls =
                provider === 'openrouter'
                  ? 'purple'
                  : provider === 'groq'
                    ? 'amber'
                    : provider === 'openai'
                      ? 'emerald'
                      : 'blue'
              return (
                <div
                  key={entry.id}
                  className="row-stack"
                  style={{
                    justifyContent: 'space-between',
                    padding: '10px 12px',
                    borderRadius: 10,
                    border: '1px solid var(--border)',
                    background: 'var(--bg)',
                  }}
                >
                  <div className="row-stack">
                    <input
                      type="checkbox"
                      checked={entry.isEnabled}
                      onChange={() => toggleGeminiKey(entry.id)}
                    />
                    <div>
                      <span className={`badge ${badgeCls}`} style={{ marginRight: 6 }}>
                        {providerDisplayLabel(provider)}
                      </span>
                      <strong>{entry.name}</strong>{' '}
                      <span className="badge neutral mono">{resolveEffectiveModel(entry)}</span>
                      <div className="mono field-hint">
                        {entry.apiKey.slice(0, 8)}••••••••{entry.apiKey.slice(-4)}
                      </div>
                    </div>
                  </div>
                  <div className="row-stack">
                    <button
                      className="btn btn-sm"
                      disabled={testingKeyId === entry.id}
                      onClick={() => void handleTestKey(entry)}
                    >
                      {testingKeyId === entry.id ? <Loader2 size={13} className="spin" /> : 'Test Key'}
                    </button>
                    <button className="btn btn-sm btn-danger" onClick={() => deleteGeminiKey(entry.id)}>
                      <Trash2 size={13} />
                    </button>
                  </div>
                </div>
              )
            })}
          </div>
        )}
      </div>

      {/* 3. CUSTOM FORMULA ZALO TEMPLATES */}
      <div ref={zaloSectionRef} className="card col-stack" style={{ gap: 14 }}>
        <div className="card-header" style={{ marginBottom: 0 }}>
          <div>
            <h3 className="card-title">
              <MessageSquareText size={17} color="var(--brand)" /> 3. Mẫu tin nhắn Zalo công thức (Tự nhập &amp; chỉnh sửa)
            </h3>
            <div className="card-subtitle">
              Không fix cứng trong code — tự do soạn mẫu và chèn công thức như <code>{'{ten}'}</code>,{' '}
              <code>{'{tien}'}</code>, <code>{'{dia_chi}'}</code>...
            </div>
          </div>
          <div className="row-stack">
            <button className="btn btn-sm" onClick={resetZaloTemplates}>
              <RotateCcw size={13} /> Khôi phục mặc định
            </button>
            <button
              className="btn btn-sm btn-primary"
              onClick={() =>
                setEditingTpl({
                  id: createUUID(),
                  title: '',
                  category: 'custom',
                  body: 'Chào {ten}, em bên Bách Hóa Xanh ',
                })
              }
            >
              <Plus size={13} /> Thêm mẫu mới
            </button>
          </div>
        </div>

        {/* Inline Template Editor */}
        {editingTpl && (
          <div
            className="col-stack"
            style={{
              padding: 16,
              borderRadius: 14,
              border: '1px solid var(--brand-border)',
              background: 'var(--brand-soft)',
              gap: 12,
            }}
          >
            <div className="grid-2">
              <div className="field">
                <label className="field-label">Tên mẫu hiển thị *</label>
                <input
                  className="input"
                  placeholder="VD: Báo giao hàng mưa gió"
                  value={editingTpl.title}
                  onChange={(e) => setEditingTpl({ ...editingTpl, title: e.target.value })}
                />
              </div>
              <div className="field">
                <label className="field-label">Phân nhóm mẫu</label>
                <select
                  className="select"
                  value={editingTpl.category}
                  onChange={(e) =>
                    setEditingTpl({ ...editingTpl, category: e.target.value as ZaloTemplateCategory })
                  }
                >
                  <option value="arriving">Báo sắp giao</option>
                  <option value="paid_online">Đơn đã CK (0đ)</option>
                  <option value="no_answer">Không nghe máy</option>
                  <option value="debt_reminder">Nhắc tiền thiếu</option>
                  <option value="sales_offer">Chào / Báo hàng</option>
                  <option value="custom">Tự tạo</option>
                </select>
              </div>
            </div>

            <div className="field">
              <label className="field-label">Bấm vào thẻ công thức để chèn nhanh vào nội dung</label>
              <div className="row-stack">
                {ZALO_FORMULA_TOKENS.map((t) => (
                  <button
                    key={t.token}
                    type="button"
                    className="token-chip"
                    onClick={() => insertTokenIntoTemplate(t.token)}
                    title={`Ví dụ: ${t.sample}`}
                  >
                    {t.token} <span style={{ fontFamily: 'var(--font-sans)', fontWeight: 500 }}>({t.label})</span>
                  </button>
                ))}
              </div>
            </div>

            <div className="field">
              <label className="field-label">Nội dung mẫu công thức *</label>
              <textarea
                ref={tplTextareaRef}
                className="textarea"
                rows={4}
                value={editingTpl.body}
                onChange={(e) => setEditingTpl({ ...editingTpl, body: e.target.value })}
              />
            </div>

            <div
              style={{
                padding: '10px 14px',
                borderRadius: 10,
                background: 'var(--surface)',
                border: '1px solid var(--border)',
              }}
            >
              <div className="field-hint" style={{ marginBottom: 4 }}>
                Xem trước với dữ liệu mẫu:
              </div>
              <div style={{ fontSize: 13.5, fontWeight: 500 }}>{samplePreviewZaloBody(editingTpl.body)}</div>
            </div>

            <div className="row-stack" style={{ justifyContent: 'flex-end' }}>
              <button className="btn" onClick={() => setEditingTpl(null)}>
                Hủy
              </button>
              <button className="btn btn-primary" onClick={handleSaveTemplate}>
                <Check size={14} /> Lưu mẫu Zalo
              </button>
            </div>
          </div>
        )}

        <div className="col-stack" style={{ gap: 8 }}>
          {settings.zaloTemplates.map((tpl, idx) => {
            const meta = zaloCategoryMeta(tpl.category)
            return (
              <div
                key={tpl.id}
                style={{
                  padding: '12px 14px',
                  borderRadius: 12,
                  border: '1px solid var(--border)',
                  background: 'var(--bg)',
                }}
              >
                <div className="row-stack" style={{ justifyContent: 'space-between' }}>
                  <div className="row-stack">
                    <strong>{tpl.title}</strong>
                    <span className={`badge ${meta.tone}`}>{meta.label}</span>
                  </div>
                  <div className="row-stack" style={{ gap: 5 }}>
                    <button
                      className="btn btn-icon btn-sm"
                      disabled={idx === 0}
                      onClick={() => moveZaloTemplate(tpl.id, -1)}
                      title="Đẩy lên"
                    >
                      <ArrowUp size={13} />
                    </button>
                    <button
                      className="btn btn-icon btn-sm"
                      disabled={idx === settings.zaloTemplates.length - 1}
                      onClick={() => moveZaloTemplate(tpl.id, 1)}
                      title="Đẩy xuống"
                    >
                      <ArrowDown size={13} />
                    </button>
                    <button className="btn btn-sm" onClick={() => setEditingTpl(tpl)}>
                      Sửa
                    </button>
                    <button className="btn btn-sm btn-danger" onClick={() => deleteZaloTemplate(tpl.id)}>
                      <Trash2 size={13} />
                    </button>
                  </div>
                </div>
                <div className="field-hint" style={{ marginTop: 6, color: 'var(--text-secondary)' }}>
                  {tpl.body}
                </div>
              </div>
            )
          })}
        </div>
      </div>

      {/* 4. BACKUP JSON (iPhone <-> Laptop) & PREFERENCES */}
      <div className="grid-2" style={{ alignItems: 'start' }}>
        <div className="card col-stack" style={{ gap: 14 }}>
          <h3 className="card-title">
            <Database size={16} color="var(--brand)" /> 4. Đồng bộ File JSON từ iPhone (Offline)
          </h3>
          <div className="field-hint">
            Tương thích 100% file <code>bhx_shipper_v4_backup_*.json</code> xuất từ mục Cài đặt trên app iPhone. Không cần internet vẫn chuyển toàn bộ đơn, khách, thu ngân, hẹn hàng sang Laptop!
          </div>
          <div className="row-stack">
            <label className="btn btn-primary" style={{ cursor: 'pointer' }}>
              <Upload size={14} /> Nhập file Backup iPhone (.json)
              <input type="file" accept=".json,application/json" hidden onChange={handleImportJson} />
            </label>
            <button className="btn" onClick={exportIPhoneBackupJSON}>
              <Download size={14} /> Xuất file Backup JSON
            </button>
          </div>

          <div className="divider" />

          <div className="row-stack" style={{ justifyContent: 'space-between' }}>
            <div>
              <div style={{ fontWeight: 700, fontSize: 13 }}>Giao diện Sáng / Tối</div>
              <div className="field-hint">Đang dùng: {settings.theme === 'dark' ? 'Chế độ tối (Dark)' : 'Chế độ sáng (Light)'}</div>
            </div>
            <button className="btn" onClick={toggleTheme}>
              {settings.theme === 'dark' ? <Sun size={14} /> : <Moon size={14} />}
              Đổi giao diện
            </button>
          </div>

          <div className="divider" />

          <div className="row-stack">
            <button className="btn btn-sm" onClick={loadSampleData}>
              Nạp dữ liệu mẫu dùng thử
            </button>
            <button
              className="btn btn-sm btn-danger"
              onClick={() => {
                if (
                  window.confirm(
                    'Xóa toàn bộ dữ liệu trên trình duyệt này? (Không ảnh hưởng dữ liệu đã lưu trên Supabase Cloud).'
                  )
                ) {
                  clearAllLocalData()
                }
              }}
            >
              <Trash2 size={13} /> Xóa sạch dữ liệu cục bộ
            </button>
          </div>
        </div>

        {/* 5. CASHIERS & SHIFT TARGETS */}
        <div className="card col-stack" style={{ gap: 14 }}>
          <h3 className="card-title">
            <Wallet size={16} color="var(--brand)" /> 5. Thu ngân &amp; Mục tiêu ca giao hàng
          </h3>

          <div className="grid-2" style={{ gap: 10 }}>
            <div className="field">
              <label className="field-label">Mục tiêu đơn / ngày</label>
              <input
                type="number"
                className="input mono"
                value={settings.dailyOrderGoal}
                onChange={(e) =>
                  updateSettings({ dailyOrderGoal: Math.max(1, Math.round(Number(e.target.value) || 25)) })
                }
              />
            </div>
            <div className="field">
              <label className="field-label">Thưởng dự kiến / đơn (VNĐ)</label>
              <input
                type="number"
                className="input mono"
                step={500}
                value={settings.estimatedBonusPerOrder}
                onChange={(e) =>
                  updateSettings({ estimatedBonusPerOrder: Math.max(0, Math.round(Number(e.target.value) || 0)) })
                }
              />
            </div>
          </div>

          <div className="divider" />

          <div className="field">
            <label className="field-label">Danh sách Thu ngân / Két tiền ({db.cashiers.length})</label>
            <div className="row-stack">
              <input
                className="input"
                style={{ flex: 1 }}
                placeholder="VD: Chị Lan (Ca chiều)..."
                value={newCashier}
                onChange={(e) => setNewCashier(e.target.value)}
                onKeyDown={(e) => {
                  if (e.key === 'Enter' && newCashier.trim()) {
                    addCashier(newCashier)
                    setNewCashier('')
                  }
                }}
              />
              <button
                className="btn btn-primary"
                onClick={() => {
                  if (newCashier.trim()) {
                    addCashier(newCashier)
                    setNewCashier('')
                  }
                }}
              >
                <Plus size={14} /> Thêm
              </button>
            </div>
          </div>

          {(() => {
            const activeCashiers = db.cashiers.filter((c) => c.isSafeDeposit || c.isActive !== false)
            const archivedCashiers = db.cashiers.filter((c) => !c.isSafeDeposit && c.isActive === false)
            const batchCountById = new Map<string, number>()
            for (const b of db.handoverBatches) {
              batchCountById.set(b.cashierId, (batchCountById.get(b.cashierId) ?? 0) + 1)
            }

            return (
              <div className="col-stack" style={{ gap: 10 }}>
                <div className="field-hint">
                  Khi có thu ngân bị cắt / nghỉ việc, bấm <strong>Nghỉ việc</strong> để ẩn khỏi bảng Nộp tiền (tránh bấm nhầm) mà <strong>giữ nguyên 100% lịch sử nộp tiền cũ</strong>. Sau đó thêm thu ngân mới ở ô trên.
                </div>

                <div className="col-stack" style={{ gap: 6 }}>
                  <div style={{ fontSize: 12, fontWeight: 700, color: 'var(--brand)' }}>
                    Đang làm việc ({activeCashiers.length})
                  </div>
                  {activeCashiers.map((c) => {
                    const batches = batchCountById.get(c.id) ?? 0
                    return (
                      <div
                        key={c.id}
                        className="row-stack"
                        style={{
                          justifyContent: 'space-between',
                          padding: '8px 11px',
                          borderRadius: 9,
                          background: 'var(--bg)',
                          border: '1px solid var(--border)',
                        }}
                      >
                        <div className="row-stack" style={{ gap: 8 }}>
                          <strong>{c.name}</strong>
                          {c.isSafeDeposit && <span className="badge emerald">Mặc định</span>}
                          {batches > 0 && <span className="badge">{batches} đợt</span>}
                        </div>
                        {c.id !== SAFE_DEPOSIT_CASHIER_ID && (
                          <div className="row-stack" style={{ gap: 6 }}>
                            <button
                              className="btn btn-sm"
                              style={{ color: '#f59e0b', borderColor: 'rgba(245, 158, 11, 0.45)' }}
                              onClick={() => toggleCashierActive(c.id, false)}
                              title="Ẩn khỏi bảng chọn Nộp tiền nhưng giữ nguyên 100% lịch sử nộp cũ"
                            >
                              Nghỉ việc
                            </button>
                            {batches === 0 && (
                              <button className="btn btn-sm btn-danger" onClick={() => deleteCashier(c.id)} title="Xóa thu ngân (chưa có đợt nộp nào)">
                                <Trash2 size={13} />
                              </button>
                            )}
                          </div>
                        )}
                      </div>
                    )
                  })}
                </div>

                {archivedCashiers.length > 0 && (
                  <div className="col-stack" style={{ gap: 6 }}>
                    <div style={{ fontSize: 12, fontWeight: 700, color: 'var(--muted)' }}>
                      Đã nghỉ — Lưu lịch sử đối soát ({archivedCashiers.length})
                    </div>
                    {archivedCashiers.map((c) => {
                      const batches = batchCountById.get(c.id) ?? 0
                      return (
                        <div
                          key={c.id}
                          className="row-stack"
                          style={{
                            justifyContent: 'space-between',
                            padding: '8px 11px',
                            borderRadius: 9,
                            background: 'var(--bg)',
                            border: '1px dashed var(--border)',
                            opacity: 0.82,
                          }}
                        >
                          <div className="row-stack" style={{ gap: 8 }}>
                            <span style={{ color: 'var(--muted)', fontWeight: 600 }}>{c.name}</span>
                            <span className="badge amber">Đã nghỉ</span>
                            {batches > 0 && <span className="badge">{batches} đợt cũ</span>}
                          </div>
                          <div className="row-stack" style={{ gap: 6 }}>
                            <button
                              className="btn btn-sm"
                              style={{ color: 'var(--brand)', borderColor: 'var(--brand-border)' }}
                              onClick={() => toggleCashierActive(c.id, true)}
                            >
                              <RotateCcw size={12} /> Làm lại
                            </button>
                            {batches === 0 && (
                              <button className="btn btn-sm btn-danger" onClick={() => deleteCashier(c.id)} title="Xóa thu ngân">
                                <Trash2 size={13} />
                              </button>
                            )}
                          </div>
                        </div>
                      )
                    })}
                  </div>
                )}
              </div>
            )
          })()}
        </div>
      </div>

      {/* 6. APP-WIDE DIAGNOSTIC ERROR LOGS & EXPORT */}
      <div ref={logsSectionRef} className="card col-stack" style={{ gap: 14 }}>
        <div className="card-header" style={{ marginBottom: 0 }}>
          <div style={{ display: 'flex', alignItems: 'center', gap: 11 }}>
            <span className="icon-badge amber">
              <FileText size={17} />
            </span>
            <div>
              <h3 className="card-title">
                6. Nhật ký lỗi hệ thống (Toàn phần mềm — Xuất Log kiểm tra)
              </h3>
              <div className="card-subtitle">
                Tự động ghi lại MỌI lỗi trong phần mềm (AI Gemini/ChatGPT, Mạng, Đồng bộ Cloud/KV, Backup/JSON, Lỗi giao diện &amp; Crash). Mọi API Key đều được TỰ ĐỘNG CHE AN TOÀN khi lưu &amp; xuất.
              </div>
            </div>
          </div>
          <div className="row-stack">
            <span className={`badge ${errorOnlyCount > 0 ? 'red' : 'emerald'}`}>
              {errorOnlyCount} lỗi · {warnOnlyCount} cảnh báo · {errorLogs.length} tổng
            </span>
          </div>
        </div>

        <div className="row-stack" style={{ justifyContent: 'space-between', flexWrap: 'wrap', gap: 8 }}>
          <div className="row-stack" style={{ gap: 6, flexWrap: 'wrap' }}>
            {(['ALL', 'ERROR', 'WARN'] as const).map((lv) => (
              <button
                key={lv}
                type="button"
                className={`btn btn-sm ${logLevelFilter === lv ? 'btn-primary' : ''}`}
                onClick={() => setLogLevelFilter(lv)}
              >
                {lv === 'ALL'
                  ? `Tất cả (${errorLogs.length})`
                  : lv === 'ERROR'
                    ? `Chỉ Lỗi (${errorOnlyCount})`
                    : `Cảnh báo (${warnOnlyCount})`}
              </button>
            ))}

            <select
              className="select"
              style={{ width: 155, padding: '6px 10px', fontSize: 12.5 }}
              value={logCatFilter}
              onChange={(e) => setLogCatFilter(e.target.value as 'ALL' | WebLogCategory)}
            >
              <option value="ALL">Mọi phân hệ</option>
              <option value="AI">AI (Gemini / ChatGPT)</option>
              <option value="SYNC">Đồng bộ Cloud / KV</option>
              <option value="NETWORK">Mạng</option>
              <option value="BACKUP">Sao lưu / Nhập xuất</option>
              <option value="UI">Giao diện / Nghiệp vụ</option>
              <option value="SYSTEM">Hệ thống / Crash</option>
            </select>
          </div>

          <div className="row-stack" style={{ gap: 6, flexWrap: 'wrap' }}>
            <button type="button" className="btn btn-sm btn-primary" onClick={() => void handleCopyDiagnosticLogs()}>
              <Copy size={13} /> Copy toàn bộ Log
            </button>
            <button type="button" className="btn btn-sm" onClick={handleDownloadDiagnosticLogs}>
              <Download size={13} /> Xuất file .txt
            </button>
            {errorLogs.length > 0 && (
              <button
                type="button"
                className="btn btn-sm btn-danger"
                onClick={() => {
                  if (window.confirm('Xóa sạch toàn bộ nhật ký lỗi trên trình duyệt này?')) {
                    clearErrorLogs()
                    notify('Đã xóa sạch nhật ký lỗi.', 'info')
                  }
                }}
              >
                <Trash2 size={13} /> Xóa Log
              </button>
            )}
          </div>
        </div>

        {filteredErrorLogs.length === 0 ? (
          <div
            style={{
              padding: '20px 14px',
              borderRadius: 12,
              border: '1px dashed var(--border)',
              background: 'var(--bg)',
              textAlign: 'center',
              color: 'var(--muted)',
              fontSize: 13,
            }}
          >
            Không có lỗi nào trong mục đang lọc. Khi có lỗi bất kỳ trong app, hệ thống sẽ tự ghi chi tiết tại đây để bạn copy hoặc xuất file gửi kiểm tra!
          </div>
        ) : (
          <div className="col-stack" style={{ gap: 8, maxHeight: 420, overflowY: 'auto', paddingRight: 4 }}>
            {filteredErrorLogs.slice(0, 80).map((entry) => {
              const isOpen = Boolean(expandedLogIds[entry.id])
              return (
                <div
                  key={entry.id}
                  style={{
                    padding: '10px 12px',
                    borderRadius: 10,
                    border: `1px solid ${entry.level === 'ERROR' ? 'var(--red-border)' : 'var(--border)'}`,
                    background: 'var(--bg)',
                  }}
                >
                  <button
                    type="button"
                    onClick={() => setExpandedLogIds((prev) => ({ ...prev, [entry.id]: !prev[entry.id] }))}
                    style={{
                      width: '100%',
                      background: 'transparent',
                      border: 'none',
                      padding: 0,
                      textAlign: 'left',
                      cursor: 'pointer',
                      color: 'inherit',
                    }}
                  >
                    <div className="row-stack" style={{ justifyContent: 'space-between', marginBottom: 4 }}>
                      <div className="row-stack" style={{ gap: 6, flexWrap: 'wrap' }}>
                        <span className={`badge ${entry.level === 'ERROR' ? 'red' : entry.level === 'WARN' ? 'amber' : 'blue'}`}>
                          {entry.level === 'ERROR' && <AlertTriangle size={11} style={{ marginRight: 3 }} />}
                          {entry.level}
                        </span>
                        <span className="badge neutral mono">{entry.category}</span>
                        {entry.httpStatus ? <span className="badge red mono">HTTP {entry.httpStatus}</span> : null}
                        {typeof entry.durationMs === 'number' ? (
                          <span className="field-hint mono">{entry.durationMs}ms</span>
                        ) : null}
                      </div>
                      <div className="row-stack" style={{ gap: 6 }}>
                        <span className="field-hint mono" style={{ fontSize: 11.5 }}>
                          {shortDateTimeVN(entry.timestamp)}
                        </span>
                        {isOpen ? <ChevronUp size={14} /> : <ChevronDown size={14} />}
                      </div>
                    </div>
                    <div style={{ fontWeight: 700, fontSize: 13.5, lineHeight: 1.4 }}>{entry.message}</div>
                    <div className="field-hint mono" style={{ fontSize: 11.5, marginTop: 2 }}>
                      {entry.source}
                    </div>
                  </button>

                  {isOpen && (
                    <div className="col-stack" style={{ gap: 6, marginTop: 8 }}>
                      {entry.metadata && Object.keys(entry.metadata).length > 0 && (
                        <div
                          className="mono"
                          style={{
                            fontSize: 11.5,
                            padding: '6px 8px',
                            borderRadius: 8,
                            background: 'var(--surface-2)',
                            color: 'var(--muted)',
                            wordBreak: 'break-word',
                          }}
                        >
                          {Object.entries(entry.metadata)
                            .map(([k, v]) => `${k}=${v}`)
                            .join('  •  ')}
                        </div>
                      )}
                      {entry.detail && (
                        <pre
                          className="mono"
                          style={{
                            margin: 0,
                            fontSize: 11.5,
                            padding: '8px 10px',
                            borderRadius: 8,
                            background: 'var(--surface-2)',
                            whiteSpace: 'pre-wrap',
                            wordBreak: 'break-word',
                            maxHeight: 180,
                            overflowY: 'auto',
                          }}
                        >
                          {entry.detail}
                        </pre>
                      )}
                    </div>
                  )}
                </div>
              )
            })}
          </div>
        )}
      </div>

      {/* Thông tin phiên bản ứng dụng */}
      <div className="panel" style={{ padding: '16px 20px' }}>
        <div
          className="row-stack"
          style={{ justifyContent: 'space-between', alignItems: 'center', flexWrap: 'wrap', gap: 12 }}
        >
          <div className="col-stack" style={{ gap: 4 }}>
            <div className="row-stack" style={{ gap: 8, alignItems: 'center' }}>
              <ShieldCheck size={17} style={{ color: 'var(--emerald)' }} />
              <strong style={{ fontSize: 15 }}>Thông tin ứng dụng</strong>
              <span className="badge green mono">v{__APP_VERSION__}</span>
            </div>
            <span className="field-hint">
              BHX Shipper Web Laptop • Đồng bộ mã phiên bản với bản cài đặt iOS (<code>BHXShipper-v{__APP_VERSION__}.ipa</code>)
            </span>
          </div>
          <button
            type="button"
            className="btn ghost"
            onClick={async () => {
              const label = `BHXShipper Web v${__APP_VERSION__}`
              await copyTextReliable(label)
              notify(`Đã sao chép ${label}`)
            }}
          >
            <Copy size={14} /> Sao chép phiên bản
          </button>
        </div>
      </div>
    </div>
  )
}
