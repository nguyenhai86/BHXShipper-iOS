import React, { useEffect, useState } from 'react'
import { X } from 'lucide-react'
import { changeBreakdown, formatVND, suggestedAmountsPaid } from '../../utils/format'

// ============================================================
export const ChangeCalculatorModal: React.FC<{
  collectAmount: number | null
  title?: string
  onClose: () => void
}> = ({ collectAmount, title, onClose }) => {
  const [billAmount, setBillAmount] = useState<number>(collectAmount ?? 0)
  const [paidAmount, setPaidAmount] = useState<number>(0)

  useEffect(() => {
    if (collectAmount === null) return
    setBillAmount(collectAmount)
    const suggestions = suggestedAmountsPaid(collectAmount)
    setPaidAmount(suggestions[1] ?? suggestions[0] ?? collectAmount)
  }, [collectAmount])

  if (collectAmount === null) return null

  const suggestions = suggestedAmountsPaid(billAmount)
  const diff = paidAmount - billAmount
  const breakdown = changeBreakdown(Math.max(0, diff))

  return (
    <div className="modal-backdrop" onClick={onClose}>
      <div className="modal-dialog" onClick={(e) => e.stopPropagation()}>
        <div className="modal-header">
          <div>
            <h3 className="modal-title">{title || 'Máy tính tiền thối nhanh'}</h3>
            <div className="card-subtitle">Chạm mệnh giá khách đưa để biết ngay số tờ cần thối</div>
          </div>
          <button className="btn btn-icon" onClick={onClose}>
            <X size={16} />
          </button>
        </div>

        <div className="modal-body">
          <div className="grid-2">
            <div className="field">
              <label className="field-label">Cần thu của khách (VNĐ)</label>
              <input
                type="number"
                className="input mono"
                value={billAmount}
                onChange={(e) => setBillAmount(Math.max(0, Number(e.target.value) || 0))}
              />
            </div>
            <div className="field">
              <label className="field-label">Khách đưa (VNĐ)</label>
              <input
                type="number"
                className="input mono"
                value={paidAmount}
                onChange={(e) => setPaidAmount(Math.max(0, Number(e.target.value) || 0))}
              />
            </div>
          </div>

          <div className="field">
            <span className="field-label">Gợi ý tờ khách hay đưa</span>
            <div className="row-stack">
              {suggestions.map((amt) => (
                <button
                  key={amt}
                  className={`chip mono ${paidAmount === amt ? 'active' : ''}`}
                  onClick={() => setPaidAmount(amt)}
                >
                  {formatVND(amt)}
                </button>
              ))}
            </div>
          </div>

          <div
            className="card"
            style={{
              background: diff < 0 ? 'var(--red-soft)' : 'var(--brand-soft)',
              borderColor: diff < 0 ? 'var(--red-border)' : 'var(--brand-border)',
              textAlign: 'center',
            }}
          >
            <div className="field-label" style={{ color: diff < 0 ? 'var(--red)' : 'var(--brand)' }}>
              {diff < 0 ? 'Khách đưa còn thiếu' : diff === 0 ? 'Khách đưa vừa đủ' : 'Tiền cần thối lại khách'}
            </div>
            <div
              className="mono"
              style={{
                fontSize: 34,
                fontWeight: 800,
                color: diff < 0 ? 'var(--red)' : 'var(--brand)',
                marginTop: 4,
              }}
            >
              {formatVND(Math.abs(diff))}
            </div>

            {breakdown.length > 0 && (
              <div className="row-stack" style={{ justifyContent: 'center', marginTop: 12 }}>
                {breakdown.map((b) => (
                  <span
                    key={b.value}
                    className="banknote-tag"
                    style={{ background: b.color, padding: '5px 10px' }}
                  >
                    {b.count} × {b.label}
                  </span>
                ))}
              </div>
            )}
          </div>
        </div>

        <div className="modal-footer">
          <button className="btn btn-primary" onClick={onClose}>
            Xong
          </button>
        </div>
      </div>
    </div>
  )
}
