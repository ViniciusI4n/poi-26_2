import http from 'k6/http';
import { check } from 'k6';

const baseUrl = __ENV.BASE || 'http://192.168.49.2:30080';
const difficulty = Number(__ENV.DIFF || 5);

export const options = {
  stages: [
    { duration: '2m', target: 5 },
    { duration: '3m', target: 15 },
    { duration: '3m', target: 40 },
    { duration: '2m', target: 0 },
  ],
};

export default function proofOfWorkRequest() {
  const payload = JSON.stringify({ data: `vu-${__VU}-iter-${__ITER}`, difficulty });
  const response = http.post(`${baseUrl}/api/pow`, payload, {
    headers: { 'Content-Type': 'application/json' },
    timeout: '120s',
  });
  check(response, { 'pow resolvido': (r) => r.status === 200 });
}
