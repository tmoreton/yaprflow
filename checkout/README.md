# Yaprflow website and free Mac download

This directory is the root of the existing Vercel project `yaprflow-checkout`
serving [yaprflow.com](https://yaprflow.com/). Its name is retained for deployment
compatibility. No account, payment, email, or activation is required.

## Local development

Run `npm ci`, `npm test`, `npm run build`, and `npm start` here. The development
server uses `http://127.0.0.1:4173` unless PORT is set. The build publishes only
the explicit allowlist in `scripts/build.mjs` to `public/`. Vercel deploys the
API functions separately.

The optional ten-second browser demo uses OPENAI_API_KEY. It checks availability
only when opened. Leave that variable unset to disable the live microphone.
The prerecorded demonstration, installer, updater and Mac dictation work
independently. Google Analytics and Meta preferences remain in Cookie settings.
Only page views, demo video engagement and free download clicks are measured by
the site's custom events.

## File delivery

- `appcast.xml` is the signed Sparkle feed. The website and the Mac updater use
  the same immutable, signed and notarized disk image.
- `lib/release.js` verifies the feed signature using the Mac app's public key
  and validates the first enclosure against the updater store, filename and
  version. Invalid feeds fail the build. The homepage displays the version
  and file size from that enclosure.
- `GET /api/download` redirects to that file without credentials. The endpoint
  works without browser JavaScript and does not pass query parameters along.
- Older confirmation and recovery links redirect to `/#download` through
  `api/legacy.js`. It strips private query strings and expires the old cookie.
  The former sales, status and webhook handlers are removed.

## Release

1. Increment the Mac marketing and build versions and add release notes in the
   repository root. Run `scripts/release.sh` there. Verify notarization and the
   Gatekeeper assessment for the app and disk image.
2. From this directory, use the public updater store's credentials to run
   `npm run upload:release -- ../build/yaprflow-X.Y.Z.dmg X.Y.Z`.
   The upload script retrieves the whole file and verifies its size and SHA-256.
3. Commit the release source to main. Run the **Publish Sparkle update** GitHub
   workflow with the release version, exact returned Blob URL, and SHA-256.
   It signs the feed, verifies it, tests the website and commits the feed.
4. Deploy this directory from that commit. Check that the production feed is
   byte-identical to the signed file, the installer matches its SHA-256 and the
   download works in a fresh browser without cookies.
