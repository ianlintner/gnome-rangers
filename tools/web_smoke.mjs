#!/usr/bin/env node
/**
 * Real-Chrome smoke & screenshot capture runner for the pre-gzipped Gnome Rangers web export.
 *
 * Zero external / paid npm dependencies: drives Google Chrome directly over CDP using Node's
 * built-in http, crypto, child_process, zlib, and WebSocket modules.
 *
 * Serves --dir over local HTTP with exact MIME types (.gz -> application/octet-stream, no
 * Content-Encoding: gzip) and the route-matching 'unsafe-eval'-free Content-Security-Policy
 * computed from index.html's single inline <script>.
 *
 * Usage:
 *   node tools/web_smoke.mjs --dir build/web --out build/web-captures
 *                            [--chrome /path/to/chrome] [--max-wire-mb 35] [--timeout 180]
 */

import { spawn } from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import zlib from 'node:zlib';

const BYTES_PER_MB = 1_000_000;
const BYTES_PER_MIB = 1_048_576;

const MIME = {
	'.html': 'text/html; charset=utf-8',
	'.js': 'text/javascript; charset=utf-8',
	'.mjs': 'text/javascript; charset=utf-8',
	'.css': 'text/css; charset=utf-8',
	'.wasm': 'application/wasm',
	'.gz': 'application/octet-stream',
	'.pck': 'application/octet-stream',
	'.webp': 'image/webp',
	'.png': 'image/png',
	'.jpg': 'image/jpeg',
	'.jpeg': 'image/jpeg',
	'.ico': 'image/x-icon',
	'.svg': 'image/svg+xml',
	'.json': 'application/json',
};

// Menu button centers at 1280x720 (verified against MenuScreen layout in ui/menus/menu.gd).
const TITLE_NEW_GAME_BTN = { x: 640, y: 400 };
const PAUSE_RESUME_BTN = { x: 640, y: 292 };

function requireArgValue(argv, index, flag) {
	if (index + 1 >= argv.length) {
		throw new Error(`${flag} requires a value`);
	}
	const val = argv[index + 1];
	if (typeof val !== 'string' || val.trim() === '') {
		throw new Error(`${flag} requires a non-empty value`);
	}
	return val;
}

function parsePositiveNumber(raw, flag) {
	if (typeof raw !== 'string' || raw.trim() === '') {
		throw new Error(`${flag} must be a positive finite number (got ${JSON.stringify(raw)})`);
	}
	const num = Number(raw);
	if (!Number.isFinite(num) || num <= 0) {
		throw new Error(`${flag} must be a positive finite number (got ${JSON.stringify(raw)})`);
	}
	return num;
}

function parseArgs(argv) {
	const opts = {
		dir: 'build/web',
		out: 'build/web-captures',
		chrome: process.env.CHROME || '',
		maxWireMb: 35,
		timeoutSec: 180,
	};
	for (let i = 0; i < argv.length; i += 1) {
		const arg = argv[i];
		if (arg === '--dir') {
			opts.dir = requireArgValue(argv, i, '--dir');
			i += 1;
		} else if (arg === '--out') {
			opts.out = requireArgValue(argv, i, '--out');
			i += 1;
		} else if (arg === '--chrome') {
			opts.chrome = requireArgValue(argv, i, '--chrome');
			i += 1;
		} else if (arg === '--max-wire-mb') {
			opts.maxWireMb = parsePositiveNumber(requireArgValue(argv, i, '--max-wire-mb'), '--max-wire-mb');
			i += 1;
		} else if (arg === '--timeout') {
			opts.timeoutSec = parsePositiveNumber(requireArgValue(argv, i, '--timeout'), '--timeout');
			i += 1;
		} else if (arg === '-h' || arg === '--help') {
			console.log(
				'Usage: node tools/web_smoke.mjs --dir build/web --out build/web-captures [--chrome PATH] [--max-wire-mb 35] [--timeout 180]'
			);
			process.exit(0);
		} else {
			throw new Error(`Unknown argument: ${arg}`);
		}
	}
	return opts;
}

function findChrome(explicitPath) {
	const candidates = explicitPath
		? [explicitPath]
		: process.platform === 'darwin'
			? ['/Applications/Google Chrome.app/Contents/MacOS/Google Chrome']
			: ['/usr/bin/google-chrome', '/usr/bin/chromium', '/usr/bin/chromium-browser'];
	for (const p of candidates) {
		if (p && fs.existsSync(p)) return p;
	}
	throw new Error(`Chrome binary not found (tried: ${candidates.join(', ')})`);
}

function computeInlineScriptHash(htmlText) {
	const hashes = [];
	const re = /<script([^>]*)>([\s\S]*?)<\/script>/gi;
	let m;
	while ((m = re.exec(htmlText)) !== null) {
		const attrs = m[1];
		const body = m[2];
		if (/\bsrc\s*=/i.test(attrs)) continue;
		const digest = crypto.createHash('sha256').update(body, 'utf8').digest('base64');
		hashes.push(`'sha256-${digest}'`);
	}
	if (hashes.length !== 1) {
		throw new Error(`Expected exactly 1 inline <script> in index.html, found ${hashes.length}`);
	}
	return hashes[0];
}

