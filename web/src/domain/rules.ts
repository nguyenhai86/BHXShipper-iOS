import type { Order, OrderStatus, OrderType, PaymentMethod } from './types'

export function defaultOrderStatus(
  orderType: OrderType,
  paymentMethod: PaymentMethod,
  collectAmount: number,
  cashierName = ''
): OrderStatus {
  if (cashierName.trim()) return 'DA_GIAO_THU_NGAN'
  if (paymentMethod === 'CHUYEN_KHOAN_SHIPPER' && collectAmount > 0) return 'CHO_NOP_TIEN'
  if (orderType === 'NHAN_TAI_SIEU_THI') return 'LUU_VET_SIEU_THI'
  if (paymentMethod === 'CHUYEN_KHOAN_ST' && collectAmount === 0) return 'DA_THANH_TOAN_CK'
  if (collectAmount === 0 && paymentMethod === 'TIEN_MAT') return 'DA_THANH_TOAN_CK'
  return 'CHO_NOP_TIEN'
}

export function needsCashHandover(order: Order): boolean {
  return order.status === 'CHO_NOP_TIEN' && order.collectAmount > 0
}

export function isCustomerOwing(order: Order): boolean {
  return !order.customerPaid && order.status !== 'HUY_HOAN' && (order.collectAmount > 0 || order.totalAmount > 0)
}

export function customerOwedAmount(order: Order): number {
  if (!isCustomerOwing(order)) return 0
  return order.collectAmount > 0 ? order.collectAmount : order.totalAmount
}
