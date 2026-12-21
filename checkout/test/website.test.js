import assert from 'node:assert/strict';
import test from 'node:test';
import { readFile } from 'node:fs/promises';
import { runInNewContext } from 'node:vm';
import { readRelease, release, renderHome } from '../lib/release.js';
import { GET as download, HEAD as downloadHead } from '../api/download.js';
import { GET as legacy } from '../api/legacy.js';
import { GET as config } from '../api/config.js';
import { checkVoiceDemo, updateVoiceDemoAvailability } from '../voice-demo.js';

const read = (path) => readFile(new URL('../' + path, import.meta.url), 'utf8');

test('free download is the first signed Sparkle enclosure with no credentials or tracking', async () => {
  const xml = await read('appcast.xml');
  assert.equal(release.url, xml.match(/<enclosure url="([^"]+)"/)[1]);
  for (const handler of [download, downloadHead]) {
    const response = handler(new Request('https://yaprflow.com/api/download?token=old&redirect=evil'));
    assert.equal(response.status, 302);
    assert.equal(response.headers.get('location'), release.url);
    assert.equal(response.headers.get('referrer-policy'), 'no-referrer');
    assert.equal(response.headers.get('cache-control'), 'no-store');
    assert.equal(response.headers.get('set-cookie'), null);
  }
  assert.throws(() => readRelease(Buffer.from(xml.replace('public.blob', 'other.blob'))), /signature/);
  assert.throws(() => readRelease(Buffer.from(xml.split('<!-- sparkle-signatures:')[0])), /signature/);
});