function startStaticServer(rootDir, cspHeader) {
	const resolvedRoot = fs.realpathSync(path.resolve(rootDir));
	const requestLog = [];
	const server = http.createServer((req, res) => {
		let reqPath = String(req.url || '/');
		try {
			const method = (req.method || 'GET').toUpperCase();
			if (method !== 'GET' && method !== 'HEAD') {
				requestLog.push({ path: reqPath, status: 405 });
				res.writeHead(405, { Allow: 'GET, HEAD' });
				res.end('Method Not Allowed');
				return;
			}

			let parsed;
			try {
				parsed = new URL(req.url || '/', 'http://127.0.0.1');
				reqPath = decodeURIComponent(parsed.pathname === '/' ? '/index.html' : parsed.pathname);
			} catch {
				requestLog.push({ path: String(req.url || ''), status: 400 });
				res.writeHead(400);
				res.end('Bad Request');
				return;
			}
			if (reqPath.includes('\0')) {
				requestLog.push({ path: reqPath, status: 400 });
				res.writeHead(400);
				res.end('Bad Request');
				return;
			}

			const filePath = path.resolve(resolvedRoot, '.' + reqPath);
			if (!filePath.startsWith(resolvedRoot + path.sep) && filePath !== resolvedRoot) {
				requestLog.push({ path: reqPath, status: 403 });
				res.writeHead(403);
				res.end('Forbidden');
				return;
			}

			let realFile;
			try {
				realFile = fs.realpathSync(filePath);
			} catch (err) {
				if (err && (err.code === 'ENOENT' || err.code === 'ENOTDIR')) {
					requestLog.push({ path: reqPath, status: 404 });
					res.writeHead(404);
					res.end('Not Found');
					return;
				}
				const status = err && err.code === 'EACCES' ? 403 : 500;
				requestLog.push({ path: reqPath, status });
				res.writeHead(status);
				res.end(status === 403 ? 'Forbidden' : 'Internal Server Error');
				return;
			}

			if (!realFile.startsWith(resolvedRoot + path.sep) && realFile !== resolvedRoot) {
				requestLog.push({ path: reqPath, status: 403 });
				res.writeHead(403);
				res.end('Forbidden');
				return;
			}

			let stat;
			try {
				stat = fs.statSync(realFile);
			} catch (err) {
				const status = err && err.code === 'ENOENT' ? 404 : 500;
				requestLog.push({ path: reqPath, status });
				res.writeHead(status);
				res.end(status === 404 ? 'Not Found' : 'Internal Server Error');
				return;
			}
			if (!stat.isFile()) {
				requestLog.push({ path: reqPath, status: 404 });
				res.writeHead(404);
				res.end('Not Found');
				return;
			}

			let data;
			try {
				data = fs.readFileSync(realFile);
			} catch (err) {
				const status = err && err.code === 'EACCES' ? 403 : 500;
				requestLog.push({ path: reqPath, status });
				res.writeHead(status);
				res.end(status === 403 ? 'Forbidden' : 'Internal Server Error');
				return;
			}

			const ext = path.extname(realFile).toLowerCase();
			const contentType = MIME[ext] || 'application/octet-stream';
			requestLog.push({ path: reqPath, status: 200, bytes: data.length, contentType });
			res.writeHead(200, {
				'Content-Type': contentType,
				'Content-Length': String(data.length),
				'Cache-Control': 'no-store',
				'X-Content-Type-Options': 'nosniff',
				'Content-Security-Policy': cspHeader,
			});
			res.end(method === 'HEAD' ? undefined : data);
		} catch {
			requestLog.push({ path: reqPath, status: 500 });
			if (!res.headersSent) {
				res.writeHead(500);
			}
			if (!res.writableEnded) {
				res.end('Internal Server Error');
			}
		}
	});
	return new Promise((resolve, reject) => {
		server.once('error', reject);
		server.listen(0, '127.0.0.1', () => {
			const addr = server.address();
			resolve({
				server,
				baseUrl: `http://127.0.0.1:${addr.port}`,
				requestLog,
				resetLog() {
					requestLog.length = 0;
				},
			});
		});
	});
}

class CDPClient {
	constructor(wsUrl, defaultTimeoutMs = 30000) {
		this.wsUrl = wsUrl;
		this.defaultTimeoutMs = defaultTimeoutMs;
		this.ws = null;
		this.nextId = 1;
		this.pending = new Map();
		this.listeners = new Map();
		this.closed = false;
		this.closeError = null;
	}

	_failAllPending(err) {
		this.closed = true;
		if (!this.closeError) {
			this.closeError = err;
		}
		for (const [, entry] of this.pending) {
			if (entry.timer) clearTimeout(entry.timer);
			entry.reject(err);
		}
		this.pending.clear();
	}

	async connect(timeoutMs = this.defaultTimeoutMs) {
		this.closed = false;
		this.closeError = null;
		const ws = new WebSocket(this.wsUrl);
		this.ws = ws;
		await new Promise((resolve, reject) => {
			let settled = false;
			const timer = setTimeout(() => {
				if (settled) return;
				settled = true;
				try {
					ws.close();
				} catch {
					// ignore close errors on timed-out connect
				}
				reject(new Error(`CDP WS connect timed out after ${timeoutMs}ms`));
			}, Math.max(1, Math.floor(timeoutMs)));

			const onOpen = () => {
				if (settled) return;
				settled = true;
				clearTimeout(timer);
				ws.removeEventListener('error', onError);
				ws.removeEventListener('close', onCloseEarly);
				resolve();
			};
			const onError = (e) => {
				if (settled) return;
				settled = true;
				clearTimeout(timer);
				ws.removeEventListener('open', onOpen);
				ws.removeEventListener('close', onCloseEarly);
				reject(new Error(`CDP WS error: ${e.message || e}`));
			};
			const onCloseEarly = (e) => {
				if (settled) return;
				settled = true;
				clearTimeout(timer);
				ws.removeEventListener('open', onOpen);
				ws.removeEventListener('error', onError);
				reject(new Error(`CDP WS closed before open (code=${e.code ?? 'unknown'})`));
			};
			ws.addEventListener('open', onOpen, { once: true });
			ws.addEventListener('error', onError, { once: true });
			ws.addEventListener('close', onCloseEarly, { once: true });
		});

		ws.addEventListener('close', (e) => {
			const reason = e.reason ? ` (${e.reason})` : '';
			this._failAllPending(new Error(`CDP WS disconnected (code=${e.code ?? 'unknown'})${reason}`));
		});
		ws.addEventListener('error', (e) => {
			this._failAllPending(new Error(`CDP WS error: ${e.message || e}`));
		});
		ws.addEventListener('message', (event) => {
			let msg;
			try {
				msg = JSON.parse(String(event.data));
			} catch {
				return;
			}
			if (msg.id) {
				const entry = this.pending.get(msg.id);
				if (entry) {
					this.pending.delete(msg.id);
					if (entry.timer) clearTimeout(entry.timer);
					if (msg.error) {
						entry.reject(new Error(`CDP ${entry.method}: ${msg.error.message}`));
					} else {
						entry.resolve(msg.result);
					}
				}
			} else if (msg.method) {
				const key = `${msg.sessionId || ''}:${msg.method}`;
				for (const fn of this.listeners.get(key) || []) {
					fn(msg.params);
				}
			}
		});
	}

