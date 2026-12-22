#!/bin/bash
# Puts the website online: the folder site/ of the last commit becomes the branch gh-pages, which GitHub Pages serves
# at https://tomm-ich.github.io/MacOS-Dynamic-Island/
set -euo pipefail
cd "$(dirname "$0")/.."

if [ -n "$(git status --porcelain -- site)" ]; then
  echo "Commit the changes in site/ first." >&2
  exit 1
fi

tree=$(git rev-parse HEAD:site)
parent=$(git ls-remote origin refs/heads/gh-pages | cut -f1)
if [ -n "$parent" ]; then
  git fetch --quiet origin gh-pages
  if [ "$(git rev-parse "$parent^{tree}")" = "$tree" ]; then
    echo "The website is up to date."
    exit 0
  fi
fi

commit=$(git commit-tree "$tree" ${parent:+-p "$parent"} -m "Website from $(git rev-parse --short HEAD)")
git push origin "$commit:refs/heads/gh-pages"
echo "Published. It can take a minute before it shows."
