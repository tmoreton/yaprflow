#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
work=$(mktemp -d -t yaprflow-library-smoke)
trap 'rm -rf "$work"' EXIT

xcrun swiftc -parse-as-library \
    Shared/TranscriptionCore.swift Shared/MeetingCore.swift Shared/MeetingPersistence.swift \
    yaprflow/HotkeyConfig.swift yaprflow/TranscriptArchive.swift yaprflow/History.swift \
    Tools/MacLibrarySmoke.swift -o "$work/library-smoke"

"$work/library-smoke" "$work"
