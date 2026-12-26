#!/usr/bin/env bash
# Signs the library with a key that only its owner has, so that the app takes books from nobody else, and sends it to GitHub.
#
#   ./sign.sh          signs whatever is new, and sends it
#   ./sign.sh --keep   signs it, and sends nothing
#
# The key is made the first time, in ~/death-by-books-library-key.pem. Keep a copy of that file somewhere safe and show
# it to nobody. Without it, phones that have the app can never be given another book.
set -euo pipefail
cd "$(dirname "$0")"
key="${KEY:-$HOME/death-by-books-library-key.pem}"
stop() { echo "STOPPED: $1" >&2; exit 1; }
command -v openssl >/dev/null || stop "this needs openssl."

if [ "${1:-}" != --keep ]; then
    [ -z "$(git status --porcelain --untracked-files=no)" ] || stop "some files here were changed. Run: git status"
    git fetch --quiet origin
    git merge --quiet --ff-only origin/main
    # A new library waits in `next`, because `main` holds only what is signed.
    if git rev-parse --quiet --verify origin/next >/dev/null; then git merge --quiet --ff-only origin/next; fi
fi

if [ ! -f "$key" ]; then
    # A second key would shut out every phone that knows the first.
    [ ! -f public-key.txt ] || stop "the library has a key already, and it is not at $key. Bring it back from your copy."
    (umask 077 && openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$key" 2>/dev/null)
    echo "Made your key: $key"
    echo "Copy that file somewhere safe, such as a password manager or a USB stick, and never send it to anyone."
fi
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT INT TERM
openssl pkey -in "$key" -pubout -out "$work/public.pem"
sed '/^-/d' "$work/public.pem" | tr -d '\n' >"$work/public.txt"
echo >>"$work/public.txt"
if [ -f public-key.txt ]; then
    cmp -s public-key.txt "$work/public.txt" || stop "this is not the key that the library was signed with before."
fi

# A signed file is the signature, a line break, and what was signed. What it is for is part of what is signed.
count=0
sign() {
    local file="$1" what="$2"
    { printf 'kruthi library 1\n%s\n' "$what"; tail -n +2 "$file"; } >"$work/what"
    head -n 1 "$file" | openssl base64 -d -A >"$work/signature" 2>/dev/null || true
    if openssl dgst -sha256 -verify "$work/public.pem" -signature "$work/signature" "$work/what" >/dev/null 2>&1; then return; fi
    openssl dgst -sha256 -sign "$key" -out "$work/signature" "$work/what"
    { openssl base64 -A -in "$work/signature"; echo; tail -n +2 "$file"; } >"$work/signed"
    cat "$work/signed" >"$file"
    count=$((count + 1))
}

# Every file is named after its hash. One that is not whole must not be signed for.
for file in catalogue/*.gz books/*/*/*.zip; do
    sum="$(openssl dgst -sha256 -r "$file" | cut -c 1-32)"
    [ "$sum" = "$(basename "${file%.*}")" ] || stop "$file is damaged."
done
for file in books/*/*/*.gz; do
    sign "$file" "sample $(basename "$(dirname "$file")") $(basename "$file" .gz)"
done
sign newest newest
sign newest-old newest
cp "$work/public.txt" public-key.txt
echo "Signed $count files."

if [ "${1:-}" != --keep ]; then
    git add --all
    # The owner's address stays out of a public history.
    if ! git diff --cached --quiet; then
        git -c user.name="Death by Books" -c user.email="21128847+bebhuvan@users.noreply.github.com" commit --quiet --message "Sign the library"
    fi
    # GitHub's own tool, if it is signed in, knows the password that git would ask for.
    login=()
    if command -v gh >/dev/null && gh auth status >/dev/null 2>&1; then login=(-c credential.helper= -c "credential.helper=!gh auth git-credential"); fi
    git ${login[@]+"${login[@]}"} push --quiet origin HEAD:main || stop "it is signed, but it did not reach GitHub. Run this again."
    echo "Sent to GitHub. It goes online with send.sh."
fi
echo "The public half of your key, which is safe to share:"
cat public-key.txt
