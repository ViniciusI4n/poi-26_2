import http from 'k6/http';
import { check } from 'k6';

const baseUrl = __ENV.BASE || 'http://192.168.49.2:30082';
const seedLinkCount = 50;
const resolveRatio = 0.8;
const jsonHeaders = { headers: { 'Content-Type': 'application/json' } };

export const options = {
  stages: [
    { duration: '2m', target: 10 },
    { duration: '3m', target: 50 },
    { duration: '3m', target: 150 },
    { duration: '2m', target: 0 },
  ],
};

function createLink(url) {
  return http.post(`${baseUrl}/api/links`, JSON.stringify({ url }), jsonHeaders);
}

function resolveLink(code) {
  return http.get(`${baseUrl}/${code}`, { redirects: 0 });
}

export function setup() {
  const codes = [];
  for (let i = 0; i < seedLinkCount; i++) {
    const response = createLink(`https://example.com/pagina-${i}`);
    if (response.status === 201) codes.push(response.json('code'));
  }
  return { codes };
}

export default function shortenerTraffic(data) {
  if (Math.random() < resolveRatio) {
    const code = data.codes[Math.floor(Math.random() * data.codes.length)];
    check(resolveLink(code), { 'link resolvido': (r) => r.status === 302 });
  } else {
    const response = createLink(`https://example.com/nova-${__VU}-${__ITER}`);
    check(response, { 'link criado': (r) => r.status === 201 });
  }
}
