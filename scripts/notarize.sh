#!/bin/bash
# Submit an app or DMG to Apple, require acceptance, and staple its ticket.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ARTIFACT="${1:?Usage: bash scripts/notarize.sh path/to/zStats.app-or.dmg}"
[[ -e "$ARTIFACT" ]] || { printf 'Artifact not found: %s\n' "$ARTIFACT" >&2; exit 1; }
mkdir -p "$ROOT/dist/notarization"
WORK="$(mktemp -d "$ROOT/dist/notarization/submission.XXXXXX")"
case "$ARTIFACT" in
    *.app)
        codesign --verify --deep --strict "$ARTIFACT"
        UPLOAD="$WORK/application.zip"
        ditto -c -k --sequesterRsrc --keepParent "$ARTIFACT" "$UPLOAD"
        ;;
    *.dmg)
        codesign --verify --strict "$ARTIFACT"
        UPLOAD="$ARTIFACT"
        ;;
    *) printf 'Expected a signed .app or .dmg.\n' >&2; exit 1 ;;
esac
printf 'Submitting %s to Apple…\n' "$(basename "$ARTIFACT")"
printf 'Submission result: %s/result.json\n' "$WORK"
xcrun notarytool submit "$UPLOAD" --keychain-profile "${NOTARY_PROFILE:-notary}" \
    --wait --output-format json > "$WORK/result.json"
python3 - "$WORK/result.json" <<'PY'
import json, sys
with open(sys.argv[1]) as file:
    result = json.load(file)
print('Submission:', result.get('id', 'unknown'), '—', result.get('status', 'unknown'))
if result.get('status') != 'Accepted':
    sys.exit('Apple did not accept this submission. Inspect the submission log before distributing it.')
PY
xcrun stapler staple "$ARTIFACT"
xcrun stapler validate "$ARTIFACT"
printf 'Notarized and stapled: %s\n' "$ARTIFACT"