	send(method, params = {}, sessionId = undefined, timeoutMs = this.defaultTimeoutMs) {
		if (this.closed || !this.ws || this.ws.readyState !== WebSocket.OPEN) {
			return Promise.reject(this.closeError || new Error(`CDP ${method}: connection is not open`));
		}
		const id = this.nextId++;
		const payload = { id, method, params };
		if (sessionId) payload.sessionId = sessionId;
		const effectiveTimeout = Math.max(1, Math.floor(timeoutMs));
		return new Promise((resolve, reject) => {
			const timer = setTimeout(() => {
				if (this.pending.delete(id)) {
					reject(new Error(`CDP ${method} timed out after ${effectiveTimeout}ms`));
				}
			}, effectiveTimeout);
			this.pending.set(id, { resolve, reject, method, timer });
			try {
				this.ws.send(JSON.stringify(payload));
			} catch (err) {
				if (this.pending.delete(id)) {
					clearTimeout(timer);
					reject(err);
				}
			}
		});
	}

	on(sessionId, method, handler) {
		const key = `${sessionId || ''}:${method}`;
		if (!this.listeners.has(key)) this.listeners.set(key, []);
		this.listeners.get(key).push(handler);
	}

	close(reason = 'CDP connection closed') {
		this._failAllPending(new Error(reason));
		if (this.ws && this.ws.readyState <= WebSocket.OPEN) {
			try {
				this.ws.close();
			} catch {
				// ignore close errors
			}
		}
	}
}

function isProcessGroupAlive(pgid) {
	if (process.platform === 'win32' || typeof pgid !== 'number' || pgid <= 0) {
		return false;
	}
	try {
		process.kill(-pgid, 0);
		return true;
	} catch (err) {
		if (err && err.code === 'ESRCH') return false;
		// EPERM means at least one process in the group still exists.
		return true;
	}
}

function signalProcessTree(proc, signal) {
	if (!proc || typeof proc.pid !== 'number' || proc.pid <= 0) {
		return false;
	}
	const leaderAlive = proc.exitCode === null && proc.signalCode === null;
	if (process.platform !== 'win32') {
		try {
			process.kill(-proc.pid, signal);
			return true;
		} catch (err) {
			if (err && err.code === 'ESRCH') {
				if (!leaderAlive) return false;
				// Non-detached child: fall back to signalling direct pid below.
			} else if (err && err.code === 'EPERM') {
				if (!leaderAlive) return true;
			}
		}
	}
	if (!leaderAlive) return false;
	try {
		proc.kill(signal);
		return true;
	} catch {
		return false;
	}
}

async function terminateProcess(proc, graceMs = 5000) {
	if (!proc) return;
	const pid = typeof proc.pid === 'number' && proc.pid > 0 ? proc.pid : null;
	if (!pid) {
		proc.stderr?.destroy?.();
		return;
	}
	const isLeaderAlive = () => proc.exitCode === null && proc.signalCode === null;
	const isAnyAlive = () => isLeaderAlive() || isProcessGroupAlive(pid);

	if (!isAnyAlive()) {
		proc.stderr?.destroy?.();
		return;
	}

	const effectiveGraceMs = Math.max(50, Math.floor(graceMs));
	const giveUpMs = effectiveGraceMs + 2000;

	await new Promise((resolve) => {
		let done = false;
		let pollTimer = null;
		let killTimer = null;
		let giveUpTimer = null;

		const finish = () => {
			if (done) return;
			done = true;
			if (pollTimer) clearInterval(pollTimer);
			if (killTimer) clearTimeout(killTimer);
			if (giveUpTimer) clearTimeout(giveUpTimer);
			proc.removeListener('exit', checkDone);
			proc.removeListener('close', checkDone);
			proc.stderr?.destroy?.();
			resolve();
		};

		const checkDone = () => {
			if (!isAnyAlive()) {
				finish();
			}
		};

		proc.on('exit', checkDone);
		proc.on('close', checkDone);

		signalProcessTree(proc, 'SIGTERM');
		if (!isAnyAlive()) {
			finish();
			return;
		}

		pollTimer = setInterval(checkDone, 25);
		killTimer = setTimeout(() => {
			if (isAnyAlive()) {
				signalProcessTree(proc, 'SIGKILL');
				checkDone();
			}
		}, effectiveGraceMs);
		giveUpTimer = setTimeout(() => {
			if (isAnyAlive()) {
				signalProcessTree(proc, 'SIGKILL');
			}
			finish();
		}, giveUpMs);
	});
}

async function launchChrome(chromePath, userDataDir, timeoutMs = 20000) {
	const args = [
		'--headless=new',
		'--remote-debugging-port=0',
		`--user-data-dir=${userDataDir}`,
		'--no-first-run',
		'--no-default-browser-check',
		'--mute-audio',
		'--window-size=1280,863',
	];
	if (process.platform === 'darwin') {
		args.push('--use-angle=metal');
	}
	args.push('about:blank');

	const proc = spawn(chromePath, args, {
		stdio: ['ignore', 'ignore', 'pipe'],
		detached: process.platform !== 'win32',
	});
	try {
		const wsUrl = await new Promise((resolve, reject) => {
			let stderrBuf = '';
			let settled = false;
			const cleanupListeners = () => {
				clearTimeout(timer);
				proc.stderr.removeListener('data', onData);
				proc.removeListener('exit', onExit);
				proc.removeListener('error', onError);
			};
			const timer = setTimeout(() => {
				if (settled) return;
				settled = true;
				cleanupListeners();
				reject(new Error(`Timed out after ${timeoutMs}ms waiting for Chrome DevTools WS URL. stderr:\n${stderrBuf}`));
			}, Math.max(1, Math.floor(timeoutMs)));
			const onData = (chunk) => {
				if (settled) return;
				stderrBuf += chunk.toString('utf8');
				const match = stderrBuf.match(/DevTools listening on (ws:\/\/[^\s]+)/);
				if (match) {
					settled = true;
					cleanupListeners();
					resolve(match[1]);
				}
			};
			const onExit = (code, signal) => {
				if (settled) return;
				settled = true;
				cleanupListeners();
				reject(new Error(`Chrome exited early (code=${code}, signal=${signal}). stderr:\n${stderrBuf}`));
			};
			const onError = (err) => {
				if (settled) return;
				settled = true;
				cleanupListeners();
				reject(new Error(`Failed to spawn Chrome: ${err.message}`));
			};
			proc.stderr.on('data', onData);
			proc.once('exit', onExit);
			proc.once('error', onError);
		});
		return { proc, wsUrl };
	} catch (err) {
		await terminateProcess(proc, 2000);
		throw err;
	}
}

