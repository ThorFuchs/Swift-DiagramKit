// SPDX-License-Identifier: Apache-2.0
// Tests rough.js and notebook.js in a bare V8 context without a DOM.
//   node --test Tests/JavaScript/*.test.mjs
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {test} from "node:test";
import vm from "node:vm";

const context = vm.createContext({}, {codeGeneration: {strings: false, wasm: false}});
for (const name of ["rough.js", "notebook.js"]) {
  vm.runInContext(readFileSync(new URL(`../../Sources/DiagramKitWeb/Resources/${name}`, import.meta.url), "utf8"), context, {filename: name});
}
const sketch = (svg, options) => context.DiagramKitNotebook.sketch(svg, options);
const page = (body) => `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 200 100">${body}</svg>`;
const inner = (body, options) => sketch(page(body), options).slice(page("").length - 6, -6);
const box = (attributes) => `<rect x="10" y="10" width="60" height="40" ${attributes}/>`;
const count = (text, pattern) => (text.match(pattern) || []).length;

test("defines only rough and the namespace", () => {
  assert.deepEqual(Object.keys(context).sort(), ["DiagramKitNotebook", "rough"]);
  assert.equal(context.DiagramKitNotebook.version, 2);
});

test("equal SVG gives equal drawings, and shapes don't influence each other", () => {
  const a = '<path d="M0 0L50 50" stroke="#123456" fill="none"/>', b = '<circle cx="90" cy="50" r="20" fill="#4e79a7"/>';
  assert.equal(inner(a + b), inner(a + b));
  assert.equal(inner(a + b), inner(a) + inner(b));
  assert.notEqual(inner(a), a);
});

test("hatches areas in their color and keeps the outline", () => {
  const drawn = inner(box('fill="#4e79a7" stroke="#222222" stroke-width="2"'));
  assert.equal(count(drawn, /<path /g), 2);
  assert.match(drawn, /fill="none" stroke="#4e79a7" stroke-width="1.4"/);
  assert.match(drawn, /fill="none" stroke="#222222" stroke-width="2"/);
  assert.doesNotMatch(drawn, /fill="#4e79a7"/);
});

test("areas stay plain where hatching would harm reading", () => {
  const plain = /<path d="[^"]+" fill="#4e79a7"/;
  assert.match(inner(box('fill="#4e79a7"') + '<text fill="#ffffff">Light</text>'), plain, "light text");
  assert.match(inner('<rect width="6" height="6" fill="#4e79a7"/>'), plain, "small");
  assert.match(inner(box('fill="#4e79a7"'), {plainFills: true}), plain, "option");
  const scale = Array.from({length: 10}, (_, i) => box(`fill="#${i}0${i}0${i}0"`)).join("");
  assert.match(inner(scale + box('fill="#4e79a7"')), plain, "color scale");
  const outline = `<path d="M0 0${Array.from({length: 120}, (_, i) => `L${i} ${40 + i % 3}`).join("")}Z" fill="#4e79a7"/>`;
  assert.match(inner(outline.repeat(3)), plain, "contours and maps");
  assert.doesNotMatch(inner(outline), plain, "a single area");
  assert.match(inner(box('fill="#fafafa"')), /fill="#fafafa"/, "very light");
  assert.match(inner(box('fill="url(#g)"')), /fill="url\(#g\)"/, "gradient");
});

