#!/usr/bin/env bash
# Uploads dist/* to the private Supabase Storage bucket "myfin-releases" and records the release
# in myfin.releases (the table every My Fin Tracker app reads to offer "Update now").
# Same approach as the Ledger app. Run by .github/workflows/release.yml. Needs:
#   VERSION, SUPABASE_URL, SUPABASE_SERVICE_KEY, MYFIN_CLOUD_DB (postgres:// URI), NOTES_FILE
# Download links are signed for a year: devices need no storage keys. Re-running refreshes them.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${VERSION:?}" "${SUPABASE_URL:?missing secret SUPABASE_URL}" "${SUPABASE_SERVICE_KEY:?missing secret SUPABASE_SERVICE_KEY}"
: "${MYFIN_CLOUD_DB:?missing secret MYFIN_CLOUD_DB}"
bucket="myfin-releases"
base="${SUPABASE_URL%/}"; base="${base%/rest/v1}"   # accept the Data API URL too
api="$base/storage/v1"
# Legacy service_role keys are JWTs and go in both headers; new secret keys (sb_secret_…) only in apikey.
if [[ "$SUPABASE_SERVICE_KEY" == sb_* ]]; then auth=(-H "apikey: $SUPABASE_SERVICE_KEY")
else auth=(-H "Authorization: Bearer $SUPABASE_SERVICE_KEY" -H "apikey: $SUPABASE_SERVICE_KEY"); fi
year=31536000

# The bucket is private: files can only be fetched with a signed link.
curl -sS "${auth[@]}" -H 'content-type: application/json' \
  -d "{\"id\":\"$bucket\",\"name\":\"$bucket\",\"public\":false}" "$api/bucket" >/dev/null || true

files='[]'
for pair in "windows:MyFinTracker-$VERSION-windows-x64.zip" "linux:MyFinTracker-$VERSION-linux-x64.tar.gz" \
            "android:my-fin-tracker-$VERSION-arm64.apk" "android-dev:my-fin-dev-$VERSION-arm64.apk"; do
  platform="${pair%%:*}"; name="${pair#*:}"; path="dist/$name"; key="$VERSION/$name"
  [ -f "$path" ] || { echo "::warning::$name was not built; the $platform app is not offered this version"; continue; }
  size="$(stat -c%s "$path")"
  # Supabase's free plan refuses files over 50 MB (a Pro project can raise its limit).
  if [ "$size" -gt $((50 * 1024 * 1024)) ] && [ -z "${LARGE_FILES_OK:-}" ]; then
    echo "::warning::$name is $((size / 1024 / 1024)) MB, over Supabase's 50 MB file limit: the $platform app is not offered this version"
    continue
  fi
  echo "Uploading $name…"
  if ! curl -fsS "${auth[@]}" -H 'x-upsert: true' -H 'content-type: application/octet-stream' \
    --data-binary @"$path" "$api/object/$bucket/$key" >/dev/null; then
    echo "::warning::Supabase refused $name: the $platform app is not offered this version"
    continue
  fi
  signed="$(curl -fsS "${auth[@]}" -H 'content-type: application/json' -d "{\"expiresIn\":$year}" \
    "$api/object/sign/$bucket/$key" | jq -r '.signedURL // .signedUrl')"
  [ -n "$signed" ] && [ "$signed" != null ] || { echo "Could not make a download link for $name" >&2; exit 1; }
  sha="$(sha256sum "$path" | cut -d' ' -f1)"
  files="$(jq -c --arg p "$platform" --arg n "$name" --arg u "$api$signed" --arg s "$sha" --argjson z "$size" \
    '. + [{platform:$p, name:$n, url:$u, sha256:$s, size:$z}]' <<<"$files")"
done
[ "$files" != '[]' ] || { echo "Nothing to release" >&2; exit 1; }

command -v psql >/dev/null || { sudo apt-get update -qq && sudo apt-get install -y -qq postgresql-client; }
echo "Recording release $VERSION…"
psql "$MYFIN_CLOUD_DB" -q -v ON_ERROR_STOP=1 -v version="$VERSION" -v notes="$(cat "${NOTES_FILE:-/dev/null}")" -v files="$files" <<'SQL'
create schema if not exists myfin;
create table if not exists myfin.releases (
  version text primary key,
  notes text not null default '',
  files jsonb not null,
  published_at timestamptz not null default now()
);
alter table myfin.releases enable row level security;
insert into myfin.releases (version, notes, files) values (:'version', :'notes', :'files'::jsonb)
on conflict (version) do update set notes = excluded.notes, files = excluded.files, published_at = now();
SQL
echo "Released $VERSION: the apps offer it at their next check (start-up or within an hour)."
