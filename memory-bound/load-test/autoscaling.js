import http from 'k6/http';
import { check } from 'k6';

const baseUrl = __ENV.BASE || 'http://192.168.49.2:30081';
const fullScanRatio = Number(__ENV.SCAN || 0.1);
const studentByIdRatio = 0.5;
const historyRatio = 0.3;

export const options = {
  stages: [
    { duration: '2m', target: 10 },
    { duration: '3m', target: 50 },
    { duration: '3m', target: 150 },
    { duration: '2m', target: 0 },
  ],
};

function randomStudentId(totalStudents) {
  return 1 + Math.floor(Math.random() * totalStudents);
}

function fullScanRequest() {
  const endpoints = [
    `${baseUrl}/students/stats`,
    `${baseUrl}/students/ranking?top=10`,
    `${baseUrl}/students/search?name=an`,
  ];
  return http.get(endpoints[Math.floor(Math.random() * endpoints.length)]);
}

function studentByIdRequest(totalStudents) {
  return http.get(`${baseUrl}/students/${randomStudentId(totalStudents)}`);
}

function historyRequest(totalStudents) {
  return http.get(`${baseUrl}/students/${randomStudentId(totalStudents)}/history`);
}

function pageRequest(totalStudents) {
  const offset = Math.floor(Math.random() * totalStudents);
  return http.get(`${baseUrl}/students?offset=${offset}&limit=20`);
}

export function setup() {
  const health = http.get(`${baseUrl}/health`);
  return { totalStudents: health.json('students') || 1000 };
}

export default function studentsTraffic(data) {
  const roll = Math.random();
  let response;
  if (roll < fullScanRatio) {
    response = fullScanRequest();
  } else if (roll < fullScanRatio + studentByIdRatio) {
    response = studentByIdRequest(data.totalStudents);
  } else if (roll < fullScanRatio + studentByIdRatio + historyRatio) {
    response = historyRequest(data.totalStudents);
  } else {
    response = pageRequest(data.totalStudents);
  }
  check(response, { 'resposta 2xx': (r) => r.status >= 200 && r.status < 300 });
}
