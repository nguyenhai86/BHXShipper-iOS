import React, { useEffect, useMemo, useState } from 'react'
import { Search, User, X } from 'lucide-react'
import { useShipperStore } from '../../store/useShipperStore'
import { formatVND, vietnameseNormalized } from '../../utils/format'
import { CopyOVButton } from '../common/CopyOVButton'

// ============================================================
export const QuickSearchModal: React.FC<{
  open: boolean
  onClose: () => void
  onSelectOrder: (orderId: string) => void
  onSelectCustomer: (customerId: string) => void
}> = ({ open, onClose, onSelectOrder, onSelectCustomer }) => {
  const { db, resolveOrderCustomerName } = useShipperStore()
  const [query, setQuery] = useState('')

  useEffect(() => {
    if (open) setQuery('')
  }, [open])

  const results = useMemo(() => {
    const q = vietnameseNormalized(query)
    if (!q) {
      return {
        orders: db.orders.slice(0, 6),
        customers: db.customers.slice(0, 5),
      }
    }
    const orders = db.orders
      .filter((o) => {
        const hay = vietnameseNormalized(
          `${o.invoiceCode} ${o.deliveryCode} ${resolveOrderCustomerName(o)} ${o.customerPhone || ''} ${o.customerPhoneLast4} ${o.deliveryAddress} ${o.summary}`
        )
        return hay.includes(q)
      })
      .slice(0, 8)
    const customers = db.customers
      .filter((c) => vietnameseNormalized(`${c.name} ${c.phone} ${c.address} ${c.note}`).includes(q))
      .slice(0, 6)
    return { orders, customers }
  }, [db.customers, db.orders, query, resolveOrderCustomerName])

  if (!open) return null

  return (
    <div className="modal-backdrop" onClick={onClose}>
      <div className="modal-dialog" onClick={(e) => e.stopPropagation()}>
        <div className="modal-header" style={{ padding: '12px 16px' }}>
          <div className="row-stack" style={{ flex: 1 }}>
            <Search size={16} color="var(--text-muted)" />
            <input
              autoFocus
              className="input"
              style={{ border: 'none', background: 'transparent', padding: '4px 6px' }}
              placeholder="Tìm mã OV, mã ĐGH, tên khách, SĐT, địa chỉ, món hàng..."
              value={query}
              onChange={(e) => setQuery(e.target.value)}
            />
          </div>
          <button className="btn btn-icon" onClick={onClose}>
            <X size={16} />
          </button>
        </div>

        <div className="modal-body" style={{ maxHeight: 460 }}>
          <div>
            <div className="nav-section-label" style={{ paddingLeft: 0 }}>
              Đơn hàng ({results.orders.length})
            </div>
            {results.orders.length === 0 ? (
              <div className="field-hint">Không tìm thấy đơn hàng khớp.</div>
            ) : (
              <div className="col-stack" style={{ gap: 6 }}>
                {results.orders.map((o) => (
                  <div key={o.id} className="row-stack" style={{ gap: 6, flexWrap: 'nowrap' }}>
                    <button
                      className="btn"
                      style={{ justifyContent: 'space-between', flex: 1, minWidth: 0, padding: '9px 12px' }}
                      onClick={() => {
                        onSelectOrder(o.id)
                        onClose()
                      }}
                    >
                      <span style={{ textAlign: 'left', overflow: 'hidden', textOverflow: 'ellipsis' }}>
                        <strong>{resolveOrderCustomerName(o)}</strong> ·{' '}
                        <span className="mono" style={{ color: 'var(--text-muted)' }}>
                          {o.invoiceCode || o.deliveryCode || 'Đơn tay'}
                        </span>
                      </span>
                      <span className="mono" style={{ color: 'var(--brand)', fontWeight: 700 }}>
                        {formatVND(o.collectAmount)}
                      </span>
                    </button>
                    {o.invoiceCode && <CopyOVButton code={o.invoiceCode} variant="icon" title={`Copy nhanh ${o.invoiceCode}`} />}
                  </div>
                ))}
              </div>
            )}
          </div>

          <div>
            <div className="nav-section-label" style={{ paddingLeft: 0 }}>
              Khách hàng ({results.customers.length})
            </div>
            {results.customers.length === 0 ? (
              <div className="field-hint">Không tìm thấy khách hàng khớp.</div>
            ) : (
              <div className="col-stack" style={{ gap: 6 }}>
                {results.customers.map((c) => (
                  <button
                    key={c.id}
                    className="btn"
                    style={{ justifyContent: 'space-between', width: '100%', padding: '9px 12px' }}
                    onClick={() => {
                      onSelectCustomer(c.id)
                      onClose()
                    }}
                  >
                    <span className="row-stack">
                      <User size={14} /> <strong>{c.name}</strong>
                    </span>
                    <span className="mono" style={{ color: 'var(--text-muted)' }}>
                      {c.phone || 'Chưa có SĐT'}
                    </span>
                  </button>
                ))}
              </div>
            )}
          </div>
        </div>
      </div>
    </div>
  )
}
