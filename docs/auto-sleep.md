# Auto-Sleep

Auto-Sleep stops a Server Room after it has had no web requests for a while, and starts it again on the next request to one of its Previews or Staging Sites. It is on by default for new rooms. It never applies to the Control, Scratchpad or Edge Rooms.

## Settings

Set these with `room create` or `room set` in the Control Room:

- `--no-sleep` or `--sleep`: turn Auto-Sleep off or on.
- `--sleep-after 41m`: the idle time before the room stops. Use a number with `s`, `m` or `h`.
- `--sleep-wait page` or `--sleep-wait hold`: while the room wakes, a browser sees a starting page (`page`, the default), or the request waits until the app is ready (`hold`, for APIs and webhooks).
- `--health-path /health`: the path that answers once the app is ready. The default is `/`. Any answer below 500 counts as ready.

## How it works

Sablier runs in the Control Room. Each sleeping room has a systemd unit there, `room-<name>.service`, which starts the room and reports it ready once its app answers. When the room stops by other means, the unit stops too. A drop-in at `sablier.service.d/room-<name>.service.conf` orders Sablier after each unit, so systemd keeps a stopped unit loaded and Sablier can see that it stopped. Sablier checks systemd every 10 seconds, so it notices the stop within about 10 seconds, and after that the next request wakes the room. A request in those first seconds can get an empty 502 answer; reload the page. The Edge Room asks Sablier on each request, after the password check, so a request without the password never wakes a room.

`room start` and `room stop` work as before. Agents working in a room over SSH don't count as requests, so a room with Auto-Sleep can stop while an agent works in it. Turn it off with `room set <name> --no-sleep` for long sessions.
