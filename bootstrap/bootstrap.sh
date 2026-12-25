# Takes a Host with the Host Baseline applied to the state "Incus initialised,
# Control, both Personal and Edge Spaces running". Safe to run again at any point.

say() { printf '==> %s\n' "$*"; }

push_text() {
  local file
  file=$(mktemp)
  printf '%s\n' "$1" >"$file"
  incus file push "$file" "$2" --create-dirs
  rm -f "$file"
}

space_exists() {
  incus info "$1" >/dev/null 2>&1
}

wait_for_space() {
  local name=$1
  local state
  for _ in $(seq 1 120); do
    state=$(incus exec "$name" -- systemctl is-system-running --wait 2>/dev/null || true)
    case "$state" in
      running | degraded) return 0 ;;
    esac
    sleep 2
  done
  echo "Virtual Space $name did not finish booting" >&2
  return 1
}

ensure_api_listener() {
  if [ "$(incus config get core.https_address)" != "$INCUS_LISTEN" ]; then
    say "Serving the Incus API on the Virtual Space bridge only"
    incus config set core.https_address "$INCUS_LISTEN"
  fi
}

ensure_image() {
  local alias=$1 metadata=$2 rootfs=$3
  if ! incus image info "$alias" >/dev/null 2>&1; then
    say "Importing the Virtual Space image $alias"
    incus image import "$metadata" "$rootfs" --alias "$alias"
  fi
}

ensure_images() {
  ensure_image "$SPACE_IMAGE_ALIAS" "$SPACE_IMAGE_METADATA" "$SPACE_IMAGE_ROOTFS"
  ensure_image "$NIXOS_IMAGE_ALIAS" "$NIXOS_IMAGE_METADATA" "$NIXOS_IMAGE_ROOTFS"
  if ! incus image info "$SPACE_IMAGE_ALIAS" --project spaces >/dev/null 2>&1; then
    incus image copy "$SPACE_IMAGE_ALIAS" local: --target-project spaces --copy-aliases
  fi
}

ensure_service_space() {
  local name=$1 image=$2 cpu=$3 memory=$4
  shift 4
  if ! space_exists "$name"; then
    say "Creating the $name space"
    incus init "$image" "$name" \
      -c boot.autostart=true \
      -c limits.cpu="$cpu" \
      -c limits.memory="$memory" \
      -c user.space.sleep=off "$@"
  fi
  if [ "$(incus config get "$name" limits.cpu)" != "$cpu" ] || [ "$(incus config get "$name" limits.memory)" != "$memory" ]; then
    say "Setting the $name space to $cpu CPUs and $memory RAM"
    incus config set "$name" limits.cpu="$cpu" limits.memory="$memory"
  fi
  if [ "$(incus query "/1.0/instances/$name" | jq -r .status)" != "Running" ]; then
    incus start "$name"
  fi
  wait_for_space "$name"
}

ensure_control_access() {
  incus file push "$INCUS_CLIENT" control/usr/local/bin/incus --mode 0755
  incus file push "$SPACE_COMMAND" control/usr/local/bin/space --mode 0755
  incus file push "$OWNER_KEYS" control/etc/space/owner-keys --create-dirs --mode 0644
  incus file push "$CADDY" control/usr/local/bin/caddy --mode 0755
  push_text "$DOMAIN" control/etc/space/domain
  incus file push "$SABLIER" control/usr/local/bin/sablier.new --mode 0755
  incus exec control -n -T -- mv -f /usr/local/bin/sablier.new /usr/local/bin/sablier
  incus file push "$SABLIER_UNIT" control/etc/systemd/system/sablier.service
  incus exec control -n -T -- systemctl daemon-reload
  incus exec control -n -T -- systemctl enable sablier
  incus exec control -n -T -- systemctl restart sablier
  incus file push "$SCRATCH_EXPIRE_SERVICE" control/etc/systemd/system/scratch-expire.service
  incus file push "$SCRATCH_EXPIRE_TIMER" control/etc/systemd/system/scratch-expire.timer
  incus exec control -n -T -- systemctl daemon-reload
  incus file push "$TEMPLATE_REFRESH_SERVICE" control/etc/systemd/system/template-refresh.service
  incus file push "$TEMPLATE_REFRESH_TIMER" control/etc/systemd/system/template-refresh.timer
  incus exec control -n -T -- systemctl daemon-reload
  incus exec control -n -T -- systemctl enable --now scratch-expire.timer template-refresh.timer
  incus exec control -n -T -- rm -rf /etc/space/templates
  for template in "$SPACE_TEMPLATES"/*.sh; do
    incus file push "$template" "control/etc/space/templates/${template##*/}" --create-dirs --mode 0644
  done

  incus exec control -- mkdir -p /root/.config/incus/servercerts
  if ! incus exec control -- test -f /root/.config/incus/client.crt; then
    incus exec control -- openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:secp384r1 -nodes \
      -keyout /root/.config/incus/client.key -out /root/.config/incus/client.crt \
      -days 3650 -subj /CN=control </dev/null
  fi

  local cert remotes fingerprint
  cert=$(mktemp)
  remotes=$(mktemp)
  trap 'rm -f "$cert" "$remotes"' RETURN
  incus file pull control/root/.config/incus/client.crt "$cert"
  fingerprint=$(openssl x509 -in "$cert" -noout -fingerprint -sha256 | cut -d= -f2 | tr -d : | tr '[:upper:]' '[:lower:]')

  if ! incus config trust list --format json | jq -e --arg f "$fingerprint" '.[] | select(.fingerprint == $f)' >/dev/null; then
    say "Trusting the Control Space for the spaces project only"
    incus config trust add-certificate "$cert" --name control --restricted --projects spaces
  fi

  incus file push /var/lib/incus/server.crt control/root/.config/incus/servercerts/host.crt
  printf '%s\n' \
    "default-remote: host" \
    "remotes:" \
    "  host:" \
    "    addr: https://$INCUS_LISTEN" \
    "    protocol: incus" \
    "    auth_type: tls" \
    "    project: spaces" \
    "    public: false" >"$remotes"
  incus file push "$remotes" control/root/.config/incus/config.yml
}

