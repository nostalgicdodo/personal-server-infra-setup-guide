# Reach a Server Room over SSH or SFTP

Server Rooms have no public SSH port. You reach one through an SSH port forward via the Host, using the same key you use for the Host.

## 1. Find the room's address

On the Host, run:

```sh
incus exec control -- room list
```

Note the room's `ADDRESS`, for example `10.150.0.42`.

## 2. Open the port forward

On your computer, run:

```sh
ssh -N -L 2222:10.150.0.42:22 owner@your-server
```

Replace `10.150.0.42` with the room's address, `owner` with your Owner user, and `your-server` with the Host's name or IP address. Leave this window open while you work.

## 3. Connect

- **Terminal:** `ssh -p 2222 root@localhost`
- **SFTP (SSH File Transfer Protocol):** `sftp -P 2222 root@localhost`
- **ForkLift or another SFTP app:** connect to server `localhost`, port `2222`, user `root`, with your SSH key.

The room's host key changes when you delete and recreate a room with the same name. If SSH warns about a changed host key for `[localhost]:2222`, remove the old entry with `ssh-keygen -R '[localhost]:2222'`.
