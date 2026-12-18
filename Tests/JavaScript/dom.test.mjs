// SPDX-License-Identifier: Apache-2.0
// Tests dom.js in a bare V8 context, which like JavaScriptCore without WebKit has no DOM, console or timers.
//   node --test Tests/JavaScript/*.test.mjs
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {test} from "node:test";
import vm from "node:vm";

const source = readFileSync(new URL("../../Sources/DiagramKitWeb/Resources/dom.js", import.meta.url), "utf8");
function load() {
  const context = vm.createContext({});
  vm.runInContext(source, context);
  return context;
}
const run = (context, code) => vm.runInContext(code, context);

test("defines only DiagramKitDOM until install()", () => {
  const context = load();
  assert.deepEqual(Object.keys(context), ["DiagramKitDOM"]);
  run(context, "DiagramKitDOM.install()");
  assert.equal(run(context, "document.body.tagName"), "body");
  assert.equal(run(context, "new XMLSerializer().serializeToString(document.createElementNS(DiagramKitDOM.SVG_NS, 'svg'))"),
    '<svg xmlns="http://www.w3.org/2000/svg"/>');
});

test("tree operations", () => {
  const context = load();
  assert.equal(run(context, `(() => {
    const d = DiagramKitDOM.createDocument();
    const g = d.createElementNS(DiagramKitDOM.SVG_NS, "g");
    const a = d.createElementNS(DiagramKitDOM.SVG_NS, "a"), b = d.createElementNS(DiagramKitDOM.SVG_NS, "b");
    g.append(b, "t"); g.insertBefore(a, b); b.after(d.createElementNS(DiagramKitDOM.SVG_NS, "c"));
    const f = d.createDocumentFragment(); f.append("x", "y"); g.prepend(f);
    a.replaceWith(d.createTextNode("A"));
    return [g.childNodes.map((n) => n.nodeName).join(","), g.textContent, b.nextSibling.tagName, g.firstElementChild.tagName].join("|");
  })()`), "#text,#text,#text,b,c,#text|xyAt|c|b");
});

test("selectors", () => {
  const context = load();
  run(context, `
    var d = DiagramKitDOM.createDocument();
    d.body.innerHTML = "";
    var svg = d.createElementNS(DiagramKitDOM.SVG_NS, "svg");
    for (const [tag, cls, id] of [["g", "axis x", "gx"], ["g", "axis y", "gy"]]) {
      const g = d.createElementNS(DiagramKitDOM.SVG_NS, tag); g.setAttribute("class", cls); g.id = id;
      const t = d.createElementNS(DiagramKitDOM.SVG_NS, "text"); t.setAttribute("data-k", id); g.append(t);
      svg.append(g);
    }
    d.body.append(svg);`);
  assert.equal(run(context, "svg.querySelectorAll('g.axis').length"), 2);
  assert.equal(run(context, "svg.querySelector('.y text').getAttribute('data-k')"), "gy");
  assert.equal(run(context, "svg.querySelectorAll('svg > g > text, #gx').length"), 3, "matched against the whole document");
  assert.equal(run(context, "d.querySelectorAll('svg > g > text, #gx').length"), 3);
  assert.equal(run(context, "d.querySelector('[data-k=gx]').parentNode.id"), "gx");
  assert.equal(run(context, "d.querySelectorAll('*').length"), 8);
  assert.equal(run(context, "svg.lastChild.firstChild.closest('.axis').id"), "gy");
  assert.throws(() => run(context, "svg.querySelector('g:first-child')"), /unsupported selector/);
});

