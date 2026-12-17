#!/bin/sh
set -eu
cd "$(dirname "$0")"
if [ -z "${GEMINI_API_KEY:-}" ]; then
  GEMINI_API_KEY=$(cat .gemini-key)
  export GEMINI_API_KEY
fi
if [ -f /etc/ssl/cert.pem ]; then export SSL_CERT_FILE="${SSL_CERT_FILE:-/etc/ssl/cert.pem}"; fi
unset PYTHONPATH
exec .venv/bin/python -m uvicorn main:app --host 127.0.0.1 --port "${PORT:-8003}"
