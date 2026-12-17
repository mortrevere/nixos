# black

`black` is the registry and backup server at `black.house.leo.surf`
(`10.0.0.29`). It is a BIOS/GRUB host: GRUB installs to `/dev/sda` and OS
probing is enabled.

## Services

- CoreDNS, node exporter, public-IP metrics, and nightly `/opt` backups.
- An unauthenticated Docker Registry v2 at `https://docker.house.leo.surf/`.
- Mnemosyne encrypted memory keeper at `https://mnemosyne.house.leo.surf/`.
- Immich at `https://photos.house.leo.surf/`.
- USB data-drive auto-mounting below `/data/<label-or-uuid>`.

Registry data persists at `/opt/docker-registry`. The shared reverse proxy
listens on ports 80 and 443, redirects HTTP to HTTPS, and forwards
`docker.house.leo.surf` to the registry's loopback port 5000. File Browser is
available at `black-files.house.leo.surf`. Mnemosyne listens on loopback port
8090 and persists SQLite data at `/opt/mnemosyne/mnemosyne.sqlite3`.
`/data/LeoBackup1` is the shared backup destination used by the server backup
jobs.

The USB mount service runs on boot and on device events; Black also retries it
every five minutes for drives that appear after boot.

Immich keeps PostgreSQL, Valkey, and its model cache under `/opt/immich` on
Black’s internal disk. The library lives at `/data/LeoBackup1/immich` on the
external drive. Immich requires that drive to be mounted before startup, and
File Browser masks the library directory.

## Secrets

Create `/etc/nixos/secrets/black.env` with:

```sh
BLACK_WIFI_SSID=your-ssid
BLACK_WIFI_PSK=your-wifi-password
```

Immich reads `DB_PASSWORD` and `POSTGRES_PASSWORD` from the root-owned mode
`0600` file `/etc/nixos/secrets/immich.env`. Set both variables to the same
generated value on Black before the first deployment.

Black is a Janus WireGuard VPN member. Create
`/etc/nixos/secrets/janus-wg.conf` as a root-owned, mode-`0600` `wg-quick`
configuration before activating the host configuration. Keep this file outside
the repository.

For wildcard certificate sync from Red, this host declares the public half of
`/etc/nixos/secrets/cert-sync_ed25519` for its restricted SFTP-only `cert-sync`
user:

```nix
{
  houseLeoSurf.certSyncPublicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDBI8fr4dZLJ52Bj2i4LgExkFHuLIiyeUW+UitsGuA75 cert-sync";
}
```

## Checks

```sh
systemctl status podman-docker-registry podman-reverse-proxy mount-data-drives.timer
systemctl status wg-quick-janus
ip -4 addr show dev janus
sudo wg show janus
curl -I -H 'Host: docker.house.leo.surf' http://127.0.0.1/
curl -Ik https://docker.house.leo.surf/v2/
curl -Ik https://black-files.house.leo.surf/
curl -Ik https://mnemosyne.house.leo.surf/health
curl -fsS https://photos.house.leo.surf/api/server/ping
findmnt /data
```

## Rebuild

```sh
./hacks/black.sh
```

## Central logs

Black runs a single Loki container and stores 90 days of logs under
`/var/lib/loki`. Black's nginx container serves the Loki API at
`https://black.house.leo.surf:3100`. Black, Blue and Red use LAN DNS.
vps-prod connects to `100.64.88.8:3100` over Janus and verifies Black's
hostname in the TLS certificate. The firewall limits access to those servers.

Use the same root-owned mode `0600` password file at
`/etc/nixos/secrets/loki-password` on all three NixOS hosts and
`/etc/alloy/secrets/loki-password` on vps-prod. The Basic Auth username is
`loki`. Restart Black's proxy, Red's Grafana and the collectors when rotating
the credential. Deploy Black before the other collectors.

Open Grafana Explore and select **Loki**. For example:

```logql
{host="red", container="reverse-proxy"} |= "100.64.88.7"
{host="red", container="janus"} |= "identity=100.64.88.7"
{host="vps-prod", source="nginx"}
```

Collection begins at rollout. Collector state lives under `/var/lib/alloy`.
Check failed units with `journalctl -u podman-alloy -u podman-loki` and
monitor Black's available disk space. Existing local logging policy and the
`/opt` backup schedule are independent of Loki retention.
