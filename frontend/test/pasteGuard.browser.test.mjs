import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

import { createServer } from 'vite';

const root = fileURLToPath(new URL('..', import.meta.url));
const profile = await mkdtemp(path.join(os.tmpdir(), 'codebattle-paste-'));
const fixture = await mkdtemp(path.join(root, '.paste-test-'));
const server = await createServer({
  configFile: false,
  root,
  optimizeDeps: { noDiscovery: true },
  resolve: { alias: [
    { find: '@mantine/notifications', replacement: path.join(fixture, 'stub.js') },
    { find: '@/i18n', replacement: path.join(fixture, 'stub.js') },
    { find: 'monaco-editor/esm/vs', replacement: path.join(root, 'node_modules/monaco-editor/esm/vs') },
  ] },
  server: { host: '127.0.0.1', port: 0, watch: null },
});
let chrome;
let socket;
const pause = () => new Promise((resolve) => setTimeout(resolve, 100));

try {
  await writeFile(path.join(fixture, 'stub.js'), `export const notifications = { show: (n) => { window.notices = (window.notices || 0) + 1; } }; export const t = (s) => s;`);
  await writeFile(path.join(fixture, 'index.html'), `<!doctype html>
    <div id="editor" style="height:400px;width:800px"></div>
    <script>window.addEventListener('error', (e) => { window.__err = String(e.message); }); window.addEventListener('unhandledrejection', (e) => { window.__err = String(e.reason && e.reason.stack || e.reason); });</script>
    <script type="module">
      import * as monaco from '/node_modules/monaco-editor/esm/vs/editor/editor.api.js';
      import { guardOwnEditor } from '/src/features/game/editor/pasteGuard.ts';
      window.testEditor = monaco.editor.create(document.getElementById('editor'), {value:'def solution(a):\\n    return a\\n',language:'python'});
      window.blocked = [];
      guardOwnEditor(window.testEditor, (type) => window.blocked.push(type));
      window.testEditor.focus();
      window.ready = true;
    </script>`);
  await server.listen();
  chrome = spawn(process.env.CHROMIUM_PATH || 'chromium', [
    '--headless', '--no-sandbox', '--disable-gpu', '--remote-debugging-port=0',
    `--user-data-dir=${profile}`, 'about:blank',
  ], { stdio: 'ignore' });
  let launchError;
  chrome.on('error', (error) => { launchError = error; });
  let port;
  for (let i = 0; i < 100 && !port; i++) {
    if (launchError) throw launchError;
    try { port = (await readFile(path.join(profile, 'DevToolsActivePort'), 'utf8')).split('\n')[0]; } catch { await pause(); }
  }
  assert.ok(port, 'Chromium did not start (override its executable with CHROMIUM_PATH)');
  const info = await (await fetch(`http://127.0.0.1:${port}/json/version`)).json();
  socket = new WebSocket(info.webSocketDebuggerUrl);
  await new Promise((resolve, reject) => {
    socket.addEventListener('open', resolve, { once: true });
    socket.addEventListener('error', reject, { once: true });
  });
  let id = 0;
  const pending = new Map();
  socket.addEventListener('message', ({ data }) => {
    const message = JSON.parse(data);
    const request = pending.get(message.id);
    if (!request) return;
    pending.delete(message.id);
    clearTimeout(request.timeout);
    if (message.error) request.reject(new Error(JSON.stringify(message.error)));
    else request.resolve(message.result);
  });
  const call = (method, params = {}, sessionId) => new Promise((resolve, reject) => {
    const requestId = ++id;
    const timeout = setTimeout(() => reject(new Error(`CDP timeout: ${method}`)), 10_000);
    pending.set(requestId, { resolve, reject, timeout });
    socket.send(JSON.stringify({ id: requestId, method, params, sessionId }));
  });
  const url = `http://127.0.0.1:${server.httpServer.address().port}/${path.basename(fixture)}/index.html`;
  const { targetId } = await call('Target.createTarget', { url });
  const { sessionId } = await call('Target.attachToTarget', { targetId, flatten: true });
  const evaluate = async (expression) => {
    const result = await call('Runtime.evaluate', { expression, returnByValue: true, awaitPromise: true }, sessionId);
    assert.equal(result.exceptionDetails, undefined, JSON.stringify(result.exceptionDetails));
    return result.result.value;
  };
  for (let i = 0; i < 200; i++) {
    if (await evaluate('window.ready')) break;
    await pause();
  }
  assert.equal(await evaluate('window.ready'), true, 'Monaco did not load: ' + (await evaluate('window.__err')));
  const reset = "window.testEditor.setValue('def solution(a):\\n    return a\\n');window.testEditor.setPosition({lineNumber:2,column:13});window.testEditor.focus();window.blocked=[];window.notices=0";
  const original = 'def solution(a):\n    return a\n';
  const text = () => evaluate('window.testEditor.getValue()');
  const settle = () => new Promise((r) => setTimeout(r, 50));

  // 1. A whole solution arriving as an IME / keyboard commit (Android long-press Paste): reverted.
  await evaluate(reset);
  const solution = '\nimport math\ndef helper(x):\n    return math.floor(x * 2) + sum(range(x))';
  await call('Input.insertText', { text: solution }, sessionId);
  await settle();
  assert.equal(await text(), original, 'external text inserted as typing must be undone');
  assert.deepEqual(await evaluate('window.blocked'), ['paste_blocked']);
  assert.equal(await evaluate('window.notices'), 1);

  // 2. Ordinary typing and word commits stay.
  await evaluate(reset);
  await call('Input.insertText', { text: ' + 1' }, sessionId);
  await call('Input.insertText', { text: 'print' }, sessionId);
  await settle();
  assert.equal(await text(), 'def solution(a):\n    return a + 1print\n');
  assert.deepEqual(await evaluate('window.blocked'), []);

  // 3. Text already in the editor (moving my own code) may come back in as one commit.
  await evaluate(reset);
  await call('Input.insertText', { text: ' if a else solution(a):  # def solution(a):' }, sessionId);
  await settle();
  assert.deepEqual(await evaluate('window.blocked'), ['paste_blocked'], 'new long text is blocked');
  await evaluate(reset);
  await evaluate("window.testEditor.setValue('def solution(a):\\n    return a + 1000000 * 3 + 2000000 * 4\\n');window.testEditor.setPosition({lineNumber:3,column:1});window.testEditor.focus();window.blocked=[]");
  await call('Input.insertText', { text: '    return a + 1000000 * 3 + 2000000 * 4' }, sessionId);
  await settle();
  assert.deepEqual(await evaluate('window.blocked'), [], 'my own code may be re-inserted');

  // 4. Neither undo nor redo brings a refused paste back.
  await evaluate(reset);
  await call('Input.insertText', { text: solution }, sessionId);
  await settle();
  for (const command of ['undo', 'redo']) {
    await evaluate(`window.testEditor.trigger('t', '${command}', null)`);
    await settle();
    assert.ok(!(await text()).includes('helper'), `${command} must not bring the refused paste back`);
  }
  console.log('Paste guard browser checks passed');
} finally {
  socket?.close();
  if (chrome?.pid && chrome.exitCode === null) {
    const exited = new Promise((resolve) => chrome.once('exit', resolve));
    chrome.kill();
    await exited;
  }
  await server.close();
  await rm(fixture, { recursive: true, force: true });
  await rm(profile, { recursive: true, force: true });
}