ensure_edge() {
  incus file push "$CADDY" edge/usr/local/bin/caddy.new --mode 0755
  incus exec edge -n -T -- mv -f /usr/local/bin/caddy.new /usr/local/bin/caddy
  incus file push "$CADDY_UNIT" edge/etc/systemd/system/caddy.service
  if ! incus exec edge -n -T -- test -f /etc/caddy/Caddyfile; then
    push_text $'{\n}' edge/etc/caddy/Caddyfile
  fi
  incus exec edge -n -T -- systemctl daemon-reload
  incus exec edge -n -T -- systemctl enable caddy
  incus exec edge -n -T -- systemctl restart caddy
  local port
  for port in 80 443; do
    if ! incus config device get edge "web-$port" listen >/dev/null 2>&1; then
      say "Forwarding Host port $port into the Edge Space"
      incus config device add edge "web-$port" proxy \
        listen="tcp:0.0.0.0:$port" connect="tcp:$EDGE_ADDRESS:$port" nat=true
    fi
  done
}

ensure_agents() {
  local tool
  for tool in "opencode:$OPENCODE" "claude:$CLAUDE_CODE"; do
    if [ "$(incus exec control -n -T -- sha256sum "/usr/local/bin/${tool%%:*}" 2>/dev/null | cut -d' ' -f1)" = "$(sha256sum "${tool#*:}" | cut -d' ' -f1)" ]; then
      continue
    fi
    say "Installing ${tool%%:*} in the Control Space"
    incus file push "${tool#*:}" "control/usr/local/bin/${tool%%:*}.new" --mode 0755
    incus exec control -n -T -- mv -f "/usr/local/bin/${tool%%:*}.new" "/usr/local/bin/${tool%%:*}"
  done
  incus file push "$OPENCODE_UNIT" control/etc/systemd/system/opencode.service
  incus file push "$AGENT_GUIDE" control/root/.claude/CLAUDE.md --create-dirs --mode 0644
  incus file push "$AGENT_GUIDE" control/root/.config/opencode/AGENTS.md --create-dirs --mode 0644
  if ! incus exec control -n -T -- test -f /etc/opencode/env; then
    say "Creating the OpenCode server password"
    local env
    env=$(mktemp)
    printf 'OPENCODE_SERVER_PASSWORD=%s\n' "$(openssl rand -hex 24)" >"$env"
    incus file push "$env" control/etc/opencode/env --create-dirs --mode 0600
    rm -f "$env"
  fi
  incus exec control -n -T -- systemctl daemon-reload
  incus exec control -n -T -- systemctl enable opencode
  incus exec control -n -T -- systemctl restart opencode

  incus file push "$OWNER_KEYS" control/root/.ssh/authorized_keys --create-dirs --mode 0600
  incus exec control -n -T -- ssh-keygen -A
  if ! incus exec control -n -T -- test -f /root/.ssh/deploy_key; then
    say "Creating the deploy key for this repo"
    incus exec control -n -T -- sh -c 'umask 077 && mkdir -p /root/.ssh && ssh-keygen -q -t ed25519 -N "" -C "control-space deploy key" -f /root/.ssh/deploy_key'
  fi
  if ! incus exec control -n -T -- grep -qs deploy_key /root/.ssh/config; then
    incus exec control -n -T -- sh -c 'umask 077 && printf "Host github.com\n  IdentityFile ~/.ssh/deploy_key\n  IdentitiesOnly yes\n" >>/root/.ssh/config'
  fi
}

print_deploy_key() {
  say "Deploy key for this repo (public half, safe to share):"
  incus exec control -n -T -- cat /root/.ssh/deploy_key.pub
  say "Add it on GitHub: your copy of this repo > Settings > Deploy keys > Add deploy key."
  say "Paste the line above, tick \"Allow write access\" and save. The private half stays in the Control Space."
  say "Then sign Claude Code and OpenCode in yourself: see docs/agents.md."
}

ensure_personal_access() {
  local name
  for name in personal personal-nixos; do
    incus file push "$OWNER_KEYS" "$name/root/.ssh/authorized_keys" --create-dirs --mode 0600
  done
}

ensure_api_listener
ensure_images
ensure_service_space control "$SPACE_IMAGE_ALIAS" 4 8GiB -d "eth0,ipv4.address=$CONTROL_ADDRESS"
ensure_service_space personal "$SPACE_IMAGE_ALIAS" 2 4GiB
ensure_service_space personal-nixos "$NIXOS_IMAGE_ALIAS" 2 4GiB
ensure_service_space edge "$SPACE_IMAGE_ALIAS" 2 2GiB -d "eth0,ipv4.address=$EDGE_ADDRESS"
ensure_personal_access
ensure_edge
ensure_control_access
ensure_agents
print_deploy_key

say "Done. Take a provider snapshot now, so you have a clean point to return to."