function sleep(ms) {
	return new Promise((r) => setTimeout(r, ms));
}

/**
 * Decode a PNG buffer (8-bit RGB or RGBA, non-interlaced) and check that it is not solid black.
 */
function assertNonBlackPng(pngBuf, label) {
	const sig = pngBuf.subarray(0, 8);
	if (!sig.equals(Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]))) {
		throw new Error(`${label}: not a valid PNG`);
	}
	let offset = 8;
	let width = 0;
	let height = 0;
	let bitDepth = 0;
	let colorType = 0;
	const idatChunks = [];
	while (offset < pngBuf.length) {
		const len = pngBuf.readUInt32BE(offset);
		const type = pngBuf.subarray(offset + 4, offset + 8).toString('ascii');
		const data = pngBuf.subarray(offset + 8, offset + 8 + len);
		offset += 12 + len;
		if (type === 'IHDR') {
			width = data.readUInt32BE(0);
			height = data.readUInt32BE(4);
			bitDepth = data[8];
			colorType = data[9];
		} else if (type === 'IDAT') {
			idatChunks.push(data);
		} else if (type === 'IEND') {
			break;
		}
	}
	if (bitDepth !== 8 || (colorType !== 2 && colorType !== 6)) {
		throw new Error(`${label}: unexpected PNG format bitDepth=${bitDepth} colorType=${colorType}`);
	}
	const bpp = colorType === 6 ? 4 : 3;
	const stride = width * bpp;
	const raw = zlib.inflateSync(Buffer.concat(idatChunks));
	const prev = Buffer.alloc(stride);
	const curr = Buffer.alloc(stride);

	let pos = 0;
	let sumLum = 0;
	let brightPixels = 0;
	let samples = 0;
	for (let y = 0; y < height; y += 1) {
		const filter = raw[pos++];
		for (let i = 0; i < stride; i += 1) {
			const x = raw[pos++];
			const a = i >= bpp ? curr[i - bpp] : 0;
			const b = prev[i];
			const c = i >= bpp ? prev[i - bpp] : 0;
			let v = x;
			if (filter === 1) v = (x + a) & 0xff;
			else if (filter === 2) v = (x + b) & 0xff;
			else if (filter === 3) v = (x + ((a + b) >> 1)) & 0xff;
			else if (filter === 4) {
				const p = a + b - c;
				const pa = Math.abs(p - a);
				const pb = Math.abs(p - b);
				const pc = Math.abs(p - c);
				const pr = pa <= pb && pa <= pc ? a : pb <= pc ? b : c;
				v = (x + pr) & 0xff;
			}
			curr[i] = v;
		}
		if (y % 8 === 0) {
			for (let x = 0; x < width; x += 8) {
				const idx = x * bpp;
				const lum = 0.2126 * curr[idx] + 0.7152 * curr[idx + 1] + 0.0722 * curr[idx + 2];
				sumLum += lum;
				if (lum > 18) brightPixels += 1;
				samples += 1;
			}
		}
		curr.copy(prev);
	}
	const meanLum = sumLum / Math.max(1, samples);
	const brightRatio = brightPixels / Math.max(1, samples);
	if (meanLum < 12 || brightRatio < 0.15) {
		throw new Error(
			`${label}: canvas looks black/blank (meanLum=${meanLum.toFixed(1)}, brightRatio=${brightRatio.toFixed(2)})`
		);
	}
	return { width, height, meanLum: Number(meanLum.toFixed(1)), brightRatio: Number(brightRatio.toFixed(2)) };
}

class PageDriver {
	constructor(cdp, browserContextId, targetId, sessionId) {
		this.cdp = cdp;
		this.browserContextId = browserContextId;
		this.targetId = targetId;
		this.sessionId = sessionId;
		this.errors = [];
		this.requests = new Map();
		this.encodedBytesTotal = 0;
		this.finishedUrls = [];
	}

	async init() {
		await this.send('Page.enable');
		await this.send('Runtime.enable');
		await this.send('Network.enable');
		await this.send('Log.enable');
		await this.send('Network.setCacheDisabled', { cacheDisabled: true });

		this.cdp.on(this.sessionId, 'Runtime.exceptionThrown', (p) => {
			const text = p.exceptionDetails?.exception?.description || p.exceptionDetails?.text || 'uncaught exception';
			this.errors.push(`pageerror: ${text}`);
		});
		this.cdp.on(this.sessionId, 'Runtime.consoleAPICalled', (p) => {
			const msg = (p.args || []).map((a) => a.value ?? a.description ?? '').join(' ');
			if (p.type === 'error') {
				this.errors.push(`console.error: ${msg}`);
			} else if (/Content Security Policy|WebGL.*error|INVALID_OPERATION/i.test(msg)) {
				this.errors.push(`console.${p.type}: ${msg}`);
			}
		});
		this.cdp.on(this.sessionId, 'Log.entryAdded', (p) => {
			const e = p.entry || {};
			if (e.level === 'error' || /Content Security Policy|WebGL/i.test(e.text || '')) {
				this.errors.push(`log.${e.level || 'info'}: ${e.text}`);
			}
		});
		this.cdp.on(this.sessionId, 'Network.requestWillBeSent', (p) => {
			this.requests.set(p.requestId, { url: p.request.url, status: null, encodedBytes: 0 });
		});
		this.cdp.on(this.sessionId, 'Network.responseReceived', (p) => {
			const rec = this.requests.get(p.requestId) || { url: p.response.url, encodedBytes: 0 };
			rec.status = p.response.status;
			rec.contentType = p.response.headers?.['content-type'] || p.response.headers?.['Content-Type'] || '';
			this.requests.set(p.requestId, rec);
			if (p.response.status >= 400) {
				this.errors.push(`http ${p.response.status}: ${p.response.url}`);
			}
		});
		this.cdp.on(this.sessionId, 'Network.loadingFailed', (p) => {
			if (!p.canceled) {
				const rec = this.requests.get(p.requestId);
				this.errors.push(`network failed (${p.errorText}): ${rec ? rec.url : p.requestId}`);
			}
		});
		this.cdp.on(this.sessionId, 'Network.loadingFinished', (p) => {
			const rec = this.requests.get(p.requestId);
			if (rec) {
				rec.encodedBytes = p.encodedDataLength || 0;
				this.encodedBytesTotal += rec.encodedBytes;
				this.finishedUrls.push({ url: rec.url, bytes: rec.encodedBytes, status: rec.status });
			}
		});
	}

