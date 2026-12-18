// SPDX-License-Identifier: Apache-2.0
// Layer 2 of DiagramKitWeb's browser surface: a small, deterministic DOM for running browser chart libraries
// in a bare JavaScriptCore context. Layer 1 (runtime.js) supplies clock, randomness and timers; layer 3
// (canvas.js) adds the 2D canvas and PNG encoding.
//
// It covers what SVG-building libraries use (D3 and Observable Plot, AntV G's SVG renderer, PlantUML's
// JavaScript build): element trees, attributes, inline styles, selectors, innerHTML as raw markup, events
// that nobody hears, XML serialization and text measurement. It loads nothing, runs no timers and reads no
// clock, so the same calls give the same markup everywhere.
//
// The script defines `globalThis.DiagramKitDOM`. Nothing else changes until an engine calls
// `DiagramKitDOM.install()`, which sets `document`, `XMLSerializer`, `Node`, `Element` and friends as
// globals. Engines that pass a document explicitly (Observable Plot's `document` option) can use
// `DiagramKitDOM.createDocument()` instead and leave the globals alone.
//
// Host function, optional, defined before or after this script runs:
//   __measureText(cssFont, text) -> [width, inkAscent, inkDescent, fontAscent, fontDescent] in points
// Without it text is estimated at 0.6 em per character.
'use strict';
(function () {
  const g = globalThis;
  const SVG_NS = 'http://www.w3.org/2000/svg';
  const XHTML_NS = 'http://www.w3.org/1999/xhtml';

  // --- Text metrics -------------------------------------------------------------------------------------------
  function fontSize(font) {
    const match = /(\d+(?:\.\d+)?)px/.exec(String(font));
    return match ? Number(match[1]) : 10;
  }

  /// Width, ink and font bounds of `text` in a CSS font, from the host when it measures.
  function metrics(font, text) {
    text = String(text);
    if (typeof g.__measureText === 'function') {
      const m = g.__measureText(String(font), text);
      if (m && m.length >= 5) {
        return { width: +m[0] || 0, inkAscent: +m[1] || 0, inkDescent: +m[2] || 0, fontAscent: +m[3] || 0, fontDescent: +m[4] || 0 };
      }
    }
    const size = fontSize(font);
    return { width: text.length * size * 0.6, inkAscent: size * 0.7, inkDescent: size * 0.2, fontAscent: size * 0.8, fontDescent: size * 0.2 };
  }

  // --- Nodes --------------------------------------------------------------------------------------------------
  class Node {
    constructor(document, type) {
      this.ownerDocument = document;
      this.nodeType = type;
      this.childNodes = [];
      this.parentNode = null;
    }
    get parentElement() { return this.parentNode && this.parentNode.nodeType === 1 ? this.parentNode : null; }
    get firstChild() { return this.childNodes[0] || null; }
    get lastChild() { return this.childNodes[this.childNodes.length - 1] || null; }
    get nextSibling() {
      if (!this.parentNode) return null;
      const siblings = this.parentNode.childNodes;
      return siblings[siblings.indexOf(this) + 1] || null;
    }
    get previousSibling() {
      if (!this.parentNode) return null;
      const siblings = this.parentNode.childNodes;
      return siblings[siblings.indexOf(this) - 1] || null;
    }
    get isConnected() {
      let node = this;
      while (node.parentNode) node = node.parentNode;
      return node.nodeType === 9;
    }
    get nodeValue() { return null; }
    appendChild(child) { return this.insertBefore(child, null); }
    insertBefore(child, reference) {
      if (child.nodeType === 11) {
        for (const node of child.childNodes.slice()) this.insertBefore(node, reference);
        return child;
      }
      if (child.parentNode) child.parentNode.removeChild(child);
      const index = reference ? this.childNodes.indexOf(reference) : -1;
      child.parentNode = this;
      if (index < 0) this.childNodes.push(child); else this.childNodes.splice(index, 0, child);
      return child;
    }
    removeChild(child) {
      const index = this.childNodes.indexOf(child);
      if (index >= 0) this.childNodes.splice(index, 1);
      child.parentNode = null;
      return child;
    }
    replaceChild(child, old) { this.insertBefore(child, old); return this.removeChild(old); }
    remove() { if (this.parentNode) this.parentNode.removeChild(this); }
    append(...nodes) { for (const node of nodes) this.appendChild(this._node(node)); }
    prepend(...nodes) {
      const reference = this.firstChild;
      for (const node of nodes) this.insertBefore(this._node(node), reference);
    }
    before(...nodes) { if (this.parentNode) for (const node of nodes) this.parentNode.insertBefore(this._node(node), this); }
    after(...nodes) {
      if (!this.parentNode) return;
      const reference = this.nextSibling;
      for (const node of nodes) this.parentNode.insertBefore(this._node(node), reference);
    }
    replaceWith(...nodes) {
      if (!this.parentNode) return;
      this.before(...nodes);
      this.remove();
    }
    _node(value) {
      return value !== null && typeof value === 'object' ? value : new Text(this.ownerDocument, String(value));
    }
    contains(node) { for (let n = node; n; n = n.parentNode) if (n === this) return true; return false; }
    hasChildNodes() { return this.childNodes.length > 0; }
    get textContent() { return this.childNodes.map((child) => child.textContent).join(''); }
    set textContent(value) {
      for (const child of this.childNodes) child.parentNode = null;
      this.childNodes = [];
      if (value !== '' && value != null) this.appendChild(new Text(this.ownerDocument, String(value)));
    }
    getRootNode() { let node = this; while (node.parentNode) node = node.parentNode; return node; }
    addEventListener() {}
    removeEventListener() {}
    dispatchEvent() { return true; }
  }

  class Text extends Node {
    constructor(document, data) { super(document, 3); this.data = String(data); }
    get nodeName() { return '#text'; }
    get nodeValue() { return this.data; }
    get textContent() { return this.data; }
    set textContent(value) { this.data = String(value); }
    cloneNode() { return new Text(this.ownerDocument, this.data); }
  }

  class ProcessingInstruction extends Node {
    constructor(document, target, data) { super(document, 7); this.target = target; this.data = data; }
    get textContent() { return ''; }
    cloneNode() { return new ProcessingInstruction(this.ownerDocument, this.target, this.data); }
  }

  // Markup set through innerHTML, kept as it is and written out unchanged. HTML lets attribute values go
  // unquoted (`<tspan x=0 dy="11">`); XML doesn't, so they are quoted here.
  const quoteAttributes = (markup) => markup.replace(/<[A-Za-z][^<>]*>/g,
    (tag) => tag.replace(/(\s[A-Za-z_:][\w:.-]*)=([^\s"'=<>`]+)/g, '$1="$2"'));

  class Raw extends Node {
    constructor(document, markup) { super(document, -1); this.markup = quoteAttributes(String(markup)); }
    get textContent() { return this.markup.replace(/<[^>]*>/g, ''); }
    cloneNode() { const copy = new Raw(this.ownerDocument, ''); copy.markup = this.markup; return copy; }
  }

  class Fragment extends Node {
    constructor(document) { super(document, 11); }
    get nodeName() { return '#document-fragment'; }
    get children() { return this.childNodes.filter((child) => child.nodeType === 1); }
    querySelector(selector) { return this.querySelectorAll(selector)[0] || null; }
    querySelectorAll(selector) { return collect(this, matcher(String(selector))); }
  }

  // Inline styles, in the order they were set. Reachable by property name (`style.maxWidth`) too.
  const kebab = (name) => name.replace(/[A-Z]/g, (c) => '-' + c.toLowerCase());
  class Style {
    constructor() { Object.defineProperty(this, '_properties', { value: new Map(), writable: true }); }
    setProperty(name, value) {
      if (value == null || value === '') this._properties.delete(String(name));
      else this._properties.set(String(name), String(value));
    }
    removeProperty(name) {
      const value = this._properties.get(String(name)) || '';
      this._properties.delete(String(name));
      return value;
    }
    getPropertyValue(name) { return this._properties.get(String(name)) || ''; }
    get cssText() { return Array.from(this._properties, ([name, value]) => `${name}:${value}`).join(';'); }
    set cssText(text) {
      this._properties = new Map();
      for (const declaration of String(text).split(';')) {
        const colon = declaration.indexOf(':');
        if (colon > 0) this.setProperty(declaration.slice(0, colon).trim(), declaration.slice(colon + 1).trim());
      }
    }
    get length() { return this._properties.size; }
  }
  function makeStyle() {
    return new Proxy(new Style(), {
      get(target, key) {
        if (typeof key !== 'string' || key in target) {
          const value = target[key];
          return typeof value === 'function' ? value.bind(target) : value;
        }
        return target.getPropertyValue(kebab(key));
      },
      set(target, key, value) {
        if (typeof key !== 'string' || key in target) target[key] = value;
        else target.setProperty(kebab(key), value);
        return true;
      },
    });
  }

  class Element extends Node {
    constructor(document, namespace, name) {
      super(document, 1);
      this.namespaceURI = namespace;
      this.tagName = name;
      this.nodeName = name;
      this.localName = name;
      this.attributes = new Map();
      this.style = makeStyle();
    }
    setAttribute(name, value) {
      if (name === 'style') this.style.cssText = String(value);
      else this.attributes.set(String(name), String(value));
    }
    setAttributeNS(namespace, name, value) { this.setAttribute(name, value); }
    getAttribute(name) {
      if (name === 'style') return this.style.length ? this.style.cssText : null;
      return this.attributes.has(name) ? this.attributes.get(name) : null;
    }
    getAttributeNS(namespace, name) { return this.getAttribute(name); }
    hasAttribute(name) { return name === 'style' ? this.style.length > 0 : this.attributes.has(name); }
    removeAttribute(name) { if (name === 'style') this.style.cssText = ''; else this.attributes.delete(name); }
    removeAttributeNS(namespace, name) { this.removeAttribute(name); }
    getAttributeNames() { return [...this.attributes.keys(), ...(this.style.length ? ['style'] : [])]; }
    get id() { return this.getAttribute('id') || ''; }
    set id(value) { this.setAttribute('id', value); }
    get className() { return this.getAttribute('class') || ''; }
    set className(value) { this.setAttribute('class', value); }
    get classList() {
      const element = this;
      const list = () => (element.getAttribute('class') || '').split(/\s+/).filter(Boolean);
      return {
        add: (...names) => element.setAttribute('class', [...new Set([...list(), ...names])].join(' ')),
        remove: (...names) => element.setAttribute('class', list().filter((name) => !names.includes(name)).join(' ')),
        contains: (name) => list().includes(name),
        toggle: (name) => {
          const has = list().includes(name);
          element.setAttribute('class', (has ? list().filter((other) => other !== name) : [...list(), name]).join(' '));
          return !has;
        },
      };
    }
    get children() { return this.childNodes.filter((child) => child.nodeType === 1); }
    get childElementCount() { return this.children.length; }
    get firstElementChild() { return this.children[0] || null; }
    get lastElementChild() { const children = this.children; return children[children.length - 1] || null; }
    set innerHTML(markup) {
      for (const child of this.childNodes) child.parentNode = null;
      this.childNodes = [];
      if (markup !== '' && markup != null) this.appendChild(new Raw(this.ownerDocument, String(markup)));
    }
    get innerHTML() { return this.childNodes.map((child) => serialize(child, this.namespaceURI)).join(''); }
    get outerHTML() { return serialize(this, null); }
    get clientWidth() { return Number(this.getAttribute('width')) || 0; }
    get clientHeight() { return Number(this.getAttribute('height')) || 0; }
    getBoundingClientRect() {
      return { x: 0, y: 0, left: 0, top: 0, right: this.clientWidth, bottom: this.clientHeight, width: this.clientWidth, height: this.clientHeight };
    }
    // The bounding box of a text element from its font attributes; other elements have no geometry here.
    getBBox() {
      if (this.tagName !== 'text' && this.tagName !== 'tspan') return { x: 0, y: 0, width: 0, height: 0 };
      const size = parseFloat(inherited(this, 'font-size')) || 10;
      const weight = inherited(this, 'font-weight') || 'normal';
      const style = inherited(this, 'font-style') || 'normal';
      const family = inherited(this, 'font-family') || 'sans-serif';
      const m = metrics(`${style} ${weight} ${size}px ${family}`, this.textContent);
      return { x: 0, y: -m.fontAscent, width: m.width, height: m.fontAscent + m.fontDescent };
    }
    getComputedTextLength() { return this.getBBox().width; }
    matches(selector) { return matcher(String(selector))(this); }
    closest(selector) {
      const match = matcher(String(selector));
      for (let node = this; node && node.nodeType === 1; node = node.parentNode) if (match(node)) return node;
      return null;
    }
    querySelector(selector) { return this.querySelectorAll(selector)[0] || null; }
    querySelectorAll(selector) { return collect(this, matcher(String(selector))); }
    getElementsByTagName(name) { return collect(this, (node) => node.nodeType === 1 && (name === '*' || node.tagName === name)); }
    cloneNode(deep) {
      const copy = this.tagName === 'canvas' && this.namespaceURI !== SVG_NS && api.createCanvas
        ? api.createCanvas(this.ownerDocument) : new Element(this.ownerDocument, this.namespaceURI, this.tagName);
      this.attributes.forEach((value, key) => copy.attributes.set(key, value));
      copy.style.cssText = this.style.cssText;
      if (deep) for (const child of this.childNodes) copy.appendChild(child.cloneNode(true));
      return copy;
    }
    focus() {}
    blur() {}
  }

  function inherited(element, name) {
    for (let node = element; node && node.nodeType === 1; node = node.parentNode) {
      const value = node.getAttribute(name);
      if (value !== null) return value;
    }
    return null;
  }

  // --- Selectors ----------------------------------------------------------------------------------------------
  // Compound selectors of a tag name or `*`, `#id`, `.class` and `[name]` / `[name=value]`, joined by
  // descendant (space) or child (`>`) combinators, and lists separated by commas. As in browsers, the whole
  // selector is matched against the document, so `svg.querySelectorAll('svg > g')` finds the svg's groups.
  function parseCompound(text) {
    const pattern = /^(\*|[A-Za-z][\w-]*)?((?:#[\w-]+|\.[\w-]+|\[[\w:-]+(?:=(?:"[^"]*"|'[^']*'|[^\]]*))?\])*)$/;
    const match = pattern.exec(text);
    if (!match || !text) throw new Error('unsupported selector: ' + text);
    const tests = [];
    if (match[1] && match[1] !== '*') tests.push((node) => node.tagName === match[1]);
    for (const part of match[2].match(/#[\w-]+|\.[\w-]+|\[[^\]]+\]/g) || []) {
      if (part[0] === '#') tests.push((node) => node.getAttribute('id') === part.slice(1));
      else if (part[0] === '.') tests.push((node) => (node.getAttribute('class') || '').split(/\s+/).includes(part.slice(1)));
      else {
        const [, name, raw] = /^\[([\w:-]+)(?:=(.*))?\]$/.exec(part);
        const value = raw === undefined ? undefined : raw.replace(/^(["'])(.*)\1$/, '$2');
        tests.push(value === undefined ? (node) => node.hasAttribute(name) : (node) => node.getAttribute(name) === value);
      }
    }
    return (node) => node.nodeType === 1 && tests.every((test) => test(node));
  }

  function matcher(selector) {
    const alternatives = selector.split(',').map((part) => {
      const tokens = part.trim().replace(/\s*>\s*/g, ' > ').split(/\s+/);
      const steps = [];
      for (let i = tokens.length - 1; i >= 0; i--) {
        if (tokens[i] === '>') continue;
        steps.push({ test: parseCompound(tokens[i]), child: tokens[i + 1] === '>' });
      }
      return steps;
    });
    const matchFrom = (node, steps, index) => {
      if (!steps[index].test(node)) return false;
      if (index === steps.length - 1) return true;
      const child = steps[index].child;
      for (let parent = node.parentNode; parent && parent.nodeType === 1; parent = parent.parentNode) {
        if (matchFrom(parent, steps, index + 1)) return true;
        if (child) return false;
      }
      return false;
    };
    return (node) => node.nodeType === 1 && alternatives.some((steps) => matchFrom(node, steps, 0));
  }

  function collect(node, predicate, out = []) {
    for (const child of node.childNodes) {
      if (predicate(child)) out.push(child);
      collect(child, predicate, out);
    }
    return out;
  }

  // --- Events and the view -----------------------------------------------------------------------------------
  // Events can be created and dispatched, but nothing listens: there is no user, so no interaction happens.
  class Event {
    constructor(type, init = {}) {
      this.type = String(type);
      this.bubbles = !!init.bubbles;
      this.cancelable = !!init.cancelable;
      this.composed = !!init.composed;
      this.defaultPrevented = false;
      this.target = null;
      this.currentTarget = null;
    }
    preventDefault() { if (this.cancelable) this.defaultPrevented = true; }
    stopPropagation() {}
    stopImmediatePropagation() {}
  }
  class CustomEvent extends Event {
    constructor(type, init = {}) { super(type, init); this.detail = init.detail === undefined ? null : init.detail; }
  }
  // The `defaultView` of a document from createDocument(): what libraries look up on the window of the
  // document they were given. No timers or animation frames: work that waits for one never runs.
  function createView(document) {
    return {
      document,
      Event,
      CustomEvent,
      devicePixelRatio: 1,
      getComputedStyle: () => ({ getPropertyValue: () => '' }),
      addEventListener() {},
      removeEventListener() {},
    };
  }

  // --- Document -----------------------------------------------------------------------------------------------
  class Document extends Node {
    constructor() {
      super(null, 9);
      this.ownerDocument = this;
      this.documentElement = new Element(this, XHTML_NS, 'html');
      this.head = new Element(this, XHTML_NS, 'head');
      this.body = new Element(this, XHTML_NS, 'body');
      this.documentElement.appendChild(this.head);
      this.documentElement.appendChild(this.body);
      this.appendChild(this.documentElement);
      this.defaultView = createView(this);
    }
    get nodeName() { return '#document'; }
    createElementNS(namespace, name) {
      name = String(name);
      if (name === 'canvas' && namespace !== SVG_NS && api.createCanvas) return api.createCanvas(this);
      return new Element(this, namespace == null ? null : String(namespace), name);
    }
    createElement(name) {
      name = String(name).toLowerCase();
      if (name === 'canvas' && api.createCanvas) return api.createCanvas(this);
      const element = new Element(this, null, name);
      if (name === 'script' || name === 'img' || name === 'link' || name === 'iframe') {
        // Nothing loads: setting a source reports a failure, as a blocked request would.
        Object.defineProperty(element, 'src', {
          get() { return ''; },
          set() {
            const fail = () => { if (typeof element.onerror === 'function') element.onerror(new Error('blocked')); };
            if (typeof g.setTimeout === 'function') g.setTimeout(fail, 0);
          },
        });
      }
      return element;
    }
    createTextNode(text) { return new Text(this, String(text)); }
    createDocumentFragment() { return new Fragment(this); }
    createProcessingInstruction(target, data) { return new ProcessingInstruction(this, target, data); }
    importNode(node, deep) { return adopt(this, node.cloneNode(deep)); }
    getElementById(id) { return collect(this, (node) => node.nodeType === 1 && node.getAttribute('id') === id)[0] || null; }
    getElementsByTagName(name) { return this.documentElement.getElementsByTagName(name); }
    querySelector(selector) { return this.querySelectorAll(selector)[0] || null; }
    querySelectorAll(selector) { return collect(this, matcher(String(selector))); }
  }

  function adopt(document, node) {
    node.ownerDocument = document;
    for (const child of node.childNodes) adopt(document, child);
    return node;
  }

  // --- Serialization ------------------------------------------------------------------------------------------
  // XML. Text and attribute values escape &, <, > (and " in attributes), so no markup can appear inside a value.
  // An element whose namespace differs from its parent's declares it, unless it sets xmlns itself.
  const escapeText = (s) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
  const escapeAttribute = (s) => escapeText(s).replace(/"/g, '&quot;');
  function serialize(node, parentNamespace) {
    if (node.nodeType === 3) return escapeText(node.data);
    if (node.nodeType === -1) return node.markup;
    if (node.nodeType === 7) return `<?${node.target} ${node.data}?>`;
    if (node.nodeType === 9 || node.nodeType === 11) return node.childNodes.map((child) => serialize(child, null)).join('');
    let out = '<' + node.tagName;
    if (node.namespaceURI && node.namespaceURI !== parentNamespace && !node.attributes.has('xmlns')) {
      out += ` xmlns="${node.namespaceURI}"`;
    }
    node.attributes.forEach((value, key) => { out += ` ${key}="${escapeAttribute(value)}"`; });
    if (node.style.length) out += ` style="${escapeAttribute(node.style.cssText)}"`;
    if (!node.childNodes.length) return out + '/>';
    return out + '>' + node.childNodes.map((child) => serialize(child, node.namespaceURI)).join('') + `</${node.tagName}>`;
  }

  // --- API ----------------------------------------------------------------------------------------------------
  const api = {
    version: 1,
    SVG_NS,
    XHTML_NS,
    Node, Text, ProcessingInstruction, Raw, Fragment, Element, Document, Event, CustomEvent,
    createDocument: () => new Document(),
    serialize: (node) => serialize(node, null),
    metrics,
    /// Set by canvas.js: creates a canvas element with a 2D context. Without it, canvases are plain elements.
    createCanvas: null,
    /// Sets `document` and the DOM constructors as globals, for libraries that use the global document.
    install() {
      const document = new Document();
      document.defaultView = g;
      g.document = document;
      g.XMLSerializer = class XMLSerializer { serializeToString(node) { return serialize(node, null); } };
      g.Node = Node;
      g.Element = Element;
      g.HTMLElement = Element;
      g.SVGElement = Element;
      g.Text = Text;
      g.DocumentFragment = Fragment;
      if (typeof g.Event !== 'function') g.Event = Event;
      if (typeof g.CustomEvent !== 'function') g.CustomEvent = CustomEvent;
      return document;
    },
  };
  g.DiagramKitDOM = api;
})();
