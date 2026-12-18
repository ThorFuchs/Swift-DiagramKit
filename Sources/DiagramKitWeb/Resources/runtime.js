// SPDX-License-Identifier: Apache-2.0
// Layer 1 of DiagramKitWeb's browser surface: the runtime a bare JavaScriptCore context lacks.
//
// The script defines `globalThis.DiagramKitRuntime` and changes nothing else. An engine's prelude calls
// `DiagramKitRuntime.install(options)` to set up, each on unless the option is false:
//   clock      a fixed UTC Date (2000-01-01) and a virtual clock for performance.now()
//   random     Math.random seeded with 0x5eed; reseed() restarts it, so every render draws the same numbers
//   timers     setTimeout/setInterval/requestAnimationFrame queued for the host, which runs them one by one
//              with runTimer() (global __runTimer()) until it returns false; that call also runs onIdle
//   promises   a Promise subclass that records rejections nobody handles in lateErrors (global __lateErrors),
//              so the host can fail a render instead of returning a chart with a part missing
//   console    console.* recorded in messages (global __messages), at most 100
//   clone      structuredClone for plain JSON-like values, Dates, Maps, Sets and RegExps
//   network    removes fetch, XMLHttpRequest, WebSocket, EventSource, Worker and friends; Image exists for
//              instanceof checks but can't be created
//   window     window, self and a few environment values (navigator, location, matchMedia, devicePixelRatio)
// Nothing here reads files, the network, the real clock or the environment.
'use strict';
(function () {
  const g = globalThis;
  const FIXED = Date.UTC(2000, 0, 1);
  const SEED = 0x5eed;
  const describe = (error) => String((error && error.message) || error);

  const state = {
    clock: 0,
    seed: SEED,
    timers: [],
    timerSequence: 0,
    lateErrors: [],
    messages: [],
    onIdle: null,
  };

  function installClock() {
    const RealDate = Date;
    class FixedDate extends RealDate {
      constructor(...args) { super(...(args.length ? args : [FIXED])); }
      static now() { return FIXED; }
      getFullYear() { return this.getUTCFullYear(); }
      getMonth() { return this.getUTCMonth(); }
      getDate() { return this.getUTCDate(); }
      getDay() { return this.getUTCDay(); }
      getHours() { return this.getUTCHours(); }
      getMinutes() { return this.getUTCMinutes(); }
      getSeconds() { return this.getUTCSeconds(); }
      getMilliseconds() { return this.getUTCMilliseconds(); }
      getTimezoneOffset() { return 0; }
      setFullYear(...a) { return this.setUTCFullYear(...a); }
      setMonth(...a) { return this.setUTCMonth(...a); }
      setDate(...a) { return this.setUTCDate(...a); }
      setHours(...a) { return this.setUTCHours(...a); }
      setMinutes(...a) { return this.setUTCMinutes(...a); }
      setSeconds(...a) { return this.setUTCSeconds(...a); }
      setMilliseconds(...a) { return this.setUTCMilliseconds(...a); }
      toString() { return this.toUTCString(); }
      toDateString() { return this.toUTCString().slice(0, 16); }
      toTimeString() { return this.toUTCString().slice(17); }
      toLocaleString() { return this.toISOString(); }
      toLocaleDateString() { return this.toISOString().slice(0, 10); }
      toLocaleTimeString() { return this.toISOString().slice(11, 19); }
    }
    // Calling Date() as a function returns a string, as it does natively.
    g.Date = new Proxy(FixedDate, { apply: () => new FixedDate().toString() });
    g.performance = { now: () => state.clock, timeOrigin: FIXED, mark() {}, measure() {} };
  }

  function installRandom() {
    Math.random = () => {
      state.seed = (Math.imul(state.seed, 1664525) + 1013904223) >>> 0;
      return state.seed / 4294967296;
    };
  }

  function installPromises() {
    // A promise counts as handled once anything calls its `then` (`catch` and `finally` call `then` too).
    const NativePromise = Promise;
    const nativeThen = NativePromise.prototype.then;
    let internal = false;
    class TrackedPromise extends NativePromise {
      constructor(executor) {
        super(executor);
        if (internal) return;
        internal = true;
        try {
          nativeThen.call(this, undefined, (reason) => {
            // Checked after the reactions queued with this one have run.
            NativePromise.resolve().then(() => { if (!this.handled) state.lateErrors.push(describe(reason)); });
          });
        } finally {
          internal = false;
        }
      }
      then(onFulfilled, onRejected) {
        this.handled = true;
        return super.then(onFulfilled, onRejected);
      }
    }
    g.Promise = TrackedPromise;
  }

  function installTimers() {
    const schedule = (callback, delay, frame) => {
      const id = ++state.timerSequence;
      state.timers.push({ id, callback, at: state.clock + Math.max(0, Number(delay) || 0), frame });
      return id;
    };
    const cancel = (id) => {
      const index = state.timers.findIndex((timer) => timer.id === id);
      if (index >= 0) state.timers.splice(index, 1);
    };
    g.setTimeout = (callback, delay, ...args) => schedule(() => callback(...args), delay, false);
    g.clearTimeout = cancel;
    // An interval reschedules itself under the same id until it is cleared.
    g.setInterval = (callback, delay, ...args) => {
      const period = Math.max(1, Number(delay) || 0);
      let id = 0;
      const tick = () => { state.timers.push({ id, callback: tick, at: state.clock + period, frame: false }); callback(...args); };
      id = schedule(tick, period, false);
      return id;
    };
    g.clearInterval = cancel;
    g.requestAnimationFrame = (callback) => schedule(() => callback(state.clock), 16, true);
    g.cancelAnimationFrame = cancel;
    g.queueMicrotask = g.queueMicrotask || ((callback) => Promise.resolve().then(callback));
    g.__runTimer = runTimer;
    g.__resetTimers = reset;
  }

  // Runs the earliest timer and advances the virtual clock to it; returns whether one ran. Equal times run in
  // the order they were set. With nothing left it calls onIdle (or the global __onIdle) and returns false.
  function runTimer() {
    if (!state.timers.length) {
      const idle = state.onIdle || g.__onIdle;
      if (typeof idle === 'function') idle();
      return false;
    }
    let next = 0;
    for (let i = 1; i < state.timers.length; i++) {
      const a = state.timers[i], b = state.timers[next];
      if (a.at < b.at || (a.at === b.at && a.id < b.id)) next = i;
    }
    const [timer] = state.timers.splice(next, 1);
    state.clock = Math.max(state.clock, timer.at);
    try {
      timer.callback();
    } catch (error) {
      state.lateErrors.push(describe(error));
    }
    return true;
  }

  // Clears timers, the virtual clock, late errors and messages, and reseeds Math.random.
  function reset() {
    state.timers.length = 0;
    state.clock = 0;
    state.lateErrors.length = 0;
    state.messages.length = 0;
    state.seed = SEED;
  }

  function installConsole() {
    const record = (level) => (...args) => {
      if (state.messages.length < 100) state.messages.push(level + ': ' + args.map(String).join(' '));
    };
    g.console = { log: record('log'), info: record('info'), warn: record('warn'), error: record('error'), debug() {}, trace() {} };
    g.__messages = state.messages;
  }

  function clone(value, seen = new Map()) {
    if (value === null || typeof value !== 'object') {
      if (typeof value === 'function') throw new TypeError('structuredClone: functions cannot be cloned');
      return value;
    }
    if (seen.has(value)) return seen.get(value);
    if (value instanceof Date) return new Date(value.getTime());
    if (value instanceof RegExp) return new RegExp(value.source, value.flags);
    if (value instanceof Map) {
      const copy = new Map();
      seen.set(value, copy);
      for (const [k, v] of value) copy.set(clone(k, seen), clone(v, seen));
      return copy;
    }
    if (value instanceof Set) {
      const copy = new Set();
      seen.set(value, copy);
      for (const v of value) copy.add(clone(v, seen));
      return copy;
    }
    if (ArrayBuffer.isView(value)) return value.slice();
    const copy = Array.isArray(value) ? [] : {};
    seen.set(value, copy);
    for (const key of Object.keys(value)) copy[key] = clone(value[key], seen);
    return copy;
  }

  function installNetwork() {
    for (const name of ['fetch', 'XMLHttpRequest', 'WebSocket', 'EventSource', 'Image', 'OffscreenCanvas', 'Worker',
      'SharedWorker', 'importScripts']) {
      try { delete g[name]; } catch (e) { /* not configurable */ }
    }
    // Libraries check `x instanceof Image`, which needs the name; this one can't be created, so it never loads.
    g.Image = class Image {
      constructor() { throw new Error('images are not available'); }
    };
  }

  function installWindow() {
    g.window = g;
    g.self = g;
    g.devicePixelRatio = 1;
    g.navigator = g.navigator || { userAgent: 'DiagramKitWeb', platform: '', maxTouchPoints: 0, language: 'en-US' };
    g.location = g.location || { href: 'about:blank', protocol: 'about:', host: '', hostname: '', origin: 'null', search: '', hash: '' };
    g.addEventListener = g.addEventListener || (() => {});
    g.removeEventListener = g.removeEventListener || (() => {});
    g.matchMedia = g.matchMedia || (() => ({ matches: false, addListener() {}, removeListener() {}, addEventListener() {}, removeEventListener() {} }));
    g.getComputedStyle = g.getComputedStyle || (() => ({ getPropertyValue: () => '' }));
  }

  g.DiagramKitRuntime = {
    version: 1,
    FIXED_TIME: FIXED,
    /// Installs the parts named in the module comment; pass `{part: false}` to leave one out.
    install(options = {}) {
      const on = (name) => options[name] !== false;
      if (on('window')) installWindow();
      if (on('clock')) installClock();
      if (on('random')) installRandom();
      if (on('promises')) installPromises();
      if (on('timers')) installTimers();
      if (on('console')) installConsole();
      if (on('clone') && typeof g.structuredClone !== 'function') g.structuredClone = (value) => clone(value);
      if (on('network')) installNetwork();
      g.__lateErrors = state.lateErrors;
      g.__reseed = () => { state.seed = SEED; };
    },
    runTimer,
    reset,
    reseed() { state.seed = SEED; },
    get now() { return state.clock; },
    get pendingTimers() { return state.timers.length; },
    get lateErrors() { return state.lateErrors; },
    get messages() { return state.messages; },
    set onIdle(callback) { state.onIdle = callback; },
    clone,
  };
})();