test("serialization escapes and keeps namespaces", () => {
  const context = load();
  assert.equal(run(context, `(() => {
    const d = DiagramKitDOM.createDocument();
    const svg = d.createElementNS(DiagramKitDOM.SVG_NS, "svg");
    const t = d.createElementNS(DiagramKitDOM.SVG_NS, "text");
    t.setAttribute("title", 'say "<hi>"'); t.style.setProperty("font-size", "10px"); t.textContent = "a<b&c";
    const div = d.createElementNS(DiagramKitDOM.XHTML_NS, "div");
    div.innerHTML = "<tspan x=0>raw</tspan>";
    svg.append(t, div);
    return DiagramKitDOM.serialize(svg);
  })()`), '<svg xmlns="http://www.w3.org/2000/svg"><text title="say &quot;&lt;hi&gt;&quot;" style="font-size:10px">a&lt;b&amp;c</text>' +
    '<div xmlns="http://www.w3.org/1999/xhtml"><tspan x="0">raw</tspan></div></svg>');
});

test("styles by property and by name", () => {
  const context = load();
  assert.equal(run(context, `(() => {
    const e = DiagramKitDOM.createDocument().createElement("div");
    e.style.maxWidth = "100%"; e.style.setProperty("color", "red"); e.style.removeProperty("color");
    e.setAttribute("style", e.getAttribute("style") + "; overflow: visible");
    return [e.style.getPropertyValue("max-width"), e.style.overflow, e.getAttribute("style")].join("|");
  })()`), "100%|visible|max-width:100%;overflow:visible");
});

test("canvas pixels and PNG", () => {
  const context = load();
  const url = run(context, `(() => {
    const c = DiagramKitDOM.createDocument().createElement("canvas");
    c.width = 3; c.height = 2;
    const g = c.getContext("2d");
    g.fillStyle = "rgba(0, 128, 255, 0.5)"; g.fillRect(0, 0, 3, 2); g.clearRect(2, 1, 1, 1);
    const px = g.getImageData(0, 0, 3, 2).data;
    if (px[0] !== 0 || px[1] !== 128 || px[2] !== 255 || px[3] !== 128 || px[23] !== 0) throw new Error("pixels " + px);
    return c.toDataURL();
  })()`);
  const png = Buffer.from(url.replace("data:image/png;base64,", ""), "base64");
  assert.deepEqual([...png.subarray(0, 8)], [137, 80, 78, 71, 13, 10, 26, 10]);
  assert.equal(png.readUInt32BE(16), 3);
  assert.equal(png.readUInt32BE(20), 2);
  assert.equal(run(context, "DiagramKitDOM.parseColor('#abc')").join(), "170,187,204,255");
  assert.equal(run(context, "DiagramKitDOM.parseColor('chartreuse')"), null);
});

test("text metrics from the host, or estimated", () => {
  const context = load();
  assert.equal(run(context, "DiagramKitDOM.metrics('10px sans-serif', 'abcd').width"), 24);
  run(context, "globalThis.__measureText = (font, text) => [text.length * 7, 8, 2, 9, 3]");
  assert.equal(run(context, "DiagramKitDOM.createDocument().createElement('canvas').getContext('2d').measureText('abc').width"), 21);
  assert.equal(run(context, `(() => {
    const d = DiagramKitDOM.createDocument();
    const t = d.createElementNS(DiagramKitDOM.SVG_NS, "text"); t.textContent = "ab";
    const b = t.getBBox(); return [b.width, b.y, b.height].join();
  })()`), "14,-9,12");
});

test("nothing loads", () => {
  const context = load();
  run(context, "var failed = 0; DiagramKitDOM.install(); globalThis.setTimeout = (f) => f(); var s = document.createElement('script'); s.onerror = () => failed++; s.src = 'https://example.com/x.js';");
  assert.equal(run(context, "failed"), 1);
  assert.equal(run(context, "s.src"), "");
});

test("documents have a view with events", () => {
  const context = load();
  assert.equal(run(context, `(() => {
    const d = DiagramKitDOM.createDocument();
    const e = new d.defaultView.CustomEvent("input", {bubbles: true, detail: 3});
    return [e.type, e.bubbles, e.detail, d.body.dispatchEvent(e), d.defaultView.document === d].join();
  })()`), "input,true,3,true,true");
  run(context, "DiagramKitDOM.install()");
  assert.equal(run(context, "document.defaultView === globalThis && typeof Event"), "function");
});
