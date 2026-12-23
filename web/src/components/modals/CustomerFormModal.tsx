import React, { useEffect, useState } from 'react'
import { Check, X } from 'lucide-react'
import type { Customer, CustomerSeverity } from '../../domain'
import { DEFAULT_CUSTOMER_TAGS } from '../../domain'
import { useShipperStore } from '../../store/useShipperStore'

// ============================================================
function parseLatLngFromText(raw: string): { lat: number; lng: number } | null {
  const m = raw.match(/(-?\d{1,2}\.\d{3,})\s*[, ]\s*(-?\d{1,3}\.\d{3,})/)
  if (!m) return null
  const lat = Number(m[1])
  const lng = Number(m[2])
  if (Math.abs(lat) <= 90 && Math.abs(lng) <= 180) return { lat, lng }
  return null
}

export const CustomerFormModal: React.FC<{
  customer: Partial<Customer> | null
  onClose: () => void
  onSaved?: (c: Customer) => void
}> = ({ customer, onClose, onSaved }) => {
  const { upsertCustomer, notify } = useShipperStore()

  const [name, setName] = useState('')
  const [phone, setPhone] = useState('')
  const [address, setAddress] = useState('')
  const [zaloName, setZaloName] = useState('')
  const [zaloLink, setZaloLink] = useState('')
  const [hasNoZalo, setHasNoZalo] = useState(false)
  const [severity, setSeverity] = useState<CustomerSeverity>('neutral')
  const [note, setNote] = useState('')
  const [tags, setTags] = useState<string[]>([])
  const [mapUrl, setMapUrl] = useState('')
  const [latText, setLatText] = useState('')
  const [lngText, setLngText] = useState('')
  const [loyaltyBarcode, setLoyaltyBarcode] = useState('')

  useEffect(() => {
    if (!customer) return
    setName(customer.name || '')
    setPhone(customer.phone || '')
    setAddress(customer.address || '')
    setZaloName(customer.zaloName || '')
    setZaloLink(customer.zaloLink || '')
    setHasNoZalo(Boolean(customer.hasNoZalo))
    setSeverity(customer.severity || 'neutral')
    setNote(customer.note || '')
    setTags(customer.tags || [])
    setMapUrl(customer.mapUrl || '')
    setLatText(customer.latitude != null ? String(customer.latitude) : '')
    setLngText(customer.longitude != null ? String(customer.longitude) : '')
    setLoyaltyBarcode(customer.loyaltyBarcode || '')
  }, [customer])

  if (!customer) return null

  const toggleTag = (tag: string) => {
    setTags((prev) => (prev.includes(tag) ? prev.filter((t) => t !== tag) : [...prev, tag]))
  }

  const handleMapUrlChange = (val: string) => {
    setMapUrl(val)
    const coords = parseLatLngFromText(val)
    if (coords) {
      setLatText(String(coords.lat))
      setLngText(String(coords.lng))
    }
  }

  const handleSave = () => {
    if (!name.trim()) {
      notify('Vui lòng nhập tên khách hàng.', 'warning')
      return
    }
    const lat = latText.trim() ? Number(latText) : null
    const lng = lngText.trim() ? Number(lngText) : null
    const saved = upsertCustomer({
      id: customer.id,
      name: name.trim(),
      phone: phone.trim(),
      address: address.trim(),
      zaloName: zaloName.trim(),
      zaloLink: zaloLink.trim(),
      hasNoZalo,
      severity,
      note: note.trim(),
      tags,
      mapUrl: mapUrl.trim(),
      latitude: lat != null && Number.isFinite(lat) ? lat : null,
      longitude: lng != null && Number.isFinite(lng) ? lng : null,
      loyaltyBarcode: loyaltyBarcode.trim(),
    })
    notify(customer.id ? 'Đã cập nhật hồ sơ khách hàng.' : 'Đã thêm khách hàng mới!', 'success')
    onSaved?.(saved)
    onClose()
  }

  return (
    <div className="modal-backdrop" onClick={onClose}>
      <div className="modal-dialog wide" onClick={(e) => e.stopPropagation()}>
        <div className="modal-header">
          <h3 className="modal-title">{customer.id ? 'Chỉnh sửa khách hàng' : 'Thêm khách hàng mới'}</h3>
          <button className="btn btn-icon" onClick={onClose}>
            <X size={16} />
          </button>
        </div>

        <div className="modal-body">
          <div className="grid-2">
            <div className="field">
              <label className="field-label">Tên khách hàng *</label>
              <input className="input" value={name} onChange={(e) => setName(e.target.value)} placeholder="VD: Chị Lan Hương" />
            </div>
            <div className="field">
              <label className="field-label">Số điện thoại</label>
              <input className="input mono" value={phone} onChange={(e) => setPhone(e.target.value)} placeholder="0909123456" />
            </div>
          </div>

          <div className="field">
            <label className="field-label">Địa chỉ giao hàng</label>
            <input className="input" value={address} onChange={(e) => setAddress(e.target.value)} placeholder="Số nhà, đường, hẻm..." />
          </div>

          <div className="grid-2">
            <div className="field">
              <label className="field-label">Mức độ ưu tiên / Cảnh báo</label>
              <select
                className="select"
                value={severity}
                onChange={(e) => setSeverity(e.target.value as CustomerSeverity)}
              >
                <option value="neutral">Bình thường</option>
                <option value="green">Thân thiện / Khách quen</option>
                <option value="amber">Cần lưu ý (Gọi trước, chó dữ...)</option>
                <option value="red">Rủi ro cao (Hay bùng hàng / Khó tính)</option>
              </select>
            </div>
            <div className="field">
              <label className="field-label">Mã thẻ Quà Tặng VIP (Barcode)</label>
              <input
                className="input mono"
                value={loyaltyBarcode}
                onChange={(e) => setLoyaltyBarcode(e.target.value)}
                placeholder="VD: 893..."
              />
            </div>
          </div>

          <div className="field">
            <label className="field-label">Thẻ ghi nhớ nhanh (Tags)</label>
            <div className="row-stack">
              {DEFAULT_CUSTOMER_TAGS.map((tag) => (
                <button
                  key={tag}
                  type="button"
                  className={`chip ${tags.includes(tag) ? 'active' : ''}`}
                  onClick={() => toggleTag(tag)}
                >
                  {tag}
                </button>
              ))}
            </div>
          </div>

          <div className="grid-2">
            <div className="field">
              <label className="field-label">Tên Zalo</label>
              <input className="input" value={zaloName} onChange={(e) => setZaloName(e.target.value)} placeholder="Tên hiển thị Zalo" />
            </div>
            <div className="field">
              <label className="field-label">Link Zalo riêng (tuỳ chọn)</label>
              <input className="input" value={zaloLink} onChange={(e) => setZaloLink(e.target.value)} placeholder="https://zalo.me/..." />
            </div>
          </div>

          <label className="row-stack" style={{ cursor: 'pointer', fontSize: 13 }}>
            <input type="checkbox" checked={hasNoZalo} onChange={(e) => setHasNoZalo(e.target.checked)} />
            <span>Khách này không sử dụng Zalo</span>
          </label>

          <div className="field">
            <label className="field-label">Dán link Google Maps hoặc tọa độ GPS (tự tách Vĩ độ/Kinh độ)</label>
            <input
              className="input"
              value={mapUrl}
              onChange={(e) => handleMapUrlChange(e.target.value)}
              placeholder="VD: https://maps.google.com/?q=10.8231,106.6897 hoặc 10.8231, 106.6897"
            />
          </div>
          <div className="grid-2">
            <div className="field">
              <label className="field-label">Vĩ độ (Latitude)</label>
              <input className="input mono" value={latText} onChange={(e) => setLatText(e.target.value)} placeholder="10.8231" />
            </div>
            <div className="field">
              <label className="field-label">Kinh độ (Longitude)</label>
              <input className="input mono" value={lngText} onChange={(e) => setLngText(e.target.value)} placeholder="106.6897" />
            </div>
          </div>

          <div className="field">
            <label className="field-label">Ghi chú chi tiết</label>
            <textarea className="textarea" rows={3} value={note} onChange={(e) => setNote(e.target.value)} placeholder="Đặc điểm nhà, giờ nhận hàng..." />
          </div>
        </div>

        <div className="modal-footer">
          <button className="btn" onClick={onClose}>
            Hủy
          </button>
          <button className="btn btn-primary" onClick={handleSave}>
            <Check size={14} /> Lưu khách hàng
          </button>
        </div>
      </div>
    </div>
  )
}