	send(method, params = {}, timeoutMs = undefined) {
		return this.cdp.send(method, params, this.sessionId, timeoutMs);
	}

	async evaluate(expression, timeoutMs = undefined) {
		const res = await this.send(
			'Runtime.evaluate',
			{
				expression,
				returnByValue: true,
				awaitPromise: true,
			},
			timeoutMs
		);
		if (res.exceptionDetails) {
			throw new Error(
				`Eval error: ${res.exceptionDetails.exception?.description || res.exceptionDetails.text}`
			);
		}
		return res.result?.value;
	}

	async waitFor(expression, label, timeoutMs) {
		const deadline = Date.now() + timeoutMs;
		let lastVal;
		while (Date.now() < deadline) {
			if (this.errors.length > 0) {
				throw new Error(`Errors while waiting for ${label}:\n  ${this.errors.join('\n  ')}`);
			}
			const remaining = deadline - Date.now();
			if (remaining <= 0) break;
			try {
				lastVal = await this.evaluate(expression, remaining);
			} catch (err) {
				if (err && /timed out/i.test(String(err.message)) && Date.now() >= deadline) {
					break;
				}
				throw err;
			}
			if (lastVal) return lastVal;
			const pauseMs = Math.min(100, Math.max(0, deadline - Date.now()));
			if (pauseMs > 0) await sleep(pauseMs);
		}
		throw new Error(`Timed out after ${timeoutMs}ms waiting for ${label} (last=${JSON.stringify(lastVal)})`);
	}

	async click(x, y) {
		await this.send('Input.dispatchMouseEvent', { type: 'mouseMoved', x, y, button: 'none', buttons: 0 });
		await sleep(30);
		await this.send('Input.dispatchMouseEvent', {
			type: 'mousePressed',
			x,
			y,
			button: 'left',
			buttons: 1,
			clickCount: 1,
		});
		await sleep(40);
		await this.send('Input.dispatchMouseEvent', {
			type: 'mouseReleased',
			x,
			y,
			button: 'left',
			buttons: 0,
			clickCount: 1,
		});
	}

	async keyDown(key, code, keyCode) {
		await this.send('Input.dispatchKeyEvent', {
			type: 'keyDown',
			key,
			code,
			windowsVirtualKeyCode: keyCode,
			nativeVirtualKeyCode: keyCode,
		});
	}

	async keyUp(key, code, keyCode) {
		await this.send('Input.dispatchKeyEvent', {
			type: 'keyUp',
			key,
			code,
			windowsVirtualKeyCode: keyCode,
			nativeVirtualKeyCode: keyCode,
		});
	}

	async pressKey(key, code, keyCode, holdMs = 50) {
		await this.keyDown(key, code, keyCode);
		await sleep(holdMs);
		await this.keyUp(key, code, keyCode);
	}

	async screenshot(outFile) {
		const { data } = await this.send('Page.captureScreenshot', { format: 'png' });
		const buf = Buffer.from(data, 'base64');
		fs.writeFileSync(outFile, buf);
		return buf;
	}

	assertNoErrors(phase) {
		if (this.errors.length > 0) {
			throw new Error(`${phase}: encountered ${this.errors.length} error(s):\n  ${this.errors.join('\n  ')}`);
		}
	}

	async dispose() {
		await this.cdp.send('Target.closeTarget', { targetId: this.targetId }, undefined, 3000).catch(() => {});
		await this.cdp
			.send('Target.disposeBrowserContext', { browserContextId: this.browserContextId }, undefined, 3000)
			.catch(() => {});
	}
}

async function createContextPage(cdp) {
	const { browserContextId } = await cdp.send('Target.createBrowserContext');
	const { targetId } = await cdp.send('Target.createTarget', {
		url: 'about:blank',
		browserContextId,
	});
	const { sessionId } = await cdp.send('Target.attachToTarget', { targetId, flatten: true });
	const page = new PageDriver(cdp, browserContextId, targetId, sessionId);
	await page.init();
	return page;
}

const VIRTUAL_GAMEPAD_INIT_SCRIPT = `
(() => {
	// Headless Chrome (--headless=new) bypasses the W3C Pointer Lock transient user-activation
	// check and auto-grants requestPointerLock() even without a user gesture. Enforce the standard
	// browser SecurityError rejection when userActivation.isActive is false so headless tests
	// exercise the real web_shell.html promise-rejection guard, unlocked gamepad play, and
	// canvas-click re-lock fallback while still using real Chrome Pointer Lock on clicks.
	const nativeRequestPointerLock = HTMLElement.prototype.requestPointerLock;
	if (nativeRequestPointerLock) {
		HTMLElement.prototype.requestPointerLock = function (...args) {
			if (navigator.userActivation && !navigator.userActivation.isActive) {
				return Promise.reject(
					new DOMException('A user gesture is required to request Pointer Lock.', 'SecurityError')
				);
			}
			return nativeRequestPointerLock.apply(this, args);
		};
	}
	const buttons = Array.from({ length: 17 }, () => ({ pressed: false, touched: false, value: 0 }));
	const axes = [0, 0, 0, 0];
	let connected = false;
	let timestamp = performance.now();
	const pad = {
		id: 'Standard Gamepad (Smoke Test)',
		index: 0,
		connected: true,
		mapping: 'standard',
		get axes() { return axes.slice(); },
		get buttons() { return buttons.map((b) => ({ ...b })); },
		get timestamp() { return timestamp; },
		hapticActuators: [],
		vibrationActuator: null,
	};
	navigator.getGamepads = () => (connected ? [pad, null, null, null] : [null, null, null, null]);
	window.__smokePad = {
		connect() {
			connected = true;
			timestamp = performance.now();
			const ev = new Event('gamepadconnected');
			Object.defineProperty(ev, 'gamepad', { value: pad });
			window.dispatchEvent(ev);
		},
		setAxis(index, value) {
			axes[index] = value;
			timestamp = performance.now();
		},
		setButton(index, pressed) {
			buttons[index] = { pressed: !!pressed, touched: !!pressed, value: pressed ? 1 : 0 };
			timestamp = performance.now();
		},
		disconnect() {
			connected = false;
			timestamp = performance.now();
			const ev = new Event('gamepaddisconnected');
			Object.defineProperty(ev, 'gamepad', { value: pad });
			window.dispatchEvent(ev);
		},
	};
})();
`;

