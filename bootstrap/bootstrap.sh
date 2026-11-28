# Takes a Host with the Host Baseline applied to the state "Incus initialised,
# Control, Scratchpad and Edge Rooms running". Safe to run again at any point.

say() { printf '==> %s\n' "$*"; }

push_text() {
  local file
  file=$(mktemp)
  printf '%s\n' "$1" >"$file"
  incus file push "$file" "$2" --create-dirs
  rm -f "$file"
}

room_exists() {
  incus info "$1" >/dev/null 2>&1
}

wait_for_room() {
  local name=$1
  local state
  for _ in $(seq 1 120); do
    state=$(incus exec "$name" -- systemctl is-system-running --wait 2>/dev/null || true)
    case "$state" in
      running | degraded) return 0 ;;
    esac
    sleep 2
  done
  echo "Server Room $name did not finish booting" >&2
  return 1
}

ensure_api_listener() {
  if [ "$(incus config get core.https_address)" != "$INCUS_LISTEN" ]; then
    say "Serving the Incus API on the Server Room bridge only"
    incus config set core.https_address "$INCUS_LISTEN"
  fi
}

ensure_image() {
  if ! incus image info "$ROOM_IMAGE_ALIAS" >/dev/null 2>&1; then
    say "Importing the Server Room image $ROOM_IMAGE_ALIAS"
    incus image import "$ROOM_IMAGE_METADATA" "$ROOM_IMAGE_ROOTFS" --alias "$ROOM_IMAGE_ALIAS"
  fi
}

ensure_service_room() {
  local name=$1 cpu=$2 memory=$3
  shift 3
  if ! room_exists "$name"; then
    say "Creating the $name room"
    incus init "$ROOM_IMAGE_ALIAS" "$name" \
      -c boot.autostart=true \
      -c limits.cpu="$cpu" \
      -c limits.memory="$memory" \
      -c user.room.sleep=off "$@"
  fi
  if [ "$(incus list "$name" --format json | jq -r '.[0].status')" != "Running" ]; then
    incus start "$name"
  fi
  wait_for_room "$name"
}

ensure_control_access() {
  incus file push "$INCUS_CLIENT" control/usr/local/bin/incus --mode 0755
  incus file push "$ROOM_COMMAND" control/usr/local/bin/room --mode 0755
  incus file push "$OWNER_KEYS" control/etc/room/owner-keys --create-dirs --mode 0644
  incus file push "$CADDY" control/usr/local/bin/caddy --mode 0755
  push_text "$DOMAIN" control/etc/room/domain
  incus file push "$SABLIER" control/usr/local/bin/sablier.new --mode 0755
  incus exec control -n -T -- mv -f /usr/local/bin/sablier.new /usr/local/bin/sablier
  incus file push "$SABLIER_UNIT" control/etc/systemd/system/sablier.service
  incus exec control -n -T -- systemctl daemon-reload
  incus exec control -n -T -- systemctl enable sablier
  incus exec control -n -T -- systemctl restart sablier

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
    say "Trusting the Control Room for the rooms project only"
    incus config trust add-certificate "$cert" --name control --restricted --projects rooms
  fi

  incus file push /var/lib/incus/server.crt control/root/.config/incus/servercerts/host.crt
  printf '%s\n' \
    "default-remote: host" \
    "remotes:" \
    "  host:" \
    "    addr: https://$INCUS_LISTEN" \
    "    protocol: incus" \
    "    auth_type: tls" \
    "    project: rooms" \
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
      say "Forwarding Host port $port into the Edge Room"
      incus config device add edge "web-$port" proxy \
        listen="tcp:0.0.0.0:$port" connect="tcp:$EDGE_ADDRESS:$port" nat=true
    fi
  done
}

ensure_api_listener
ensure_image
ensure_service_room control 2 4GiB -d "eth0,ipv4.address=$CONTROL_ADDRESS"
ensure_service_room scratchpad 2 4GiB
ensure_service_room edge 1 1GiB -d "eth0,ipv4.address=$EDGE_ADDRESS"
ensure_edge
ensure_control_access

say "Done. Take a provider snapshot now, so you have a clean point to return to."
