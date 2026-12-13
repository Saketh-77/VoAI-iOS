// The core's host functions, written over the two calls Swift supplies: `get` answers at once, `call` later.
// Everything crosses as JSON, in the core's own shapes (docs/host-ports.md in VoAI-core).
(function (native) {
  const get = (name, args) => { const json = native.get(name, JSON.stringify(args ?? null)); return json == null ? undefined : JSON.parse(json); };
  const call = (name, args, onStart) => new Promise((resolve) => native.call(name, JSON.stringify(args ?? null), (json) => resolve(json == null ? null : JSON.parse(json)), onStart ?? (() => {})));
  globalThis.console = { log: () => {}, warn: () => {}, error: (...parts) => get('log', { stage: 'core', outcome: 'error', code: parts.map(String).join(' ').slice(0, 120) }) };

  // What a failed function answers: the contract's way of saying it could not be done.
  const NOT_COUNTED = { count: null, empty: null, strips: 0, why: 'unavailable' };

  const sleep = (ms) => call('sleep', ms);
  let timerId = 0;
  const timers = new Map();

  const ports = {
    // A failed read rejects: the core treats it as nothing seen.
    capture: async (options) => (await call('capture', options ?? {})) ?? Promise.reject(new Error('capture')),
    countTablets: null,
    agent: null,
    watchPath: null, // set by canWatchPath when the app can check the path (obstacle-alerts)
    say: async (text, lang, onStart) => (await call('say', { text, lang }, onStart)) ?? 'unspoken',
    stopSpeaking: () => get('stopSpeaking'),
    setSpeechLanguage: (lang) => get('setSpeechLanguage', VoAICore.REGISTRY[lang].bcp47),
    cloud: async (request) => (await call('cloud', request)) ?? { error: 'unavailable' },
    cloudState: () => get('cloudState'),
    dial: (number) => get('dial', number),
    panel: (command) => get('panel', command),
    now: () => get('now'),
    sleep,
    timer: (ms, fn) => {
      const id = ++timerId;
      timers.set(id, fn);
      sleep(ms).then(() => { const due = timers.get(id); timers.delete(id); due?.(); });
      return () => timers.delete(id);
    },
    today: () => get('today'),
    onView: (view) => get('onView', view),
    log: (entry) => get('log', entry),
    using: (operation) => get('using', operation),
  };

  // A label read or a pill count: the core's own rules over pictures Swift holds. `ask` reaches those pictures.
  const framesOf = (shot) => Array.from({ length: shot.count }, (_, id) => ({ id, width: shot.width, height: shot.height }));
  const upright = (turn, shot) => ({ text, score, box }) => {
    const a = VoAICore.unrotate({ x: box.x, y: box.y }, turn, shot.width, shot.height);
    const b = VoAICore.unrotate({ x: box.x + box.w, y: box.y + box.h }, turn, shot.width, shot.height);
    return { text, score, box: { x: Math.min(a.x, b.x), y: Math.min(a.y, b.y), w: Math.abs(a.x - b.x), h: Math.abs(a.y - b.y) } };
  };

  return {
    ports,
    readLabel: async (shot, ask) => {
      const frames = framesOf(shot);
      const request = (name, args) => new Promise((resolve) => ask(name, JSON.stringify(args), (json) => resolve(json == null ? null : JSON.parse(json))));
      const copies = frames.slice(0, 2).map((frame, i) => ({ ...frame, kind: i ? 'enhanced' : 'averaged' }));
      const readers = {
        google: () => VoAICore.readCloud(frames, frames.map((f) => f.id), (indices) => request('pages', indices), (frame) => frame.id),
        device: () => VoAICore.readOriented(copies, async (copy, turn) => ((await request('lines', { index: copy.id, turn })) ?? []).map(upright(turn, shot))),
      };
      const { lines, reading } = await VoAICore.readWith(readers, shot.reader);
      // Guidance uses the copy that found the most text.
      reading.lines = lines.reduce((a, b) => (b.length > a.length ? b : a), []);
      reading.frame = { width: shot.width, height: shot.height };
      return { reading, copies: lines };
    },
    countPills: (shot, ask) => {
      const frames = framesOf(shot);
      return VoAICore.countFrames(frames, frames.map((f) => f.id), (frame) => new Promise((resolve) => ask('pills', JSON.stringify(frame.id), (json) => resolve(json == null ? null : JSON.parse(json)))));
    },
    // The ones the core reads as "absent" when they are not there.
    canCount: (on) => { ports.countTablets = on ? async () => (await call('countTablets')) ?? NOT_COUNTED : null; },
    hasAgent: (on) => {
      const ask = (mode) => (request) => call('agent', { mode, ...request });
      ports.agent = on ? { decide: ask('decide'), word: ask('word'), label: (request) => call('agent', { mode: 'label', lang: 'en', ...request }) } : null;
    },
    canWatchPath: (on) => { ports.watchPath = on ? async (mode) => Boolean(await call('watchPath', mode)) : null; },
    canVibrate: (on) => {
      if (!on) return;
      ports.haptic = (name, options) => get('haptic', { name, count: options?.count });
      ports.stopHaptics = () => get('stopHaptics');
    },
  };
})
