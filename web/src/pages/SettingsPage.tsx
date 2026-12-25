import React, { useEffect, useRef, useState } from 'react'
import {
  ArrowDown,
  ArrowUp,
  Check,
  Cloud,
  Copy,
  Database,
  Download,
  Eye,
  EyeOff,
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
import { testGeminiKey } from '../services/geminiService'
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
    kvSavedAt,
    isSavingKv,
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
    deleteCashier,
    exportIPhoneBackupJSON,
    importIPhoneBackupJSON,
    loadSampleData,
    clearAllLocalData,
    notify,
  } = useShipperStore()

  const zaloSectionRef = useRef<HTMLDivElement | null>(null)
  const [showSupaKey, setShowSupaKey] = useState(false)
  const [testingSupa, setTestingSupa] = useState(false)
  const [supaStatus, setSupaStatus] = useState<{ ok: boolean; message: string } | null>(null)
  const [transferCodeInput, setTransferCodeInput] = useState('')
  const [importingTransfer, setImportingTransfer] = useState(false)

  // Gemini Key Form
  const [kName, setKName] = useState('')
  const [kKey, setKKey] = useState('')
  const [kModel, setKModel] = useState(GEMINI_MODEL_OPTIONS[0].id)
  const [testingKeyId, setTestingKeyId] = useState<string | null>(null)

  // Zalo Template Editor State
  const [editingTpl, setEditingTpl] = useState<ZaloQuickTemplate | null>(null)
  const tplTextareaRef = useRef<HTMLTextAreaElement | null>(null)

  // Cashier Form
  const [newCashier, setNewCashier] = useState('')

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

  const handleAddGeminiKey = () => {
    if (!kKey.trim()) {
      notify('Vui lòng dán Gemini API Key.', 'warning')
      return
    }
    const entry: GeminiAPIKeyEntry = {
      id: createUUID(),
      name: kName.trim() || `Key #${settings.geminiKeyEntries.length + 1}`,
      apiKey: kKey.replace(/[\s"'`]+/g, ''),
      model: kModel,
      isEnabled: true,
    }
    saveGeminiKey(entry)
    setKName('')
    setKKey('')
    notify(`Đã thêm ${entry.name}!`, 'success')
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
            <div className="banner-sub">Tùy biến hiệu ứng Cực Quang Hologram, cấu hình Cloudflare KV, Supabase, Gemini &amp; Mẫu Zalo</div>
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
            <span className="banner-metric-label">Gemini Keys</span>
            <span className="banner-metric-val" style={{ color: '#67e8f9' }}>
              {settings.geminiKeyEntries.filter((k) => k.isEnabled).length} bật
            </span>
          </div>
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
            <span className="badge emerald">
              {kvSavedAt
                ? `Cloudflare KV đang bật · Lưu lúc ${shortDateTimeVN(kvSavedAt)}`
                : 'Cloudflare KV đã sẵn sàng'}
            </span>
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
              background: kvAvailable ? 'var(--brand-soft)' : 'var(--bg)',
              border: `1px solid ${kvAvailable ? 'var(--brand-border)' : 'var(--border)'}`,
              gap: 10,
            }}
          >
            <div style={{ fontWeight: 800, fontSize: 13.5, color: kvAvailable ? 'var(--brand)' : 'var(--text)' }}>
              Đồng bộ tự động mọi máy qua Cloudflare KV (Khuyên dùng)
            </div>
            <div className="field-hint">
              {kvAvailable ? (
                <>
                  Mọi thay đổi <strong>Supabase, Gemini Key, Mẫu Zalo</strong> sẽ được lưu thẳng vào kho KV riêng trên tài khoản Cloudflare của bạn. Sang máy tính khác mở đúng link web là <strong>tự có hết Key &amp; tự kéo đơn từ iPhone</strong> — không đăng nhập, không nhập lại!
                </>
              ) : (
                <>
                  Khi chạy trên <strong>Cloudflare Pages</strong> có gắn <code>BHX_CONFIG_KV</code>, bạn chỉ cần bấm nút lưu 1 lần duy nhất để mọi máy mở web đều tự nhận sẵn toàn bộ Key.
                </>
              )}
            </div>
            <div className="row-stack">
              <button
                className="btn btn-primary"
                disabled={!kvAvailable || isSavingKv}
                onClick={() => void saveConfigToCloudflareKV()}
              >
                {isSavingKv ? <Loader2 size={14} className="spin" /> : <Cloud size={14} />}
                Lưu toàn bộ Key &amp; Mẫu Zalo lên Cloudflare
              </button>
              {kvAvailable && kvSavedAt && (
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

          {/* Secondary: 1-Touch Magic Link & Code from iPhone */}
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
              Nạp nhanh từ iPhone / Dự phòng Link 1 chạm
            </div>
            <div className="field-hint">
              Bạn cũng có thể dán mã <code>BHXCFG1/2:...</code> xuất từ iPhone vào đây (hệ thống tự lưu lên Cloudflare KV luôn) hoặc copy Link Riêng làm bản dự phòng trong Zalo.
            </div>

            <div className="row-stack">
              <button className="btn btn-sm" onClick={() => void handleCopyMagicLink()}>
                <Link2 size={13} /> Copy Link Riêng
              </button>
              <button className="btn btn-sm" onClick={() => void handleCopyTransferCode()}>
                <Copy size={13} /> Copy mã nén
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

      {/* 2. MULTI GEMINI API KEYS */}
      <div className="card col-stack" style={{ gap: 14 }}>
        <div className="card-header" style={{ marginBottom: 0 }}>
          <div>
            <h3 className="card-title">
              <KeyRound size={17} color="var(--brand)" /> 2. Multi Gemini API Key (Quét AI hóa đơn)
            </h3>
            <div className="card-subtitle">
              Thêm nhiều Key miễn phí để hệ thống tự xoay vòng, quét 10–20 hóa đơn liên tục không bị giới hạn tốc độ
            </div>
          </div>
        </div>

        <div
          className="col-stack"
          style={{ padding: 12, borderRadius: 12, background: 'var(--bg)', border: '1px solid var(--border)', gap: 10 }}
        >
          <div style={{ display: 'grid', gridTemplateColumns: '180px 1fr 220px auto', gap: 8 }}>
            <input
              className="input"
              placeholder="Tên gợi nhớ (Key 1)"
              value={kName}
              onChange={(e) => setKName(e.target.value)}
            />
            <input
              type="password"
              className="input mono"
              placeholder="Dán Gemini API Key (AQ.Ab8... hoặc AIzaSy...)"
              value={kKey}
              onChange={(e) => setKKey(e.target.value)}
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
          <div className="field-hint">Chưa có Gemini API Key nào. Bạn lấy miễn phí tại Google AI Studio (aistudio.google.com).</div>
        ) : (
          <div className="col-stack" style={{ gap: 8 }}>
            {settings.geminiKeyEntries.map((entry) => (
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
                    <strong>{entry.name}</strong>{' '}
                    <span className="badge neutral mono">{entry.model}</span>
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
            ))}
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

          <div className="col-stack" style={{ gap: 6 }}>
            {db.cashiers.map((c) => (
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
                <div className="row-stack">
                  <strong>{c.name}</strong>
                  {c.isSafeDeposit && <span className="badge emerald">Mặc định</span>}
                </div>
                {c.id !== SAFE_DEPOSIT_CASHIER_ID && (
                  <button className="btn btn-sm btn-danger" onClick={() => deleteCashier(c.id)}>
                    <Trash2 size={13} />
                  </button>
                )}
              </div>
            ))}
          </div>
        </div>
      </div>
    </div>
  )
}
