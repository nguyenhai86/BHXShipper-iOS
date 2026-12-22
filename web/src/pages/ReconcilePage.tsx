import React, { useMemo } from 'react'
import {
  AlertTriangle,
  Banknote,
  Calculator,
  CheckCircle2,
  Cloud,
  Minus,
  Plus,
  RotateCcw,
  Trash2,
  Wallet,
} from 'lucide-react'
import { useShipperStore } from '../store/useShipperStore'
import { VND_BANKNOTES, isCustomerOwing, needsCashHandover } from '../types/models'
import { formatVND, shortDateTimeVN } from '../utils/format'

interface ReconcilePageProps {
  onOpenHandover: (orderIds: string[]) => void
  onOpenChangeCalc: (amount: number, title: string) => void
}

export const ReconcilePage: React.FC<ReconcilePageProps> = ({ onOpenHandover, onOpenChangeCalc }) => {
  const {
    db,
    settings,
    cashCounter,
    reconciliation,
    pendingSyncCount,
    setCashCount,
    resetCashCounter,
    updateSettings,
    deleteHandoverBatch,
    syncTwoWay,
    isSyncing,
  } = useShipperStore()

  const pendingOrders = useMemo(() => db.orders.filter(needsCashHandover), [db.orders])
  const unpaidCount = useMemo(() => db.orders.filter(isCustomerOwing).length, [db.orders])
  const openPromisesCount = useMemo(() => db.customerPromises.filter((p) => !p.isCompleted).length, [db.customerPromises])

  const physicalTotal = useMemo(() => {
    return VND_BANKNOTES.reduce((sum, n) => sum + n.value * (cashCounter.counts[n.value] || 0), 0)
  }, [cashCounter.counts])

  const netCashAfterFund = physicalTotal - settings.openingChangeFund
  const expectedCashInPocket = reconciliation.cashInPocketExpected
  const cashDelta = netCashAfterFund - expectedCashInPocket

  const deltaTone = cashDelta === 0 ? 'emerald' : cashDelta > 0 ? 'blue' : 'red'
  const deltaLabel =
    cashDelta === 0
      ? 'KHỚP TIỀN 100%!'
      : cashDelta > 0
        ? `ĐANG DƯ +${formatVND(cashDelta)}`
        : `ĐANG THIẾU ${formatVND(Math.abs(cashDelta))}`

  return (
    <div className="grid-asymmetric" style={{ alignItems: 'start' }}>
      {/* LEFT: Cash Reconciliation + Checklist + Handover Batches */}
      <div className="col-stack" style={{ gap: 16 }}>
        <div className="card col-stack" style={{ gap: 14 }}>
          <div className="card-header" style={{ marginBottom: 0 }}>
            <div>
              <h3 className="card-title">
                <Wallet size={16} color="var(--brand)" /> Đối soát tiền ca &amp; Nộp thu ngân
              </h3>
              <div className="card-subtitle">Tự động tách tiền mặt trong túi, CK cá nhân và nợ khách</div>
            </div>
            <button
              className="btn btn-primary"
              disabled={pendingOrders.length === 0}
              onClick={() => onOpenHandover(pendingOrders.map((o) => o.id))}
            >
              <Wallet size={14} /> Nộp {pendingOrders.length} đơn ({formatVND(reconciliation.totalPendingToShop)})
            </button>
          </div>

          <div className="grid-2" style={{ gap: 10 }}>
            <div className="kpi-card" style={{ padding: 13 }}>
              <div className="field-hint">Tổng phải nộp siêu thị</div>
              <div className="mono" style={{ fontSize: 22, fontWeight: 800, color: 'var(--brand)' }}>
                {formatVND(reconciliation.totalPendingToShop)}
              </div>
              <div className="field-hint">{reconciliation.pendingOrderCount} đơn đang chờ nộp</div>
            </div>

            <div className="kpi-card" style={{ padding: 13 }}>
              <div className="field-hint">Tiền mặt bắt buộc phải có trong túi</div>
              <div className="mono" style={{ fontSize: 22, fontWeight: 800 }}>
                {formatVND(reconciliation.cashInPocketExpected)}
              </div>
              <div className="field-hint">{reconciliation.cashInPocketOrderCount} đơn tiền mặt đã thu</div>
            </div>

            <div className="kpi-card" style={{ padding: 13 }}>
              <div className="field-hint">Tiền đang nằm ở TK ngân hàng cá nhân</div>
              <div className="mono" style={{ fontSize: 18, fontWeight: 800, color: 'var(--indigo)' }}>
                {formatVND(reconciliation.personalBankExpected)}
              </div>
              <div className="field-hint">{reconciliation.personalBankOrderCount} đơn CK cá nhân</div>
            </div>

            <div className="kpi-card" style={{ padding: 13 }}>
              <div className="field-hint">Khách nợ trong các đơn chờ nộp</div>
              <div className="mono" style={{ fontSize: 18, fontWeight: 800, color: 'var(--red)' }}>
                {formatVND(reconciliation.unpaidInsidePending)}
              </div>
              <div className="field-hint">{reconciliation.unpaidInsidePendingCount} đơn khách chưa thanh toán</div>
            </div>
          </div>

          {reconciliation.advancedForHandedOverDebts > 0 && (
            <div className="badge amber" style={{ padding: '9px 12px', borderRadius: 10, whiteSpace: 'normal' }}>
              <AlertTriangle size={14} /> Bạn đang ứng túi nộp trước cho {reconciliation.advancedDebtsCount} đơn khách nợ:{' '}
              <strong className="mono">{formatVND(reconciliation.advancedForHandedOverDebts)}</strong>
            </div>
          )}
        </div>

        {/* Shift Closing Checklist */}
        <div className="card col-stack" style={{ gap: 10 }}>
          <h3 className="card-title">Checklist chốt ca cuối ngày</h3>

          {[
            {
              ok: pendingOrders.length === 0,
              label:
                pendingOrders.length === 0
                  ? 'Đã nộp đủ tiền tất cả đơn cho thu ngân / két'
                  : `Còn ${pendingOrders.length} đơn (${formatVND(reconciliation.totalPendingToShop)}) chưa nộp`,
            },
            {
              ok: unpaidCount === 0,
              label:
                unpaidCount === 0
                  ? 'Không còn đơn khách nợ tiền'
                  : `Còn ${unpaidCount} đơn khách nợ (${formatVND(reconciliation.totalCustomerDebtAll)})`,
            },
            {
              ok: openPromisesCount === 0,
              label:
                openPromisesCount === 0
                  ? 'Không còn món nợ hàng / hẹn khách mở'
                  : `Còn ${openPromisesCount} lời hẹn / nợ hàng cần theo dõi`,
            },
            {
              ok: pendingSyncCount === 0 && Boolean(settings.supabaseUrl),
              label: settings.supabaseUrl
                ? pendingSyncCount === 0
                  ? 'Đã đồng bộ 100% dữ liệu lên Supabase Cloud'
                  : `Có ${pendingSyncCount} thay đổi cục bộ chưa đẩy lên Cloud`
                : 'Chưa cấu hình đồng bộ Cloud (đang dùng cục bộ trên máy)',
            },
          ].map((item, idx) => (
            <div
              key={idx}
              className="row-stack"
              style={{
                justifyContent: 'space-between',
                padding: '9px 12px',
                borderRadius: 10,
                background: 'var(--bg)',
                border: '1px solid var(--border)',
              }}
            >
              <div className="row-stack">
                {item.ok ? (
                  <CheckCircle2 size={16} color="var(--brand)" />
                ) : (
                  <AlertTriangle size={16} color="var(--amber)" />
                )}
                <span style={{ fontSize: 13.5 }}>{item.label}</span>
              </div>
              {idx === 3 && settings.supabaseUrl && pendingSyncCount > 0 && (
                <button className="btn btn-sm btn-primary" disabled={isSyncing} onClick={() => void syncTwoWay()}>
                  <Cloud size={13} /> Đồng bộ ngay
                </button>
              )}
            </div>
          ))}
        </div>

        {/* Handover Batch History */}
        <div className="card col-stack" style={{ gap: 10 }}>
          <h3 className="card-title">Lịch sử đợt nộp tiền ({db.handoverBatches.length})</h3>
          {db.handoverBatches.length === 0 ? (
            <div className="field-hint">Chưa có đợt bàn giao tiền nào được ghi nhận.</div>
          ) : (
            <div className="col-stack" style={{ gap: 8 }}>
              {db.handoverBatches.slice(0, 15).map((b) => (
                <div
                  key={b.id}
                  className="row-stack"
                  style={{
                    justifyContent: 'space-between',
                    padding: '10px 12px',
                    borderRadius: 10,
                    border: '1px solid var(--border)',
                    background: 'var(--bg)',
                  }}
                >
                  <div>
                    <div className="row-stack">
                      <strong>{b.cashierName}</strong>
                      <span className="badge emerald">{b.orderCount} đơn</span>
                    </div>
                    <div className="field-hint">
                      {shortDateTimeVN(b.handoverTime)}
                      {b.note ? ` · ${b.note}` : ''}
                    </div>
                  </div>
                  <div className="row-stack">
                    <span className="mono" style={{ fontWeight: 800, color: 'var(--brand)' }}>
                      {formatVND(b.totalAmount)}
                    </span>
                    <button
                      className="btn btn-sm btn-danger"
                      title="Hoàn tác đợt nộp này"
                      onClick={() => {
                        if (window.confirm('Hoàn tác đợt nộp này? Các đơn trong đợt sẽ quay lại Chờ nộp.')) {
                          deleteHandoverBatch(b.id)
                        }
                      }}
                    >
                      <Trash2 size={13} />
                    </button>
                  </div>
                </div>
              ))}
            </div>
          )}
        </div>
      </div>

      {/* RIGHT: 9-Note VND Cash Denomination Counter */}
      <div className="card col-stack" style={{ gap: 14 }}>
        <div className="card-header" style={{ marginBottom: 0 }}>
          <div>
            <h3 className="card-title">
              <Banknote size={16} color="var(--brand)" /> Máy đếm tiền mặt 9 mệnh giá
            </h3>
            <div className="card-subtitle">Nhập số tờ thực tế đang cầm để đối chiếu ngay lập tức</div>
          </div>
          <div className="row-stack">
            <button className="btn btn-sm" onClick={() => onOpenChangeCalc(0, 'Máy tính tiền thối nhanh')}>
              <Calculator size={13} /> Thối tiền
            </button>
            <button className="btn btn-sm" onClick={resetCashCounter}>
              <RotateCcw size={13} /> Xóa số tờ
            </button>
          </div>
        </div>

        {/* Live Result Banner */}
        <div
          className="card"
          style={{
            padding: 15,
            background:
              deltaTone === 'emerald'
                ? 'var(--brand-soft)'
                : deltaTone === 'blue'
                  ? 'var(--blue-soft)'
                  : 'var(--red-soft)',
            borderColor:
              deltaTone === 'emerald'
                ? 'var(--brand-border)'
                : deltaTone === 'blue'
                  ? 'var(--blue-border)'
                  : 'var(--red-border)',
          }}
        >
          <div className="row-stack" style={{ justifyContent: 'space-between' }}>
            <span className={`badge ${deltaTone}`}>{deltaLabel}</span>
            <span className="field-hint">
              Cần có: <strong className="mono">{formatVND(expectedCashInPocket)}</strong>
            </span>
          </div>
          <div className="grid-2" style={{ marginTop: 10, gap: 10 }}>
            <div>
              <div className="field-hint">Tổng tiền mặt đếm được</div>
              <div className="mono" style={{ fontSize: 20, fontWeight: 800 }}>
                {formatVND(physicalTotal)}
              </div>
            </div>
            <div>
              <div className="field-hint">Tiền hàng thực thu (đã trừ quỹ thối)</div>
              <div className="mono" style={{ fontSize: 20, fontWeight: 800 }}>
                {formatVND(netCashAfterFund)}
              </div>
            </div>
          </div>
        </div>

        <div className="field">
          <label className="field-label">Quỹ tiền thối mang theo đầu ca (VNĐ)</label>
          <input
            type="number"
            className="input mono"
            step={10000}
            value={settings.openingChangeFund}
            onChange={(e) =>
              updateSettings({ openingChangeFund: Math.max(0, Math.round(Number(e.target.value) || 0)) })
            }
          />
        </div>

        <div className="col-stack" style={{ gap: 7 }}>
          {VND_BANKNOTES.map((note) => {
            const count = cashCounter.counts[note.value] || 0
            return (
              <div key={note.value} className="cash-note-row">
                <div className="banknote-tag" style={{ background: note.color }}>
                  {note.label}
                </div>
                <div className="stepper">
                  <button
                    className="btn btn-icon btn-sm"
                    onClick={() => setCashCount(note.value, count - 1)}
                    disabled={count <= 0}
                  >
                    <Minus size={13} />
                  </button>
                  <input
                    type="number"
                    min={0}
                    value={count === 0 ? '' : count}
                    placeholder="0"
                    onChange={(e) => setCashCount(note.value, Number(e.target.value) || 0)}
                  />
                  <button className="btn btn-icon btn-sm" onClick={() => setCashCount(note.value, count + 1)}>
                    <Plus size={13} />
                  </button>
                </div>
                <div className="mono" style={{ textAlign: 'right', fontWeight: 700, fontSize: 13.5 }}>
                  {formatVND(count * note.value)}
                </div>
              </div>
            )
          })}
        </div>
      </div>
    </div>
  )
}
