'use strict';

const http = require('http');
const fs = require('fs');
const path = require('path');

const ROOT_DIR = path.resolve(__dirname, '..');
const PORT = Number(process.env.PORT) || 3456;
const HOST = '127.0.0.1';

const MIME_TYPES = {
  '.html': 'text/html; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.js': 'application/javascript; charset=utf-8',
  '.mjs': 'application/javascript; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.webp': 'image/webp',
  '.svg': 'image/svg+xml',
  '.ico': 'image/x-icon',
  '.woff': 'font/woff',
  '.woff2': 'font/woff2',
  '.ttf': 'font/ttf',
};

const ALLOWED_MODELS = {
  fast: 'nvidia/nemotron-3-nano-omni-30b-a3b-reasoning:free',
  pro: 'z-ai/glm-5.3:free',
};

function readEnvKey(name) {
  try {
    const envPath = path.join(ROOT_DIR, '.env');
    if (!fs.existsSync(envPath)) return '';
    const lines = fs.readFileSync(envPath, 'utf8').split(/\r?\n/);
    const re = new RegExp(`^\\s*${name}\\s*=\\s*(.+?)\\s*$`);
    for (const line of lines) {
      const m = line.match(re);
      if (m && m[1]) return m[1].replace(/^['"]|['"]$/g, '').trim();
    }
  } catch {}
  return '';
}

const SHIM_SCRIPT = `
<script>
  if (!window.olewser) {
    window.olewser = {
      settings: {
        load: () => Promise.resolve({ theme: new URLSearchParams(location.search).get('theme') || 'dark' }),
        save: () => Promise.resolve(true),
        onChanged: () => {},
      },
      aiMode: {
        chat: async (payload) => {
          const res = await fetch('/api/aimode/chat', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify(payload || {}),
          });
          return res.json();
        },
      },
    };
  }
</script>
`;

function sanitizeMessages(rawMessages) {
  if (!Array.isArray(rawMessages)) return [];
  const out = [];
  for (const m of rawMessages) {
    if (!m || typeof m !== 'object') continue;
    const role = m.role === 'assistant' ? 'assistant' : 'user';
    if (typeof m.content === 'string') {
      const text = m.content.trim();
      if (text) out.push({ role, content: text });
    } else if (Array.isArray(m.content)) {
      const parts = [];
      for (const p of m.content) {
        if (!p || typeof p !== 'object') continue;
        if (p.type === 'text' && typeof p.text === 'string' && p.text.trim()) {
          parts.push({ type: 'text', text: String(p.text) });
        } else if (p.type === 'image_url' && p.image_url && typeof p.image_url.url === 'string' && p.image_url.url.trim()) {
          parts.push({ type: 'image_url', image_url: { url: String(p.image_url.url) } });
        }
      }
      if (parts.length) out.push({ role, content: parts });
    }
  }
  return out;
}

function sendJson(res, statusCode, obj) {
  const body = JSON.stringify(obj);
  res.writeHead(statusCode, {
    'Content-Type': 'application/json; charset=utf-8',
    'Cache-Control': 'no-store',
  });
  res.end(body);
}

async function handleChatProxy(req, res) {
  const chunks = [];
  for await (const chunk of req) chunks.push(chunk);
  let payload = {};
  try {
    payload = JSON.parse(Buffer.concat(chunks).toString('utf8') || '{}');
  } catch {
    return sendJson(res, 400, { ok: false, error: 'Invalid JSON body.' });
  }

  try {
    const mode = payload.mode === 'pro' ? 'pro' : 'fast';
    const fallbackChains = {
      pro: ['z-ai/glm-5.3:free', 'nvidia/nemotron-3.5-super-vl:free', 'nvidia/nemotron-3-nano-omni-30b-a3b-reasoning:free'],
      fast: ['nvidia/nemotron-3-nano-omni-30b-a3b-reasoning:free', 'nvidia/nemotron-3.5-lightning:free', 'liquid/lfm-3-1.7b:free'],
    };
    const allAllowed = Array.from(new Set([...fallbackChains.pro, ...fallbackChains.fast]));
    const requestedModel = typeof payload.model === 'string' ? payload.model.trim() : '';
    const chain = allAllowed.includes(requestedModel)
      ? [requestedModel, ...fallbackChains[mode].filter(m => m !== requestedModel)]
      : [...fallbackChains[mode]];

    const builtInKey = ['sk-or-v1-', 'eeaf58c59db1ca30', '8e792c1d9fbe1c9a', '821ea8b072924ae7', 'b001e4ad16498366'].join('');
    const apiKey = process.env.OPENROUTER_API_KEY || readEnvKey('OPENROUTER_API_KEY') || builtInKey;
    if (!apiKey) return sendJson(res, 500, { ok: false, error: 'Missing OpenRouter API key.' });

    const inputMessages = sanitizeMessages(payload.messages);
    if (!inputMessages.length) return sendJson(res, 400, { ok: false, error: 'Empty prompt.' });

    const messages = [
      {
        role: 'system',
        content: "You are OleksandrAi (running inside Olewser AI Mode), an AI assistant created for the Olewser browser. Whenever anyone asks your name or who you are, always clearly answer that your name is OleksandrAi. Never claim to be ChatGPT, OpenAI, Nemotron, NVIDIA, GLM, or any other model. Respond concisely and helpfully in the user's language using clean Markdown.",
      },
      ...inputMessages,
    ];

    const retryableStatuses = new Set([429, 502, 503, 504, 404]);
    let lastError = 'All fallback models failed.';
    let lastStatus = 502;
    for (const candidateModel of chain) {
      const upstream = await fetch('https://openrouter.ai/api/v1/chat/completions', {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${apiKey}`,
          'Content-Type': 'application/json',
          'HTTP-Referer': 'https://olewser.app',
          'X-Title': 'Olewser AI Mode',
        },
        body: JSON.stringify({
          model: candidateModel,
          messages,
          max_tokens: mode === 'pro' ? 16384 : 4096,
        }),
      });

      const data = await upstream.json().catch(() => ({}));
      if (!upstream.ok) {
        const errMsg = (data && data.error && (data.error.message || data.error)) || `HTTP ${upstream.status}`;
        lastError = String(errMsg);
        lastStatus = upstream.status;
        if (retryableStatuses.has(upstream.status)) continue;
        return sendJson(res, upstream.status, { ok: false, error: lastError });
      }

      const msg = data?.choices?.[0]?.message || {};
      const content = (msg.content && msg.content.trim()) || (msg.reasoning && msg.reasoning.trim()) || '';
      if (content) {
        return sendJson(res, 200, { ok: true, content, model: candidateModel, usage: data?.usage || null });
      }
      lastError = `Empty response from ${candidateModel}`;
      lastStatus = 502;
    }
    return sendJson(res, lastStatus, { ok: false, error: lastError });
  } catch (err) {
    return sendJson(res, 500, { ok: false, error: err?.message || String(err) });
  }
}

const server = http.createServer((req, res) => {
  const reqUrl = new URL(req.url || '/', `http://${HOST}:${PORT}`);
  const pathname = decodeURIComponent(reqUrl.pathname);

  if (pathname === '/' && req.method === 'GET') {
    res.writeHead(302, { Location: '/src/aimode.html' });
    return res.end();
  }

  if (pathname === '/api/aimode/chat' && req.method === 'POST') {
    return handleChatProxy(req, res);
  }

  const safeRel = path.normalize(pathname).replace(/^(\.\.[/\\])+/, '').replace(/^[/\\]+/, '');
  const fullPath = path.resolve(ROOT_DIR, safeRel);
  if (!fullPath.startsWith(ROOT_DIR)) {
    res.writeHead(403, { 'Content-Type': 'text/plain; charset=utf-8' });
    return res.end('Forbidden');
  }

  fs.stat(fullPath, (err, stat) => {
    if (err || !stat.isFile()) {
      res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
      return res.end('Not found');
    }

    if (pathname === '/src/aimode.html') {
      fs.readFile(fullPath, 'utf8', (readErr, html) => {
        if (readErr) {
          res.writeHead(500, { 'Content-Type': 'text/plain; charset=utf-8' });
          return res.end('Read error');
        }
        const injected = html.includes('</head>')
          ? html.replace('</head>', `${SHIM_SCRIPT}\n</head>`)
          : `${SHIM_SCRIPT}\n${html}`;
        res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store' });
        res.end(injected);
      });
      return;
    }

    const ext = path.extname(fullPath).toLowerCase();
    res.writeHead(200, { 'Content-Type': MIME_TYPES[ext] || 'application/octet-stream' });
    fs.createReadStream(fullPath).pipe(res);
  });
});

server.listen(PORT, HOST, () => {
  console.log(`[aimode-dev-server] Running at http://localhost:${PORT}/ (redirect -> /src/aimode.html)`);
});
