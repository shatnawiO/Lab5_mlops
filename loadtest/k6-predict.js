// Checkpoint 3: load test /predict through the Gateway and watch the HPA scale.
//   k6 run loadtest/k6-predict.js                          (API port-forwarded to localhost:8080)
//   k6 run -e BASE_URL=http://<gateway-ip> loadtest/k6-predict.js
// In another terminal:  kubectl -n churn get hpa churn-api -w
//
// The thresholds mirror the SLO (SLO.md): the run fails if more than 0.5% of requests fail
// or if p95 latency goes above 250 ms.
//
// Sizing (measured on one uvicorn process): about 12 ms of CPU per /predict, so one full core serves
// ~80 req/s and one pod at its 500m limit ~40 req/s. 30 VUs with a 0.25 s pause ask for ~100 req/s:
// more than 2 pods can serve (the HPA must scale), well within 6 pods (~240 req/s).
import http from 'k6/http';
import { check, sleep } from 'k6';

const BASE_URL = __ENV.BASE_URL || 'http://localhost:8080';

export const options = {
  scenarios: {
    ramp: {
      executor: 'ramping-vus',
      startVUs: 0,
      stages: [
        { duration: '1m', target: 5 },    // warm up (~15 req/s)
        { duration: '2m', target: 30 },   // push CPU past the 60% target: the HPA adds pods
        { duration: '3m', target: 30 },   // hold (~100 req/s): latency recovers as new pods become Ready
        { duration: '1m', target: 0 },    // ramp down: the HPA removes pods after its 60 s window
      ],
      gracefulRampDown: '10s',
    },
  },
  thresholds: {
    'http_req_failed{name:predict}': ['rate<0.005'],
    'http_req_duration{name:predict}': ['p(95)<250'],
    checks: ['rate>0.99'],
  },
};

const CONTRACTS = ['month-to-month', 'one-year', 'two-year'];
const INTERNET = ['dsl', 'fiber', 'none'];

function pick(list) {
  return list[Math.floor(Math.random() * list.length)];
}

// Customers drawn from roughly the same ranges as the training data (churn_v1.csv),
// so the prediction-distribution panel shows a realistic spread.
function customer() {
  return {
    tenure_months: Math.floor(Math.random() * 73),
    monthly_charges: Math.round((12 + Math.random() * 118) * 100) / 100,
    contract: pick(CONTRACTS),
    internet_service: pick(INTERNET),
    support_calls: Math.floor(Math.random() * 7),
  };
}

export default function () {
  const res = http.post(`${BASE_URL}/predict`, JSON.stringify(customer()), {
    headers: { 'Content-Type': 'application/json' },
    tags: { name: 'predict' },
  });
  check(res, {
    'status is 200': (r) => r.status === 200,
    'has a probability': (r) => r.status === 200 && r.json('churn_probability') !== undefined,
  });
  sleep(0.25);
}
