import type { Order, ShiftCashReconciliation } from './types'
import { customerOwedAmount, isCustomerOwing, needsCashHandover } from './rules'

export function computeShiftCashReconciliation(orders: Order[]): ShiftCashReconciliation {
  const pendingOrders = orders.filter(needsCashHandover)
  const totalPendingToShop = pendingOrders.reduce((s, o) => s + o.collectAmount, 0)

  const cashInPocketOrders = pendingOrders.filter((o) => o.customerPaid && o.paymentMethod === 'TIEN_MAT')
  const personalBankOrders = pendingOrders.filter((o) => o.customerPaid && o.paymentMethod === 'CHUYEN_KHOAN_SHIPPER')
  const unpaidInsidePendingOrders = pendingOrders.filter((o) => !o.customerPaid)

  const cashInPocketExpected = cashInPocketOrders.reduce((s, o) => s + o.collectAmount, 0)
  const personalBankExpected = personalBankOrders.reduce((s, o) => s + o.collectAmount, 0)
  const unpaidInsidePending = unpaidInsidePendingOrders.reduce((s, o) => s + o.collectAmount, 0)

  const advancedDebts = orders.filter((o) => o.status === 'DA_GIAO_THU_NGAN' && isCustomerOwing(o))
  const advancedForHandedOverDebts = advancedDebts.reduce((s, o) => s + customerOwedAmount(o), 0)

  const allUnpaid = orders.filter(isCustomerOwing)
  const totalCustomerDebtAll = allUnpaid.reduce((s, o) => s + customerOwedAmount(o), 0)

  const sumComponents = cashInPocketExpected + personalBankExpected + unpaidInsidePending
  return {
    totalPendingToShop,
    pendingOrderCount: pendingOrders.length,
    cashInPocketExpected,
    cashInPocketOrderCount: cashInPocketOrders.length,
    personalBankExpected,
    personalBankOrderCount: personalBankOrders.length,
    unpaidInsidePending,
    unpaidInsidePendingCount: unpaidInsidePendingOrders.length,
    advancedForHandedOverDebts,
    advancedDebtsCount: advancedDebts.length,
    totalCustomerDebtAll,
    isBalanced: sumComponents === totalPendingToShop,
  }
}
