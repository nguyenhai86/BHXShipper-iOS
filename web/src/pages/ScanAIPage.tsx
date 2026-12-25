import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import {
  AlertTriangle,
  Check,
  CheckCircle2,
  ClipboardPaste,
  CloudUpload,
  Loader2,
  QrCode,
  ScanLine,
  Settings,
  Trash2,
  Upload,
} from 'lucide-react'
import { useShipperStore } from '../store/useShipperStore'
import type { OrderType, PaymentMethod } from '../domain'
import { analyzeReceiptWithGemini, evaluateOrderMoneyCheck } from '../services/geminiService'
import { uploadImageToSupabaseBucket } from '../services/supabaseSync'
import { preprocessReceiptImage } from '../utils/imagePreprocess'
import { createUUID, formatVND, parseVNDateTimeText, phoneLast4 } from '../utils/format'

interface ScanDraftItem {
  draftId: string
  fileName: string
  previewUrl: string
  imageBlob: Blob
  selected: boolean
  isDuplicateOV: boolean
  qrVerifiedOV: boolean
  isBlurry: boolean
  wasBackgroundTrimmed: boolean
  mathWarning: string | null
  usedModelInfo: string
  matchedCustomerId: string | null
  matchedCustomerName: string | null
  invoiceCode: string
  deliveryCode: string
  deliverySlot: string
  deliveryTimeIso: string
  orderType: OrderType
  paymentMethod: PaymentMethod
  totalAmount: number
  pointsUsed: number
  transferAmount: number
  collectAmount: number
  customerName: string
  customerPhone: string
  customerPhoneLast4: string
  deliveryAddress: string
  summary: string
  note: string
  staffCode: string
}

interface ScanAIPageProps {
  onNavigate: (tab: string) => void
}

