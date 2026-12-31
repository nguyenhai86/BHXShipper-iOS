import React, { useEffect, useMemo, useState } from 'react'
import { Check, Plus, Wallet, X } from 'lucide-react'
import { SAFE_DEPOSIT_CASHIER_ID, needsCashHandover } from '../../domain'
import { useShipperStore } from '../../store/useShipperStore'
import { formatVND } from '../../utils/format'

// ============================================================
export const HandoverModal: React.FC<{
  orderIds: string[] | null
  onClose: () => void
  onCompleted?: () => void
}> = ({ orderIds, onClose, onCompleted }) => {
  const { db, handoverOrders, addCashier } = useShipperStore()
  const [cashierId, setCashierId] = useState<string>(SAFE_DEPOSIT_CASHIER_ID)
  const [note, setNote] = useState('')
  const [newCashierName, setNewCashierName] = useState('')

  const targetOrders = useMemo(() => {
    if (!orderIds) return []
    const set = new Set(orderIds)
    return db.orders.filter((o) => set.has(o.id) && needsCashHandover(o))
  }, [db.orders, orderIds])

  const activeCashiers = useMemo(
    () => db.cashiers.filter((c) => c.isSafeDeposit || c.isActive !== false),
    [db.cashiers]
  )

  useEffect(() => {
    if (orderIds && activeCashiers.length > 0) {
      setCashierId(activeCashiers[0].id)
      setNote('')
    }
  }, [orderIds, activeCashiers])

  if (!orderIds) return null

  const totalAmount = targetOrders.reduce((s, o) => s + o.collectAmount, 0)
  const unpaidCount = targetOrders.filter((o) => !o.customerPaid).length

  const handleQuickAddCashier = () => {
    const created = addCashier(newCashierName)
    if (created) {
      setCashierId(created.id)
      setNewCashierName('')
    }
  }

  const handleSubmit = () => {
    const batch = handoverOrders(
      targetOrders.map((o) => o.id),
      cashierId,
      note
    )
    if (batch) {
      onCompleted?.()
      onClose()
    }
  }

  return (
    <div className="modal-backdrop" onClick={onClose}>
      <div className="modal-dialog" onClick={(e) => e.stopPropagation()}>
        <div className="modal-header">
          <div>
            <h3 className="modal-title">Xác nhận nộp tiền / Đưa két</h3>
            <div className="card-subtitle">
              {targetOrders.length} đơn hợp lệ · Tổng nộp:{' '}
              <strong className="mono">{formatVND(totalAmount)}</strong>
            </div>
          </div>
          <button className="btn btn-icon" onClick={onClose}>
            <X size={16} />
          </button>
        </div>

        <div className="modal-body">
          {unpaidCount > 0 && (
            <div className="badge amber" style={{ padding: '8px 12px', borderRadius: 10, whiteSpace: 'normal' }}>
              Lưu ý: Có {unpaidCount} đơn khách chưa trả tiền nằm trong đợt nộp này (bạn đang ứng trước nộp siêu thị).
            </div>
          )}

          <div className="field">
            <label className="field-label">Chọn thu ngân đang làm / Đưa két</label>
            <div className="row-stack">
              {activeCashiers.map((c) => (
                <button
                  key={c.id}
                  className={`chip ${cashierId === c.id ? 'active' : ''}`}
                  onClick={() => setCashierId(c.id)}
                >
                  <Wallet size={13} /> {c.name}
                </button>
              ))}
            </div>
          </div>

          <div className="row-stack">
            <input
              className="input"
              style={{ flex: 1 }}
              placeholder="Thêm nhanh tên thu ngân mới..."
              value={newCashierName}
              onChange={(e) => setNewCashierName(e.target.value)}
            />
            <button className="btn" onClick={handleQuickAddCashier} disabled={!newCashierName.trim()}>
              <Plus size={14} /> Thêm
            </button>
          </div>

          <div className="field">
            <label className="field-label">Ghi chú đợt bàn giao (tuỳ chọn)</label>
            <input
              className="input"
              placeholder="VD: Nộp ca sáng, đã ký sổ thu ngân..."
              value={note}
              onChange={(e) => setNote(e.target.value)}
            />
          </div>
        </div>

        <div className="modal-footer">
          <button className="btn" onClick={onClose}>
            Hủy
          </button>
          <button className="btn btn-primary" onClick={handleSubmit} disabled={targetOrders.length === 0}>
            <Check size={14} /> Xác nhận nộp {formatVND(totalAmount)}
          </button>
        </div>
      </div>
    </div>
  )
}
