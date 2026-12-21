// Small Chrome DevTools Protocol client using Node's built-in WebSocket and fetch.
// No third-party packages or test frameworks.
import { spawn } from "node:child_process";
import { mkdtemp, rm } from "node:fs/promises";
import { existsSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import http from "node:http";
import { readFile, stat } from "node:fs/promises";
import { extname } from "node:path";

function resolveChromeExe() {
  // 1. Explicit override — set by the browser-actions/setup-chrome step in CI.
  if (process.env.CHROME_PATH && existsSync(process.env.CHROME_PATH)) return process.env.CHROME_PATH;
  // 2. Platform defaults.
  switch (process.platform) {
    case "win32": {
      const candidates = [
        join(process.env["PROGRAMFILES(X86)"] || "C:\\Program Files (x86)", "Google\\Chrome\\Application\\chrome.exe"),
        join(process.env.PROGRAMFILES || "C:\\Program Files", "Google\\Chrome\\Application\\chrome.exe"),
        join(process.env.LOCALAPPDATA || "", "Google\\Chrome\\Application\\chrome.exe"),
        join(process.env["PROGRAMFILES(X86)"] || "C:\\Program Files (x86)", "Microsoft\\Edge\\Application\\msedge.exe"),
        join(process.env.PROGRAMFILES || "C:\\Program Files", "Microsoft\\Edge\\Application\\msedge.exe"),
      ];
      for (const c of candidates) {
        if (c && existsSync(c)) return c;
      }
      return "C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe";
    }
    case "linux":
      return "/usr/bin/google-chrome";
    default: // darwin
      return "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";
  }
}
const CHROME_PATH = resolveChromeExe();

const MIME_TYPES = {
  ".html": "text/html; charset=utf-8",
  ".js": "text/javascript; charset=utf-8",
  ".mjs": "text/javascript; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".json": "application/json; charset=utf-8",
  ".png": "image/png",
  ".jpg": "image/jpeg",
  ".jpeg": "image/jpeg",
  ".svg": "image/svg+xml",
  ".ico": "image/x-icon",
  ".woff2": "font/woff2",
};

/** Starts a minimal static HTTP server serving the given directory. */
export async function startServer(distDir) {
  const server = http.createServer(async (req, res) => {
    try {
      const url = new URL(req.url, `http://${req.headers.host}`);
      let pathname = url.pathname;
      if (pathname === "/") pathname = "/index.html";
      let filePath = join(distDir, pathname);

      try {
        const s = await stat(filePath);
        if (s.isDirectory()) {
          filePath = join(filePath, "index.html");
        }
      } catch {
        // SPA fallback to index.html
        filePath = join(distDir, "index.html");
      }

      const data = await readFile(filePath);
      const ext = extname(filePath).toLowerCase();
      const contentType = MIME_TYPES[ext] || "application/octet-stream";
      res.writeHead(200, { "Content-Type": contentType });
      res.end(data);
    } catch (err) {
      res.writeHead(500, { "Content-Type": "text/plain" });
      res.end(String(err));
    }
  });

  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  const port = server.address().port;
  return {
    port,
    url: `http://127.0.0.1:${port}`,
    close: () => new Promise((resolve) => server.close(resolve)),
  };
}

export class CdpSession {
  constructor(ws) {
    this.ws = ws;
    this.nextId = 1;
    this.pending = new Map();
    this.eventListeners = new Map();

    this.ws.addEventListener("message", (event) => {
      try {
        const msg = JSON.parse(event.data);
        if (msg.id && this.pending.has(msg.id)) {
          const { resolve, reject } = this.pending.get(msg.id);
          this.pending.delete(msg.id);
          if (msg.error) {
            reject(new Error(`CDP Error [${msg.error.code}]: ${msg.error.message}`));
          } else {
            resolve(msg.result);
          }
        } else if (msg.method) {
          const listeners = this.eventListeners.get(msg.method) || [];
          for (const listener of listeners) {
            listener(msg.params);
          }
        }
      } catch (err) {
        console.error("Failed to parse CDP message:", err);
      }
    });
  }

  send(method, params = {}) {
    return new Promise((resolve, reject) => {
      const id = this.nextId++;
      this.pending.set(id, { resolve, reject });
      this.ws.send(JSON.stringify({ id, method, params }));
    });
  }

  on(event, handler) {
    if (!this.eventListeners.has(event)) {
      this.eventListeners.set(event, []);
    }
    this.eventListeners.get(event).push(handler);
  }

  async evaluate(expression) {
    const res = await this.send("Runtime.evaluate", {
      expression,
      returnByValue: true,
      awaitPromise: true,
    });
    if (res.exceptionDetails) {
      const desc = res.exceptionDetails.exception?.description || res.exceptionDetails.text;
      throw new Error(`Evaluation failed: ${desc}`);
    }
    return res.result?.value;
  }

  async click(selector, { modifiers = 0 } = {}) {
    const rect = await this.evaluate(`(() => {
      const el = document.querySelector(${JSON.stringify(selector)});
      if (!el) return null;
      el.scrollIntoView({ block: 'center' });
      const r = el.getBoundingClientRect();
      return { x: r.left + r.width / 2, y: r.top + r.height / 2, visible: r.width > 0 && r.height > 0 };
    })()`);

    if (!rect) {
      throw new Error(`Element not found for click: ${selector}`);
    }

    await this.send("Input.dispatchMouseEvent", {
      type: "mouseMoved",
      x: rect.x,
      y: rect.y,
    });
    await this.send("Input.dispatchMouseEvent", {
      type: "mousePressed",
      x: rect.x,
      y: rect.y,
      button: "left",
      clickCount: 1,
      modifiers,
    });
    await this.send("Input.dispatchMouseEvent", {
      type: "mouseReleased",
      x: rect.x,
      y: rect.y,
      button: "left",
      clickCount: 1,
      modifiers,
    });
  }

  async hover(selector) {
    const rect = await this.evaluate(`(() => {
      const el = document.querySelector(${JSON.stringify(selector)});
      if (!el) return null;
      const r = el.getBoundingClientRect();
      return { x: r.left + r.width / 2, y: r.top + r.height / 2 };
    })()`);

    if (!rect) {
      throw new Error(`Element not found for hover: ${selector}`);
    }

    await this.send("Input.dispatchMouseEvent", {
      type: "mouseMoved",
      x: rect.x,
      y: rect.y,
    });
  }

  async pressKey(key, { modifiers = 0, code = "", text = "" } = {}) {
    const keyMap = {
      Enter: { code: "Enter", vk: 13, text: "\r" },
      Escape: { code: "Escape", vk: 27 },
      Tab: { code: "Tab", vk: 9 },
      Delete: { code: "Delete", vk: 46 },
      ArrowLeft: { code: "ArrowLeft", vk: 37 },
      ArrowUp: { code: "ArrowUp", vk: 38 },
      ArrowRight: { code: "ArrowRight", vk: 39 },
      ArrowDown: { code: "ArrowDown", vk: 40 },
      Home: { code: "Home", vk: 36 },
      End: { code: "End", vk: 35 },
      Space: { code: "Space", vk: 32, text: " " },
    };

    const def = keyMap[key] || {};
    const effectiveCode = code || def.code || (key.length === 1 ? `Key${key.toUpperCase()}` : key);
    const effectiveText = text !== undefined ? text : def.text || (key.length === 1 ? key : "");
    const vk = def.vk || (key.length === 1 ? key.toUpperCase().charCodeAt(0) : 0);

    await this.send("Input.dispatchKeyEvent", {
      type: "rawKeyDown",
      key,
      code: effectiveCode,
      windowsVirtualKeyCode: vk,
      modifiers,
      text: effectiveText,
      unmodifiedText: effectiveText,
    });

    if (effectiveText) {
      await this.send("Input.dispatchKeyEvent", {
        type: "char",
        key,
        code: effectiveCode,
        text: effectiveText,
        unmodifiedText: effectiveText,
        modifiers,
      });
    }

    await this.send("Input.dispatchKeyEvent", {
      type: "keyUp",
      key,
      code: effectiveCode,
      windowsVirtualKeyCode: vk,
      modifiers,
    });
  }

  async type(text) {
    for (const char of text) {
      await this.pressKey(char, { text: char });
    }
  }

  async setMediaReducedMotion(reduced) {
    await this.send("Emulation.setEmulatedMedia", {
      media: "",
      features: [{ name: "prefers-reduced-motion", value: reduced ? "reduce" : "no-preference" }],
    });
  }

  async setMediaColorScheme(scheme) {
    await this.send("Emulation.setEmulatedMedia", {
      media: "",
      features: [{ name: "prefers-color-scheme", value: scheme }],
    });
  }

  /** Saves a PNG of the page (or of a clip rectangle) to `file`. */
  async screenshot(file, clip) {
    const { writeFile } = await import("node:fs/promises");
    const params = { format: "png", captureBeyondViewport: false };
    if (clip) params.clip = { ...clip, scale: 1 };
    const res = await this.send("Page.captureScreenshot", params);
    await writeFile(file, Buffer.from(res.data, "base64"));
  }

  /** Starts collecting console errors, warnings and uncaught exceptions. Returns the live array. */
  collectProblems() {
    const problems = [];
    this.on("Runtime.exceptionThrown", (p) => {
      const d = p.exceptionDetails;
      problems.push({ kind: "exception", text: d?.exception?.description || d?.text || "unknown" });
    });
    this.on("Runtime.consoleAPICalled", (p) => {
      if (p.type === "error" || p.type === "warning" || p.type === "assert") {
        const text = (p.args || []).map((a) => a.value ?? a.description ?? "").join(" ");
        problems.push({ kind: `console.${p.type}`, text });
      }
    });
    this.on("Log.entryAdded", (p) => {
      if (p.entry.level === "error" || p.entry.level === "warning") {
        problems.push({ kind: `log.${p.entry.level}`, text: `${p.entry.text} ${p.entry.url || ""}` });
      }
    });
    return problems;
  }

  async setWindowSize(width, height, deviceScaleFactor = 1) {
    await this.send("Emulation.setDeviceMetricsOverride", {
      width,
      height,
      deviceScaleFactor,
      mobile: false,
    });
  }

  async wheel(selector, { deltaX = 0, deltaY = 0, modifiers = 0 } = {}) {
    const rect = await this.evaluate(`(() => {
      const el = document.querySelector(${JSON.stringify(selector)});
      if (!el) return null;
      const r = el.getBoundingClientRect();
      return { x: r.left + r.width / 2, y: r.top + r.height / 2 };
    })()`);
    if (!rect) throw new Error(`Element not found for wheel: ${selector}`);
    await this.send("Input.dispatchMouseEvent", {
      type: "mouseWheel",
      x: rect.x,
      y: rect.y,
      deltaX,
      deltaY,
      modifiers,
    });
  }

  async drag(fromSelector, { dx = 0, dy = 0, steps = 5 } = {}) {
    const rect = await this.evaluate(`(() => {
      const el = document.querySelector(${JSON.stringify(fromSelector)});
      if (!el) return null;
      const r = el.getBoundingClientRect();
      return { x: r.left + r.width / 2, y: r.top + r.height / 2 };
    })()`);
    if (!rect) throw new Error(`Element not found for drag: ${fromSelector}`);
    const startX = rect.x;
    const startY = rect.y;
    await this.send("Input.dispatchMouseEvent", { type: "mouseMoved", x: startX, y: startY });
    await this.send("Input.dispatchMouseEvent", { type: "mousePressed", x: startX, y: startY, button: "left", clickCount: 1 });
    for (let i = 1; i <= steps; i++) {
      const curX = startX + (dx * i) / steps;
      const curY = startY + (dy * i) / steps;
      await this.send("Input.dispatchMouseEvent", { type: "mouseMoved", x: curX, y: curY, button: "left" });
    }
    await this.send("Input.dispatchMouseEvent", { type: "mouseReleased", x: startX + dx, y: startY + dy, button: "left", clickCount: 1 });
  }
}

export async function launchChrome({ port = 0 } = {}) {
  const tmpDir = await mkdtemp(join(tmpdir(), "annote-chrome-"));

  // Find a free port for CDP if not specified
  let cdpPort = port;
  if (!cdpPort) {
    const srv = http.createServer();
    await new Promise((resolve) => srv.listen(0, "127.0.0.1", resolve));
    cdpPort = srv.address().port;
    await new Promise((resolve) => srv.close(resolve));
  }

  const proc = spawn(
    CHROME_PATH,
    [
      `--remote-debugging-port=${cdpPort}`,
      "--headless=new",
      `--user-data-dir=${tmpDir}`,
      "--no-first-run",
      "--no-default-browser-check",
      "--disable-background-networking",
      "--disable-sync",
      "--disable-translate",
      "--mute-audio",
      "--window-size=1280,800",
      "about:blank",
    ],
    { stdio: ["ignore", "pipe", "pipe"] }
  );

  // Wait for DevTools endpoint
  let targets = null;
  const deadline = Date.now() + 10000;
  while (Date.now() < deadline) {
    try {
      const res = await fetch(`http://127.0.0.1:${cdpPort}/json/list`);
      if (res.ok) {
        targets = await res.json();
        if (targets.length > 0) break;
      }
    } catch {
      // Chrome starting up
    }
    await new Promise((r) => setTimeout(r, 100));
  }

  if (!targets || targets.length === 0) {
    proc.kill();
    await rm(tmpDir, { recursive: true, force: true }).catch(() => {});
    throw new Error("Failed to connect to Chrome DevTools endpoint");
  }

  const pageTarget = targets.find((t) => t.type === "page") || targets[0];
  const ws = new WebSocket(pageTarget.webSocketDebuggerUrl);
  await new Promise((resolve, reject) => {
    ws.addEventListener("open", resolve, { once: true });
    ws.addEventListener("error", reject, { once: true });
  });

  const session = new CdpSession(ws);
  await session.send("Page.enable");
  await session.send("Runtime.enable");
  await session.send("DOM.enable");
  await session.send("CSS.enable");
  await session.send("Log.enable");

  return {
    session,
    async navigate(url) {
      await session.send("Page.navigate", { url });
      // Wait for page to initialize and window.__annote to exist
      let ready = false;
      const waitDeadline = Date.now() + 5000;
      while (Date.now() < waitDeadline) {
        try {
          const ok = await session.evaluate("typeof window.__annote !== 'undefined' && document.readyState === 'complete'");
          if (ok) {
            ready = true;
            break;
          }
        } catch {}
        await new Promise((r) => setTimeout(r, 50));
      }
      if (!ready) {
        throw new Error(`Page navigation timed out or window.__annote not found at ${url}`);
      }
    },
    async close() {
      try {
        ws.close();
      } catch {}
      proc.kill("SIGTERM");
      await new Promise((r) => setTimeout(r, 200));
      await rm(tmpDir, { recursive: true, force: true }).catch(() => {});
    },
  };
}
