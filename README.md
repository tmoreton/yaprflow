<div align="center">
  <img src="yaprflow/Assets.xcassets/AppIcon.appiconset/icon_256.png" width="128" alt="Yaprflow">
  <h1>Yaprflow</h1>
  <p><strong>On-device dictation and meeting transcription for Mac, iPhone and iPad.</strong></p>
  <p>Press Command-T. Speak. Press Command-T again. Paste clean text anywhere.</p>
</div>

---

Yaprflow transcribes speech on your device. On Mac, press Command-T to
dictate or Command-M to start a meeting. Press the shortcut again to finish.
Dictation copies text to the clipboard. Meetings save a transcript and any
notes you typed, without pasting into the active app.

The Mac app is available as a free, signed and notarized download from
yaprflow.com. No account is required. Current Yaprflow-owned source is
available under PolyForm Noncommercial 1.0.0. Commercial use of the source
requires a separate license.

## Highlights

- The same recording overlay shows your latest phrase after pauses. Choose
  Last phrase, Waveform, or Hidden in General. The menu bar still indicates
  recording when the overlay is hidden.
- Meetings distinguish your microphone from Mac audio and show timestamps.
  Open Notes to type alongside a live transcript. Closing Notes keeps
  recording. Pause discards incoming audio and stops the timer while the
  devices remain connected.
- Library searches local dictations and meetings. Copy a transcript, edit a
  meeting title and notes, or reveal a Markdown file in Finder. Earlier saved
  text remains readable.
- On iPhone and iPad, Dictation copies speech to the clipboard. In-person
  Meeting uses only the device microphone and saves typed notes and a
  transcript locally.
- The bundled Parakeet speech model automatically recognizes 25 supported
  European languages. Both apps discard audio after transcription.

## Install

