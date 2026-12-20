#!/bin/sh
# Deploys the Worker. If the private notes repo names a custom domain, the
# Worker is attached to it too; the domain is kept out of this repo.
set -e
cd "$(dirname "$0")"
domain_file=../../news-rewrite-notes/server-domain.txt
if [ -s "$domain_file" ]; then
  exec npx wrangler deploy --domain "$(tr -d '[:space:]' < "$domain_file")"
fi
exec npx wrangler deploy
