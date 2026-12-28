// SPDX-License-Identifier: Apache-2.0
// The notebook look: redraws the shapes of a finished SVG as if by hand, with rough.js.
//
// Loading defines `DiagramKitNotebook`. It works on the markup alone and needs no DOM, so it runs
// in a bare JavaScriptCore context, in a page and in Node. `rough.js` must be loaded before the
// first call. The seed of every shape comes from the shape itself, so equal SVG gives equal
// drawings, and a change to one shape leaves the strokes of the others alone.
'use strict';
(function (global) {
  const SHAPES = new Set(['path', 'rect', 'circle', 'ellipse', 'line', 'polyline', 'polygon']);
  // Elements whose shapes are definitions, not drawings.
  const DEFINITIONS = new Set(['defs', 'clipPath', 'mask', 'pattern', 'marker', 'symbol', 'filter',
    'linearGradient', 'radialGradient']);
  const GEOMETRY = new Set(['d', 'x', 'y', 'width', 'height', 'rx', 'ry', 'r', 'cx', 'cy', 'x1', 'y1', 'x2', 'y2',
    'points', 'pathLength']);
  const PAINT = ['fill', 'stroke', 'stroke-width', 'stroke-dasharray', 'stroke-dashoffset', 'fill-opacity',
    'stroke-opacity', 'fill-rule'];
  const MARKER = /^marker(-start|-mid|-end)?$/;
  const MARKUP = new RegExp('<!--[\\s\\S]*?-->|<!\\[CDATA\\[[\\s\\S]*?\\]\\]>|<\\?[\\s\\S]*?\\?>|' +
    '<(\\/?)([A-Za-z][\\w:.-]*)((?:\\s+[\\w:.-]+\\s*=\\s*(?:"[^"]*"|\'[^\']*\'))*)\\s*(\\/?)>', 'g');
  // Text and lines lighter than this can't be read on white paper.
  const LIGHT = 0.86;
  // The lightness of dark paper of an unknown color, and the one up to which text can't be read on it.
  const DARK_PAPER = 0.1;
  const DARK = 0.3;
  // Fills that are closer to the paper than this stay plain: hatching would not show, or would look
  // like dirt. Narrow ones need more.
  const FAINT = 0.14;
  const FAINT_NARROW = 0.3;
  // With more fill colors than this, color carries values (heat maps, choropleths) and fills stay plain.
  const MOST_HATCHED_COLORS = 9;
  // Three or more filled outlines with more points than this are contours, regions of a map or
  // densities. They nest or touch, so hatching would run together.
  const MANY_POINTS = 100;
  // So many texts are compared with the areas to find out about the paper.
  const MOST_TEXTS = 200;
  const ANGLES = [-41, 41, -80, 10];

  function attributes(raw) {
    const result = {};
    for (const m of raw.matchAll(/([\w:.-]+)\s*=\s*(?:"([^"]*)"|'([^']*)')/g)) {
      result[m[1]] = m[2] !== undefined ? m[2] : m[3].replace(/"/g, '&quot;');
    }
    return result;
  }

  // The declarations of a style attribute, without splitting at a `;` in quotes, parentheses or an entity.
  function declarations(style) {
    const result = {};
    for (const m of (style || '').matchAll(/([\w-]+)\s*:\s*((?:&[#\w]+;|"[^"]*"|'[^']*'|\([^)]*\)|[^;])*)/g)) {
      result[m[1]] = m[2].trim();
    }
    return result;
  }

  function hash(text) {
    let value = 2166136261;
    for (let i = 0; i < text.length; i++) { value = Math.imul(value ^ text.charCodeAt(i), 16777619); }
    return (value >>> 1) || 1;
  }

  // Red, green, blue (0 to 255) and alpha (0 to 1) of a hex or rgb() color; undefined for others.
  function channels(color) {
    let m = /^#([0-9a-f]{3,8})$/i.exec(color);
    if (m) {
      const digits = m[1].length < 6 ? Array.from(m[1], function (d) { return d + d; }).join('') : m[1];
      const values = digits.match(/../g).map(function (h) { return parseInt(h, 16); });
      return [values[0], values[1], values[2], values.length > 3 ? values[3] / 255 : 1];
    }
    m = /^rgba?\(\s*([\d.]+)[,\s]+([\d.]+)[,\s]+([\d.]+)(?:\s*[,/]\s*([\d.]+)(%?))?/i.exec(color);
    if (!m) { return undefined; }
    return [Number(m[1]), Number(m[2]), Number(m[3]), m[4] === undefined ? 1 : Number(m[4]) / (m[5] ? 100 : 1)];
  }

  // 0 for black to 1 for white; named and other colors count as medium.
  function lightness(color) {
    if (/^white$/i.test(color)) { return 1; }
    if (/^black$/i.test(color)) { return 0; }
    const c = channels(color);
    return c ? (0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2]) / 255 : 0.4;
  }

  function invisible(color) {
    if (!color || color === 'none' || color === 'transparent') { return true; }
    const c = channels(color);
    return c !== undefined && c[3] === 0;
  }

  // The attributes with percentages resolved against the nearest viewport, or null where that has no size.
  function resolved(a, viewport) {
    let result = a;
    for (const name in a) {
      if (!GEOMETRY.has(name) || !/^\s*[\d.+-]+%\s*$/.test(a[name])) { continue; }
      const whole = name === 'r' ? Math.hypot(viewport.width, viewport.height) / Math.SQRT2
        : /^(x|cx|rx|x1|x2|width)$/.test(name) ? viewport.width : viewport.height;
      if (!(whole > 0)) { return null; }
      if (result === a) { result = Object.assign({}, a); }
      result[name] = String(parseFloat(a[name]) / 100 * whole);
    }
    return result;
  }

  function extent(drawable) {
    let left = Infinity, top = Infinity, right = -Infinity, bottom = -Infinity;
    for (const set of drawable.sets) {
      for (const op of set.ops) {
        for (let i = 0; i + 1 < op.data.length; i += 2) {
          left = Math.min(left, op.data[i]); right = Math.max(right, op.data[i]);
          top = Math.min(top, op.data[i + 1]); bottom = Math.max(bottom, op.data[i + 1]);
        }
      }
    }
    if (right < left) { return { left: 0, top: 0, right: 0, bottom: 0, width: 0, height: 0 }; }
    return { left: left, top: top, right: right, bottom: bottom, width: right - left, height: bottom - top };
  }

  // Path data and points with line breaks and tabs, also those written as `&#10;`, as spaces.
  function spaced(data) {
    return data.replace(/&#(?:x0*[9ad]|0*(?:9|10|13));/gi, ' ').trim();
  }

  // Draws one shape with rough.js, or returns null for one without geometry.
  function draw(generator, tag, a, options) {
    const n = function (name) { return parseFloat(a[name]) || 0; };
    switch (tag) {
      case 'rect': {
        const x = n('x'), y = n('y'), w = n('width'), h = n('height');
        if (w <= 0 || h <= 0) { return null; }
        const r = Math.min(Math.max(n('rx'), n('ry')), w / 2, h / 2);
        if (r < 1) { return generator.rectangle(x, y, w, h, options); }
        return generator.path('M' + (x + r) + ' ' + y + 'L' + (x + w - r) + ' ' + y +
          'Q' + (x + w) + ' ' + y + ' ' + (x + w) + ' ' + (y + r) + 'L' + (x + w) + ' ' + (y + h - r) +
          'Q' + (x + w) + ' ' + (y + h) + ' ' + (x + w - r) + ' ' + (y + h) + 'L' + (x + r) + ' ' + (y + h) +
          'Q' + x + ' ' + (y + h) + ' ' + x + ' ' + (y + h - r) + 'L' + x + ' ' + (y + r) +
          'Q' + x + ' ' + y + ' ' + (x + r) + ' ' + y + 'Z', options);
      }
      case 'circle':
        return n('r') > 0 ? generator.circle(n('cx'), n('cy'), 2 * n('r'), options) : null;
      case 'ellipse':
        return n('rx') > 0 && n('ry') > 0 ? generator.ellipse(n('cx'), n('cy'), 2 * n('rx'), 2 * n('ry'), options) : null;
      case 'line':
        return generator.line(n('x1'), n('y1'), n('x2'), n('y2'), options);
      case 'path':
        return /\d/.test(a.d) ? generator.path(spaced(a.d), options) : null;
      default: {
        const values = spaced(a.points || '').trim().split(/[\s,]+/).map(Number);
        const points = [];
        for (let i = 0; i + 1 < values.length; i += 2) { points.push([values[i], values[i + 1]]); }
        if (points.length < 2) { return null; }
        return tag === 'polygon' ? generator.polygon(points, options) : generator.linearPath(points, options);
      }
    }
  }

  // One <path> with its paint, as attributes or, where a stylesheet would override those, as a style.
  function pathMarkup(d, paint, important) {
    const names = Object.keys(paint).filter(function (name) { return paint[name] !== undefined; });
    if (important) {
      return '<path d="' + d + '" style="' + names.map(function (name) {
        return name + ':' + paint[name] + '!important';
      }).join(';') + '"/>';
    }
    return '<path d="' + d + '"' + names.map(function (name) { return ' ' + name + '="' + paint[name] + '"'; }).join('') + '/>';
  }

  // `currentColor` as the color it stands for.
  function seen(color, paint) { return color === 'currentColor' ? paint.color || color : color; }

  // How far a color is from the paper, from 0 to 1.
  function contrast(color, paper) { return Math.abs(lightness(color) - paper); }

  // The hand-drawn paths for one shape, or null to keep the shape as it is.
  function sketch(generator, tag, a, paint, page) {
    const fill = tag === 'line' ? 'none' : (paint.fill === undefined ? '#000' : paint.fill);
    const stroke = paint.stroke;
    const filled = !invisible(fill) && Number(paint['fill-opacity']) !== 0;
    const width = paint['stroke-width'] === undefined ? 1 : parseFloat(paint['stroke-width']);
    const stroked = !invisible(stroke) && Number(paint['stroke-opacity']) !== 0 && width !== 0;
    if (!filled && !stroked) { return null; }
    if (isPaper(tag, a, page)) { return null; }
    let exact = null;
    try {
      exact = draw(generator, tag, a, { roughness: 0, bowing: 0, disableMultiStroke: true, seed: 1 });
    } catch (_) {
      // Path data that rough.js can't read, such as arc flags without spaces: the shape stays exact.
    }
    if (!exact) { return null; }
    const box = extent(exact);
    const size = Math.max(box.width, box.height), narrow = Math.min(box.width, box.height);
    // Dots stay dots; broken geometry stays the renderer's business.
    if (!(size >= 3 && Number.isFinite(size))) { return null; }

    // `currentColor` is written as it is, so the drawing still follows the page around it.
    const hatched = filled && !page.plainFills && !page.plainColors.has(fill) && !/^url/.test(fill) && narrow >= 9 &&
      contrast(seen(fill, paint), page.paper) > (narrow < 26 && !page.hatchedColors.has(fill) ? FAINT_NARROW : FAINT);
    const strokeWidth = stroked ? (width > 0 ? width : 1) : 1.3;
    const options = {
      seed: hash(tag + JSON.stringify(a)),
      roughness: size < 14 ? 0.5 : size < 40 ? 0.9 : 1.2,
      bowing: filled ? 1.2 : 0.8,
      strokeWidth: strokeWidth,
      preserveVertices: true,
      // Doubled strokes blur hairlines, light lines and drawings dense with colors, such as contours.
      disableMultiStroke: page.plainFills || (stroked && (strokeWidth < 1 || contrast(seen(stroke, paint), page.paper) < 0.2)),
    };
    const paths = [];
    const add = function (drawable, partOf) {
      for (const part of generator.toPaths(drawable)) {
        const d = part.d.trim();
        if (d) { paths.push(pathMarkup(d, partOf(part), page.important)); }
      }
    };
    if (hatched) {
      // Less jitter than the outline, so that the hatching stays inside it.
      add(draw(generator, tag, a, Object.assign({}, options, {
        stroke: 'none', fill: fill, fillStyle: 'hachure', roughness: 0.6, fillWeight: 1.4,
        hachureGap: Math.max(4, Math.min(7, narrow / 5)), hachureAngle: ANGLES[page.colorIndex(fill) % ANGLES.length],
      })), function () {
        return { fill: 'none', stroke: fill, 'stroke-width': 1.4, 'stroke-dasharray': 'none',
                 'stroke-opacity': paint['fill-opacity'], 'stroke-linecap': 'round' };
      });
    } else if (filled) {
      add(draw(generator, tag, a, Object.assign({}, options, { stroke: 'none', fill: fill, fillStyle: 'solid' })), function () {
        return { fill: fill, stroke: 'none', 'fill-opacity': paint['fill-opacity'], 'fill-rule': paint['fill-rule'] };
      });
    }
    if (stroked || hatched) {
      const color = stroked ? stroke : fill;
      add(draw(generator, tag, a, Object.assign({}, options, { stroke: color })), function () {
        return { fill: 'none', stroke: color, 'stroke-width': strokeWidth,
                 'stroke-opacity': stroked ? paint['stroke-opacity'] : paint['fill-opacity'],
                 'stroke-dasharray': stroked && !invisible(paint['stroke-dasharray']) ? paint['stroke-dasharray'] : 'none',
                 'stroke-dashoffset': stroked ? paint['stroke-dashoffset'] : undefined,
                 'stroke-linecap': 'round' };
      });
    }
    return paths.length ? paths.join('') : null;
  }

  // Arrowheads belong to the original line, so an invisible copy of it carries them.
  function markerCarrier(tag, a, paint, own) {
    const markers = Object.keys(own).filter(function (name) { return MARKER.test(name) && own[name] !== 'none'; });
    if (!markers.length) { return ''; }
    let markup = '<' + tag;
    for (const name in a) { if (GEOMETRY.has(name)) { markup += ' ' + name + '="' + a[name] + '"'; } }
    const style = markers.map(function (name) { return name + ':' + own[name]; });
    style.push('fill:none!important', 'stroke:none!important');
    if (paint['stroke-width'] !== undefined) { style.push('stroke-width:' + paint['stroke-width'] + '!important'); }
    return markup + ' style="' + style.join(';') + '"/>';
  }

  // The paint of an element: its own, from `style` before attributes, over that of its parent.
  function inherited(parent, a, style) {
    const paint = Object.assign({}, parent);
    for (const name of PAINT) {
      const value = (style[name] !== undefined ? style[name] : a[name] || '').replace(/\s*!important$/, '');
      if (value && value !== 'inherit') { paint[name] = value; }
    }
    const color = style.color || a.color;
    if (color && color !== 'inherit' && color !== 'currentColor') { paint.color = color; }
    return paint;
  }

  // The size that a root or nested `svg` gives its content.
  function viewportOf(a) {
    const box = (a.viewBox || '').trim().split(/[\s,]+/).map(Number);
    const size = function (value) { return /%/.test(value) ? 0 : parseFloat(value) || 0; };
    return { width: box[2] || size(a.width), height: box[3] || size(a.height) };
  }

  // A background is paper, not a drawing.
  function isPaper(tag, a, page) {
    return tag === 'rect' && page.width > 0 && parseFloat(a.width) >= page.width * 0.97 &&
      parseFloat(a.height) >= page.height * 0.97;
  }

  function multiplied(m, n) {
    return [m[0] * n[0] + m[2] * n[1], m[1] * n[0] + m[3] * n[1], m[0] * n[2] + m[2] * n[3], m[1] * n[2] + m[3] * n[3],
      m[0] * n[4] + m[2] * n[5] + m[4], m[1] * n[4] + m[3] * n[5] + m[5]];
  }

  // The matrix of a `transform` attribute, after `m`.
  function transformed(m, transform) {
    let result = m;
    for (const part of (transform || '').matchAll(/(\w+)\s*\(([^)]*)\)/g)) {
      const v = (part[2].match(/[-+]?(?:\d+\.?\d*|\.\d+)(?:e[-+]?\d+)?/gi) || []).map(Number);
      const angle = (v[0] || 0) * Math.PI / 180, cos = Math.cos(angle), sin = Math.sin(angle);
      switch (part[1]) {
        case 'matrix': if (v.length === 6) { result = multiplied(result, v); } break;
        case 'translate': result = multiplied(result, [1, 0, 0, 1, v[0] || 0, v[1] || 0]); break;
        case 'scale': result = multiplied(result, [v[0], 0, 0, v.length > 1 ? v[1] : v[0], 0, 0]); break;
        case 'rotate': {
          const x = v[1] || 0, y = v[2] || 0;
          result = multiplied(result, [cos, sin, -sin, cos, x - cos * x + sin * y, y - sin * x - cos * y]);
          break;
        }
        case 'skewX': result = multiplied(result, [1, 0, Math.tan(angle), 1, 0, 0]); break;
        case 'skewY': result = multiplied(result, [1, Math.tan(angle), 0, 1, 0, 0]); break;
      }
    }
    return result;
  }

  // The classes without their numbers: `node section-2` and `node section-3` are the same kind.
  function kindOf(classes) { return (classes || '').replace(/\d+/g, '').trim(); }

  // The filled shapes and the texts of a drawing with the paint they inherit, and the lightness of its
  // paper, which is undefined where the drawing has none.
  function survey(svg) {
    const found = { areas: [], texts: [], paper: undefined };
    const page = { width: 0, height: 0 };
    const stack = [];
    let definitions = 0, siblings = 0;
    const paper = function (color) {
      const c = invisible(color) || /^url/.test(color) ? undefined : channels(color) || (/^(white|black)$/i.test(color) ? [0, 0, 0, 1] : undefined);
      if (c && c[3] > 0.5) { found.paper = lightness(color); }
    };
    for (const m of svg.matchAll(MARKUP)) {
      const tag = m[2];
      if (!tag) { continue; }
      if (m[1]) {
        const top = stack.pop();
        if (top && top.definition) { definitions -= 1; }
        continue;
      }
      const a = attributes(m[3]);
      const style = declarations(a.style);
      const parent = stack.length ? stack[stack.length - 1] : { paint: {}, matrix: [1, 0, 0, 1, 0, 0], group: 0 };
      const paint = inherited(parent.paint, a, style);
      let matrix = transformed(parent.matrix, a.transform);
      const hidden = parent.hidden || (style.display || a.display) === 'none' || (style.visibility || a.visibility) === 'hidden';
      if (tag === 'svg') {
        if (!stack.length) {
          Object.assign(page, viewportOf(a));
          paper(style['background-color'] || (/#[0-9a-f]+|rgba?\([^)]*\)|\b(?:white|black)\b/i.exec(style.background || '') || [])[0]);
        } else {
          matrix = multiplied(matrix, [1, 0, 0, 1, parseFloat(a.x) || 0, parseFloat(a.y) || 0]);
        }
      }
      const isText = tag === 'text' || tag === 'tspan';
      const size = parseFloat(style['font-size'] || a['font-size']) || parent.size || 12;
      // A tspan without a place of its own stands in its text.
      const at = !isText ? parent.at : ['x', 'y'].map(function (axis, i) {
        const place = parseFloat(a[axis]);
        return (Number.isFinite(place) ? place : (parent.at || [0, 0])[i]) + (parseFloat(a['d' + axis]) || 0);
      });
      const fill = paint.fill === undefined ? '#000' : paint.fill;
      if (!definitions && !hidden && !invisible(fill) && Number(paint['fill-opacity']) !== 0) {
        if (isText) {
          // The words stand right after the tag.
          if (/^\s*[^<\s]/.test(svg.slice(m.index + m[0].length, m.index + m[0].length + 200))) {
            found.texts.push({ color: seen(fill, paint), size: size, x: matrix[0] * at[0] + matrix[2] * at[1] + matrix[4],
              y: matrix[1] * at[0] + matrix[3] * at[1] + matrix[5] });
          }
        } else if (SHAPES.has(tag) && tag !== 'line' && tag !== 'polyline') {
          if (isPaper(tag, a, page)) {
            paper(seen(fill, paint));
          } else {
            found.areas.push({ tag: tag, a: a, fill: fill, color: seen(fill, paint), matrix: matrix,
              group: parent.group + tag, kind: a.class || parent.kind ? tag + '|' + kindOf(a.class) + '|' + (parent.kind || '') : '' });
          }
        }
      }
      if (!m[4]) {
        const definition = DEFINITIONS.has(tag);
        if (definition) { definitions += 1; }
        siblings += 1;
        stack.push({ paint: paint, matrix: matrix, hidden: hidden, definition: definition, group: siblings, kind: kindOf(a.class),
          at: at, size: size });
      }
    }
    return found;
  }

  // Whether a text stands on or right beside an area. Undefined where an area can't be read.
  function isOnArea(generator, text, area) {
    if (area.box === undefined) {
      area.box = null;
      try {
        const shape = draw(generator, area.tag, area.a, { roughness: 0, bowing: 0, disableMultiStroke: true, seed: 1 });
        if (shape) {
          const m = area.matrix, corners = extent(shape);
          const xs = [], ys = [];
          for (const x of [corners.left, corners.right]) {
            for (const y of [corners.top, corners.bottom]) { xs.push(m[0] * x + m[2] * y + m[4]); ys.push(m[1] * x + m[3] * y + m[5]); }
          }
          area.box = [Math.min(...xs), Math.min(...ys), Math.max(...xs), Math.max(...ys)];
        }
      } catch (_) { area.box = 'unread'; }
    }
    if (area.box === 'unread') { return undefined; }
    return area.box !== null && text.x >= area.box[0] - text.size && text.x <= area.box[2] + text.size &&
      text.y >= area.box[1] - text.size && text.y <= area.box[3] + text.size;
  }

  // The lightness of the paper: that of the drawing's background. Without one, light text that
  // stands on no area can only be meant for dark paper.
  function paperOf(generator, found) {
    if (found.paper !== undefined) { return found.paper; }
    const light = found.texts.filter(function (text) { return lightness(text.color) > LIGHT; });
    // Some of very many texts are enough, and keep the time in bounds.
    const step = Math.max(1, Math.ceil(light.length / MOST_TEXTS));
    const isDark = light.some(function (text, index) {
      return index % step === 0 && found.areas.every(function (area) { return isOnArea(generator, text, area) === false; });
    });
    return isDark ? DARK_PAPER : 1;
  }

  // Whether fills keep their full color: many fill colors, text that needs them behind it, because
  // it is as light or as dark as the paper, or several outlines of data.
  function needsPlainFills(found, paper, isTextChecked) {
    if (!isTextChecked && found.texts.some(function (text) { return paper < 0.5 ? lightness(text.color) < DARK : lightness(text.color) > LIGHT; })) { return true; }
    const colors = new Set();
    let outlines = 0;
    for (const area of found.areas) {
      if (/^url/.test(area.fill) || contrast(area.color, paper) <= FAINT) { continue; }
      colors.add(area.fill);
      const numbers = (area.a.d || area.a.points || '').match(/\d+(?:\.\d+)?/g);
      if (numbers && numbers.length > 2 * MANY_POINTS) { outlines += 1; }
    }
    return outlines >= 3 || colors.size > MOST_HATCHED_COLORS;
  }

  // The colors of areas side by side of which some are too faint to be hatched, as in a map with few
  // regions. Plain ones among hatched ones would seem to mean something, so all of them stay plain.
  // Areas are side by side in one group, or as the only ones in groups of the same kind, as the
  // nodes of a mind map are. Where none is too faint, light ones are hatched in narrow areas as well,
  // if the others are.
  function mixedColors(found, paper) {
    const groups = new Map(), sizes = new Map();
    for (const area of found.areas) { sizes.set(area.group, (sizes.get(area.group) || 0) + 1); }
    const add = function (key, least, area) {
      if (!groups.has(key)) { groups.set(key, { least: least, colors: new Map() }); }
      groups.get(key).colors.set(area.fill, contrast(area.color, paper));
    };
    for (const area of found.areas) {
      if (/^url/.test(area.fill)) { continue; }
      add(area.group, 3, area);
      if (area.kind && sizes.get(area.group) === 1) { add(area.kind, 2, area); }
    }
    const result = { plain: new Set(), hatched: new Set() };
    for (const group of groups.values()) {
      const values = Array.from(group.colors.values()).filter(function (value) { return value > 0.02; });
      const isFaint = values.some(function (v) { return v <= FAINT; });
      const colors = !isFaint ? (values.some(function (v) { return v > FAINT_NARROW; }) ? result.hatched : undefined)
        : values.length >= group.least && values.some(function (v) { return v > FAINT; }) ? result.plain : undefined;
      if (colors) { for (const color of group.colors.keys()) { colors.add(color); } }
    }
    return result;
  }

  // Redraws the shapes of `svg`. Text, images, definitions and everything else stay as they are.
  // options.important writes paint as `style` with `!important`, for an SVG with a stylesheet; the
  // shapes must then carry their computed paint. options.plainFills keeps every fill plain;
  // false says that no text needs the fills, for a host whose text has its color from a stylesheet.
  // options.paper is 'light' or 'dark' for a host that knows the paper; otherwise the drawing tells.
  function sketchSVG(svg, options) {
    const settings = options || {};
    const generator = global.rough.generator();
    const angles = new Map();
    const found = survey(svg);
    const paper = settings.paper === 'dark' ? DARK_PAPER : settings.paper === 'light' ? 1 : paperOf(generator, found);
    const mixed = mixedColors(found, paper);
    const page = {
      width: 0, height: 0,
      important: settings.important === true,
      plainFills: settings.plainFills === true || needsPlainFills(found, paper, settings.plainFills === false),
      plainColors: mixed.plain,
      hatchedColors: mixed.hatched,
      paper: paper,
      colorIndex: function (color) {
        if (!angles.has(color)) { angles.set(color, angles.size); }
        return angles.get(color);
      },
    };
    const stack = [];
    let definitions = 0;
    return svg.replace(MARKUP, function (whole, closing, tag, raw, selfClosing) {
      if (!tag) { return whole; }
      if (closing) {
        const top = stack.pop();
        if (top && top.definition) { definitions -= 1; }
        return top && top.redrawn ? '</g>' : whole;
      }
      const a = attributes(raw);
      const style = declarations(a.style);
      const parent = stack.length ? stack[stack.length - 1] : { paint: {}, viewport: page };
      const paint = inherited(parent.paint, a, style);
      let viewport = parent.viewport;
      if (tag === 'svg') {
        viewport = viewportOf(a);
        if (!stack.length) { Object.assign(page, viewport); }
      }
      let result = whole;
      let redrawn = false;
      if (SHAPES.has(tag) && !definitions && (style.display || a.display) !== 'none') {
        const geometry = resolved(a, viewport);
        const paths = geometry && sketch(generator, tag, geometry, paint, page);
        if (paths) {
          redrawn = true;
          // The group takes over what identifies, moves and clips the shape.
          let group = '';
          const rest = [];
          for (const name in a) {
            if (!GEOMETRY.has(name) && !PAINT.includes(name) && !MARKER.test(name) && name !== 'style') {
              group += ' ' + name + '="' + a[name] + '"';
            }
          }
          const markers = {};
          for (const name in a) { if (MARKER.test(name)) { markers[name] = a[name]; } }
          for (const name in style) {
            if (MARKER.test(name)) { markers[name] = style[name]; } else if (!PAINT.includes(name)) { rest.push(name + ':' + style[name]); }
          }
          if (rest.length) { group += ' style="' + rest.join(';') + '"'; }
          result = '<g' + group + '>' + paths + markerCarrier(tag, a, paint, markers) + (selfClosing ? '</g>' : '');
        }
      }
      if (!selfClosing) {
        const definition = DEFINITIONS.has(tag);
        if (definition) { definitions += 1; }
        stack.push({ paint: paint, viewport: viewport, definition: definition, redrawn: redrawn });
      }
      return result;
    });
  }

  global.DiagramKitNotebook = Object.freeze({ version: 2, sketch: sketchSVG });
})(globalThis);
