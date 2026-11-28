# Renders the Edge Room's Caddyfile and the rooms' ingress network ACL from Server Room metadata.
# Runs on the Host, because the Control Room may manage neither the Edge Room nor network ACLs.

acl="rooms-ingress"

incus exec edge -n -T -- systemctl is-active -q caddy 2>/dev/null || exit 0

rooms=$(incus list --project rooms --format json)

targets=$(jq -c '[.[]
  | {
      ip: ((.state.network.eth0.addresses // []) | map(select(.family == "inet")) | .[0].address),
      port: .config["user.room.app-port"],
      previews: (.config | to_entries | map(select(.key | startswith("user.room.preview."))
        | {label: (.key | ltrimstr("user.room.preview.")), hash: .value}))
    }
  | select(.ip != null and .port != null and (.previews | length) > 0)]' <<<"$rooms")

caddyfile=$(jq -r --arg global "$CADDY_GLOBAL" --arg domain "$PREVIEW_DOMAIN" '
  "{\n\t\($global)\n}\n" + ([.[] as $t | $t.previews[]
    | "\n\(.label).\($domain) {\n\tbasic_auth {\n\t\tpreview \(.hash)\n\t}\n\treverse_proxy \($t.ip):\($t.port)\n}\n"] | join(""))' <<<"$targets")

rules=$(jq -c --arg host "$HOST_ADDRESS" --arg edge "$EDGE_ADDRESS" '{
  description: "Server Rooms accept only the Host, and the Edge Room on their app port",
  config: {},
  egress: [],
  ingress: ([{action: "allow", source: $host, state: "enabled"}]
    + [.[] | {action: "allow", source: $edge, destination: .ip, protocol: "tcp", destination_port: .port, state: "enabled"}])
}' <<<"$targets")

incus network acl show "$acl" >/dev/null 2>&1 || incus network acl create "$acl"
if [ "$(incus query "/1.0/network-acls/$acl" | jq -c '{description, config, egress, ingress}')" != "$(jq -c '{description, config, egress, ingress}' <<<"$rules")" ]; then
  incus query -X PUT "/1.0/network-acls/$acl" --data "$rules" >/dev/null
fi

if [ "$(incus profile device get default eth0 security.acls --project rooms)" != "$acl" ]; then
  incus profile device set default eth0 --project rooms \
    security.acls="$acl" security.acls.default.ingress.action=drop security.acls.default.egress.action=allow
fi

current=$(incus file pull edge/etc/caddy/Caddyfile - 2>/dev/null || true)
if [ "$current" != "$caddyfile" ]; then
  file=$(mktemp)
  printf '%s\n' "$caddyfile" >"$file"
  incus file push "$file" edge/etc/caddy/Caddyfile --create-dirs
  rm -f "$file"
  incus exec edge -n -T -- systemctl reload-or-restart caddy
fi
