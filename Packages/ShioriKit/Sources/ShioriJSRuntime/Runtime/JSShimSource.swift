import Foundation

/// Audited ES2020 polyfill and `ShioriHost` bridge wrapper evaluated inside every fresh `JSContext`.
enum JSShimSource {
    static let source: String = #"""
(function (global) {
  "use strict";

  // --- Base64 (atob / btoa) ---
  const B64_CHARS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

  function btoaPolyfill(input) {
    const str = String(input);
    let output = "";
    for (let i = 0; i < str.length; i += 3) {
      const c1 = str.charCodeAt(i);
      const c2 = i + 1 < str.length ? str.charCodeAt(i + 1) : NaN;
      const c3 = i + 2 < str.length ? str.charCodeAt(i + 2) : NaN;
      if (c1 > 255 || (!Number.isNaN(c2) && c2 > 255) || (!Number.isNaN(c3) && c3 > 255)) {
        throw new Error("btoa: The string to be encoded contains characters outside of the Latin1 range.");
      }
      const enc1 = c1 >> 2;
      const enc2 = ((c1 & 3) << 4) | (Number.isNaN(c2) ? 0 : (c2 >> 4));
      const enc3 = Number.isNaN(c2) ? 64 : (((c2 & 15) << 2) | (Number.isNaN(c3) ? 0 : (c3 >> 6)));
      const enc4 = Number.isNaN(c3) ? 64 : (c3 & 63);
      output += B64_CHARS.charAt(enc1)
        + B64_CHARS.charAt(enc2)
        + (enc3 === 64 ? "=" : B64_CHARS.charAt(enc3))
        + (enc4 === 64 ? "=" : B64_CHARS.charAt(enc4));
    }
    return output;
  }

  function atobPolyfill(input) {
    const str = String(input).replace(/[\t\n\f\r ]+/g, "");
    if (str.length % 4 === 1) {
      throw new Error("atob: The string to be decoded is not correctly encoded.");
    }
    let output = "";
    let bc = 0;
    let bs = 0;
    for (let i = 0; i < str.length; i++) {
      const ch = str.charAt(i);
      if (ch === "=") break;
      const idx = B64_CHARS.indexOf(ch);
      if (idx === -1) {
        throw new Error("atob: The string to be decoded contains invalid characters.");
      }
      bs = bc % 4 ? bs * 64 + idx : idx;
      if (bc++ % 4) {
        output += String.fromCharCode(255 & (bs >> ((-2 * bc) & 6)));
      }
    }
    return output;
  }

  if (typeof global.btoa !== "function") global.btoa = btoaPolyfill;
  if (typeof global.atob !== "function") global.atob = atobPolyfill;

  // --- TextEncoder / TextDecoder (UTF-8) ---
  class TextEncoderPolyfill {
    constructor() {
      this.encoding = "utf-8";
    }
    encode(input = "") {
      const str = String(input);
      const bytes = [];
      for (let i = 0; i < str.length; i++) {
        let code = str.charCodeAt(i);
        if (code < 0x80) {
          bytes.push(code);
        } else if (code < 0x800) {
          bytes.push(0xc0 | (code >> 6), 0x80 | (code & 0x3f));
        } else if (code >= 0xd800 && code <= 0xdbff && i + 1 < str.length) {
          const next = str.charCodeAt(++i);
          code = 0x10000 + (((code & 0x3ff) << 10) | (next & 0x3ff));
          bytes.push(
            0xf0 | (code >> 18),
            0x80 | ((code >> 12) & 0x3f),
            0x80 | ((code >> 6) & 0x3f),
            0x80 | (code & 0x3f)
          );
        } else {
          bytes.push(
            0xe0 | (code >> 12),
            0x80 | ((code >> 6) & 0x3f),
            0x80 | (code & 0x3f)
          );
        }
      }
      return new Uint8Array(bytes);
    }
  }

  class TextDecoderPolyfill {
    constructor(encoding = "utf-8") {
      this.encoding = String(encoding).toLowerCase();
    }
    decode(input) {
      if (!input) return "";
      const bytes = input instanceof Uint8Array
        ? input
        : ArrayBuffer.isView(input)
          ? new Uint8Array(input.buffer, input.byteOffset, input.byteLength)
          : new Uint8Array(input);
      let out = "";
      let i = 0;
      while (i < bytes.length) {
        const b1 = bytes[i++];
        if (b1 < 0x80) {
          out += String.fromCharCode(b1);
        } else if (b1 >= 0xc0 && b1 < 0xe0) {
          const b2 = bytes[i++] & 0x3f;
          out += String.fromCharCode(((b1 & 0x1f) << 6) | b2);
        } else if (b1 >= 0xe0 && b1 < 0xf0) {
          const b2 = bytes[i++] & 0x3f;
          const b3 = bytes[i++] & 0x3f;
          out += String.fromCharCode(((b1 & 0x0f) << 12) | (b2 << 6) | b3);
        } else {
          const b2 = bytes[i++] & 0x3f;
          const b3 = bytes[i++] & 0x3f;
          const b4 = bytes[i++] & 0x3f;
          let cp = ((b1 & 0x07) << 18) | (b2 << 12) | (b3 << 6) | b4;
          cp -= 0x10000;
          out += String.fromCharCode(0xd800 + (cp >> 10), 0xdc00 + (cp & 0x3ff));
        }
      }
      return out;
    }
  }

  if (typeof global.TextEncoder !== "function") global.TextEncoder = TextEncoderPolyfill;
  if (typeof global.TextDecoder !== "function") global.TextDecoder = TextDecoderPolyfill;

  // --- URLSearchParams ---
  function encodeParam(str) {
    return encodeURIComponent(String(str)).replace(/%20/g, "+");
  }

  function decodeParam(str) {
    return decodeURIComponent(String(str).replace(/\+/g, " "));
  }

  class URLSearchParamsPolyfill {
    constructor(init) {
      this._entries = [];
      if (!init) return;
      if (typeof init === "string") {
        const cleaned = init.startsWith("?") ? init.slice(1) : init;
        if (cleaned.length > 0) {
          for (const part of cleaned.split("&")) {
            if (!part) continue;
            const eq = part.indexOf("=");
            if (eq === -1) {
              this._entries.push([decodeParam(part), ""]);
            } else {
              this._entries.push([decodeParam(part.slice(0, eq)), decodeParam(part.slice(eq + 1))]);
            }
          }
        }
      } else if (Array.isArray(init)) {
        for (const pair of init) {
          if (pair && pair.length >= 2) {
            this._entries.push([String(pair[0]), String(pair[1])]);
          }
        }
      } else if (init instanceof URLSearchParamsPolyfill) {
        this._entries = init._entries.map(([k, v]) => [k, v]);
      } else if (typeof init === "object") {
        for (const key of Object.keys(init)) {
          this._entries.push([String(key), String(init[key])]);
        }
      }
    }
    append(name, value) {
      this._entries.push([String(name), String(value)]);
      this._sync();
    }
    delete(name) {
      const target = String(name);
      this._entries = this._entries.filter(([k]) => k !== target);
      this._sync();
    }
    get(name) {
      const target = String(name);
      for (const [k, v] of this._entries) {
        if (k === target) return v;
      }
      return null;
    }
    getAll(name) {
      const target = String(name);
      return this._entries.filter(([k]) => k === target).map(([, v]) => v);
    }
    has(name) {
      const target = String(name);
      return this._entries.some(([k]) => k === target);
    }
    set(name, value) {
      const target = String(name);
      const val = String(value);
      let replaced = false;
      const next = [];
      for (const [k, v] of this._entries) {
        if (k === target) {
          if (!replaced) {
            next.push([target, val]);
            replaced = true;
          }
        } else {
          next.push([k, v]);
        }
      }
      if (!replaced) next.push([target, val]);
      this._entries = next;
      this._sync();
    }
    keys() { return this._entries.map(([k]) => k)[Symbol.iterator](); }
    values() { return this._entries.map(([, v]) => v)[Symbol.iterator](); }
    entries() { return this._entries.map(([k, v]) => [k, v])[Symbol.iterator](); }
    forEach(cb, thisArg) {
      for (const [k, v] of this._entries) cb.call(thisArg, v, k, this);
    }
    [Symbol.iterator]() { return this.entries(); }
    toString() {
      return this._entries.map(([k, v]) => `${encodeParam(k)}=${encodeParam(v)}`).join("&");
    }
    _sync() {
      if (typeof this._onChange === "function") this._onChange();
    }
  }

  // --- URL ---
  function parseURLString(input) {
    const match = /^([a-zA-Z][a-zA-Z0-9+\-.]*):\/\/([^/?#]*)([^?#]*)(\?[^#]*)?(#.*)?$/.exec(input);
    if (!match) return null;
    const protocol = match[1].toLowerCase() + ":";
    const authority = match[2];
    const pathname = match[3] || "/";
    const search = match[4] || "";
    const hash = match[5] || "";

    const atIdx = authority.lastIndexOf("@");
    const hostPort = atIdx === -1 ? authority : authority.slice(atIdx + 1);
    let hostname = hostPort;
    let port = "";
    if (hostPort.startsWith("[")) {
      const closeIdx = hostPort.indexOf("]");
      if (closeIdx !== -1) {
        hostname = hostPort.slice(0, closeIdx + 1).toLowerCase();
        if (hostPort.charAt(closeIdx + 1) === ":") {
          port = hostPort.slice(closeIdx + 2);
        }
      }
    } else {
      const colonIdx = hostPort.lastIndexOf(":");
      if (colonIdx !== -1) {
        hostname = hostPort.slice(0, colonIdx).toLowerCase();
        port = hostPort.slice(colonIdx + 1);
      } else {
        hostname = hostPort.toLowerCase();
      }
    }
    const defaultPort = (protocol === "https:" && port === "443") || (protocol === "http:" && port === "80");
    if (defaultPort) port = "";
    const host = port ? `${hostname}:${port}` : hostname;
    return { protocol, host, hostname, port, pathname, search, hash };
  }

  function resolvePath(basePath, relPath) {
    if (relPath.startsWith("/")) return normalizePath(relPath);
    const dir = basePath.slice(0, basePath.lastIndexOf("/") + 1);
    return normalizePath(dir + relPath);
  }

  function normalizePath(path) {
    const segments = path.split("/");
    const resolved = [];
    for (let i = 0; i < segments.length; i++) {
      const seg = segments[i];
      if (seg === "..") {
        if (resolved.length > 1) resolved.pop();
      } else if (seg !== ".") {
        resolved.push(seg);
      }
    }
    const joined = resolved.join("/");
    return joined.startsWith("/") ? joined : "/" + joined;
  }

  class URLPolyfill {
    constructor(input, base) {
      const raw = String(input);
      let parsed = parseURLString(raw);
      if (!parsed && base !== undefined) {
        const baseObj = base instanceof URLPolyfill ? base : new URLPolyfill(String(base));
        if (raw.startsWith("//")) {
          parsed = parseURLString(baseObj.protocol + raw);
        } else if (raw.startsWith("?")) {
          parsed = {
            protocol: baseObj.protocol, host: baseObj.host, hostname: baseObj.hostname, port: baseObj.port,
            pathname: baseObj.pathname, search: raw.split("#")[0],
            hash: raw.includes("#") ? raw.slice(raw.indexOf("#")) : ""
          };
        } else if (raw.startsWith("#")) {
          parsed = {
            protocol: baseObj.protocol, host: baseObj.host, hostname: baseObj.hostname, port: baseObj.port,
            pathname: baseObj.pathname, search: baseObj.search, hash: raw
          };
        } else {
          const hashIdx = raw.indexOf("#");
          const hash = hashIdx === -1 ? "" : raw.slice(hashIdx);
          const withoutHash = hashIdx === -1 ? raw : raw.slice(0, hashIdx);
          const qIdx = withoutHash.indexOf("?");
          const search = qIdx === -1 ? "" : withoutHash.slice(qIdx);
          const relPath = qIdx === -1 ? withoutHash : withoutHash.slice(0, qIdx);
          parsed = {
            protocol: baseObj.protocol, host: baseObj.host, hostname: baseObj.hostname, port: baseObj.port,
            pathname: resolvePath(baseObj.pathname, relPath), search, hash
          };
        }
      }
      if (!parsed) {
        throw new TypeError(`Invalid URL: ${raw}`);
      }
      this.protocol = parsed.protocol;
      this.host = parsed.host;
      this.hostname = parsed.hostname;
      this.port = parsed.port;
      this.pathname = parsed.pathname;
      this._search = parsed.search;
      this.hash = parsed.hash;
      this.searchParams = new URLSearchParamsPolyfill(this._search);
      this.searchParams._onChange = () => {
        const qs = this.searchParams.toString();
        this._search = qs ? `?${qs}` : "";
      };
    }
    get search() { return this._search; }
    set search(value) {
      const s = String(value);
      this._search = s && !s.startsWith("?") ? `?${s}` : s;
      this.searchParams = new URLSearchParamsPolyfill(this._search);
      this.searchParams._onChange = () => {
        const qs = this.searchParams.toString();
        this._search = qs ? `?${qs}` : "";
      };
    }
    get origin() { return `${this.protocol}//${this.host}`; }
    get href() { return `${this.origin}${this.pathname}${this._search}${this.hash}`; }
    toString() { return this.href; }
    toJSON() { return this.href; }
  }

  if (typeof global.URLSearchParams !== "function") global.URLSearchParams = URLSearchParamsPolyfill;
  if (typeof global.URL !== "function") global.URL = URLPolyfill;

  // --- Bridge envelope helper ---
  function makeBridgeError(errObj) {
    const err = new Error(errObj.message || "Bridge error");
    err.shioriKind = errObj.kind || "jsException";
    return err;
  }

  function unwrapEnvelope(rawJson) {
    const parsed = JSON.parse(rawJson);
    if (!parsed.ok) {
      throw makeBridgeError(parsed);
    }
    return parsed.value;
  }

  // --- Console ---
  function formatLogArg(arg) {
    if (typeof arg === "string") return arg;
    if (arg instanceof Error) return arg.stack ? `${arg.message}\n${arg.stack}` : arg.message;
    try {
      return JSON.stringify(arg);
    } catch (_) {
      return String(arg);
    }
  }

  function emitLog(level, args) {
    const message = Array.prototype.slice.call(args).map(formatLogArg).join(" ");
    if (typeof global.__shioriNativeLog === "function") {
      global.__shioriNativeLog(level, message);
    }
  }

  const consoleBridge = Object.freeze({
    debug: function () { emitLog("debug", arguments); },
    log: function () { emitLog("log", arguments); },
    info: function () { emitLog("info", arguments); },
    warn: function () { emitLog("warn", arguments); },
    error: function () { emitLog("error", arguments); }
  });
  global.console = consoleBridge;

  // --- Timers (cooperative, bounded) ---
  let nextTimerId = 1;
  const timers = Object.create(null);

  global.setTimeout = function (fn, delayMs) {
    if (typeof fn !== "function") return 0;
    const id = nextTimerId++;
    const args = Array.prototype.slice.call(arguments, 2);
    const clampedDelay = Math.max(0, Math.min(Number(delayMs) || 0, 30000));
    timers[id] = () => fn.apply(undefined, args);
    global.__shioriNativeScheduleTimer(id, clampedDelay);
    return id;
  };

  global.clearTimeout = function (id) {
    if (timers[id]) {
      delete timers[id];
      global.__shioriNativeCancelTimer(id);
    }
  };

  global.__shioriFireTimer = function (id) {
    const cb = timers[id];
    if (!cb) return;
    delete timers[id];
    try {
      cb();
    } catch (err) {
      emitLog("error", [err]);
    }
  };

  // --- Async HTTP bridge ---
  let nextHttpId = 1;
  const pendingHttp = Object.create(null);

  global.__shioriSettleHttp = function (reqId, responseJson, errorJson) {
    const deferred = pendingHttp[reqId];
    if (!deferred) return;
    delete pendingHttp[reqId];
    if (errorJson) {
      try {
        deferred.reject(makeBridgeError(JSON.parse(errorJson)));
      } catch (_) {
        deferred.reject(new Error(String(errorJson)));
      }
      return;
    }
    try {
      deferred.resolve(JSON.parse(responseJson));
    } catch (err) {
      deferred.reject(err);
    }
  };

  const httpBridge = Object.freeze({
    request: function (options) {
      return new Promise((resolve, reject) => {
        const reqId = nextHttpId++;
        pendingHttp[reqId] = { resolve, reject };
        try {
          global.__shioriNativeHttpRequest(reqId, JSON.stringify(options || {}));
        } catch (err) {
          delete pendingHttp[reqId];
          reject(err);
        }
      });
    }
  });

  // --- HTML bridge (SwiftSoup) ---
  const htmlBridge = Object.freeze({
    parse: (html, baseUrl) => unwrapEnvelope(global.__shioriNativeHtmlParse(String(html), baseUrl == null ? null : String(baseUrl))),
    select: (docId, css) => unwrapEnvelope(global.__shioriNativeHtmlSelect(Number(docId), String(css))),
    selectFirst: (docId, css) => unwrapEnvelope(global.__shioriNativeHtmlSelectFirst(Number(docId), String(css))),
    text: (id) => unwrapEnvelope(global.__shioriNativeHtmlText(Number(id))),
    ownText: (id) => unwrapEnvelope(global.__shioriNativeHtmlOwnText(Number(id))),
    attr: (id, name) => unwrapEnvelope(global.__shioriNativeHtmlAttr(Number(id), String(name))),
    absUrl: (id, name) => unwrapEnvelope(global.__shioriNativeHtmlAbsUrl(Number(id), String(name))),
    html: (id) => unwrapEnvelope(global.__shioriNativeHtmlOuter(Number(id))),
    innerHtml: (id) => unwrapEnvelope(global.__shioriNativeHtmlInner(Number(id))),
    dispose: (docId) => { global.__shioriNativeHtmlDispose(Number(docId)); }
  });

  // --- Crypto bridge ---
  const cryptoBridge = Object.freeze({
    sha256: (input, isBase64 = false) => unwrapEnvelope(global.__shioriNativeCryptoSha256(String(input), Boolean(isBase64))),
    md5: (input, isBase64 = false) => unwrapEnvelope(global.__shioriNativeCryptoMd5(String(input), Boolean(isBase64))),
    hmacSha256: (key, data, isBase64Key = false, isBase64Data = false) =>
      unwrapEnvelope(global.__shioriNativeCryptoHmacSha256(String(key), String(data), Boolean(isBase64Key), Boolean(isBase64Data))),
    base64Encode: (input) => unwrapEnvelope(global.__shioriNativeCryptoBase64Encode(String(input))),
    base64Decode: (input) => unwrapEnvelope(global.__shioriNativeCryptoBase64Decode(String(input))),
    aesDecrypt: (ciphertextBase64, keyBase64, ivBase64, mode = "cbc") =>
      unwrapEnvelope(global.__shioriNativeCryptoAesDecrypt(String(ciphertextBase64), String(keyBase64), String(ivBase64), String(mode)))
  });

  // --- Storage bridge ---
  const storageBridge = Object.freeze({
    get: (key) => unwrapEnvelope(global.__shioriNativeStorageGet(String(key))),
    set: (key, value) => unwrapEnvelope(global.__shioriNativeStorageSet(String(key), String(value))),
    remove: (key) => unwrapEnvelope(global.__shioriNativeStorageRemove(String(key))),
    keys: () => unwrapEnvelope(global.__shioriNativeStorageKeys())
  });

  // --- Runtime info ---
  const rawInfo = global.__shioriNativeRuntimeInfo ? JSON.parse(global.__shioriNativeRuntimeInfo()) : {};
  const runtimeInfo = Object.freeze({
    hostVersion: String(rawInfo.hostVersion || "1.0.0"),
    apiVersion: String(rawInfo.apiVersion || "1.0"),
    platform: String(rawInfo.platform || "ios")
  });

  // --- Frozen ShioriHost ---
  global.ShioriHost = Object.freeze({
    http: httpBridge,
    html: htmlBridge,
    crypto: cryptoBridge,
    storage: storageBridge,
    console: consoleBridge,
    runtimeInfo: runtimeInfo
  });

  // --- Web-style fetch() convenience wrapper ---
  global.fetch = async function (input, init = {}) {
    const url = input instanceof URLPolyfill ? input.href : String(input);
    const res = await httpBridge.request({
      url: url,
      method: init.method || "GET",
      headers: init.headers || undefined,
      body: init.body != null ? String(init.body) : undefined,
      followRedirects: init.redirect === "manual" ? false : true
    });
    const lowerHeaders = Object.create(null);
    const rawHeaders = res.headers || {};
    for (const key of Object.keys(rawHeaders)) {
      lowerHeaders[key.toLowerCase()] = String(rawHeaders[key]);
    }
    const headersObj = {
      get: (name) => {
        const val = lowerHeaders[String(name).toLowerCase()];
        return val === undefined ? null : val;
      },
      has: (name) => Object.prototype.hasOwnProperty.call(lowerHeaders, String(name).toLowerCase()),
      entries: () => Object.keys(lowerHeaders).map((k) => [k, lowerHeaders[k]])[Symbol.iterator]()
    };
    return {
      ok: res.status >= 200 && res.status < 300,
      status: res.status,
      url: res.finalUrl,
      headers: headersObj,
      text: async () => res.body,
      json: async () => JSON.parse(res.body)
    };
  };

  // --- Extension export lookup & invocation ---
  function resolveExtension() {
    if (global.ShioriExtension && typeof global.ShioriExtension === "object") {
      return global.ShioriExtension;
    }
    if (global.module && global.module.exports && typeof global.module.exports === "object") {
      if (Object.keys(global.module.exports).length > 0) {
        return global.module.exports;
      }
    }
    return null;
  }

  global.__shioriHasExtension = function () {
    return resolveExtension() !== null;
  };

  global.__shioriInvoke = function (invokeId, methodName, argsJson) {
    function reportError(err) {
      const payload = {
        kind: (err && err.shioriKind) ? String(err.shioriKind) : "jsException",
        message: (err && err.message) ? String(err.message) : String(err),
        stack: (err && err.stack) ? String(err.stack) : null,
        line: (err && typeof err.line === "number") ? err.line : null
      };
      global.__shioriNativeInvokeDone(invokeId, null, JSON.stringify(payload));
    }

    function reportSuccess(value) {
      try {
        const json = JSON.stringify(value === undefined ? null : value);
        global.__shioriNativeInvokeDone(invokeId, json, null);
      } catch (err) {
        reportError(err);
      }
    }

    const ext = resolveExtension();
    if (!ext || typeof ext[methodName] !== "function") {
      global.__shioriNativeInvokeDone(
        invokeId,
        null,
        JSON.stringify({ kind: "missingExport", message: String(methodName), stack: null, line: null })
      );
      return;
    }

    let args;
    try {
      args = JSON.parse(argsJson);
    } catch (err) {
      reportError(err);
      return;
    }

    let result;
    try {
      result = ext[methodName].apply(ext, args);
    } catch (err) {
      reportError(err);
      return;
    }

    Promise.resolve(result).then(reportSuccess, reportError);
  };

  global.__shioriTeardown = function () {
    for (const id of Object.keys(pendingHttp)) delete pendingHttp[id];
    for (const id of Object.keys(timers)) delete timers[id];
    const keys = [
      "ShioriHost",
      "ShioriExtension",
      "module",
      "exports",
      "fetch",
      "__shioriHasExtension",
      "__shioriInvoke",
      "__shioriSettleHttp",
      "__shioriFireTimer",
      "__shioriTeardown",
      "__shioriNativeLog",
      "__shioriNativeScheduleTimer",
      "__shioriNativeCancelTimer",
      "__shioriNativeHttpRequest",
      "__shioriNativeHtmlParse",
      "__shioriNativeHtmlSelect",
      "__shioriNativeHtmlSelectFirst",
      "__shioriNativeHtmlText",
      "__shioriNativeHtmlOwnText",
      "__shioriNativeHtmlAttr",
      "__shioriNativeHtmlAbsUrl",
      "__shioriNativeHtmlOuter",
      "__shioriNativeHtmlInner",
      "__shioriNativeHtmlDispose",
      "__shioriNativeCryptoSha256",
      "__shioriNativeCryptoMd5",
      "__shioriNativeCryptoHmacSha256",
      "__shioriNativeCryptoBase64Encode",
      "__shioriNativeCryptoBase64Decode",
      "__shioriNativeCryptoAesDecrypt",
      "__shioriNativeStorageGet",
      "__shioriNativeStorageSet",
      "__shioriNativeStorageRemove",
      "__shioriNativeStorageKeys",
      "__shioriNativeInvokeDone",
      "__shioriNativeRuntimeInfo"
    ];
    for (const key of keys) {
      try {
        delete global[key];
      } catch (_) {
        global[key] = undefined;
      }
    }
  };
})(globalThis);
"""#
}
