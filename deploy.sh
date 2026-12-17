#!/bin/bash
# Run on the Mac with a Vercel Hobby account, after vercel login.
set -euo pipefail
cd "$(dirname "$0")/server"
export PATH="$HOME/Library/Android/sdk/platform-tools:$PATH"
umask 077
test -s .gemini-key || { echo "Missing .gemini-key"; exit 1; }
if ! test -s .device-token; then
 python3 -c 'import secrets;print(secrets.token_urlsafe(32),end="")' >.device-token
fi
vercel whoami
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
cp main.py requirements.txt "$stage/"
printf '{"framework":"fastapi"}\n' >"$stage/vercel.json"
name="aftercall-$(shasum -a 256 .device-token |cut -c1-12)"
vercel link --yes --project "$name" --cwd "$stage"
# Keep secrets out of command arguments, the uploaded files and source control.
push_secret(){
 vercel env add "$1" production --force --sensitive --cwd "$stage"
}
tr -d '\r\n' <.gemini-key | push_secret GEMINI_API_KEY
python3 -c 'import hashlib;print(hashlib.sha256(open(".device-token","rb").read().strip()).hexdigest(),end="")' | push_secret AFTERCALL_TOKEN_SHA256
printf 1 | push_secret AFTERCALL_CLOUD
vercel deploy --prod --yes --cwd "$stage"
host="https://$name.vercel.app"
python3 pair.py "$host"
