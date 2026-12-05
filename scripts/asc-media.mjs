#!/usr/bin/env node
// Uploads one App Store screenshot or app preview into a set (reserve, upload parts, commit).
// Usage: node scripts/asc-media.mjs screenshot|preview <set-id> <file>
// API calls go through scripts/asc.mjs, so the token never appears here.
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import crypto from 'node:crypto';
import {execFileSync, spawnSync} from 'node:child_process';

const [kind, setId, file] = process.argv.slice(2);
if (!['screenshot', 'preview'].includes(kind) || !setId || !file) {
  console.error('Usage: node scripts/asc-media.mjs screenshot|preview <set-id> <file>');
  process.exit(2);
}
const here = path.dirname(new URL(import.meta.url).pathname);
const api = (method, route, body) => {
  const args = [path.join(here, 'asc.mjs'), method, route];
  if (body) {
    const tmp = path.join(fs.mkdtempSync(path.join(os.tmpdir(), 'asc-')), 'body.json');
    fs.writeFileSync(tmp, JSON.stringify(body));
    args.push(tmp);
  }
  return JSON.parse(execFileSync('node', args, {encoding: 'utf8', maxBuffer: 16 * 1024 * 1024}));
};

const type = kind === 'screenshot' ? 'appScreenshots' : 'appPreviews';
const setType = kind === 'screenshot' ? 'appScreenshotSet' : 'appPreviewSet';
const data = fs.readFileSync(file);
const attributes = {fileName: path.basename(file), fileSize: data.length};
if (kind === 'preview') attributes.mimeType = 'video/mp4';
const reserved = api('POST', `/v1/${type}`, {
  data: {type, attributes, relationships: {[setType]: {data: {type: setType + 's', id: setId}}}},
}).data;
for (const op of reserved.attributes.uploadOperations) {
  const headers = op.requestHeaders.flatMap(h => ['--header', `${h.name}: ${h.value}`]);
  const part = data.subarray(op.offset, op.offset + op.length);
  const result = spawnSync('curl', ['--ipv4', '--silent', '--show-error', '--fail', '--request', op.method,
    ...headers, '--data-binary', '@-', '--url', op.url, '--max-time', '300'], {input: part});
  if (result.status !== 0) throw new Error(`part upload failed: ${result.stderr}`);
}
const checksum = crypto.createHash('md5').update(data).digest('hex');
api('PATCH', `/v1/${type}/${reserved.id}`, {
  data: {type, id: reserved.id, attributes: {uploaded: true, sourceFileChecksum: checksum}},
});
console.log(`${kind} ${path.basename(file)} -> ${reserved.id}`);
