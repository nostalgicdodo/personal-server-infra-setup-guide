# Renders the Edge Space's Caddyfile and the space-isolation network ACL from Virtual Space metadata,
# and deletes downloaded app images that no instance has used for two minutes.
# Runs on the Host, because the Control Space may manage neither the Edge Space nor network ACLs.
# Metadata is untrusted: anything with the Control Space's certificate can write it.

acl="space-isolation"

spaces=$(incus list --project spaces --format json)

targets=$(jq -c --arg domain "$DOMAIN" '[.[]
  | select(.ephemeral | not)
  | .config as $config
  | {
      name: .name,
      ip: (.expanded_devices.eth0["ipv4.address"] // ((.state.network.eth0.addresses // []) | map(select(.family == "inet")) | .[0].address)),
      sleep: ($config["user.space.sleep"] == "on"),
      after: ($config["user.space.sleep-after"] // "41m" | if test("^[1-9][0-9]{0,4}[smh]$") then . else "41m" end),
      wait: ($config["user.space.sleep-wait"] // "page" | if . == "hold" then . else "page" end),
      port: ($config["user.space.app-port"] // ""),
      sites: ($config | to_entries | map(
          (.key | capture("^user\\.space\\.(?<kind>preview|staging)\\.(?<label>.*)$")) as $m
          | select($m != null)
          | {
              kind: $m.kind,
              label: $m.label,
              hash: .value,
              hosts: (["\($m.label).\($m.kind)s.\($domain)"]
                + ([$config["user.space.\($m.kind)-domain.\($m.label)"] // empty]
                  | map(select(test("^(?=.{1,253}$)([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\\.)+[a-z]{2,63}$")))))
            }
          | select((.label | test("^[a-z0-9][a-z0-9-]*[a-z0-9]--[a-z0-9]+$")) and (.label | length) <= 63
              and ((.label | split("--") | length) == 2) and ((.label | split("--") | .[0] | length) >= 3)
              and (.hash | test("^\\$2[aby]\\$[0-9]{2}\\$[./A-Za-z0-9]{53}$")))))
    }
  | select(.ip != null and (.ip | test("^([0-9]{1,3}\\.){3}[0-9]{1,3}$")) and (.port | test("^[0-9]{1,5}$")) and (.port | tonumber) >= 1 and (.port | tonumber) <= 65535
      and (.sites | length) > 0)]' <<<"$spaces")

links=$(jq -c '[.[] | {name, ip: (.expanded_devices.eth0["ipv4.address"] // ""), uses: (.config["user.space.uses"] // "" | split(",")), port: (.config["user.space.service-port"] // "")}] as $all
  | [$all[] as $consumer | $consumer.uses[] as $use | $all[] | select(.name == $use and .port != "")
      | {source: $consumer.ip, destination: .ip, port}]
  | map(select((.source | test("^([0-9]{1,3}\\.){3}[0-9]{1,3}$")) and (.destination | test("^([0-9]{1,3}\\.){3}[0-9]{1,3}$"))
      and (.port | test("^[0-9]{1,5}$")) and (.port | tonumber) >= 1 and (.port | tonumber) <= 65535))' <<<"$spaces")

rules=$(jq -c --argjson links "$links" --arg host "$HOST_ADDRESS" --arg edge "$EDGE_ADDRESS" --arg control "$CONTROL_ADDRESS" --arg sablier "$SABLIER_PORT" '{
  description: "Virtual Spaces accept only the Host, the Control Space, web traffic to the Edge Space, and the Edge Space on the Sablier port and on app ports with a Preview or Staging Site, and consumers on the port of each Shared Service Space they use",
  config: {},
  egress: [],
  ingress: ([
      {action: "allow", source: $host, state: "enabled"},
      {action: "allow", source: $control, state: "enabled"},
      {action: "allow", destination: $edge, protocol: "tcp", destination_port: "80,443", state: "enabled"},
      {action: "allow", source: $edge, destination: $control, protocol: "tcp", destination_port: $sablier, state: "enabled"}
    ]
    + ([.[] | {action: "allow", source: $edge, destination: .ip, protocol: "tcp", destination_port: .port, state: "enabled"}] | unique)
    + ([$links[] | {action: "allow", source, destination, protocol: "tcp", destination_port: .port, state: "enabled"}] | unique))
}' <<<"$targets")

normalize='{description, config: (.config // {}), egress: [(.egress // [])[] | with_entries(select(.value != ""))], ingress: [(.ingress // [])[] | with_entries(select(.value != ""))]}'
if [ "$(incus query "/1.0/network-acls/$acl" | jq -cS "$normalize")" != "$(jq -cS "$normalize" <<<"$rules")" ]; then
  incus query -X PUT "/1.0/network-acls/$acl" --data "$rules" >/dev/null
fi

isolation=$(incus query "/1.0/profiles/default?project=spaces" | jq -c '.devices.eth0 | [."security.acls", ."security.acls.default.ingress.action", ."security.acls.default.egress.action"]' 2>/dev/null || true)
if [ "$isolation" != "[\"$acl\",\"drop\",\"allow\"]" ]; then
  incus profile device set default eth0 --project spaces \
    security.acls="$acl" security.acls.default.ingress.action=drop security.acls.default.egress.action=allow
fi

incus exec edge -n -T -- systemctl is-active -q caddy 2>/dev/null || exit 0

caddyfile=$(jq -r --arg global "$CADDY_GLOBAL" --arg sablier "http://$CONTROL_ADDRESS:$SABLIER_PORT" '
  def sleep_block: if .sleep then
      "\tsablier \($sablier) {\n\t\tnames space-\(.name).service\n\t\tsession_duration \(.after)\n"
      + (if .wait == "hold" then "\t\tblocking {\n\t\t\ttimeout 5m\n\t\t}\n" else "\t\tdynamic {\n\t\t\tdisplay_name \(.name)\n\t\t\trefresh_frequency 2s\n\t\t}\n" end)
      + "\t}\n"
    else "" end;
  [.[] as $t | $t.sites[] | . + ($t | {name, ip, port, sleep, after, wait})] | unique_by(.kind, .label)
  | [.[] | .hosts[] as $h | {h: $h, site: .}] | unique_by(.h) | group_by(.site.kind, .site.label)
  | map(.[0].site + {hosts: map(.h)})
  | "{\n\torder sablier before reverse_proxy\n\t\($global)\n}\n" + (map("\n\(.hosts | join(", ")) {\n\tbasic_auth {\n\t\t\(.kind) \(.hash)\n\t}\n\(sleep_block)\treverse_proxy \(.ip):\(.port)\n}\n") | join(""))' <<<"$targets")

current=$(incus file pull edge/etc/caddy/Caddyfile - 2>/dev/null || true)
if [ "$current" != "$caddyfile" ]; then
  file=$(mktemp)
  printf '%s\n' "$caddyfile" >"$file"
  incus file push "$file" edge/etc/caddy/Caddyfile --create-dirs
  rm -f "$file"
  incus exec edge -n -T -- systemctl reload-or-restart caddy
fi

used=$(incus list --all-projects --format json | jq -c '[.[].config["volatile.base_image"] // empty]')
stale=$(incus image list --all-projects --format json | jq -r --argjson now "$(date +%s)" --argjson used "$used" '
  def seconds: sub("\\.[0-9]+"; "") | sub("\\+00:00$"; "Z") | fromdateiso8601;
  .[] | select(.cached and (.fingerprint as $f | $used | index([$f]) | not))
  | select($now - ([.uploaded_at, .last_used_at] | map(seconds) | max) > 120) | "\(.project) \(.fingerprint)"')
while read -r project fingerprint; do
  if [ -n "$fingerprint" ]; then
    incus image delete "$fingerprint" --project "$project"
  fi
done <<<"$stale"
