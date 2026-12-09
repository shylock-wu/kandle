#!/usr/bin/env bash
set -euo pipefail

: "${SSH_HOST:?Set the production SSH_HOST variable}"
: "${SSH_PORT:?Set the production SSH_PORT variable}"
: "${SSH_USER:?Set the production SSH_USER variable}"
: "${DEPLOY_ROOT:?Set the production DEPLOY_ROOT variable}"
: "${SITE_URL:?Set the production SITE_URL variable}"
: "${SSH_PRIVATE_KEY:?Set the SSH_PRIVATE_KEY environment secret}"
: "${SSH_KNOWN_HOSTS:?Set the SSH_KNOWN_HOSTS environment secret}"
: "${GITHUB_SHA:?GITHUB_SHA is required}"

DEPLOY_ROOT="${DEPLOY_ROOT%/}"

if [[ ! "$SSH_HOST" =~ ^[A-Za-z0-9.-]+$ ]]; then
  echo "SSH_HOST must be a DNS name or IPv4 address" >&2
  exit 1
fi

if [[ ! "$SSH_PORT" =~ ^[0-9]{1,5}$ ]] || (( 10#$SSH_PORT < 1 || 10#$SSH_PORT > 65535 )); then
  echo "SSH_PORT must be between 1 and 65535" >&2
  exit 1
fi

if [[ ! "$SSH_USER" =~ ^[A-Za-z_][A-Za-z0-9_-]*$ ]]; then
  echo "SSH_USER contains unsupported characters" >&2
  exit 1
fi

if [[ ! "$DEPLOY_ROOT" =~ ^/[A-Za-z0-9._/-]+$ || "$DEPLOY_ROOT" == "/" ]]; then
  echo "DEPLOY_ROOT must be an absolute path without spaces or shell characters" >&2
  exit 1
fi

case "/$DEPLOY_ROOT/" in
  */../*|*/./*)
    echo "DEPLOY_ROOT cannot contain dot path segments" >&2
    exit 1
    ;;
esac

if [[ ! "$SITE_URL" =~ ^https://[A-Za-z0-9.-]+(:[0-9]+)?/?$ ]]; then
  echo "SITE_URL must be an HTTPS origin, such as https://charts.example.com" >&2
  exit 1
fi

if [[ ! "$GITHUB_SHA" =~ ^[a-f0-9]{40}$ ]]; then
  echo "GITHUB_SHA is not a full commit SHA" >&2
  exit 1
fi

if [[ ! -s dist/index.html || ! -s dist/version.json ]]; then
  echo "The downloaded frontend artifact is incomplete" >&2
  exit 1
fi

build_id=$(jq -er '.build | strings' dist/version.json)
if [[ ! "$build_id" =~ ^[a-f0-9]{12}$ ]]; then
  echo "dist/version.json contains an invalid build id" >&2
  exit 1
fi

ssh_port=$((10#$SSH_PORT))
ssh_target="$SSH_USER@$SSH_HOST"
release_target="releases/$GITHUB_SHA"
release_path="$DEPLOY_ROOT/$release_target"
site_url="${SITE_URL%/}"
key_file="$RUNNER_TEMP/kandle_deploy_key"
known_hosts_file="$RUNNER_TEMP/kandle_known_hosts"

printf '%s\n' "$SSH_PRIVATE_KEY" > "$key_file"
printf '%s\n' "$SSH_KNOWN_HOSTS" > "$known_hosts_file"
chmod 600 "$key_file" "$known_hosts_file"

ssh_options=(
  -i "$key_file"
  -p "$ssh_port"
  -o BatchMode=yes
  -o IdentitiesOnly=yes
  -o StrictHostKeyChecking=yes
  -o "UserKnownHostsFile=$known_hosts_file"
  -o ConnectTimeout=15
)

remote_state=$(ssh "${ssh_options[@]}" "$ssh_target" \
  "if [ -L '$DEPLOY_ROOT/current' ]; then readlink '$DEPLOY_ROOT/current'; elif [ -e '$DEPLOY_ROOT/current' ]; then printf other; fi")
previous_target=""
if [[ -n "$remote_state" && "$remote_state" != "other" ]]; then
  managed_target="${remote_state#"$DEPLOY_ROOT/"}"
  if [[ ! "$managed_target" =~ ^releases/[a-f0-9]{40}$ ]]; then
    echo "The existing current symlink does not point to a managed release" >&2
    exit 1
  fi
  previous_target="$managed_target"
elif [[ "$remote_state" == "other" ]]; then
  echo "DEPLOY_ROOT/current exists and must be a symlink" >&2
  exit 1
fi

tar -C dist -czf - . | ssh "${ssh_options[@]}" "$ssh_target" "
  set -eu
  umask 022
  mkdir -p '$DEPLOY_ROOT/releases'
  staging=\$(mktemp -d '$DEPLOY_ROOT/releases/.upload.XXXXXXXX')
  trap 'rm -rf -- \"\$staging\"' EXIT
  tar -xzf - -C \"\$staging\"
  test -s \"\$staging/index.html\"
  test -s \"\$staging/version.json\"
  if [ -d '$release_path' ]; then
    diff -qr '$release_path' \"\$staging\"
  else
    chmod 755 \"\$staging\"
    mv -T \"\$staging\" '$release_path'
  fi"
ssh "${ssh_options[@]}" "$ssh_target" \
  "ln -sfn '$release_target' '$DEPLOY_ROOT/current.next' && mv -Tf '$DEPLOY_ROOT/current.next' '$DEPLOY_ROOT/current'"

rollback() {
  if [[ -n "$previous_target" ]]; then
    ssh "${ssh_options[@]}" "$ssh_target" \
      "ln -sfn '$previous_target' '$DEPLOY_ROOT/current.next' && mv -Tf '$DEPLOY_ROOT/current.next' '$DEPLOY_ROOT/current'"
  else
    ssh "${ssh_options[@]}" "$ssh_target" "unlink '$DEPLOY_ROOT/current'"
  fi
}

if ! curl --fail --silent --show-error --retry 5 --retry-connrefused --retry-delay 2 \
  "$site_url/" --output /dev/null; then
  echo "Homepage smoke check failed, rolling back the release" >&2
  rollback
  exit 1
fi

if ! curl --fail --silent --show-error --retry 5 --retry-connrefused --retry-delay 2 \
  "$site_url/version.json?deploy=$GITHUB_SHA" | jq -e --arg build "$build_id" '.build == $build' >/dev/null; then
  echo "version.json smoke check failed, rolling back the release" >&2
  rollback
  exit 1
fi

echo "Deployed $GITHUB_SHA (build $build_id) to $site_url"