async function runProductionCheck(cdp, serverInfo, opts) {
	console.log('[1/4] Production mode (NO window.__grTelemetry)...');
	serverInfo.resetLog();
	const page = await createContextPage(cdp);
	try {
		await page.send('Emulation.setDeviceMetricsOverride', {
			width: 1280,
			height: 720,
			deviceScaleFactor: 1,
			mobile: false,
		});
		// Install virtual gamepad hook only (still NO window.__grTelemetry) so we can exercise
		// unlocked-play resume -> canvas-click re-lock without test telemetry.
		await page.send('Page.addScriptToEvaluateOnNewDocument', {
			source: VIRTUAL_GAMEPAD_INIT_SCRIPT,
		});

		await page.send('Page.navigate', { url: `${serverInfo.baseUrl}/index.html` });
		await page.waitFor('window.__godotReady === true', 'production __godotReady', opts.timeoutSec * 1000);
		await sleep(300);

		const telemetryType = await page.evaluate('typeof window.__gr');
		if (telemetryType !== 'undefined') {
			throw new Error(`Production mode must not publish window.__gr (got ${telemetryType})`);
		}

		// Cold-load network transferSize check (both Resource Timing API and CDP encodedDataLength).
		const perfTransfer = await page.evaluate(`
			(() => {
				const nav = performance.getEntriesByType('navigation').reduce((s, e) => s + (e.transferSize || 0), 0);
				const res = performance.getEntriesByType('resource').reduce((s, e) => s + (e.transferSize || 0), 0);
				return { nav, res, total: nav + res };
			})()
		`);
		const requestedPaths = serverInfo.requestLog.map((r) => r.path);
		if (!requestedPaths.includes('/index.wasm.gz') || !requestedPaths.includes('/index.pck.gz')) {
			throw new Error(`Expected index.wasm.gz and index.pck.gz requests, saw: ${requestedPaths.join(', ')}`);
		}
		if (requestedPaths.includes('/index.wasm') || requestedPaths.includes('/index.pck')) {
			throw new Error(`Unexpected raw .wasm/.pck request in gzipped build: ${requestedPaths.join(', ')}`);
		}
		const maxWireBytes = Math.floor(opts.maxWireMb * BYTES_PER_MB);
		const wireBytes = Math.max(perfTransfer.total, page.encodedBytesTotal);
		console.log(
			`  cold-load transferSize: perf=${(perfTransfer.total / BYTES_PER_MB).toFixed(2)} MB, ` +
				`cdp=${(page.encodedBytesTotal / BYTES_PER_MB).toFixed(2)} MB ` +
				`(${(wireBytes / BYTES_PER_MIB).toFixed(2)} MiB; limit ${opts.maxWireMb} MB = ${maxWireBytes} bytes)`
		);
		if (wireBytes > maxWireBytes) {
			throw new Error(
				`Cold-load transferSize ${(wireBytes / BYTES_PER_MB).toFixed(2)} MB (${wireBytes} bytes) ` +
					`exceeds ${opts.maxWireMb} MB (${maxWireBytes} bytes)`
			);
		}

		// Click New Game and verify window.__grPlaying === true and real Pointer Lock.
		await page.click(TITLE_NEW_GAME_BTN.x, TITLE_NEW_GAME_BTN.y);
		await page.waitFor('window.__grPlaying === true', 'production __grPlaying === true', 30000);
		await page.waitFor(
			"document.pointerLockElement === document.getElementById('canvas')",
			'production initial pointer lock',
			10000
		);

		// Release pointer lock -> game pauses cleanly (window.__grPlaying === false).
		await page.evaluate('document.exitPointerLock()');
		await page.waitFor('window.__grPlaying === false', 'production pause on lock loss', 10000);
		// Wait for Chrome's 5s transient user activation from clicking New Game to expire so
		// the gamepad-only resume hits the no-gesture Pointer Lock refusal.
		await page.waitFor(
			'!navigator.userActivation || !navigator.userActivation.isActive',
			'production userActivation expiry',
			10000
		);

		// Resume via virtual gamepad A (no DOM pointer/key user gesture), so the game enters
		// playing state while pointerLockElement remains null; then verify canvas-click re-lock.
		await page.evaluate('window.__smokePad.connect()');
		await sleep(150);
		await page.evaluate('window.__smokePad.setButton(0, true)');
		await sleep(150);
		await page.evaluate('window.__smokePad.setButton(0, false)');
		await page.waitFor('window.__grPlaying === true', 'production resume via gamepad', 10000);
		await sleep(300);

		const lockedBeforeClick = await page.evaluate(
			"document.pointerLockElement === document.getElementById('canvas')"
		);
		if (lockedBeforeClick) {
			throw new Error('Expected unlocked pointer after gamepad resume before testing canvas-click fallback');
		}
		await page.click(640, 360);
		await page.waitFor(
			"document.pointerLockElement === document.getElementById('canvas')",
			'production canvas-click re-lock fallback',
			10000
		);

		page.assertNoErrors('Production mode');
		console.log(`  PASS: cold-load <= ${opts.maxWireMb} MB, 0 errors, New Game + canvas-click re-lock without telemetry`);
		return {
			perfTransferBytes: perfTransfer.total,
			cdpTransferBytes: page.encodedBytesTotal,
			wireBytes,
			wireMB: Number((wireBytes / BYTES_PER_MB).toFixed(2)),
			wireMiB: Number((wireBytes / BYTES_PER_MIB).toFixed(2)),
		};
	} finally {
		await page.dispose();
	}
}