test("dark paper is hatched too", () => {
  const plain = /<path d="[^"]+" fill="#4e79a7"/, hatch = /fill="none" stroke="#4e79a7" stroke-width="1.4"/;
  const area = box('fill="#4e79a7"'), dark = '<rect width="200" height="100" fill="#101014"/>';
  const label = (fill, x, y) => `<text x="${x}" y="${y}" fill="${fill}">Words</text>`;
  assert.match(inner(dark + area + label("#ffffff", 20, 30)), hatch, "a dark background");
  assert.match(inner(area + label("#ffffff", 20, 90)), hatch, "light text beside the areas");
  assert.match(inner(`<g transform="translate(100 0)">${area}</g>${label("#ffffff", 20, 30)}`), hatch, "the area is moved away");
  assert.match(inner(`<g transform="translate(100 0)">${area}</g>${label("#ffffff", 120, 30)}`), plain, "the area is moved below");
  assert.match(sketch(page(area + label("#ffffff", 20, 30)).replace("<svg", '<svg style="background:#101014"')), hatch, "a dark page");
  assert.match(inner(area + label("#ffffff", 20, 30), {paper: "dark"}), hatch, "the host says so");
  assert.match(inner(area + label("#ffffff", 20, 90), {paper: "light"}), plain, "the host says otherwise");
  assert.match(inner(dark + area + label("#111111", 20, 30)), plain, "dark text needs the area");
  assert.match(inner(dark + area + "<text>Words</text>"), plain, "text is black by default");
  assert.match(inner(dark + area + "<text>Words</text>", {plainFills: false}), hatch, "the host has checked the text");
  assert.match(inner(dark + box('fill="#242428"')), /<path d="[^"]+" fill="#242428"/, "hardly differs from the paper");
  assert.match(inner(dark + box('fill="#fafafa"')), /fill="none" stroke="#fafafa" stroke-width="1.4"/, "light on dark");
});

test("areas side by side are all hatched or all plain", () => {
  const region = (fill) => `<path d="M0 0H40V40H0Z" fill="${fill}"/>`;
  const map = `<g>${["#f2f6fa", "#8fb3d1", "#20567f"].map(region).join("")}</g>`;
  assert.equal(count(inner(map), /stroke-width="1.4"/g), 0);
  assert.equal(count(inner(map + box('fill="#20567f"')), /stroke-width="1.4"/g), 0, "nor the key of the legend");
  assert.equal(count(inner(map.replace("#f2f6fa", "#b07aa1")), /stroke-width="1.4"/g), 3);
  assert.equal(count(inner(map.replace("#f2f6fa", "#ffffff")), /stroke-width="1.4"/g), 2, "paper is no color of the map");
  const node = (section, fill) => `<g class="node section-${section}"><rect class="bkg" width="60" height="40" fill="${fill}"/></g>`;
  assert.equal(count(inner(node(0, "#e8f4e8") + node(1, "#20567f")), /stroke-width="1.4"/g), 0, "nodes of one kind");
  assert.equal(count(inner(node(0, "#b07aa1") + node(1, "#20567f")), /stroke-width="1.4"/g), 2);
  assert.equal(count(inner(node(0, "#e8f4e8") + node(1, "#20567f").replace("node", "node important")), /stroke-width="1.4"/g), 1, "another kind");
  const bar = (y, fill) => `<rect y="${y}" width="60" height="16" fill="${fill}"/>`;
  assert.equal(count(inner(bar(0, "#f2c94c") + bar(20, "#20567f") + bar(40, "#b07aa1")), /stroke-width="1.4"/g), 3, "narrow bars");
  assert.equal(count(inner(bar(0, "#f2c94c")), /stroke-width="1.4"/g), 0, "a light narrow bar alone");
});

test("keeps text, definitions, comments, backgrounds, dots and invisible shapes", () => {
  for (const body of [
    '<text x="1" y="2" font-family="A">a &lt; b</text>',
    '<defs><clipPath id="c"><rect width="50" height="50"/></clipPath><marker id="m"><path d="M0 0L9 9L0 9Z"/></marker></defs>',
    '<!-- <rect width="50" height="50"/> -->',
    '<style><![CDATA[ rect > path { fill: red } ]]></style>',
    '<rect width="200" height="100" fill="#ffffff"/>',
    '<circle r="1" fill="#000000"/>',
    box('fill="none"'), box('fill="#00000000"'), box('fill="rgba(0, 0, 0, 0)"'), box('fill="transparent" stroke="none"'),
    box('display="none"'), '<path d=""/>', '<rect width="0" height="40"/>',
  ]) assert.equal(inner(body), body);
});

