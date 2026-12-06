// k6 load test for the agent. Settings come from environment variables, so one script serves every test.
import http from 'k6/http';
import { check, sleep } from 'k6';

const questions = ['Where is my order?', 'What is your return policy?', 'Can I change my address?', 'Where is my order A-1001?'];

export const options = {
  stages: [
    { duration: __ENV.RAMP || '30s', target: Number(__ENV.VUS || 5) },
    { duration: __ENV.HOLD || '3m', target: Number(__ENV.VUS || 5) },
    { duration: '30s', target: 0 },
  ],
  thresholds: { http_req_failed: ['rate<0.05'], http_req_duration: ['p(95)<20000'] },
};

export default function () {
  const q = questions[Math.floor(Math.random() * questions.length)];
  const r = http.post(`${__ENV.TARGET || 'http://triage-agent.agents.svc'}/ask`, JSON.stringify({ question: q }),
    { headers: { 'Content-Type': 'application/json' } });
  check(r, { 'status is 200': (x) => x.status === 200 });
  sleep(Number(__ENV.THINK || 0.5));
}
