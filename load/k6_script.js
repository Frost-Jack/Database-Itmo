import http from 'k6/http';
import { check, group, sleep } from 'k6';

const ENDPOINTS = [
  'account_overview',
  'payment_create',
  'subscription_status_update',
  'report_revenue',
  'report_top_services',
  'usage_push',
];


const thresholds = { http_req_failed: ['rate<0.10'] };
for (const e of ENDPOINTS) {
  thresholds[`http_req_duration{endpoint:${e}}`] = ['p(95)<60000'];
}

export const options = {
  stages: [
    { duration: '1m', target: 10 },
    { duration: '3m', target: 10 },
    { duration: '30s', target: 0 },
  ],
  thresholds,
};

const BASE = __ENV.WORKLOAD_URL || 'http://workload:8080';
const PROFILE = __ENV.PROFILE || '1';

export function setup() {
  const res = http.get(`${BASE}/api/_meta?sample=2000`);
  if (res.status !== 200) throw new Error(`/_meta returned ${res.status}: ${res.body}`);
  const meta = res.json();
  console.log(`[setup] accounts=${meta.account_ids.length} subscriptions=${meta.subscription_ids.length} services=${meta.service_ids.length}`);
  return meta;
}

function pick(arr) { return arr[Math.floor(Math.random() * arr.length)]; }

function isoDate(daysAgo) {
  const d = new Date();
  d.setDate(d.getDate() - daysAgo);
  return d.toISOString().slice(0, 10);
}

export default function (meta) {
  group('oltp', () => {
    const accountId = pick(meta.account_ids);
    const r1 = http.get(`${BASE}/api/accounts/${accountId}/overview`, { tags: { endpoint: 'account_overview' } });
    check(r1, { 'overview 200': r => r.status === 200 });

    const r2 = http.post(
      `${BASE}/api/payments`,
      JSON.stringify({ account_id: accountId, amount: Math.round(Math.random() * 50000) / 100 }),
      { headers: { 'Content-Type': 'application/json' }, tags: { endpoint: 'payment_create' } },
    );
    check(r2, { 'payment 200': r => r.status === 200 });

    if (Math.random() < 0.2) {
      const status = ['active', 'suspended', 'active', 'active'][Math.floor(Math.random() * 4)];
      const r3 = http.patch(
        `${BASE}/api/subscriptions/${pick(meta.subscription_ids)}/status`,
        JSON.stringify({ status }),
        { headers: { 'Content-Type': 'application/json' }, tags: { endpoint: 'subscription_status_update' } },
      );
      check(r3, { 'status 200': r => r.status === 200 });
    }
  });

  if (Math.random() < 0.1) {
    group('olap', () => {
      const dateFrom = isoDate(365);
      const dateTo = isoDate(0);
      const r1 = http.get(`${BASE}/api/reports/revenue?date_from=${dateFrom}&date_to=${dateTo}`, { tags: { endpoint: 'report_revenue' } });
      check(r1, { 'revenue 200': r => r.status === 200 });

      const r2 = http.get(`${BASE}/api/reports/top-services?date_from=${dateFrom}&date_to=${dateTo}`, { tags: { endpoint: 'report_top_services' } });
      check(r2, { 'top-services 200': r => r.status === 200 });
    });
  }

  group('log', () => {
    const r = http.post(
      `${BASE}/api/usage`,
      JSON.stringify({
        subscription_id: pick(meta.subscription_ids),
        service_id: pick(meta.service_ids),
        quantity: Math.round(Math.random() * 10000) / 10,
      }),
      { headers: { 'Content-Type': 'application/json' }, tags: { endpoint: 'usage_push' } },
    );
    check(r, { 'usage 200': r => r.status === 200 });
  });

  sleep(0.2);
}

function pad(s, n) { s = String(s); return s + ' '.repeat(Math.max(0, n - s.length)); }
function fmt(x) { return (x === undefined || x === null) ? '-' : (Math.round(x * 100) / 100).toFixed(2); }

export function handleSummary(data) {
  const rows = [
    ['Endpoint', 'Reqs', 'p50 (ms)', 'p95 (ms)', 'p99 (ms)', 'avg (ms)'],
    ['--------', '----', '--------', '--------', '--------', '--------'],
  ];
  for (const e of ENDPOINTS) {
    const m = data.metrics[`http_req_duration{endpoint:${e}}`];
    if (!m || !m.values) {
      rows.push([e, '0', '-', '-', '-', '-']);
      continue;
    }
    const v = m.values;
    rows.push([
      e,
      String(v.count ?? '?'),
      fmt(v.med),
      fmt(v['p(95)']),
      fmt(v['p(99)']),
      fmt(v.avg),
    ]);
  }
  const widths = rows[0].map((_, i) => Math.max(...rows.map(r => String(r[i]).length)));
  const lines = rows.map(r => '| ' + r.map((c, i) => pad(c, widths[i])).join(' | ') + ' |');
  const text = `\nk6 summary — profile ${PROFILE}\n` + lines.join('\n') + '\n';

  return {
    stdout: text,
    [`/profiling/${PROFILE}/k6_summary.json`]: JSON.stringify(data, null, 2),
    [`/profiling/${PROFILE}/k6_p95.md`]: text,
  };
}