async function runTelemetryAndGameplayCheck(cdp, serverInfo, opts) {
	console.log('[2/4] Telemetry mode (title, New Game, WASD movement, Escape/Pause/Resume, gamepad)...');
	const page = await createContextPage(cdp);
	try {
		await page.send('Emulation.setDeviceMetricsOverride', {
			width: 1280,
			height: 720,
			deviceScaleFactor: 1,
			mobile: false,
		});
		await page.send('Page.addScriptToEvaluateOnNewDocument', {
			source: `window.__grTelemetry = true;\n${VIRTUAL_GAMEPAD_INIT_SCRIPT}`,
		});

		await page.send('Page.navigate', { url: `${serverInfo.baseUrl}/index.html` });
		await page.waitFor(
			'window.__godotReady === true && window.__gr && window.__gr.warmupDone === true && window.__gr.state === "title"',
			'telemetry __godotReady & warmupDone',
			opts.timeoutSec * 1000
		);
		await sleep(400);

		const titlePath = path.join(opts.out, 'web_title.png');
		const titlePng = await page.screenshot(titlePath);
		const titleStats = assertNonBlackPng(titlePng, 'web_title.png');
		console.log(`  saved ${titlePath} (${titleStats.width}x${titleStats.height}, meanLum=${titleStats.meanLum})`);

		// Click New Game.
		await page.click(TITLE_NEW_GAME_BTN.x, TITLE_NEW_GAME_BTN.y);
		await page.waitFor('window.__gr && window.__gr.state === "playing"', 'state === playing', 30000);
		await page.waitFor(
			'window.__gr.pointerLocked === true && window.__gr.audioRunning === true',
			'pointerLocked & audioRunning',
			10000
		);
		// Let the 0.25s entry fade complete before moving / capturing.
		await sleep(450);

		const startPos = await page.evaluate('({ x: window.__gr.px, z: window.__gr.pz })');
		await page.keyDown('w', 'KeyW', 87);
		await sleep(1500);
		await page.keyUp('w', 'KeyW', 87);
		await sleep(150);
		const afterWPos = await page.evaluate('({ x: window.__gr.px, z: window.__gr.pz })');
		const wasdDist = Math.hypot(afterWPos.x - startPos.x, afterWPos.z - startPos.z);
		if (!(wasdDist > 1.0)) {
			throw new Error(
				`WASD W-hold moved only ${wasdDist.toFixed(3)}m (expected > 1.0m): ${JSON.stringify(startPos)} -> ${JSON.stringify(afterWPos)}`
			);
		}
		const approachPath = path.join(opts.out, 'web_approach_glades.png');
		const approachPng = await page.screenshot(approachPath);
		const approachStats = assertNonBlackPng(approachPng, 'web_approach_glades.png');
		console.log(
			`  WASD moved ${wasdDist.toFixed(2)}m; saved ${approachPath} (meanLum=${approachStats.meanLum})`
		);

		// Escape -> PAUSED -> screenshot -> click Resume -> playing & pointerLocked.
		console.log('[3/4] Pause & Resume flow...');
		await page.pressKey('Escape', 'Escape', 27);
		await page.waitFor('window.__gr.state === "paused"', 'Escape -> paused', 10000);
		await sleep(300);
		const pausePath = path.join(opts.out, 'web_pause_resume.png');
		const pausePng = await page.screenshot(pausePath);
		assertNonBlackPng(pausePng, 'web_pause_resume.png');
		console.log(`  saved ${pausePath}`);

		// Wait past Chrome's pointer-lock cooldown before clicking Resume.
		await sleep(1300);
		await page.click(PAUSE_RESUME_BTN.x, PAUSE_RESUME_BTN.y);
		await page.waitFor(
			'window.__gr.state === "playing" && window.__gr.pointerLocked === true',
			'Resume -> playing & pointerLocked',
			10000
		);
		console.log('  PASS: Escape -> PAUSED -> Resume re-locked cleanly');

		// Virtual gamepad movement while pointerLocked === false.
		await page.evaluate('document.exitPointerLock()');
		await page.waitFor('window.__gr.state === "paused"', 'pause on lock loss before gamepad test', 10000);
		await page.waitFor(
			'!navigator.userActivation || !navigator.userActivation.isActive',
			'telemetry userActivation expiry',
			10000
		);
		await page.evaluate('window.__smokePad.connect()');
		await sleep(150);
		await page.evaluate('window.__smokePad.setButton(0, true)');
		await sleep(150);
		await page.evaluate('window.__smokePad.setButton(0, false)');
		await page.waitFor('window.__gr.state === "playing"', 'gamepad resume', 10000);
		await sleep(200);

		const lockedForPad = await page.evaluate('window.__gr.pointerLocked');
		if (lockedForPad !== false) {
			throw new Error(`Expected pointerLocked === false during gamepad test, got ${lockedForPad}`);
		}
		const padStart = await page.evaluate('({ x: window.__gr.px, z: window.__gr.pz })');
		await page.evaluate('window.__smokePad.setAxis(1, -1.0)');
		await sleep(1500);
		await page.evaluate('window.__smokePad.setAxis(1, 0.0)');
		await sleep(150);
		const padEnd = await page.evaluate('({ x: window.__gr.px, z: window.__gr.pz, locked: window.__gr.pointerLocked })');
		const padDist = Math.hypot(padEnd.x - padStart.x, padEnd.z - padStart.z);
		if (padEnd.locked !== false) {
			throw new Error('Expected pointerLocked === false throughout gamepad movement');
		}
		if (!(padDist > 1.0)) {
			throw new Error(
				`Virtual gamepad moved only ${padDist.toFixed(3)}m while unlocked (expected > 1.0m)`
			);
		}
		console.log(`  PASS: virtual gamepad moved ${padDist.toFixed(2)}m with pointerLocked === false`);

		page.assertNoErrors('Telemetry mode');
		return {
			wasdDist: Number(wasdDist.toFixed(2)),
			padDist: Number(padDist.toFixed(2)),
		};
	} finally {
		await page.dispose();
	}
}

