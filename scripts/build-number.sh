#!/bin/sh
# Prints the build number: how many commits this repo has, plus one when
# there are uncommitted changes, so a build made just before its commit
# carries the number that commit will have. The web page and the app show
# it, and it goes into feedback, so a report can be matched to the code.
cd "$(dirname "$0")/.."
count=$(git rev-list --count HEAD 2>/dev/null || echo 0)
if [ -n "$(git status --porcelain 2>/dev/null)" ]; then
  count=$((count + 1))
fi
echo "$count"
