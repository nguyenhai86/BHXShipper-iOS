import React, { useEffect, useState } from 'react'
import { Copy, ExternalLink, MessageCircle, Settings, X } from 'lucide-react'
import { useShipperStore } from '../../store/useShipperStore'
import { renderZaloTemplate, zaloCategoryMeta } from '../../utils/format'

// ============================================================
export interface ZaloModalContext {
  customerName: string
  phone?: string
  zaloLink?: string
  amountText?: string
  totalAmountText?: string
  dateText?: string
  slotText?: string
  itemName?: string
  address?: string
  invoiceCode?: string
  deliveryCode?: string
  onSent?: () => void
}

export const ZaloTemplateModal: React.FC<{
  context: ZaloModalContext | null
  onClose: () => void
  onOpenSettingsTemplates: () => void
}> = ({ context, onClose, onOpenSettingsTemplates }) => {
  const { settings, notify } = useShipperStore()
  const [selectedId, setSelectedId] = useState<string>('')
  const [draft, setDraft] = useState<string>('')

  const templates = settings.zaloTemplates

  useEffect(() => {
    if (!context) return
    const first = templates[0]
    if (first) {
      setSelectedId(first.id)
      setDraft(renderZaloTemplate(first, context))
    }
  }, [context, templates])

  if (!context) return null

  const cleanPhone = (context.phone || '').replace(/\D/g, '')
  const zaloUrl = context.zaloLink?.trim()
    ? context.zaloLink.trim()
    : cleanPhone
      ? `https://zalo.me/${cleanPhone}`
      : 'https://chat.zalo.me/'

  const handleCopy = async () => {
    try {
      await navigator.clipboard.writeText(draft)
      notify('Đã sao chép tin nhắn Zalo!', 'success')
      context.onSent?.()
    } catch {
      notify('Không thể tự copy — bạn hãy bôi đen và Ctrl+C nhé.', 'warning')
    }
  }

  const handleCopyAndOpen = async () => {
    try {
      await navigator.clipboard.writeText(draft)
    } catch {
      // ignore
    }
    window.open(zaloUrl, '_blank', 'noopener,noreferrer')
    notify('Đã copy nội dung và mở Zalo Web!', 'success')
    context.onSent?.()
    onClose()
  }

  return (
    <div className="modal-backdrop" onClick={onClose}>
      <div className="modal-dialog wide" onClick={(e) => e.stopPropagation()}>
        <div className="modal-header">
          <div>
            <h3 className="modal-title">Gửi tin nhắn Zalo theo mẫu công thức</h3>
            <div className="card-subtitle">
              Khách: <strong>{context.customerName || 'Khách lẻ'}</strong>
              {cleanPhone ? ` · ${cleanPhone}` : ''}
            </div>
          </div>
          <button className="btn btn-icon" onClick={onClose} aria-label="Đóng">
            <X size={16} />
          </button>
        </div>

        <div className="modal-body">
          <div className="row-stack" style={{ justifyContent: 'space-between' }}>
            <span className="field-label">Chọn mẫu tin ({templates.length} mẫu)</span>
            <button
              className="btn btn-sm"
              onClick={() => {
                onClose()
                onOpenSettingsTemplates()
              }}
            >
              <Settings size={13} /> Chỉnh sửa mẫu / Công thức
            </button>
          </div>

          <div className="row-stack">
            {templates.map((tpl) => {
              const meta = zaloCategoryMeta(tpl.category)
              return (
                <button
                  key={tpl.id}
                  className={`chip ${selectedId === tpl.id ? 'active' : ''}`}
                  onClick={() => {
                    setSelectedId(tpl.id)
                    setDraft(renderZaloTemplate(tpl, context))
                  }}
                >
                  <span>{tpl.title}</span>
                  {selectedId !== tpl.id && <span className={`badge ${meta.tone}`}>{meta.label}</span>}
                </button>
              )
            })}
          </div>

          <div className="field">
            <label className="field-label">Nội dung đã ghép tự động (có thể chỉnh sửa trước khi gửi)</label>
            <textarea
              className="textarea"
              rows={5}
              value={draft}
              onChange={(e) => setDraft(e.target.value)}
            />
          </div>
        </div>

        <div className="modal-footer">
          <button className="btn" onClick={handleCopy}>
            <Copy size={14} /> Chỉ sao chép
          </button>
          <button className="btn btn-primary" onClick={handleCopyAndOpen}>
            <MessageCircle size={14} /> Copy &amp; Mở Zalo ({cleanPhone ? cleanPhone : 'Zalo Web'})
            <ExternalLink size={13} />
          </button>
        </div>
      </div>
    </div>
  )
}
