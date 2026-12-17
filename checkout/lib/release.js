import { createPublicKey, verify } from 'node:crypto';
import { readFileSync } from 'node:fs';

// Same Ed25519 key as SUPublicEDKey in the direct Mac build.
const publicKey = createPublicKey({
  format: 'jwk',
  key: { kty: 'OKP', crv: 'Ed25519', x: Buffer.from('+pDUc2ivfnr9FJrMcu8LIS+S19ek19DfS3XT209PmKE=', 'base64').toString('base64url') },
});

export function readRelease(bytes) {
  // Sparkle signs the original bytes before the trailing signature comment.
  const xml = bytes.toString('utf8');
  const signature = /<!-- sparkle-signatures:\nedSignature: ([\w+/=]+)\nlength: (\d+)\n-->\s*$/.exec(xml);
  if (!signature || Number(signature[2]) !== bytes.length - Buffer.byteLength(signature[0]) ||
      !verify(null, bytes.subarray(0, Number(signature[2])), publicKey, Buffer.from(signature[1], 'base64'))) {
    throw new Error('Invalid Sparkle feed signature');
  }

  // Never combine fields from different releases or from the embedded notes.
  const item = xml.match(/<item>([\s\S]*?)<\/item>/)?.[1]?.replace(/<!\[CDATA\[[\s\S]*?\]\]>/g, '');
  const version = item?.match(/<sparkle:shortVersionString>(\d+\.\d+\.\d+)<\/sparkle:shortVersionString>/)?.[1];
  const enclosure = item?.match(/<enclosure\b[^>]*\/>/)?.[0];
  const url = enclosure?.match(/\burl="([^"]+)"/)?.[1];
  const size = Number(enclosure?.match(/\blength="(\d+)"/)?.[1]);
  const path = /^https:\/\/m3kx2mv37nzf8tbz\.public\.blob\.vercel-storage\.com\/updates\/(\d+\.\d+\.\d+)\/[a-f0-9]{20}\/yaprflow-\1-[A-Za-z0-9]+\.dmg$/.exec(url);
  if (!path || path[1] !== version || !Number.isSafeInteger(size) || size < 1 ||
      !/sparkle:edSignature="[\w+/=]+"/.test(enclosure)) {
    throw new Error('Missing or unexpected Mac installer');
  }
  return { version, url, size };
}

export const release = readRelease(readFileSync(new URL('../appcast.xml', import.meta.url)));

export function renderHome(html) {
  return html.replaceAll('{{version}}', release.version)
    .replaceAll('{{size}}', Math.round(release.size / 1_000_000) + ' MB');
}
