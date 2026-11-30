# Renders the Edge Room's Caddyfile and the room-isolation network ACL from Server Room metadata.
# Runs on the Host, because the Control Room may manage neither the Edge Room nor network ACLs.
# Metadata is untrusted: anything with the Control Room's certificate can write it.

acl="room-isolation"

rooms=$(incus list --project rooms --format json)

targets=$(jq -c --arg domain "$DOMAIN" '[.[]
  | .config as $config
  | {
      ip: ((.state.network.eth0.addresses // []) | map(select(.family == "inet")) | .[0].address),
      port: ($config["user.room.app-port"] // ""),
      sites: ($config | to_entries | map(
          (.key | capture("^user\\.room\\.(?<kind>preview|staging)\\.(?<label>.*)$")) as $m
          | select($m != null)
          | {
              kind: $m.kind,
              label: $m.label,
              hash: .value,
              hosts: (["\($m.label).\($m.kind)s.\($domain)"]
                + ([$config["user.room.\($m.kind)-domain.\($m.label)"] // empty]
                  | map(select(test("^(?=.{1,253}$)([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\\.)+[a-z]{2,63}$")))))
            }
          | select((.label | test("^[a-z0-9][a-z0-9-]*[a-z0-9]--[a-z0-9]+$")) and (.label | length) <= 63
              and ((.label | split("--") | length) == 2) and ((.label | split("--") | .[0] | length) >= 3)
              and (.hash | test("^\\$2[aby]\\$[0-9]{2}\\$[./A-Za-z0-9]{53}$")))))
    }
  | select(.ip != null and (.port | test("^[0-9]{1,5}$")) and (.port | tonumber) >= 1 and (.port | tonumber) <= 65535
      and (.sites | length) > 0)]' <<<"$rooms")

rules=$(jq -c --arg host "$HOST_ADDRESS" --arg edge "$EDGE_ADDRESS" '{
  description: "Server Rooms accept only the Host, web traffic to the Edge Room, and the Edge Room on app ports with a Preview or Staging Site",
  config: {},
  egress: [],
  ingress: ([
      {action: "allow", source: $host, state: "enabled"},
      {action: "allow", destination: $edge, protocol: "tcp", destination_port: "80,443", state: "enabled"}
    ]
    + ([.[] | {action: "allow", source: $edge, destination: .ip, protocol: "tcp", destination_port: .port, state: "enabled"}] | unique))
}' <<<"$targets")

normalize='{description, config: (.config // {}), egress: [(.egress // [])[] | with_entries(select(.value != ""))], ingress: [(.ingress // [])[] | with_entries(select(.value != ""))]}'
if [ "$(incus query "/1.0/network-acls/$acl" | jq -c "$normalize")" != "$(jq -c "$normalize" <<<"$rules")" ]; then
  incus query -X PUT "/1.0/network-acls/$acl" --data "$rules" >/dev/null
fi

isolation=$(incus query "/1.0/profiles/default?project=rooms" | jq -c '.devices.eth0 | [."security.acls", ."security.acls.default.ingress.action", ."security.acls.default.egress.action"]' 2>/dev/null || true)
if [ "$isolation" != "[\"$acl\",\"drop\",\"allow\"]" ]; then
  incus profile device set default eth0 --project rooms \
    security.acls="$acl" security.acls.default.ingress.action=drop security.acls.default.egress.action=allow
fi

incus exec edge -n -T -- systemctl is-active -q caddy 2>/dev/null || exit 0

caddyfile=$(jq -r --arg global "$CADDY_GLOBAL" '
  [.[] as $t | $t.sites[] | . + {ip: $t.ip, port: $t.port}] | unique_by(.kind, .label)
  | [.[] | .hosts[] as $h | {h: $h, site: .}] | unique_by(.h) | group_by(.site.kind, .site.label)
  | map(.[0].site + {hosts: map(.h)})
  | "{\n\t\($global)\n}\n" + (map("\n\(.hosts | join(", ")) {\n\tbasic_auth {\n\t\t\(.kind) \(.hash)\n\t}\n\treverse_proxy \(.ip):\(.port)\n}\n") | join(""))' <<<"$targets")

current=$(incus file pull edge/etc/caddy/Caddyfile - 2>/dev/null || true)
if [ "$current" != "$caddyfile" ]; then
  file=$(mktemp)
  printf '%s\n' "$caddyfile" >"$file"
  incus file push "$file" edge/etc/caddy/Caddyfile --create-dirs
  rm -f "$file"
  incus exec edge -n -T -- systemctl reload-or-restart caddy
fi
