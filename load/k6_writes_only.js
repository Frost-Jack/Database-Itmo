import http from 'k6/http';
import { check, group, sleep } from 'k6';

export const options = {
  stages: [
    { duration: '10s', target: 10 },
    { duration: '40s', target: 10 },
    { duration: '10s', target: 0 },
  ],
};

const BASE = __ENV.WORKLOAD_URL || 'http://workload:8080';

export function setup() {
  const res = http.get(`${BASE}/api/_meta?sample=2000`);
  if (res.status !== 200) throw new Error(`/_meta returned ${res.status}`);
  const meta = res.json();
  console.log(`[setup] accounts=${meta.account_ids.length} subscriptions=${meta.subscription_ids.length}`);
  return meta;
}

function pick(arr) { return arr[Math.floor(Math.random() * arr.length)]; }

export default function (meta) {
  group('writes', () => {
    http.post(
      `${BASE}/api/payments`,
      JSON.stringify({ account_id: pick(meta.account_ids), amount: Math.round(Math.random() * 50000) / 100 }),
      { headers: { 'Content-Type': 'application/json' }, tags: { endpoint: 'payment_create' } },
    );

    http.post(
      `${BASE}/api/usage`,
      JSON.stringify({
        subscription_id: pick(meta.subscription_ids),
        service_id: pick(meta.service_ids),
        quantity: Math.round(Math.random() * 10000) / 10,
      }),
      { headers: { 'Content-Type': 'application/json' }, tags: { endpoint: 'usage_push' } },
    );

    if (Math.random() < 0.3) {
      http.patch(
        `${BASE}/api/subscriptions/${pick(meta.subscription_ids)}/status`,
        JSON.stringify({ status: 'active' }),
        { headers: { 'Content-Type': 'application/json' }, tags: { endpoint: 'subscription_status_update' } },
      );
    }
  });
  sleep(0.1);
}
