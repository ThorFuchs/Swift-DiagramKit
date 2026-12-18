// SPDX-License-Identifier: Apache-2.0
// Layer 3 of DiagramKitWeb's browser surface: a 2D canvas for dom.js, loaded after it.
//
// Canvases have an RGBA pixel buffer. Rectangles, image data and whole-canvas copies are drawn; paths are not.
// fillText paints the text's ink box (from the host's metrics) in the fill style, which is what libraries that
// find a font's ascent and descent by scanning drawn pixels (AntV G) need. toDataURL encodes the buffer as a
// PNG with stored zlib blocks, so it is deterministic. Colors are parsed by `DiagramKitDOM.parseColor`, which
// an engine may replace (Swift-Plot uses d3.color); the default understands hex, rgb()/rgba() and a few names.
'use strict';
(function () {
  const g = globalThis;
  const api = g.DiagramKitDOM;
  if (!api) throw new Error('canvas.js needs dom.js');
  const {Element, metrics} = api;

  // --- Canvas -------------------------------------------------------------------------------------------------
  // A 2D context with a pixel buffer. Rectangles and image data are drawn; paths and text are not, but text
  // is measured. Colors are parsed by `DiagramKitDOM.parseColor`, which an engine may replace (for example
  // with d3.color); the default understands hex and rgb()/rgba() colors.
  class Context2D {
    constructor(canvas) {
      this.canvas = canvas;
      this.font = '10px sans-serif';
      this.textBaseline = 'alphabetic';
      this.textAlign = 'start';
      this.fillStyle = '#000';
      this.strokeStyle = '#000';
      this.globalAlpha = 1;
      this.lineWidth = 1;
      this.filter = 'none';
    }
    get _pixels() { return this.canvas._pixels(); }
    measureText(text) {
      const m = metrics(this.font, text);
      return {
        width: m.width,
        actualBoundingBoxAscent: m.inkAscent,
        actualBoundingBoxDescent: m.inkDescent,
        fontBoundingBoxAscent: m.fontAscent,
        fontBoundingBoxDescent: m.fontDescent,
        actualBoundingBoxLeft: 0,
        actualBoundingBoxRight: m.width,
      };
    }
    fillRect(x, y, width, height) {
      const color = api.parseColor(this.fillStyle);
      if (!color) return;
      const alpha = Math.round(color[3] * Math.max(0, Math.min(1, this.globalAlpha)));
      this._fill(x, y, width, height, [color[0], color[1], color[2], alpha]);
    }
    // Paints the ink box of the text, from the host's metrics, honoring textAlign and textBaseline.
    fillText(text, x, y) {
      const m = metrics(this.font, text);
      let left = Number(x);
      if (this.textAlign === 'center') left -= m.width / 2;
      else if (this.textAlign === 'right' || this.textAlign === 'end') left -= m.width;
      let baseline = Number(y);
      switch (this.textBaseline) {
        case 'top': case 'hanging': baseline += m.fontAscent; break;
        case 'middle': baseline += (m.fontAscent - m.fontDescent) / 2; break;
        case 'bottom': case 'ideographic': baseline -= m.fontDescent; break;
        default: break;
      }
      const top = Math.round(baseline - Math.ceil(m.inkAscent));
      const bottom = Math.round(baseline + Math.ceil(m.inkDescent));
      if (m.width > 0 && bottom > top) this.fillRect(left, top, Math.max(1, m.width), bottom - top);
    }
    clearRect(x, y, width, height) { this._fill(x, y, width, height, [0, 0, 0, 0]); }
    _fill(x, y, width, height, rgba) {
      const { width: w, height: h } = this.canvas;
      const pixels = this._pixels;
      const x0 = Math.max(0, Math.round(x)), x1 = Math.min(w, Math.round(x + width));
      const y0 = Math.max(0, Math.round(y)), y1 = Math.min(h, Math.round(y + height));
      for (let row = y0; row < y1; row++) for (let column = x0; column < x1; column++) pixels.set(rgba, (row * w + column) * 4);
    }
    createImageData(width, height) {
      if (width && typeof width === 'object') ({ width, height } = width);
      width = Math.max(1, width | 0);
      height = Math.max(1, height | 0);
      if (width * height > 16777216) throw new Error('image data too large');
      return { width, height, data: new Uint8ClampedArray(width * height * 4) };
    }
    getImageData(x, y, width, height) {
      const image = this.createImageData(width, height);
      const { width: w, height: h } = this.canvas;
      const pixels = this._pixels;
      for (let row = 0; row < image.height; row++) {
        for (let column = 0; column < image.width; column++) {
          const sx = (x | 0) + column, sy = (y | 0) + row;
          if (sx < 0 || sy < 0 || sx >= w || sy >= h) continue;
          const from = (sy * w + sx) * 4, to = (row * image.width + column) * 4;
          for (let k = 0; k < 4; k++) image.data[to + k] = pixels[from + k];
        }
      }
      return image;
    }
    putImageData(image, x = 0, y = 0) {
      const { width: w, height: h } = this.canvas;
      const pixels = this._pixels;
      for (let row = 0; row < image.height; row++) {
        for (let column = 0; column < image.width; column++) {
          const dx = (x | 0) + column, dy = (y | 0) + row;
          if (dx < 0 || dy < 0 || dx >= w || dy >= h) continue;
          const from = (row * image.width + column) * 4, to = (dy * w + dx) * 4;
          for (let k = 0; k < 4; k++) pixels[to + k] = image.data[from + k];
        }
      }
    }
    drawImage(source) {
      // Only whole canvases of the same size, which is how blurred rasters copy themselves.
      if (source && source._pixels && source.width === this.canvas.width && source.height === this.canvas.height) {
        this._pixels.set(source._pixels());
      }
    }
    save() {} restore() {} scale() {} translate() {} rotate() {} setTransform() {} resetTransform() {} transform() {}
    beginPath() {} closePath() {} moveTo() {} lineTo() {} bezierCurveTo() {} quadraticCurveTo() {} arc() {} arcTo() {}
    ellipse() {} rect() {} fill() {} stroke() {} clip() {} strokeText() {} setLineDash() {}
    getLineDash() { return []; }
    createLinearGradient() { return { addColorStop() {} }; }
    createRadialGradient() { return { addColorStop() {} }; }
    createPattern() { return null; }
  }

  function createCanvas(document) {
    const canvas = new Element(document, null, 'canvas');
    let width = 300, height = 150, pixels = null, context = null;
    Object.defineProperties(canvas, {
      width: { get: () => width, set: (value) => { width = Math.max(0, value | 0); pixels = null; }, enumerable: true },
      height: { get: () => height, set: (value) => { height = Math.max(0, value | 0); pixels = null; }, enumerable: true },
    });
    canvas._pixels = () => {
      if (!pixels) {
        if (width * height > 16777216) throw new Error('canvas too large');
        pixels = new Uint8ClampedArray(width * height * 4);
      }
      return pixels;
    };
    canvas.getContext = (kind) => kind === '2d' ? (context = context || new Context2D(canvas)) : null;
    canvas.toDataURL = (type) => {
      if (type !== undefined && type !== 'image/png') throw new Error('only PNG images can be encoded');
      return 'data:image/png;base64,' + base64(encodePNG({ width, height, data: canvas._pixels() }));
    };
    return canvas;
  }

  // Hex (#rgb, #rgba, #rrggbb, #rrggbbaa), rgb()/rgba() and a few names; [r, g, b, a] with a in 0…255.
  const NAMED = { black: [0, 0, 0, 255], white: [255, 255, 255, 255], transparent: [0, 0, 0, 0], none: null };
  function parseColor(value) {
    const text = String(value).trim().toLowerCase();
    if (text in NAMED) return NAMED[text];
    let match;
    if ((match = /^#([0-9a-f]{3,8})$/.exec(text))) {
      let hex = match[1];
      if (hex.length === 3 || hex.length === 4) hex = hex.split('').map((c) => c + c).join('');
      if (hex.length !== 6 && hex.length !== 8) return null;
      const n = (i) => parseInt(hex.slice(i, i + 2), 16);
      return [n(0), n(2), n(4), hex.length === 8 ? n(6) : 255];
    }
    if ((match = /^rgba?\(([^)]*)\)$/.exec(text))) {
      const parts = match[1].split(/[\s,/]+/).filter(Boolean);
      const channel = (p) => p.endsWith('%') ? parseFloat(p) * 2.55 : parseFloat(p);
      const alpha = parts[3] === undefined ? 1 : parts[3].endsWith('%') ? parseFloat(parts[3]) / 100 : parseFloat(parts[3]);
      const rgba = [channel(parts[0]), channel(parts[1]), channel(parts[2]), alpha * 255];
      return rgba.every(Number.isFinite) ? rgba.map((v) => Math.max(0, Math.min(255, Math.round(v)))) : null;
    }
    return null;
  }

  // --- PNG: uncompressed (stored zlib blocks), so it is deterministic -----------------------------------------
  const CRC_TABLE = new Int32Array(256).map((_, n) => {
    let c = n;
    for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
    return c;
  });
  function crc32(bytes) {
    let c = -1;
    for (const byte of bytes) c = CRC_TABLE[(c ^ byte) & 255] ^ (c >>> 8);
    return (c ^ -1) >>> 0;
  }
  const u32 = (v) => Uint8Array.of(v >>> 24, (v >>> 16) & 255, (v >>> 8) & 255, v & 255);
  function concat(parts) {
    const out = new Uint8Array(parts.reduce((n, part) => n + part.length, 0));
    let offset = 0;
    for (const part of parts) { out.set(part, offset); offset += part.length; }
    return out;
  }
  /// `{width, height, data}` with RGBA bytes to a PNG file's bytes.
  function encodePNG(image) {
    const { width, height, data } = image;
    if (!(width > 0 && height > 0 && width * height <= 16777216)) throw new Error('image too large');
    const raw = new Uint8Array((width * 4 + 1) * height);
    for (let y = 0; y < height; y++) raw.set(data.subarray(y * width * 4, (y + 1) * width * 4), y * (width * 4 + 1) + 1);
    const blocks = [];
    for (let offset = 0; ; offset += 65535) {
      const part = raw.subarray(offset, offset + 65535);
      const last = offset + 65535 >= raw.length;
      blocks.push(Uint8Array.of(last ? 1 : 0, part.length & 255, part.length >>> 8, ~part.length & 255, (~part.length >>> 8) & 255), part);
      if (last) break;
    }
    let a = 1, b = 0;
    for (const byte of raw) { a = (a + byte) % 65521; b = (b + a) % 65521; }
    const zlib = concat([Uint8Array.of(0x78, 0x01), ...blocks, u32(((b << 16) | a) >>> 0)]);
    const chunk = (type, body) => {
      const typed = concat([Uint8Array.from(type, (c) => c.charCodeAt(0)), body]);
      return concat([u32(body.length), typed, u32(crc32(typed))]);
    };
    return concat([
      Uint8Array.of(137, 80, 78, 71, 13, 10, 26, 10),
      chunk('IHDR', concat([u32(width), u32(height), Uint8Array.of(8, 6, 0, 0, 0)])),
      chunk('IDAT', zlib),
      chunk('IEND', new Uint8Array(0)),
    ]);
  }
  function base64(bytes) {
    const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
    let out = '';
    for (let i = 0; i < bytes.length; i += 3) {
      const n = (bytes[i] << 16) | ((bytes[i + 1] || 0) << 8) | (bytes[i + 2] || 0);
      out += alphabet[n >> 18] + alphabet[(n >> 12) & 63];
      out += i + 1 < bytes.length ? alphabet[(n >> 6) & 63] : '=';
      out += i + 2 < bytes.length ? alphabet[n & 63] : '=';
    }
    return out;
  }

  Object.assign(api, {Context2D, createCanvas, parseColor, encodePNG, base64});
})();