[Download Yaprflow for Mac](https://yaprflow.com/api/download) for free.
Open the signed and notarized disk image, drag Yaprflow to Applications, then
open the app and allow microphone access. No account or activation is required.
See the [install guide](https://yaprflow.com/#download) for details.

Developers may also clone and build the source for uses permitted by its
applicable license. Commercial source use requires a separate written license.
The official compiled app uses the separate [app license](EULA.md).

The Mac app requires macOS 14 Sonoma or later. The repository also contains an
iPhone/iPad source target requiring iOS 17 or later; it is separate from the
Mac direct download.

Platform-specific model, language, capture, and distribution claims are kept in
[`PLATFORM_CAPABILITIES.md`](PLATFORM_CAPABILITIES.md). Treat that matrix as the
source of truth when updating product, store, privacy, or release copy.

All speech-recognition models ship inside official apps. The Mac app starts
preparing its recognizer in the background at launch. Recording before that
preparation finishes—or after the recognizer has been released while idle—can
take a little longer while the on-device runtimes initialize.

## Using Yaprflow on Mac

Yaprflow runs as a menu-bar app. Click the waveform icon to open the menu.

- **Dictation** starts or stops short-form speech-to-text and copies the
  result to the clipboard.
- **Change shortcut**: open Settings, click the keyboard shortcut button, then
  press the new key combination or tap a modifier such as Option by itself.
  Escape cancels shortcut capture. Modifier-only shortcuts require macOS
  Accessibility access.
- **Auto-paste**: enable it in Settings to paste finished dictation at the
  current cursor automatically. The text is still copied to the clipboard if
  Accessibility access has not been granted.
- **Automatic multilingual recognition**: the bundled Parakeet model detects
  supported languages while you speak, with no language setting to manage.
- **Meetings** start directly from the menu or Command-M. On first use,
  confirm microphone and Mac audio or choose microphone only. Tell participants
  before starting capture. Use Settings → General to change either shortcut
  if it conflicts with another app's Minimize or New Tab shortcut.
- **Switching to a meeting** during dictation requires confirmation. Mac audio
  starts at that point. Earlier dictated words are kept as a note. A long
  dictation never switches automatically. Use Library → More → Save as Meeting
  to create a copy afterwards.
- **Library** opens the most recently selected item or the newest result.
  Starting a recording never requires opening the Library.
- **Send Feedback** is available in Settings for reporting a problem, making a
  suggestion, or asking a question. Review and send the prepared email in your
  mail app; no transcript or audio is attached.
- **Command-Q** quits the app.

## Vocabulary

The vocabulary file is plain Markdown. Open Settings and choose
`Vocabulary` → `Open File`, then add one replacement per line:

```text
spoken phrase => preferred spelling
yapper flow => Yaprflow
swift you eye => SwiftUI
dot net => .NET
```

Supported separators are `=>`, `->`, and `=`. Blank lines and lines beginning
with `#` are ignored.

## Privacy and local data

The installed apps recognize speech locally. They do not send audio or
transcripts to a provider. Version 5.3 has no text generation tools and does
not access credentials saved by older versions. The optional website microphone
demo runs separately and sends audio to an online transcription service.
See the [Privacy Policy](https://yaprflow.com/policies/#privacy).

The Mac telemetry switch sends fixed usage and failure events to
Aptabase when a release build has an app key. It is on by default, can be
turned off at any time, and includes no transcript or free-form text.

On macOS, Yaprflow writes user data into its existing sandbox container's
Application Support directory:

- Transcripts: `Yaprflow/Transcripts/*.md`
- Meetings: `Yaprflow/Meetings/*.{json,md}`
- Vocabulary: `Yaprflow/Vocabulary.md`
- Preferences: bundle domain `com.tmoreton.yaprflow`

Open Settings → Privacy to reveal saved dictations and meetings. Raw microphone
and system audio are held only for processing and are not retained after
transcription.

On iOS, up to 50 recent Dictation results, mode preferences, and
in-person meetings are stored in the app's separate local container. Meeting
JSON and Markdown files use the same schema as Mac, but there is currently no
Mac/iOS sync.

The iPhone and iPad app also has a feedback button in its top bar. Feedback is
sent only when you choose to send the email draft. For a recommendation on
measuring app usage without changing this privacy behavior, see
[docs/ANALYTICS_PLAN.md](docs/ANALYTICS_PLAN.md).

## How it works

Both apps use AVFoundation, Core ML, and the pinned
[FluidAudio](https://github.com/FluidInference/FluidAudio) package for
Parakeet inference. The Mac UI uses AppKit and SwiftUI; the iPhone and iPad UI
uses SwiftUI and UIKit.

1. The global hotkey toggles `TranscriptionController`.
2. `AudioCapture` records microphone buffers with `AVAudioEngine`.
3. A reusable `AVAudioConverter` resamples the stream and the bundled Silero
   Core ML VAD finds speech endpoints.
4. Speech segments are decoded offline by the bundled Parakeet TDT 0.6B v3
   Core ML model. Dictation caps segments at 30 seconds; each meeting
   source caps them at 25 seconds so memory does not grow with meeting length.
5. Yaprflow applies local cleanup and vocabulary replacements.
6. Dictation text is copied and saved as Markdown. Meetings are saved as
   JSON and Markdown with the speaker labels, timestamps and typed notes.

The complete Parakeet ASR and Silero VAD models are bundled in both apps. On
Mac, Yaprflow prepares the shared recognizer in the background at launch. It
uses the CPU and Neural Engine when available and tests the model with one
second of silence before recording. The first preparation can take longer
while Core ML compiles the model. If acceleration is unavailable or preparation
fails, Yaprflow uses the CPU with the same bundled model. An interrupted
initialization or two consecutive loads of at least ten seconds also select
the CPU for subsequent loads until the app or macOS is updated.

Dictation and Meeting Notes share one recognizer. Yaprflow releases it after
five idle minutes or on memory pressure while idle. A later cold start
initializes it again. Source builds may fetch checksum-pinned model files when absent.
The Mac app uses network access for enabled usage telemetry and, in the
direct-download edition, software updates.

On both platforms, Parakeet automatically detects Bulgarian, Croatian, Czech, Danish, Dutch,
English, Estonian, Finnish, French, German, Greek, Hungarian, Italian, Latvian,
Lithuanian, Maltese, Polish, Portuguese, Romanian, Russian, Slovak, Slovenian,
Spanish, Swedish, and Ukrainian. Language selection is automatic.

## Repository layout

```text
yaprflow/                       macOS menu-bar app
yaprflow-iOS/                   iPhone and iPad app target
yaprflow.xcodeproj/             Xcode project and shared schemes
docs/                           legacy GitHub Pages website and bundle brief
checkout/                       production website and signed Mac downloads
scripts/macos-library-smoke.sh  checks shortcuts, saved text and Library updates
scripts/fetch-models.sh         fetches and verifies pinned build-time models
scripts/copy-models.sh          verifies and stages the exact Xcode model payload
scripts/app-store-release.sh    creates and verifies Mac App Store packages
scripts/ios-app-store-release.sh creates and verifies iOS App Store archives
scripts/testflight-release.sh   gates every TestFlight candidate on both platforms
scripts/release.sh              creates signed DMGs and direct-download releases
LICENSE                         current source license and historical boundaries
COMMERCIAL-LICENSING.md         separate commercial source-license inquiries
CONTRIBUTING.md                 issue and contribution policy
LICENSES/                       preserved historical and third-party license text
THIRD_PARTY_NOTICES.md          dependency and model provenance
```

## Build from source

Requirements:

- macOS 14 or later
- Xcode 26 or later with command-line tools
- Network access for the initial, checksum-verified dependency and model fetch
- Hugging Face CLI (`brew install huggingface-cli`) for the bundled Parakeet and
  Silero VAD models.

```bash
git clone https://github.com/tmoreton/yaprflow.git
cd yaprflow
scripts/fetch-models.sh
open yaprflow.xcodeproj
```

Build the Mac app from the command line:

```bash
xcodebuild \
  -project yaprflow.xcodeproj \
  -scheme yaprflow \
  -destination 'platform=macOS' \
  build
```

Run the shared transcription-policy unit tests without building an app target:

```bash
swift test
```

Exercise iOS meeting JSON/Markdown persistence, reload, export, empty-capture
protection, and deletion on macOS:

```bash
scripts/ios-meeting-store-smoke.sh
```

The shared schemes are:

- `yaprflow`: direct-download macOS build with Sparkle, bundle ID
  `com.tmoreton.yaprflow`, version 5.3.1 (40).
- `yaprflow-AppStore`: Mac App Store build without Sparkle, using the same app
  identity and version so both editions are produced from the same source.
- `yaprflow-iOS`: iPhone/iPad, bundle ID `com.tmoreton.yaprflow.ios`, version
  1.0.0 (8).

The fetch script pins exact Hugging Face revisions and validates every bundled
model file with `scripts/model-checksums.sha256`.

## Distribution and releases

The Mac app has two isolated distribution paths. The `yaprflow` scheme produces
a Developer ID signed and notarized DMG for free website downloads. The
`yaprflow-AppStore` scheme produces an App Store signed package with no Sparkle
framework, feed settings, updater UI, or Sparkle installer entitlements. Apple
delivers updates for that edition. Both editions use the same marketing version
and build number for each release.

The production website lives in [checkout/](checkout/README.md). Its download
links use the newest installer from the signed Sparkle feed. The original
website remains in the docs directory. The release script verifies the bundled
app, entitlements, notices, privacy manifest, and model hashes before packaging.

For a local unsigned test DMG:

```bash
SKIP_NOTARIZE=1 scripts/release.sh
```

For a signed local DMG, configure a Developer ID identity and Apple
notarization credentials, put the Mac Aptabase app key in the ignored `.env`
(see `.env.example`), then run:

```bash
scripts/release.sh 5.3.1
```

The resulting DMG stays local until you upload it to the updater store.

### Direct-download updates

The Mac target uses Sparkle 2.10.0 for updates outside the App Store. Open
Settings → About and choose **Check Now**. Automatic checks default to once
a day. Verified updates can download and install when Yaprflow next relaunches.
Users can turn automatic updating off in Settings. Sparkle compares
the appcast's `sparkle:version` with the app's increasing `CFBundleVersion`;
every release must therefore increment `CURRENT_PROJECT_VERSION` as well as the
marketing version.

The stable feed is [appcast.xml](https://yaprflow.com/appcast.xml). The first
item identifies the current Mac download. Publish the notarized DMG to the
existing public Yaprflow updater store, verify it, and run the **Publish
Sparkle update** workflow with its immutable URL and SHA-256. See the
[website release instructions](checkout/README.md#release).

The workflow uses the Sparkle signing key in the GitHub Actions release
environment. The app validates the signed feed and archive. The website
also verifies the feed signature before selecting the free installer.
Older versions without the updater can install the latest disk image directly.

### Mac App Store updates

Build the matching Mac App Store release with the same public version and build
number used for the direct edition:

```bash
APP_STORE_VERSION=5.1.4 \
  APP_STORE_BUILD_NUMBER=11 \
  scripts/app-store-release.sh
```

The script archives the `yaprflow-AppStore` scheme, exports an App Store signed
installer to `build/app-store/5.1.4-11/`, and verifies its identity, receipt
profile, entitlements, models, notices, privacy manifest, and universal binary.
It also rejects any Sparkle setting, framework, file, or binary linkage. The
script does not upload the package; upload the verified package with Transporter
or App Store Connect. Once Apple approves and releases it, the Mac App Store
handles automatic updates for customers who installed that edition.

The website and App Store editions are separate. Each installed edition remains on
its own update channel. Installing one edition over the other intentionally
switches the installed copy to the newly installed channel.

## License and branding

Yaprflow-owned source code in releases through version 4.0.14 and repository
revisions through commit
`0af74ab27f24933d16c004336cf63eac95c0a6b0` remains available under Apache
License 2.0. Revisions after that boundary through commit
`0153bbd696421d07cca72822c8840a028e064ebb` remain available under PolyForm
Shield 1.0.0. Later revisions are offered under PolyForm Noncommercial 1.0.0,
adopted September 19, 2026. Previously granted rights remain available under
the license attached to those historical revisions.

The current license permits noncommercial use, modification, and distribution
under its terms. Commercial use, including commercial resale, requires a
separate written license. Copyright ownership remains with Tim Moreton. See
[LICENSE](LICENSE) for the complete terms and
[COMMERCIAL-LICENSING.md](COMMERCIAL-LICENSING.md) for commercial inquiries.
Because it restricts commercial use, this is a source-available license rather
than an OSI-approved open-source license.
Yaprflow currently accepts outside code only under a prior written contributor
agreement; see [CONTRIBUTING.md](CONTRIBUTING.md).

Third-party libraries and models retain their own licenses. Parakeet TDT 0.6B
v3 is available under CC BY 4.0; FluidAudio is Apache-2.0; and Silero VAD uses
MIT terms. See
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) and the in-app
Acknowledgements.

The Yaprflow name, icon, logo, domain, and associated branding are not licensed
for competing distributions. See [TRADEMARKS.md](TRADEMARKS.md).

## Support

See [yaprflow.com/support.html](https://yaprflow.com/support.html) or email
<tim@yaprflow.com>.
