// Génère les icônes de l'application ZAYA à partir du nouveau symbole coloré.
// Le symbole rose-corail est centré sur un fond rose très clair.
// Usage : cd mobile/flutter_app/tool/icons && npm install && npm run icons
import sharp from 'sharp';
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';

const app = process.argv[2] ?? join(import.meta.dirname, '..', '..');
const logo = join(app, 'assets', 'brand', 'zaya_logo_color.png');
const res = join(app, 'android', 'app', 'src', 'main', 'res');

const logoMeta = await sharp(logo).metadata();
const logoRatio = (logoMeta.width ?? 1) / (logoMeta.height ?? 1);

/** Logo centré sur un carré transparent de `size` px, hauteur = `ratio` × size. */
async function logoLayer(size, ratio) {
  const h = Math.round(size * ratio);
  const w = Math.round(logoRatio * h);
  const scaled = await sharp(logo).resize({ width: w, height: h, fit: 'contain' }).png().toBuffer();
  return sharp({ create: { width: size, height: size, channels: 4, background: { r: 0, g: 0, b: 0, alpha: 0 } } })
    .composite([{ input: scaled, left: Math.round((size - w) / 2), top: Math.round((size - h) / 2) }])
    .png()
    .toBuffer();
}

/** Fond rose pâle de ZAYA (haut-gauche → bas-droite), coins arrondis facultatifs. */
function gradientSvg(size, radius) {
  return Buffer.from(
    `<svg xmlns="http://www.w3.org/2000/svg" width="${size}" height="${size}">` +
      `<defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1">` +
      `<stop offset="0" stop-color="#FFF8FA"/><stop offset="1" stop-color="#FFEAF0"/></linearGradient></defs>` +
      `<rect width="${size}" height="${size}" rx="${radius}" ry="${radius}" fill="url(#g)"/></svg>`,
  );
}

async function composite(size, { radius = 0, ratio = 0.6 } = {}) {
  return sharp(gradientSvg(size, radius))
    .composite([{ input: await logoLayer(size, ratio) }])
    .png()
    .toBuffer();
}

const written = [];
async function save(path, buffer) {
  mkdirSync(join(path, '..'), { recursive: true });
  writeFileSync(path, buffer);
  written.push(path.replace(app, '').replaceAll('\\', '/'));
}

// 3. Android : icône adaptative (Android 8+) et icône classique (versions antérieures).
const densities = { mdpi: 1, hdpi: 1.5, xhdpi: 2, xxhdpi: 3, xxxhdpi: 4 };
for (const [name, scale] of Object.entries(densities)) {
  // Premier plan 108 dp ; la flamme reste dans la zone sûre de 66 dp (≈ 61 %).
  await save(join(res, `mipmap-${name}`, 'ic_launcher_foreground.png'), await logoLayer(Math.round(108 * scale), 0.58));
  const legacy = Math.round(48 * scale);
  await save(join(res, `mipmap-${name}`, 'ic_launcher.png'), await composite(legacy, { radius: legacy * 0.22, ratio: 0.62 }));
}
await save(
  join(res, 'drawable', 'ic_launcher_background.xml'),
  Buffer.from(`<?xml version="1.0" encoding="utf-8"?>\n` +
    `<shape xmlns:android="http://schemas.android.com/apk/res/android" android:shape="rectangle">` +
    `<gradient android:angle="315" android:startColor="#FFF8FA" android:endColor="#FFEAF0" android:type="linear"/>` +
    `</shape>\n`),
);

// 4. iOS : carrés pleins sans transparence (iOS applique son propre arrondi).
const iosDir = join(app, 'ios', 'Runner', 'Assets.xcassets', 'AppIcon.appiconset');
const contents = JSON.parse(readFileSync(join(iosDir, 'Contents.json'), 'utf8'));
const done = new Set();
for (const image of contents.images) {
  if (!image.filename || done.has(image.filename)) continue;
  const px = Math.round(parseFloat(image.size) * parseFloat(image.scale));
  const png = await sharp(await composite(px, { ratio: 0.6 })).flatten({ background: '#FFF8FA' }).png().toBuffer();
  await save(join(iosDir, image.filename), png);
  done.add(image.filename);
}

// 5. Web : icônes arrondies, icônes « maskable » (zone sûre de 80 %) et favicon.
const web = join(app, 'web');
await save(join(web, 'icons', 'Icon-192.png'), await composite(192, { radius: 42, ratio: 0.62 }));
await save(join(web, 'icons', 'Icon-512.png'), await composite(512, { radius: 112, ratio: 0.62 }));
await save(join(web, 'icons', 'Icon-maskable-192.png'), await composite(192, { ratio: 0.5 }));
await save(join(web, 'icons', 'Icon-maskable-512.png'), await composite(512, { ratio: 0.5 }));
await save(join(web, 'favicon.png'), await composite(48, { radius: 10, ratio: 0.66 }));

console.log(`${written.length} fichiers écrits :`);
for (const f of written) console.log('  ' + f);
