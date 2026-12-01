# Auto-Sleep

Auto-Sleep stops a Virtual Space after it has had no web requests for a while, and starts it again on the next request to one of its Previews or Staging Sites. It is on by default for new spaces. It never applies to the Control, Personal or Edge Spaces.

## Settings

Set these with `space create` or `space set` in the Control Space:

- `--no-sleep` or `--sleep`: turn Auto-Sleep off or on.
- `--sleep-after 41m`: the idle time before the space stops. Use a number with `s`, `m` or `h`.
- `--sleep-wait page` or `--sleep-wait hold`: while the space wakes, a browser sees a starting page (`page`, the default), or the request waits until the app is ready (`hold`, for APIs and webhooks).
- `--health-path /health`: the path that answers once the app is ready. The default is `/`. Any answer below 500 counts as ready.

## How it works

Sablier runs in the Control Space. Each sleeping space has a systemd unit there, `space-<name>.service`, which starts the space and reports it ready once its app answers. When the space stops by other means, the unit stops too. A drop-in at `sablier.service.d/space-<name>.service.conf` orders Sablier after each unit, so systemd keeps a stopped unit loaded and Sablier can see that it stopped. Sablier checks systemd every 10 seconds, so it notices the stop within about 10 seconds, and after that the next request wakes the space. A request in those first seconds can get an empty 502 answer; reload the page. The Edge Space asks Sablier on each request, after the password check, so a request without the password never wakes a space.

`space start` and `space stop` work as before. Agents working in a space over SSH don't count as requests, so a space with Auto-Sleep can stop while an agent works in it. Turn it off with `space set <name> --no-sleep` for long sessions.

## Shared Service Spaces

A Shared Service Space runs one service, such as a database, for other Virtual Spaces. Create it with the port it serves on, then create each consumer with `--uses`:

```
space create db --service-port 5432
space create shop --app-port 8080 --uses db
```

- A consumer can reach its Shared Service Space only on that port. Other spaces can't reach it at all.
- Waking a consumer starts its Shared Service Spaces first and waits until each one answers on its port.
- A Shared Service Space stops when the last of its consumers stops, and `space list` shows its sleep policy as `with-consumers`. Right after `space create` it keeps running, so you can set up its service.
- `space stop` on a Shared Service Space also stops its consumers that are awake.
- `space delete` refuses to delete a Shared Service Space while a consumer still uses it. Deleting a consumer removes its network rule.

The consumer's unit declares `Requires=` on the shared unit and starts it before it starts its own space. The shared unit has `StopWhenUnneeded=yes`, so systemd stops it after the last consumer unit stops. The consumer unit has no `After=` on the shared unit: while it waited it would show as inactive, and Sablier would take that for a stop by hand and stop the consumer again.