async function runMobileSplashCheck(cdp, serverInfo, opts) {
	console.log('[4/4] Mobile phone splash (390x844 coarse pointer, 0 .wasm/.pck/.gz)...');
	serverInfo.resetLog();
	const page = await createContextPage(cdp);
	try {
		await page.send('Emulation.setDeviceMetricsOverride', {
			width: 390,
			height: 844,
			deviceScaleFactor: 2,
			mobile: true,
		});
		await page.send('Emulation.setTouchEmulationEnabled', { enabled: true, maxTouchPoints: 5 });
		await page.send('Emulation.setEmulatedMedia', {
			features: [{ name: 'pointer', value: 'coarse' }],
		});

		await page.send('Page.navigate', { url: `${serverInfo.baseUrl}/index.html` });
		await page.waitFor(
			`(() => {
				const phone = document.getElementById('phone');
				const img = phone && phone.querySelector('img');
				return Boolean(phone && !phone.hidden && img && img.complete && img.naturalWidth > 0);
			})()`,
			'phone splash visible & image loaded',
			15000
		);
		await sleep(1500);

		const state = await page.evaluate(`(() => {
			const phone = document.getElementById('phone');
			const loading = document.getElementById('loading');
			const img = phone.querySelector('img');
			return {
				coarse: window.matchMedia('(pointer: coarse)').matches,
				phoneHidden: phone.hidden,
				loadingHidden: loading.hidden,
				text: phone.innerText,
				imgWidth: img.naturalWidth,
				imgHeight: img.naturalHeight,
			};
		})()`);
		if (!state.coarse || state.phoneHidden || !state.loadingHidden) {
			throw new Error(`Unexpected phone splash state: ${JSON.stringify(state)}`);
		}
		if (!/keyboard and mouse/i.test(state.text) || !/game controller/i.test(state.text)) {
			throw new Error(`Phone splash missing expected copy: ${state.text}`);
		}

		const badReqs = [
			...serverInfo.requestLog.map((r) => r.path),
			...page.finishedUrls.map((u) => u.url),
		].filter((u) => /\.(wasm|pck|gz)(\?|$)/i.test(u));
		if (badReqs.length > 0) {
			throw new Error(`Phone viewport downloaded engine payloads: ${badReqs.join(', ')}`);
		}

		const mobilePath = path.join(opts.out, 'web_mobile_splash.png');
		const mobilePng = await page.screenshot(mobilePath);
		assertNonBlackPng(mobilePng, 'web_mobile_splash.png');
		page.assertNoErrors('Mobile splash');
		console.log(`  PASS: 0 .wasm/.pck/.gz requests; saved ${mobilePath}`);
	} finally {
		await page.dispose();
	}
}

async function main() {
	const opts = parseArgs(process.argv.slice(2));
	const buildDir = path.resolve(opts.dir);
	const outDir = path.resolve(opts.out);
	const indexPath = path.join(buildDir, 'index.html');
	if (!fs.existsSync(indexPath)) {
		throw new Error(`Missing exported index.html at ${indexPath}`);
	}
	fs.mkdirSync(outDir, { recursive: true });

	const chromePath = findChrome(opts.chrome);
	const htmlText = fs.readFileSync(indexPath, 'utf8');
	const scriptHash = computeInlineScriptHash(htmlText);
	const cspHeader =
		`default-src 'self'; script-src 'self' ${scriptHash} 'wasm-unsafe-eval'; ` +
		`style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:; font-src 'self' data:; ` +
		`media-src 'self' blob:; connect-src 'self'; worker-src 'self' blob:; frame-ancestors 'self'`;
	console.log(`web_smoke.mjs: inline script CSP hash = ${scriptHash}`);

	const serverInfo = await startStaticServer(buildDir, cspHeader);
	const profileDir = fs.mkdtempSync(path.join(os.tmpdir(), 'gr-web-smoke-'));
	const launchTimeoutMs = Math.min(20000, opts.timeoutSec * 1000);
	const cdpDefaultTimeoutMs = Math.min(30000, opts.timeoutSec * 1000);
	let chromeProc = null;
	let cdp = null;
	try {
		const launched = await launchChrome(chromePath, profileDir, launchTimeoutMs);
		chromeProc = launched.proc;
		cdp = new CDPClient(launched.wsUrl, cdpDefaultTimeoutMs);
		chromeProc.once('exit', (code, signal) => {
			if (cdp) {
				cdp.close(`Chrome exited unexpectedly (code=${code}, signal=${signal})`);
			}
		});
		await cdp.connect(cdpDefaultTimeoutMs);

		const prod = await runProductionCheck(cdp, serverInfo, opts);
		const game = await runTelemetryAndGameplayCheck(cdp, serverInfo, opts);
		await runMobileSplashCheck(cdp, serverInfo, opts);

		console.log(
			`web_smoke.mjs: ALL PASS (wire=${prod.wireMB} MB / ${prod.wireMiB} MiB, wasd=${game.wasdDist}m, gamepad=${game.padDist}m, csp=${scriptHash})`
		);
	} finally {
		if (cdp) cdp.close();
		await terminateProcess(chromeProc, 5000);
		if (typeof serverInfo.server.closeAllConnections === 'function') {
			serverInfo.server.closeAllConnections();
		}
		serverInfo.server.close();
		fs.rmSync(profileDir, { recursive: true, force: true });
	}
}

export {
	BYTES_PER_MB,
	CDPClient,
	PageDriver,
	launchChrome,
	parseArgs,
	startStaticServer,
	terminateProcess,
};

function isMainModule() {
	if (!process.argv[1]) return false;
	try {
		return fs.realpathSync(process.argv[1]) === fs.realpathSync(fileURLToPath(import.meta.url));
	} catch {
		return false;
	}
}

if (isMainModule()) {
	main().catch((err) => {
		console.error(`web_smoke.mjs: FAIL — ${err && err.stack ? err.stack : err}`);
		process.exit(1);
	});
}
