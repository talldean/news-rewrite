#!/bin/sh
# Deploys the Worker. Two private values come from the notes repo when it is
# there, so that they stay out of this one: a custom domain to attach the
# Worker to, and the address the web page's "Give feedback" link writes to.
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
exec npx wrangler deploy "$@"
