#!/bin/sh
# Deploys the Worker. Private values come from the notes repo when it is
# there, so that they stay out of this one: a custom domain to attach the
# Worker to, the address the web page's "Give feedback" link writes to, and
# the federated credential that lets the Worker call Claude without a key.
set -e
cd "$(dirname "$0")"
notes=../../news-rewrite-notes
set --
if [ -s "$notes/server-domain.txt" ]; then
  set -- "$@" --domain "$(tr -d '[:space:]' < "$notes/server-domain.txt")"
fi
if [ -f "$notes/Private.xcconfig" ]; then
  email=$(sed -n 's/^FEEDBACK_EMAIL *= *\([^ ]*\) *$/\1/p' "$notes/Private.xcconfig")
  if [ -n "$email" ]; then
    set -- "$@" --var "FEEDBACK_EMAIL:$email"
  fi
fi
# The build number, shown on the Statistics tab and added to feedback.
set -- "$@" --var "VERSION:$(sh ../scripts/build-number.sh)"
# Wrangler reads bindings only from its config file, so the private one is
# added to a copy of the config, which is not committed.
if [ -s "$notes/federated-credentials.toml" ]; then
  cat wrangler.toml "$notes/federated-credentials.toml" > .wrangler-deploy.toml
  set -- "$@" --config .wrangler-deploy.toml
fi
exec npx wrangler deploy "$@"
