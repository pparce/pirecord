// Pinta un SVG en PNG con Chromium (Playwright). Uso: node svg2png.js entrada.svg salida.png lado
// Alternativa a svg2png.swift para Linux; generar.sh elige la que haya.
const { chromium } = require('playwright');
const fs = require('fs');
(async () => {
  const [src, out, side] = process.argv.slice(2);
  const n = Number(side);
  const svg = fs.readFileSync(src, 'utf8')
    .replace(/<svg([^>]*?)\swidth="[^"]*"/, '<svg$1')
    .replace(/<svg([^>]*?)\sheight="[^"]*"/, '<svg$1')
    .replace('<svg', `<svg width="${n}" height="${n}"`);
  const b = await chromium.launch();
  const p = await b.newPage({ viewport: { width: n, height: n } });
  await p.setContent(`<html><body style="margin:0;background:transparent">${svg}</body></html>`);
  await p.locator('svg').screenshot({ path: out, omitBackground: true });
  await b.close();
})();
