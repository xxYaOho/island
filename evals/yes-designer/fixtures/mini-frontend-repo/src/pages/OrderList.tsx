import { AppShell } from '../components/AppShell';

export interface OrderRow {
  id: string;
  customer: string;
  amount: number;
  status: 'paid' | 'pending';
}

const ORDERS: OrderRow[] = [
  { id: 'ORD-101', customer: 'Acme', amount: 1200, status: 'paid' },
  { id: 'ORD-102', customer: 'Globex', amount: 850, status: 'pending' },
];

export function OrderList() {
  return AppShell({
    title: '订单列表',
    children: `<section class="list-page" data-region="page-frame">
      <div class="list-page__summary">共 ${ORDERS.length} 条订单</div>
      <div class="list-page__table-wrap" data-region="table-body">
        <table class="data-table">
          <thead><tr><th>单号</th><th>客户</th><th>金额</th><th>状态</th></tr></thead>
          <tbody>
            ${ORDERS.map(o => `<tr><td>${o.id}</td><td>${o.customer}</td><td>${o.amount}</td><td>${o.status}</td></tr>`).join('')}
          </tbody>
        </table>
      </div>
      <footer class="list-page__footer">共 ${ORDERS.length} 条记录</footer>
    </section>`,
  });
}