export const ScanAIPage: React.FC<ScanAIPageProps> = ({ onNavigate }) => {
  const { db, settings, createOrder, findMatchingCustomer, upsertCustomer, notify } = useShipperStore()

  const [isDragging, setIsDragging] = useState(false)
  const [isProcessing, setIsProcessing] = useState(false)
  const [progress, setProgress] = useState({ done: 0, total: 0 })
  const [drafts, setDrafts] = useState<ScanDraftItem[]>([])
  const [uploadToSupabase, setUploadToSupabase] = useState(true)
  const [autoCreateCustomer, setAutoCreateCustomer] = useState(false)
  const [isSaving, setIsSaving] = useState(false)
  const fileInputRef = useRef<HTMLInputElement | null>(null)

  const activeKeyCount = settings.geminiKeyEntries.filter((k) => k.isEnabled && k.apiKey.trim()).length
  const hasSupabase = Boolean(settings.supabaseUrl.trim() && settings.supabaseAnonKey.trim())

  const existingOVSet = useMemo(
    () =>
      new Set(
        db.orders
          .map((o) => o.invoiceCode.trim().toUpperCase())
          .filter((code) => code.length >= 10)
      ),
    [db.orders]
  )

  const processFiles = useCallback(
    async (files: File[]) => {
      const images = files.filter((f) => f.type.startsWith('image/'))
      if (images.length === 0) {
        notify('Không tìm thấy file ảnh hợp lệ (JPG/PNG/WEBP).', 'warning')
        return
      }
      if (activeKeyCount === 0) {
        notify('Chưa có Gemini API Key. Vui lòng vào Cài đặt thêm API Key trước khi quét!', 'warning')
        return
      }

      setIsProcessing(true)
      setProgress({ done: 0, total: images.length })

      const queue = [...images]
      const concurrency = Math.min(Math.max(3, activeKeyCount * 2), 6, images.length)
      const collected: ScanDraftItem[] = []
      const failedNames: string[] = []
      let skippedDuplicateViaQR = 0
      let completedCount = 0

      const worker = async () => {
        while (queue.length > 0) {
          const file = queue.shift()
          if (!file) break
          try {
            const prep = await preprocessReceiptImage(file)

            // Cấp độ 3: Nếu giải mã QR góc trên-phải thấy mã OV ĐÃ LƯU trong sổ -> chặn trùng ngay, 0 tốn lượt Gemini!
            if (prep.qrVerifiedOV && existingOVSet.has(prep.qrVerifiedOV)) {
              skippedDuplicateViaQR += 1
              collected.push({
                draftId: createUUID(),
                fileName: file.name || 'clipboard.jpg',
                previewUrl: prep.dataUrl,
                imageBlob: prep.cloudBlob,
                selected: false,
                isDuplicateOV: true,
                qrVerifiedOV: true,
                isBlurry: prep.isBlurry,
                wasBackgroundTrimmed: prep.wasBackgroundTrimmed,
                mathWarning: null,
                usedModelInfo: 'QR Local (0 token AI)',
                matchedCustomerId: null,
                matchedCustomerName: null,
                invoiceCode: prep.qrVerifiedOV,
                deliveryCode: '',
                deliverySlot: '',
                deliveryTimeIso: new Date().toISOString(),
                orderType: 'GIAO_HANG',
                paymentMethod: 'TIEN_MAT',
                totalAmount: 0,
                pointsUsed: 0,
                transferAmount: 0,
                collectAmount: 0,
                customerName: '',
                customerPhone: '',
                customerPhoneLast4: '',
                deliveryAddress: '',
                summary: 'Đơn đã có sẵn trong sổ (chặn trùng tức thì bằng mã QR)',
                note: '',
                staffCode: '',
              })
              continue
            }

            const { result, usedKeyName, usedModel } = await analyzeReceiptWithGemini(
              prep.base64,
              settings.geminiKeyEntries,
              prep.qrVerifiedOV
            )
            const items = result.items.length > 0 ? result.items : [{}]
            for (const item of items) {
              const ov = (item.invoice_code || '').trim().toUpperCase()
              const dup = Boolean(ov && existingOVSet.has(ov))
              const matched = findMatchingCustomer(
                item.customer_phone,
                item.customer_phone_last4,
                item.customer_name
              )
              const pm: PaymentMethod =
                item.payment_method === 'CHUYEN_KHOAN_ST' ? 'CHUYEN_KHOAN_ST' : 'TIEN_MAT'

              const lineSum = item.line_items_sum ?? 0
              const totalAmt = item.total_amount ?? 0
              const pts = item.points_used ?? 0
              let mathWarning: string | null = null
              if (lineSum > 0 && totalAmt > 0 && Math.abs(lineSum - totalAmt) > 2000 && Math.abs(Math.abs(lineSum - totalAmt) - pts) > 2000) {
                mathWarning = `Tổng từng món (${formatVND(lineSum)}) lệch Tổng bill (${formatVND(totalAmt)}) — kiểm tra lại`
              }

              collected.push({
                draftId: createUUID(),
                fileName: file.name || 'clipboard.jpg',
                previewUrl: prep.dataUrl,
                imageBlob: prep.cloudBlob,
                selected: !dup,
                isDuplicateOV: dup,
                qrVerifiedOV: Boolean(prep.qrVerifiedOV && ov === prep.qrVerifiedOV),
                isBlurry: prep.isBlurry,
                wasBackgroundTrimmed: prep.wasBackgroundTrimmed,
                mathWarning,
                usedModelInfo: `${usedKeyName} · ${usedModel} (High-Res)`,
                matchedCustomerId: matched?.id ?? null,
                matchedCustomerName: matched?.name ?? null,
                invoiceCode: ov,
                deliveryCode: item.delivery_code || '',
                deliverySlot: item.delivery_slot || '',
                deliveryTimeIso: parseVNDateTimeText(item.delivery_time_text),
                orderType: item.is_store_pickup ? 'NHAN_TAI_SIEU_THI' : 'GIAO_HANG',
                paymentMethod: pm,
                totalAmount: totalAmt,
                pointsUsed: pts,
                transferAmount: item.transfer_amount ?? 0,
                collectAmount: item.collect_amount ?? 0,
                customerName: item.customer_name || matched?.name || '',
                customerPhone: item.customer_phone || matched?.phone || '',
                customerPhoneLast4:
                  matched?.phone
                    ? phoneLast4(matched.phone)
                    : item.customer_phone_last4 || phoneLast4(item.customer_phone || ''),
                deliveryAddress: item.delivery_address || matched?.address || '',
                summary: item.summary || '',
                note: item.note || '',
                staffCode: item.staff_code || '',
              })
            }
          } catch (err) {
            failedNames.push(`${file.name}: ${err instanceof Error ? err.message : String(err)}`)
          } finally {
            completedCount += 1
            setProgress({ done: completedCount, total: images.length })
          }
        }
      }

      await Promise.all(Array.from({ length: concurrency }, () => worker()))

      setDrafts((prev) => [...collected, ...prev])
      setIsProcessing(false)

      if (failedNames.length > 0) {
        notify(`Quét xong ${collected.length} đơn, lỗi ${failedNames.length} ảnh (${failedNames[0]})`, 'warning')
      } else if (skippedDuplicateViaQR > 0) {
        notify(`Quét xong ${collected.length} đơn (đã chặn ${skippedDuplicateViaQR} đơn trùng tức thì qua mã QR — 0 tốn AI)!`, 'success')
      } else {
        notify(`Đã quét thành công ${collected.length} đơn từ ${images.length} ảnh!`, 'success')
      }
    },
    [activeKeyCount, existingOVSet, findMatchingCustomer, notify, settings.geminiKeyEntries]
  )

  // Global Ctrl+V clipboard paste support!
  useEffect(() => {
    const onPaste = (e: ClipboardEvent) => {
      const items = e.clipboardData?.items
      if (!items) return
      const pastedFiles: File[] = []
      for (const item of Array.from(items)) {
        if (item.type.startsWith('image/')) {
          const f = item.getAsFile()
          if (f) pastedFiles.push(f)
        }
      }
      if (pastedFiles.length > 0) {
        e.preventDefault()
        void processFiles(pastedFiles)
      }
    }
    window.addEventListener('paste', onPaste)
    return () => window.removeEventListener('paste', onPaste)
  }, [processFiles])

  const updateDraft = (draftId: string, patch: Partial<ScanDraftItem>) => {
    setDrafts((prev) => prev.map((d) => (d.draftId === draftId ? { ...d, ...patch } : d)))
  }

  const removeDraft = (draftId: string) => {
    setDrafts((prev) => prev.filter((d) => d.draftId !== draftId))
  }

  const handleSaveSelected = async () => {
    const chosen = drafts.filter((d) => d.selected)
    if (chosen.length === 0) {
      notify('Chưa chọn đơn nào để lưu.', 'warning')
      return
    }
    setIsSaving(true)
    let savedCount = 0
    try {
      // Upload song song tối đa 4 ảnh hóa đơn cùng lúc (nhanh gấp ~4 lần khi lưu đợt 8-20 đơn!)
      const uploadedUrls = new Map<string, string | null>()
      if (hasSupabase && uploadToSupabase) {
        const dayPrefix = new Date().toISOString().slice(0, 10)
        const uploadQueue = [...chosen]
        const uploadWorkers = Math.min(4, uploadQueue.length)
        await Promise.all(
          Array.from({ length: uploadWorkers }, async () => {
            while (uploadQueue.length > 0) {
              const item = uploadQueue.shift()
              if (!item) break
              try {
                const path = `${dayPrefix}/${createUUID()}.jpg`
                const url = await uploadImageToSupabaseBucket(
                  { url: settings.supabaseUrl, anonKey: settings.supabaseAnonKey },
                  'receipts',
                  path,
                  item.imageBlob
                )
                uploadedUrls.set(item.draftId, url)
              } catch {
                uploadedUrls.set(item.draftId, null)
              }
            }
          })
        )
      }

      for (const d of chosen) {
        let customerId = d.matchedCustomerId
        let customerPhone: string | null = d.customerPhone.trim() || null

        if (!customerId && autoCreateCustomer && (d.customerName.trim() || d.customerPhone.trim())) {
          const created = upsertCustomer({
            name: d.customerName.trim() || `Khách ${d.customerPhone}`,
            phone: d.customerPhone.trim(),
            address: d.deliveryAddress.trim(),
          })
          customerId = created.id
          customerPhone = created.phone || null
        }

        const cloudImageUrl = uploadedUrls.get(d.draftId) ?? null

        createOrder({
          customerId,
          customerPhone,
          orderType: d.orderType,
          paymentMethod: d.paymentMethod,
          invoiceCode: d.invoiceCode,
          deliveryCode: d.deliveryCode,
          deliverySlot: d.deliverySlot,
          deliveryTime: d.deliveryTimeIso,
          totalAmount: d.totalAmount,
          pointsUsed: d.pointsUsed,
          transferAmount: d.transferAmount,
          collectAmount: d.collectAmount,
          customerNameHint: d.customerName,
          customerPhoneHint: d.customerPhone,
          customerPhoneLast4: d.customerPhoneLast4,
          deliveryAddress: d.deliveryAddress,
          summary: d.summary,
          note: d.note,
          staffCode: d.staffCode,
          cloudImageUrl,
          ocrStatus: 'DONE',
          customerPaid: true,
        })
        savedCount += 1
      }

      const savedIds = new Set(chosen.map((c) => c.draftId))
      setDrafts((prev) => prev.filter((d) => !savedIds.has(d.draftId)))
      notify(`Đã lưu ${savedCount} đơn hàng vào sổ giao hàng!`, 'success')
    } finally {
      setIsSaving(false)
    }
  }

  return (
    <div className="col-stack" style={{ gap: 18 }}>
      {/* Holographic AI Scanner Command Banner */}
      <div className="page-hero-banner banner-teal">
        <div style={{ display: 'flex', alignItems: 'center', gap: 14 }}>
          <div className="banner-orb">
            <ScanLine size={24} />
          </div>
          <div>
            <div className="banner-kicker">Trạm quét AI 5 cấp độ · High-Res + QR 100%</div>
            <h2 className="banner-title">Quét hóa đơn siêu nét hàng loạt</h2>
            <div className="banner-sub">Tự giải mã QR khóa OV, cắt nền tối, trừ điểm VIP &amp; chống treo khi quét 8–20 phiếu</div>
          </div>
        </div>
        <div className="banner-metrics">
          <div className="banner-metric-chip">
            <span className="banner-metric-label">API Key sẵn sàng</span>
            <span className="banner-metric-val" style={{ color: '#6ee7b7' }}>
              {activeKeyCount} key
            </span>
          </div>
          <div className="banner-metric-chip">
            <span className="banner-metric-label">Phiếu chờ lưu</span>
            <span className="banner-metric-val" style={{ color: '#67e8f9' }}>
              {drafts.length} đơn
            </span>
          </div>
        </div>
      </div>

      {activeKeyCount === 0 && (
        <div
          className="welcome-banner"
          style={{ background: 'var(--amber-soft)', borderColor: 'var(--amber-border)' }}
        >
          <div>
            <strong style={{ color: 'var(--amber)' }}>Chưa cấu hình Gemini API Key</strong>
            <div style={{ fontSize: 13, color: 'var(--text-secondary)', marginTop: 2 }}>
              Bản web không lưu cứng API Key để đảm bảo bảo mật. Hãy thêm 1 hoặc nhiều Gemini API Key miễn phí trong Cài đặt để bật quét hóa đơn hàng loạt.
            </div>
          </div>
          <button className="btn btn-primary" onClick={() => onNavigate('settings')}>
            <Settings size={14} /> Thêm Gemini API Key ngay
          </button>
        </div>
      )}

      {/* Cyber HUD Dropzone */}
      <div className="card">
        <div
          className={`scan-dropzone ${isDragging ? 'drag-over' : ''} ${isProcessing ? 'scanning' : ''}`}
          onClick={() => fileInputRef.current?.click()}
          onDragOver={(e) => {
            e.preventDefault()
            setIsDragging(true)
          }}
          onDragLeave={() => setIsDragging(false)}
          onDrop={(e) => {
            e.preventDefault()
            setIsDragging(false)
            void processFiles(Array.from(e.dataTransfer.files))
          }}
        >
          <span className="hud-corner tl" aria-hidden="true" />
          <span className="hud-corner tr" aria-hidden="true" />
          <span className="hud-corner bl" aria-hidden="true" />
          <span className="hud-corner br" aria-hidden="true" />
          <input
            ref={fileInputRef}
            type="file"
            accept="image/*"
            multiple
            hidden
            onChange={(e) => {
              if (e.target.files) void processFiles(Array.from(e.target.files))
              e.target.value = ''
            }}
          />

          {isProcessing ? (
            <div className="col-stack" style={{ alignItems: 'center', gap: 10 }}>
              <div className="scan-icon-orb">
                <Loader2 size={28} className="spin" />
              </div>
              <div style={{ fontWeight: 800, fontSize: 16.5 }}>
                Đang quét AI song song ({progress.done}/{progress.total} ảnh)...
              </div>
              <div className="progress-track" style={{ width: '100%', maxWidth: 380 }}>
                <div
                  className="progress-fill"
                  style={{ width: `${progress.total ? Math.round((progress.done / progress.total) * 100) : 0}%` }}
                />
              </div>
              <div className="field-hint">Tự động xoay vòng {activeKeyCount} API Key · Luồng tối đa 3 ảnh song song (chống treo 0/8)</div>
            </div>
          ) : (
            <div className="col-stack" style={{ alignItems: 'center', gap: 10 }}>
              <div className="scan-icon-orb">
                <ScanLine size={27} />
              </div>
              <div style={{ fontWeight: 800, fontSize: 17.5, letterSpacing: '-0.015em' }}>
                Kéo thả nhiều ảnh hóa đơn BHX vào đây hoặc bấm để chọn
              </div>
              <div style={{ fontSize: 13.5, color: 'var(--text-secondary)' }}>
                Hỗ trợ bấm <span className="kbd">Ctrl + V</span> dán ảnh trực tiếp từ Zalo PC / chụp màn hình · Quét hàng loạt 8–20 phiếu không bị treo
              </div>
              <div className="row-stack" style={{ marginTop: 6 }}>
                <span className="badge emerald">
                  <Upload size={12} /> Chọn nhiều ảnh
                </span>
                <span className="badge blue">
                  <ClipboardPaste size={12} /> Dán Clipboard (Ctrl+V)
                </span>
                <span className="badge teal">Tự đọc QR khóa mã OV &amp; trừ điểm VIP</span>
              </div>
            </div>
          )}
        </div>
      </div>

      {/* Review Drafts */}
      {drafts.length > 0 && (
        <div className="col-stack" style={{ gap: 14 }}>
          <div className="batch-bar">
            <div className="row-stack">
              <strong>
                Danh sách chờ duyệt ({drafts.filter((d) => d.selected).length}/{drafts.length} đơn được chọn)
              </strong>
              <label className="row-stack" style={{ fontSize: 12.5, cursor: 'pointer' }}>
                <input
                  type="checkbox"
                  checked={autoCreateCustomer}
                  onChange={(e) => setAutoCreateCustomer(e.target.checked)}
                />
                <span>Tự thêm khách mới vào danh bạ</span>
              </label>
              {hasSupabase && (
                <label className="row-stack" style={{ fontSize: 12.5, cursor: 'pointer' }}>
                  <input
                    type="checkbox"
                    checked={uploadToSupabase}
                    onChange={(e) => setUploadToSupabase(e.target.checked)}
                  />
                  <span>
                    <CloudUpload size={13} style={{ verticalAlign: 'middle' }} /> Upload ảnh lên Supabase Storage
                  </span>
                </label>
              )}
            </div>

            <div className="row-stack">
              <button className="btn btn-sm" onClick={() => setDrafts([])}>
                Xóa tất cả bản nháp
              </button>
              <button
                className="btn btn-primary"
                disabled={isSaving || drafts.filter((d) => d.selected).length === 0}
                onClick={handleSaveSelected}
              >
                {isSaving ? <Loader2 size={14} className="spin" /> : <Check size={14} />}
                Lưu {drafts.filter((d) => d.selected).length} đơn đã chọn
              </button>
            </div>
          </div>

          {drafts.map((d) => {
            const check = evaluateOrderMoneyCheck({
              totalAmount: d.totalAmount,
              pointsUsed: d.pointsUsed,
              transferAmount: d.transferAmount,
              collectAmount: d.collectAmount,
            })

            return (
              <div
                key={d.draftId}
                className="card"
                style={{
                  borderColor: d.isDuplicateOV
                    ? 'var(--red-border)'
                    : !check.isMatched
                      ? 'var(--amber-border)'
                      : 'var(--border)',
                  opacity: d.selected ? 1 : 0.65,
                }}
              >
                <div style={{ display: 'grid', gridTemplateColumns: '140px 1fr', gap: 18 }}>
                  <div className="col-stack" style={{ gap: 8 }}>
                    <img
                      src={d.previewUrl}
                      alt={d.fileName}
                      style={{
                        width: '100%',
                        height: 170,
                        objectFit: 'cover',
                        borderRadius: 10,
                        border: '1px solid var(--border)',
                      }}
                    />
                    <div className="field-hint" style={{ fontSize: 11, wordBreak: 'break-all' }}>
                      {d.usedModelInfo}
                    </div>
                  </div>

                  <div className="col-stack" style={{ gap: 10 }}>
                    <div className="row-stack" style={{ justifyContent: 'space-between' }}>
                      <div className="row-stack">
                        <label className="row-stack" style={{ cursor: 'pointer', fontWeight: 700 }}>
                          <input
                            type="checkbox"
                            checked={d.selected}
                            onChange={(e) => updateDraft(d.draftId, { selected: e.target.checked })}
                          />
                          <span>Lưu đơn này</span>
                        </label>
                        {d.isDuplicateOV && (
                          <span className="badge red">
                            <AlertTriangle size={12} /> Trùng mã OV đã có trong sổ
                          </span>
                        )}
                        {d.qrVerifiedOV && (
                          <span className="badge emerald">
                            <QrCode size={12} /> QR✓ Chốt OV 100%
                          </span>
                        )}
                        {d.wasBackgroundTrimmed && (
                          <span className="badge teal">Đã cắt nền</span>
                        )}
                        {d.isBlurry && (
                          <span className="badge amber">
                            <AlertTriangle size={12} /> Ảnh hơi mờ — kiểm tra kỹ số
                          </span>
                        )}
                        <span className={`badge ${check.isMatched ? 'emerald' : 'amber'}`}>
                          {check.isMatched ? <CheckCircle2 size={12} /> : <AlertTriangle size={12} />}
                          {check.explanation}
                        </span>
                        {d.mathWarning && (
                          <span className="badge amber">
                            <AlertTriangle size={12} /> {d.mathWarning}
                          </span>
                        )}
                        {d.matchedCustomerName && (
                          <span className="badge blue">Khớp danh bạ: {d.matchedCustomerName}</span>
                        )}
                      </div>

                      <button className="btn btn-sm btn-danger" onClick={() => removeDraft(d.draftId)}>
                        <Trash2 size={13} /> Bỏ
                      </button>
                    </div>

                    <div className="grid-2" style={{ gap: 10 }}>
                      <div className="field">
                        <label className="field-label">Mã OV</label>
                        <input
                          className="input mono"
                          value={d.invoiceCode}
                          onChange={(e) => updateDraft(d.draftId, { invoiceCode: e.target.value.toUpperCase() })}
                        />
                      </div>
                      <div className="field">
                        <label className="field-label">Mã ĐGH / Khung giờ</label>
                        <input
                          className="input mono"
                          value={d.deliveryCode}
                          onChange={(e) => updateDraft(d.draftId, { deliveryCode: e.target.value })}
                        />
                      </div>
                      <div className="field">
                        <label className="field-label">Tên khách</label>
                        <input
                          className="input"
                          value={d.customerName}
                          onChange={(e) => updateDraft(d.draftId, { customerName: e.target.value })}
                        />
                      </div>
                      <div className="field">
                        <label className="field-label">SĐT khách</label>
                        <input
                          className="input mono"
                          value={d.customerPhone}
                          onChange={(e) => updateDraft(d.draftId, { customerPhone: e.target.value })}
                        />
                      </div>
                    </div>

                    <div
                      style={{
                        display: 'grid',
                        gridTemplateColumns: 'repeat(4, minmax(0, 1fr))',
                        gap: 10,
                      }}
                    >
                      <div className="field">
                        <label className="field-label">Tổng bill</label>
                        <input
                          type="number"
                          className="input mono"
                          value={d.totalAmount}
                          onChange={(e) => updateDraft(d.draftId, { totalAmount: Number(e.target.value) || 0 })}
                        />
                      </div>
                      <div className="field">
                        <label className="field-label">Trừ điểm VIP</label>
                        <input
                          type="number"
                          className="input mono"
                          value={d.pointsUsed}
                          onChange={(e) => updateDraft(d.draftId, { pointsUsed: Number(e.target.value) || 0 })}
                        />
                      </div>
                      <div className="field">
                        <label className="field-label">Đã CK ST</label>
                        <input
                          type="number"
                          className="input mono"
                          value={d.transferAmount}
                          onChange={(e) => updateDraft(d.draftId, { transferAmount: Number(e.target.value) || 0 })}
                        />
                      </div>
                      <div className="field">
                        <label className="field-label" style={{ color: 'var(--brand)' }}>
                          Thu khách ({formatVND(d.collectAmount)})
                        </label>
                        <input
                          type="number"
                          className="input mono"
                          style={{ borderColor: 'var(--brand)' }}
                          value={d.collectAmount}
                          onChange={(e) => updateDraft(d.draftId, { collectAmount: Number(e.target.value) || 0 })}
                        />
                      </div>
                    </div>

                    <div className="grid-2" style={{ gap: 10 }}>
                      <div className="field">
                        <label className="field-label">Địa chỉ</label>
                        <input
                          className="input"
                          value={d.deliveryAddress}
                          onChange={(e) => updateDraft(d.draftId, { deliveryAddress: e.target.value })}
                        />
                      </div>
                      <div className="field">
                        <label className="field-label">Hình thức thanh toán</label>
                        <select
                          className="select"
                          value={d.paymentMethod}
                          onChange={(e) =>
                            updateDraft(d.draftId, { paymentMethod: e.target.value as PaymentMethod })
                          }
                        >
                          <option value="TIEN_MAT">Tiền mặt</option>
                          <option value="CHUYEN_KHOAN_SHIPPER">CK Cá nhân Shipper</option>
                          <option value="CHUYEN_KHOAN_ST">CK Siêu thị</option>
                        </select>
                      </div>
                    </div>
                  </div>
                </div>
              </div>
            )
          })}
        </div>
      )}
    </div>
  )
}
