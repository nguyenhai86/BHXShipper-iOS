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
  Loader2,
  MessageSquareText,
  Moon,
  Plus,
  RefreshCw,
  RotateCcw,
  ShieldCheck,
  Sun,
  Trash2,
  Upload,
  Wallet,
} from 'lucide-react'
import { useShipperStore } from '../store/useShipperStore'
import type { GeminiAPIKeyEntry, ZaloQuickTemplate, ZaloTemplateCategory } from '../types/models'
import { GEMINI_MODEL_OPTIONS, SAFE_DEPOSIT_CASHIER_ID, ZALO_FORMULA_TOKENS } from '../types/models'
import { testGeminiKey } from '../services/geminiService'
import { createUUID, samplePreviewZaloBody, shortDateTimeVN, zaloCategoryMeta } from '../utils/format'
import { SUPABASE_SCHEMA_SQL } from '../utils/supabaseSchemaSql'

interface SettingsPageProps {
  focusSection?: string | null
}

export const SettingsPage: React.FC<SettingsPageProps> = ({ focusSection }) => {
  const {
    db,
    settings,
    isSyncing,
    pendingSyncCount,
    updateSettings,
    toggleTheme,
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
    try {
      const res = await testSupabase()
      notify(res.message, res.ok ? 'success' : 'error')
    } finally {
      setTestingSupa(false)
    }
  }

  const handleCopySql = async () => {
    try {
      await navigator.clipboard.writeText(SUPABASE_SCHEMA_SQL)
      notify('Đã sao chép toàn bộ Supabase SQL Schema!', 'success')
    } catch {
      notify('Không thể tự copy SQL.', 'warning')
    }
  }

  const handleAddGeminiKey = () => {
    if (!kKey.trim()) {
      notify('Vui lòng dán Gemini API Key.', 'warning')
      return
    }
    const entry: GeminiAPIKeyEntry = {
      id: createUUID(),
      name: kName.trim() || `Key #${settings.geminiKeyEntries.length + 1}`,
      apiKey: kKey.trim(),
      model: kModel,
      isEnabled: true,
    }
    saveGeminiKey(entry)
    setKName('')
    setKKey('')
    notify(`Đã thêm ${entry.name} vào trình duyệt cục bộ.`, 'success')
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
      {/* Security Notice */}
      <div className="welcome-banner">
        <div className="row-stack" style={{ gap: 12 }}>
          <ShieldCheck size={22} color="var(--brand)" />
          <div>
            <div style={{ fontWeight: 800, color: 'var(--brand)' }}>
              An toàn bảo mật — Không lưu cứng Key trong mã nguồn
            </div>
            <div style={{ fontSize: 13, color: 'var(--text-secondary)' }}>
              Mọi khóa Supabase và Gemini API Key bạn nhập dưới đây chỉ được lưu trong <code>localStorage</code> trên chính trình duyệt máy tính của bạn, không gửi đi bất kỳ server trung gian nào.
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
              placeholder="Dán AIzaSy... Gemini API Key"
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
