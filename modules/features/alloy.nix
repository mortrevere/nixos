{ hostname, pkgs, ... }:

let
  homeLan = import ../home-lan.nix;
  configFile = pkgs.writeText "config.alloy" ''
    loki.relabel "journal" {
      forward_to = []
      rule {
        source_labels = ["__journal__systemd_unit"]
        target_label  = "unit"
      }
      rule {
        source_labels = ["__journal_container_name"]
        target_label  = "container"
      }
      rule {
        source_labels = ["__journal_syslog_identifier"]
        target_label  = "identifier"
      }
    }

    loki.source.journal "host" {
      labels        = { host = "${hostname}", source = "journal" }
      max_age       = "168h"
      relabel_rules = loki.relabel.journal.rules
      forward_to    = [loki.relabel.exclude_loki.receiver]
    }

    loki.relabel "exclude_loki" {
      forward_to = [loki.write.black.receiver]
      rule {
        action        = "drop"
        source_labels = ["container"]
        regex         = "loki"
      }
      rule {
        action        = "drop"
        source_labels = ["unit"]
        regex         = "podman-loki[.]service"
      }
    }

    loki.write "black" {
      endpoint {
        url = "https://black.${homeLan.domain}:3100/loki/api/v1/push"
        basic_auth {
          username      = "loki"
          password_file = "/run/secrets/loki-password"
        }
      }
    }
  '';
in
{
  homeServer.irisNotify.serviceNames = [ "podman-alloy" ];

  systemd.tmpfiles.rules = [ "d /var/lib/alloy 0700 root root -" ];

  virtualisation.oci-containers.containers.alloy = {
    image = "docker.io/grafana/alloy:v1.16.1@sha256:41e0ad9b7c74cdc0a01ca8ce10f8d8262d49029167fd0b1d2db84a0f10468284";
    cmd = [
      "run"
      "--server.http.listen-addr=127.0.0.1:12345"
      "--storage.path=/var/lib/alloy"
      "--disable-reporting"
      "/etc/alloy/config.alloy"
    ];
    volumes = [
      "${configFile}:/etc/alloy/config.alloy:ro"
      "/etc/machine-id:/etc/machine-id:ro"
      "/var/log/journal:/var/log/journal:ro"
      "/run/log/journal:/run/log/journal:ro"
      "/var/lib/alloy:/var/lib/alloy"
      "/etc/nixos/secrets/loki-password:/run/secrets/loki-password:ro"
    ];
    extraOptions = [
      "--network=host"
      "--user=0:0"
    ];
  };

  systemd.services.podman-alloy.preStart = ''
    test -s /etc/nixos/secrets/loki-password
    mkdir -p /run/log/journal
    # Initialize once at the journal tail, then let Alloy manage its cursor.
    seed=/var/lib/alloy/loki.source.journal.host/positions.yml
    if [ ! -s "$seed" ]; then
      cursor="$("${pkgs.systemd}/bin/journalctl" -n 1 --show-cursor -o cat --quiet --no-pager | sed -n 's/^-- cursor: //p')"
      test -n "$cursor"
      umask 077
      mkdir -p "$(dirname "$seed")"
      printf 'positions:\n  ? {path: cursor-loki.source.journal.host, labels: ""}\n  : "%s"\n' "$cursor" > "$seed.tmp"
      mv "$seed.tmp" "$seed"
    fi
  '';
}
