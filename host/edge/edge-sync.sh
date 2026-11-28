# Renders the Edge Room's Caddyfile and the room-isolation network ACL from Server Room metadata.
# Runs on the Host, because the Control Room may manage neither the Edge Room nor network ACLs.
# Metadata is untrusted: anything with the Control Room's certificate can write it.

acl="room-isolation"

rooms=$(incus list --project rooms --format json)

targets=$(jq -c '[.[]
  | {
      ip: ((.state.network.eth0.addresses // []) | map(select(.family == "inet")) | .[0].address),
      port: (.config["user.room.app-port"] // ""),
      previews: (.config | to_entries | map(select(.key | startswith("user.room.preview."))
        | {label: (.key | ltrimstr("user.room.preview.")), hash: .value}
        | select((.label | test("^[a-z0-9][a-z0-9-]*[a-z0-9]--[a-z0-9]+$")) and (.label | length) <= 63
            and ((.label | split("--") | length) == 2) and ((.label | split("--") | .[0] | length) >= 3)
            and (.hash | test("^\\$2[aby]\\$[0-9]{2}\\$[./A-Za-z0-9]{53}$")))))
    }
  | select(.ip != null and (.port | test("^[0-9]{1,5}$")) and (.port | tonumber) >= 1 and (.port | tonumber) <= 65535
      and (.previews | length) > 0)]' <<<"$rooms")

rules=$(jq -c --arg host "$HOST_ADDRESS" --arg edge "$EDGE_ADDRESS" '{
  description: "Server Rooms accept only the Host, web traffic to the Edge Room, and the Edge Room on app ports with a Preview",
  config: {},
  egress: [],
  ingress: ([
      {action: "allow", source: $host, state: "enabled"},
      {action: "allow", destination: $edge, protocol: "tcp", destination_port: "80,443", state: "enabled"}
    ]
    + ([.[] | {action: "allow", source: $edge, destination: .ip, protocol: "tcp", destination_port: .port, state: "enabled"}] | unique))
}' <<<"$targets")

if [ "$(incus query "/1.0/network-acls/$acl" | jq -c '{description, config, egress, ingress}')" != "$(jq -c '{description, config, egress, ingress}' <<<"$rules")" ]; then
  incus query -X PUT "/1.0/network-acls/$acl" --data "$rules" >/dev/null
fi

isolation=$(incus query "/1.0/profiles/default?project=rooms" | jq -c '.devices.eth0 | [."security.acls", ."security.acls.default.ingress.action", ."security.acls.default.egress.action"]' 2>/dev/null || true)
if [ "$isolation" != "[\"$acl\",\"drop\",\"allow\"]" ]; then
  incus profile device set default eth0 --project rooms \
    security.acls="$acl" security.acls.default.ingress.action=drop security.acls.default.egress.action=allow
fi

incus exec edge -n -T -- systemctl is-active -q caddy 2>/dev/null || exit 0

caddyfile=$(jq -r --arg global "$CADDY_GLOBAL" --arg domain "$PREVIEW_DOMAIN" '
  [.[] as $t | $t.previews[] | {label, hash, ip: $t.ip, port: $t.port}] | unique_by(.label)
  | "{\n\t\($global)\n}\n" + (map("\n\(.label).\($domain) {\n\tbasic_auth {\n\t\tpreview \(.hash)\n\t}\n\treverse_proxy \(.ip):\(.port)\n}\n") | join(""))' <<<"$targets")

current=$(incus file pull edge/etc/caddy/Caddyfile - 2>/dev/null || true)
if [ "$current" != "$caddyfile" ]; then
  file=$(mktemp)
  printf '%s\n' "$caddyfile" >"$file"
  incus file push "$file" edge/etc/caddy/Caddyfile --create-dirs
  rm -f "$file"
  incus exec edge -n -T -- systemctl reload-or-restart caddy
fi
