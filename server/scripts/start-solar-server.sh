#!/usr/bin/env bash
# Starts the Solar Plant server and restarts it if it ever stops by itself.
cd "$(dirname "$0")/.." || exit 1

if ! command -v node >/dev/null 2>&1; then
  echo "Node.js is not installed. Install the LTS version from https://nodejs.org and run this again."
  exit 1
fi

if [ ! -f .env ]; then
  cp .env.example .env
  echo "Created .env from .env.example. Edit it (set FIREBASE_PROJECT_ID), then run this script again."
  exit 0
fi

while true; do
  echo "[$(date)] Starting the server..."
  node server.mjs
  echo "[$(date)] The server stopped. Restarting in 5 seconds (Ctrl+C to quit)."
  sleep 5
done