test('download metadata and links are available without scripts or a demo key', async () => {
  const html = renderHome(await read('index.html'));
  const metadata = JSON.parse(html.split('<script type="application/ld+json">')[1].split('</script>')[0]);
  assert.equal(metadata.isAccessibleForFree, true);
  assert.equal(metadata.offers.price, '0');
  assert.equal(metadata.softwareVersion, release.version);
  assert.ok(html.includes('Version ' + release.version));
  assert.ok(html.includes(Math.round(release.size / 1_000_000) + ' MB'));
  assert.ok(html.split('href="/api/download"').length >= 4);
  assert.doesNotMatch(html, /{{|<form|data-price|founding|checkout|[\$]7\.99/i);
  for (const page of [html, await read('support.html'), await read('policies/index.html')]) {
    assert.match(page, /href="\/api\/download"/);
    assert.doesNotMatch(page, /stripe|private download|[\$]7\.99/i);
  }
  const settings = await config().json();
  assert.deepEqual(Object.keys(settings), ['voiceDemoAvailable']);
  assert.equal(typeof settings.voiceDemoAvailable, 'boolean');
});

test('the homepage and app license link to the public repository and its source license', async () => {
  const repo = 'https://github.com/tmoreton/yaprflow';
  const html = renderHome(await read('index.html'));
  const actions = html.split('<div class="hero-actions">')[1].split('</div>')[0];
  assert.ok(actions.includes(`href="${repo}"`));
  assert.match(actions, /src="\/assets\/brand\/github-mark\.svg"[\s\S]*View source on GitHub/);
  assert.match(await read('assets/brand/github-mark.svg'), /<svg /);
  assert.ok(html.split('<footer')[1].includes(`href="${repo}"`));
  for (const page of [html, await read('policies/index.html')]) {
    assert.ok(page.includes(`href="${repo}"`));
    assert.ok(page.includes(`href="${repo}/blob/main/LICENSE"`));
    assert.match(page, /PolyForm Noncommercial/);
  }
});

test('old receipt and recovery links lose all private references before loading a page', async () => {
  const routes = JSON.parse(await read('vercel.json')).rewrites;
  for (const path of ['/api/complete', '/api/redeem', '/confirmation.html']) {
    assert.equal(routes.find(r => r.source === path).destination, '/api/legacy');
    const response = legacy(new Request('https://yaprflow.com' + path + '?token=private&session_id=private'));
    assert.equal(response.status, 303);
    assert.equal(response.headers.get('location'), '/#download');
    assert.equal(response.headers.get('referrer-policy'), 'no-referrer');
    assert.match(response.headers.get('set-cookie'), /Max-Age=0/);
    assert.match(response.headers.get('cache-control'), /no-store/);
  }
});

test('optional microphone demo fails closed, can retry, and preserves active recordings', async () => {
  const button = { dataset: {}, disabled: true };
  const status = {};
  const transcript = { dataset: {} };
  const card = { dataset: {} };
  const nodes = { 'live-transcribe-button': button, 'live-transcribe-status': status,
    'live-transcript': transcript, 'live-transcriber': card };
  const doc = { getElementById: id => nodes[id] };
  await checkVoiceDemo(doc, async () => { throw new Error('offline'); });
  assert.equal(button.disabled, true);
  assert.match(status.textContent, /unavailable/);
  await checkVoiceDemo(doc, async () => Response.json({ voiceDemoAvailable: true }));
  assert.equal(button.disabled, false);
  assert.equal(status.textContent, 'Ready when you are');
  card.dataset.active = 'true';
  transcript.textContent = 'Some words';
  updateVoiceDemoAvailability(doc, false);
  assert.equal(button.disabled, false);
  assert.equal(transcript.textContent, 'Some words');
});

test('the Sparkle feed publishes only signed updater assets', async () => {
  const appcast = await readFile(new URL('../appcast.xml', import.meta.url), 'utf8');
  const items = [...appcast.matchAll(/<item>([\s\S]*?)<\/item>/g)].map((match) => match[1]);
  assert.ok(items.length >= 1 && items.length <= 3);
  for (const item of items) {
    const version = item.match(/<sparkle:shortVersionString>(\d+\.\d+\.\d+)<\/sparkle:shortVersionString>/)?.[1];
    assert.ok(version);
    assert.match(item, /<sparkle:version>\d+<\/sparkle:version>/);
    assert.match(
      item,
      new RegExp(`https://[^/]+\\.public\\.blob\\.vercel-storage\\.com/updates/${version.replaceAll('.', '\\.')}/[^"\\s]+\\.dmg`),
    );
    assert.match(item, /<enclosure [^>]*sparkle:edSignature="[A-Za-z0-9+/=]+"\/>/);
  }
  if (process.env.RELEASE_VERSION) {
    assert.match(items[0], new RegExp(`<sparkle:shortVersionString>${process.env.RELEASE_VERSION.replaceAll('.', '\\.')}<\\/sparkle:shortVersionString>`));
  }
  assert.match(appcast, /<!-- sparkle-signatures:[\s\S]*edSignature: [A-Za-z0-9+/=]+/);
  assert.doesNotMatch(appcast, /<sparkle:releaseNotesLink/);
  assert.equal((appcast.match(/<enclosure /g) || []).length, items.length);
});

test('the actual microphone entrypoint never requests permission while server availability is unconfirmed', async () => {
  const html = await readFile(new URL('../index.html', import.meta.url), 'utf8');
  const source = html.slice(html.indexOf('const startLiveTranscription = async () => {'), html.indexOf("liveButton?.addEventListener('click'"));
  assert.ok(source.length > 0);
  for (const availability of [undefined, 'checking', 'unavailable']) {
    let microphoneRequests = 0;
    await runInNewContext(`${source}\nstartLiveTranscription();`, {
      isFilePreview: false,
      liveButton: { dataset: { demoAvailability: availability } },
      navigator: { mediaDevices: { getUserMedia() { microphoneRequests += 1; } } },
    });
    assert.equal(microphoneRequests, 0);
  }
});

test('the Mac product pages describe transcription, shortcuts and the Library', async () => {
  const home = renderHome(await read('index.html'));
  assert.match(home, /⌘M/);
  assert.match(home, /Start Meeting/);
  assert.match(home, /Library/);
  for (const page of [home, await read('support.html'), await read('policies/index.html')]) {
    assert.doesNotMatch(page, /AI Summary|Apple Intelligence|OpenRouter|Ollama|custom prompt|API key|AI summaries/i);
  }
});