test("inherits paint, and style wins over attributes", () => {
  assert.match(inner(`<g fill="none" stroke="#00ff00" stroke-width="3">${box("")}</g>`), /stroke="#00ff00" stroke-width="3"/);
  assert.match(inner(box('fill="#ff0000" style="fill:none;stroke:#0000ff"')), /^<g><path d="[^"]+" fill="none" stroke="#0000ff"/);
  assert.match(inner(`<g color="#ffffff">${box('fill="none" stroke="currentColor"')}</g>`), /stroke="currentColor"/);
});

test("a group keeps what identifies, moves and clips a shape", () => {
  const drawn = inner(box('id="a" class="b" transform="translate(1 2)" clip-path="url(#c)" opacity="0.5" fill="#4e79a7" style="mix-blend-mode:multiply;fill:#4e79a7"'));
  assert.ok(drawn.startsWith('<g id="a" class="b" transform="translate(1 2)" clip-path="url(#c)" opacity="0.5" style="mix-blend-mode:multiply"><path '));
  assert.ok(drawn.endsWith("</g>"));
  assert.match(inner('<rect width="50" height="50"><title>T</title></rect>'), /^<g><path .*<title>T<\/title><\/g>$/);
});

test("dashes and arrowheads stay on the line", () => {
  const drawn = inner('<path d="M0 0L90 50" fill="none" stroke="#333333" stroke-dasharray="4 2" marker-end="url(#m)"/>');
  assert.match(drawn, /stroke-dasharray="4 2"/);
  assert.match(drawn, /<path d="M0 0L90 50" style="marker-end:url\(#m\);fill:none!important;stroke:none!important"\/>/);
  assert.equal(count(drawn, /marker-end/g), 1);
});

test("writes paint as important styles for SVG with a stylesheet", () => {
  const drawn = inner(box('fill="#4e79a7" stroke="#222222"'), {important: true});
  assert.match(drawn, /style="fill:none!important;stroke:#4e79a7!important/);
  assert.doesNotMatch(drawn, / (fill|stroke)="/);
});

test("resolves percentages in the nearest viewport", () => {
  const swatch = (size) => `<svg${size}><rect width="100%" height="100%" fill="#4e79a7"/></svg>`;
  const points = inner(swatch(' width="15" height="15"')).match(/[\d.]+ [\d.]+/g).flatMap((p) => p.split(" ").map(Number));
  assert.ok(Math.max(...points) > 12 && Math.max(...points) < 18);
  assert.equal(inner(swatch("")), swatch(""));
});

test("reads path data with line breaks and keeps shapes it can't read", () => {
  assert.equal(inner('<path d="M0 0&#10;  L50 9&#xA;L20 40" stroke="#000" fill="none"/>').replace(/<path d="[^"]*"/, ""),
    '<g> fill="none" stroke="#000" stroke-width="1" stroke-dasharray="none" stroke-linecap="round"/></g>');
  const compact = '<path d="M0 0a20 20 0 0140 0"/>';
  assert.equal(inner(compact), compact);
});

test("draws every kind of shape without broken numbers", () => {
  const drawn = inner(['<line x1="0" y1="0" x2="50" y2="9" stroke="#000"/>', '<polyline points="0,0 20,30 40,5" fill="none" stroke="#000"/>',
    '<polygon points="0 0 40 0 20 40" fill="#4e79a7"/>', '<ellipse cx="50" cy="50" rx="30" ry="20" fill="#4e79a7"/>',
    '<rect width="50" height="40" rx="6" fill="#4e79a7"/>', '<path d="M10 10a20 20 0 0 1 40 0c0 9 9 9 9 20z" fill="#4e79a7"/>'].join(""));
  assert.equal(count(drawn, /<g>/g), 6);
  assert.doesNotMatch(drawn, /NaN|undefined|Infinity|<(line|polyline|polygon|ellipse|rect)/);
});
