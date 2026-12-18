#!/usr/bin/env bash
# Works out the live settings for a build: a GitHub variable (V_<NAME>) wins, otherwise the
# value in live-settings.env. Writes LIVE_DEFINES and ALLOW_CLEARTEXT for the later steps
# (to $GITHUB_ENV when running in CI, otherwise to the screen).
# Prints which settings are set, never their values.
set -euo pipefail
cd "$(dirname "$0")/.."

FILE="${LIVE_SETTINGS_FILE:-live-settings.env}"
OUT="${GITHUB_ENV:-/dev/stdout}"

from_file() {
  [ -f "$FILE" ] || return 0
  # first KEY=value line, Windows line ends removed
  grep -E "^$1=" "$FILE" | head -1 | cut -d= -f2- | tr -d '\r' | sed 's/[[:space:]]*$//' || true
}

defines=""
for key in SERVER_URL FIREBASE_API_KEY FIREBASE_APP_ID FIREBASE_PROJECT_ID FIREBASE_SENDER_ID ALLOW_CLEARTEXT; do
  var="V_$key"
  val="${!var:-}"
  src="GitHub variable"
  if [ -z "$val" ]; then
    val="$(from_file "$key")"
    src="$FILE"
  fi
  if [ -z "$val" ]; then
    echo "$key: not set"
    continue
  fi
  case "$val" in
    *[[:space:]\"\'\`\$\;\&\|\<\>\(\)]*) echo "$key: has a space or odd character, ignored ($src)"; continue ;;
  esac
  echo "$key: set ($src)"
  if [ "$key" = "ALLOW_CLEARTEXT" ]; then
    echo "ALLOW_CLEARTEXT=$val" >> "$OUT"
  else
    defines="$defines --dart-define=$key=$val"
  fi
done
echo "LIVE_DEFINES=${defines# }" >> "$OUT"
