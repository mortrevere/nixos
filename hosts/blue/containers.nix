{
  config,
  lib,
  pkgs,
  ...
}:

let
  homeLan = import ../../modules/home-lan.nix;
  atvImage = "docker.house.leo.surf/atv:latest";
  jellyfinTranscodeTmpfsSize = "4G";
  certMount = "/etc/house.leo.surf";
  nginxErrorPages = import ../../modules/nginx-error-pages.nix;
  linksCorsProbes = import ../../modules/links-cors-probes.nix;

  redirectServer = serverName: ''
    server {
      listen 80;
      server_name ${serverName};
      return 301 https://$host$request_uri;
    }
  '';

  proxyHeaders = ''
    proxy_http_version 1.1;
    proxy_set_header Host $host;
    proxy_set_header X-Forwarded-Host $host;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto https;
    proxy_set_header X-Forwarded-Port 443;
    proxy_read_timeout 300s;
    proxy_buffering off;
  '';

  upgradeHeaders = ''
    proxy_set_header Upgrade $http_upgrade;
    proxy_set_header Connection $connection_upgrade;
  '';

  noCacheHeaders = ''
    ${linksCorsProbes.headers}
    add_header Cache-Control "no-store, no-cache, must-revalidate, proxy-revalidate, max-age=0" always;
    add_header Pragma "no-cache" always;
    add_header Expires "0" always;
  '';

  janusAuthRequestLocation = ''
    location = /_janus_validate {
      internal;
      proxy_pass https://janus.house.leo.surf/auth/validate?app_name=$host&identity=$remote_addr;
      proxy_pass_request_body off;
      proxy_set_header Content-Length "";
      proxy_set_header Host janus.house.leo.surf;
      proxy_ssl_server_name on;
    }
  '';

  vpnProtectedLocation = proxyConfig: ''
    location / {
      error_page 418 = @janus_auth;
      if ($janus_vpn_client) {
        return 418;
      }
      ${proxyConfig}
    }

    location @janus_auth {
      internal;
      recursive_error_pages on;
      error_page 403 = @house_error_403;
      auth_request /_janus_validate;
      ${proxyConfig}
    }

    ${janusAuthRequestLocation}
  '';

  reverseProxyNginxConf = pkgs.writeText "reverse-proxy-nginx.conf" ''
    events {}

    http {
      include /etc/nginx/mime.types;
      default_type application/octet-stream;
      access_log off;
      resolver 127.0.0.1 ipv6=off valid=30s;
      ${linksCorsProbes.headers}
      ${linksCorsProbes.methodMap}
      ${linksCorsProbes.hideUpstreamHeaders}

      map $http_upgrade $connection_upgrade {
        default upgrade;
        "" close;
      }

      geo $janus_vpn_client {
        default 0;
        ${homeLan.vpnClientCidr} 1;
      }

      server {
        listen 80 default_server;
        server_name _;
        ${nginxErrorPages.serverSnippet}
        return 404;
      }

      ${redirectServer "transmission.house.leo.surf"}
      ${redirectServer "cinema.house.leo.surf"}
      ${redirectServer "blue-files.house.leo.surf"}
      ${redirectServer "atv.house.leo.surf"}
      ${redirectServer "photos.house.leo.surf"}

      server {
        listen 443 ssl;
        server_name photos.house.leo.surf;
        ssl_certificate ${certMount}/fullchain.pem;
        ssl_certificate_key ${certMount}/privkey.pem;
        ${nginxErrorPages.serverSnippet}
        client_max_body_size 0;
        proxy_request_buffering off;

        ${vpnProtectedLocation ''
          proxy_pass http://127.0.0.1:2283;
          ${linksCorsProbes.proxyMethod}
          proxy_http_version 1.1;
          proxy_set_header Host $host;
          proxy_set_header X-Real-IP $remote_addr;
          proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
          proxy_set_header X-Forwarded-Proto $scheme;
          proxy_buffering off;
          proxy_read_timeout 600s;
          proxy_send_timeout 600s;
          ${upgradeHeaders}
        ''}
      }

      server {
        listen 443 ssl default_server;
        server_name _;
        ssl_certificate ${certMount}/fullchain.pem;
        ssl_certificate_key ${certMount}/privkey.pem;
        ${nginxErrorPages.serverSnippet}
        return 404;
      }

      server {
        listen 443 ssl;
        server_name transmission.house.leo.surf;
        ssl_certificate ${certMount}/fullchain.pem;
        ssl_certificate_key ${certMount}/privkey.pem;
        ${nginxErrorPages.serverSnippet}

        ${vpnProtectedLocation ''
          proxy_pass http://127.0.0.1:9091;
          ${linksCorsProbes.proxyMethod}
          ${proxyHeaders}
          ${upgradeHeaders}
        ''}
      }

      server {
        listen 443 ssl;
        server_name cinema.house.leo.surf;
        ssl_certificate ${certMount}/fullchain.pem;
        ssl_certificate_key ${certMount}/privkey.pem;
        ${nginxErrorPages.serverSnippet}

        ${vpnProtectedLocation ''
          proxy_pass http://127.0.0.1:8096;
          ${linksCorsProbes.proxyMethod}
          ${proxyHeaders}
          proxy_set_header X-Real-IP $remote_addr;
          ${upgradeHeaders}
        ''}
      }

      server {
        listen 443 ssl;
        server_name blue-files.house.leo.surf;
        ssl_certificate ${certMount}/fullchain.pem;
        ssl_certificate_key ${certMount}/privkey.pem;
        ${nginxErrorPages.serverSnippet}
        client_max_body_size 0;

        ${vpnProtectedLocation ''
          proxy_pass http://127.0.0.1:8089;
          ${linksCorsProbes.proxyMethod}
          ${proxyHeaders}
        ''}
      }

      server {
        listen 443 ssl;
        server_name atv.house.leo.surf;
        ssl_certificate ${certMount}/fullchain.pem;
        ssl_certificate_key ${certMount}/privkey.pem;
        ${nginxErrorPages.serverSnippet}

        ${vpnProtectedLocation ''
          proxy_pass http://127.0.0.1:8090;
          ${linksCorsProbes.proxyMethod}
          ${proxyHeaders}
          ${upgradeHeaders}
          ${noCacheHeaders}
        ''}
      }
    }
  '';

  jellyfinElegantFinCss = ''
    @import url("https://cdn.jsdelivr.net/gh/lscambo13/ElegantFin@main/Theme/ElegantFin-jellyfin-theme-build-latest-minified.css");
  '';

  jellyfinBranding = pkgs.writeText "jellyfin-branding.xml" ''
    <?xml version="1.0" encoding="utf-8"?>
    <BrandingOptions xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema">
      <LoginDisclaimer />
      <CustomCss>${jellyfinElegantFinCss}</CustomCss>
      <SplashscreenEnabled>false</SplashscreenEnabled>
    </BrandingOptions>
  '';

  jellyfinBootstrap = pkgs.writeShellScript "jellyfin-bootstrap" ''
    set -euo pipefail

    system_xml=/opt/jellyfin/config/system.xml
    if [ -f "$system_xml" ] && ${pkgs.gnugrep}/bin/grep -q '<IsStartupWizardCompleted>true</IsStartupWizardCompleted>' "$system_xml"; then
      exit 0
    fi

    if [ -z "''${JELLYFIN_ADMIN_USER:-}" ] || [ -z "''${JELLYFIN_ADMIN_PASSWORD:-}" ]; then
      echo "JELLYFIN_ADMIN_USER and JELLYFIN_ADMIN_PASSWORD must be set"
      exit 1
    fi

    base_url=http://127.0.0.1:8096

    startup_complete=false
    for _ in $(${pkgs.coreutils}/bin/seq 1 60); do
      info="$(${pkgs.curl}/bin/curl --fail --silent "$base_url/System/Info/Public" 2>/dev/null || true)"
      if [ -n "$info" ]; then
        startup_complete="$(printf '%s' "$info" | ${pkgs.jq}/bin/jq -r '.StartupWizardCompleted')"
        break
      fi
      ${pkgs.coreutils}/bin/sleep 2
    done

    if [ "$startup_complete" = true ]; then
      exit 0
    fi

    config_json=
    for _ in $(${pkgs.coreutils}/bin/seq 1 60); do
      config_json="$(${pkgs.curl}/bin/curl --fail --silent "$base_url/Startup/Configuration" 2>/dev/null || true)"
      if [ -n "$config_json" ]; then
        break
      fi
      ${pkgs.coreutils}/bin/sleep 2
    done

    ${pkgs.curl}/bin/curl --fail --silent --show-error \
      --header 'Content-Type: application/json' \
      --data "$(printf '%s' "$config_json" | ${pkgs.jq}/bin/jq '.ServerName = "blue" | .UICulture = "fr-FR" | .MetadataCountryCode = "FR" | .PreferredMetadataLanguage = "fr"')" \
      "$base_url/Startup/Configuration" >/dev/null

    ${pkgs.curl}/bin/curl --fail --silent --show-error \
      --header 'Content-Type: application/json' \
      --data "$(${pkgs.jq}/bin/jq -n --arg name "$JELLYFIN_ADMIN_USER" --arg password "$JELLYFIN_ADMIN_PASSWORD" '{Name: $name, Password: $password}')" \
      "$base_url/Startup/User" >/dev/null

    ${pkgs.curl}/bin/curl --fail --silent --show-error \
      --header 'Content-Type: application/json' \
      --data '{"EnableRemoteAccess":true}' \
      "$base_url/Startup/RemoteAccess" >/dev/null

    ${pkgs.curl}/bin/curl --fail --silent --show-error \
      --request POST \
      "$base_url/Startup/Complete" >/dev/null
  '';

  transmissionWatcher = pkgs.writeShellApplication {
    name = "transmission-complete-watcher";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.findutils
      pkgs.jq
    ];
    text = ''
      watch_dir=/opt/transmission/downloads/complete
      state_file=/tmp/transmission-watcher

      current="$(mktemp "$state_file.current.XXXXXX")"
      trap 'rm -f "$current"' EXIT

      if [ -d "$watch_dir" ]; then
        find "$watch_dir" -mindepth 1 -printf '%P\n' |
          sort > "$current"
      else
        : > "$current"
      fi

      if [ ! -e "$state_file" ]; then
        install -m 0644 "$current" "$state_file"
        exit 0
      fi

      new_paths="$(
        comm -13 "$state_file" "$current" |
          jq -R . |
          jq -s .
      )"

      install -m 0644 "$current" "$state_file"

      if [ "$new_paths" = "[]" ]; then
        exit 0
      fi

      attr="$(jq -cn --argjson files "$new_paths" '{files: $files}')"
      ${config.homeServer.irisNotify.package}/bin/iris-notify \
        -t transmission \
        -a "$attr" \
        "completed downloads changed"
    '';
  };
in
{
  virtualisation.oci-containers.backend = "podman";

  homeServer.irisNotify.serviceNames = [
    "podman-atv"
    "podman-transmission"
    "podman-jellyfin"
    "podman-filebrowser"
    "jellyfin-bootstrap"
  ];

  systemd.tmpfiles.rules = [
    "d /opt/transmission 0755 root root -"
    "d /opt/transmission/config 0755 1000 100 -"
    "d /opt/transmission/downloads 0755 1000 100 -"
    "d /opt/transmission/watch 0755 1000 100 -"
    "d /opt/jellyfin 0755 root root -"
    "d /opt/jellyfin/config 0755 1000 100 -"
    "d /opt/jellyfin/transcodes 0770 1000 100 -"
    "C+ /opt/jellyfin/config/branding.xml 0644 1000 100 - ${jellyfinBranding}"
    "d /opt/atv 0755 root root -"
    "d /opt/atv/certs 0750 root root -"
    "d /opt/others 0755 root root -"
    "d /opt/filebrowser 0755 root root -"
    "d /opt/filebrowser/config 0750 1000 100 -"
    "d /opt/filebrowser/database 0750 1000 100 -"
    "L+ /opt/jellyfin/media - - - - /opt/transmission/downloads"
  ];

  fileSystems."/opt/jellyfin/transcodes" = {
    device = "tmpfs";
    fsType = "tmpfs";
    options = [
      "rw"
      "nosuid"
      "nodev"
      "noatime"
      "mode=0770"
      "uid=1000"
      "gid=100"
      "size=${jellyfinTranscodeTmpfsSize}"
    ];
  };

  homeServer.reverseProxy = {
    nginxConfig = reverseProxyNginxConf;
    after = [
      "podman-atv.service"
      "podman-transmission.service"
      "podman-jellyfin.service"
      "podman-filebrowser.service"
    ];
    wants = [
      "podman-atv.service"
      "podman-transmission.service"
      "podman-jellyfin.service"
      "podman-filebrowser.service"
    ];
  };

  virtualisation.oci-containers.containers = {
    atv = {
      image = atvImage;
      environment = {
        HOST = "127.0.0.1";
        PORT = "8090";
        CIDR = "10.0.0.0/24";
        CERT_DIR = "/opt/atv/certs";
        CLIENT_NAME = "ATV";
        API_BASE_URL = "https://atv.house.leo.surf";
      };
      volumes = [
        "/opt/atv:/opt/atv"
      ];
      extraOptions = [
        "--network=host"
      ];
    };

    transmission = {
      image = "lscr.io/linuxserver/transmission:4.0.6";
      environment = {
        PUID = "1000";
        PGID = "100";
        TZ = "Europe/Paris";
      };
      volumes = [
        "/opt/transmission/config:/config"
        "/opt/transmission/downloads:/downloads"
        "/opt/transmission/watch:/watch"
      ];
      extraOptions = [
        "--publish=127.0.0.1:9091:9091"
        "--publish=51413:51413"
        "--publish=51413:51413/udp"
      ];
    };

    jellyfin = {
      image = "lscr.io/linuxserver/jellyfin:10.11.11ubu2404-ls41";
      environment = {
        PUID = "1000";
        PGID = "100";
        TZ = "Europe/Paris";
        JELLYFIN_PublishedServerUrl = "https://cinema.house.leo.surf";
      };
      volumes = [
        "/opt/jellyfin/config:/config"
        "/opt/jellyfin/transcodes:/config/transcodes"
        "/opt/jellyfin/transcodes:/config/cache/transcodes"
        "/opt/jellyfin/media:/data/media:ro"
        "/opt/others:/data/others:ro"
        "/data/Extreme_SSD/archives/films:/media/extreme-ssd-films:ro"
        "/data/Extreme_SSD/archives/series:/media/extreme-ssd-series:ro"
      ];
      extraOptions = [
        "--publish=127.0.0.1:8096:8096"
        "--device=/dev/dri:/dev/dri"
      ];
    };

    filebrowser = {
      image = "docker.io/filebrowser/filebrowser:latest";
      cmd = [
        "--address=0.0.0.0"
        "--port=8080"
        "--root=/srv"
        "--database=/database/filebrowser.db"
        "--config=/config/settings.json"
        "--noauth"
      ];
      volumes = [
        "/data:/srv"
        "/opt:/srv/opt"
        "/opt/filebrowser/config:/config"
        "/opt/filebrowser/database:/database"
      ];
      extraOptions = [
        "--no-healthcheck"
        "--publish=127.0.0.1:8089:8080"
      ];
    };

  };

  systemd.services = {
    podman-jellyfin = {
      after = [ "mount-data-drives.service" ];
      wants = [ "mount-data-drives.service" ];
    };

    podman-filebrowser = {
      after = [ "mount-data-drives.service" ];
      wants = [ "mount-data-drives.service" ];
    };
  };

  environment.systemPackages = with pkgs; [
    podman-compose
    transmissionWatcher
  ];

  services.cron = {
    enable = true;
    systemCronJobs = [
      "*/5 * * * * root ${transmissionWatcher}/bin/transmission-complete-watcher"
    ];
  };

  system.activationScripts.restartBlueContainers.text = ''
    if [ "''${NIXOS_ACTION:-}" = switch ] && [ -d /run/systemd/system ]; then
      for service in atv transmission jellyfin filebrowser; do
        if ${pkgs.systemd}/bin/systemctl --quiet is-active "podman-$service.service"; then
          ${pkgs.systemd}/bin/systemctl restart "podman-$service.service"
        fi
      done
    fi
  '';

  systemd.services.jellyfin-bootstrap = {
    description = "Bootstrap Jellyfin admin user";
    after = [ "podman-jellyfin.service" ];
    wants = [ "podman-jellyfin.service" ];
    wantedBy = [ "multi-user.target" ];
    unitConfig.ConditionPathExists = "/etc/nixos/secrets/blue.env";
    serviceConfig = {
      Type = "oneshot";
      EnvironmentFile = "/etc/nixos/secrets/blue.env";
      ExecStart = jellyfinBootstrap;
      TimeoutStartSec = "30s";
    };
  };

  systemd.services.podman-atv = {
    after = [
      "network-online.target"
      "podman-coredns.service"
    ];
    wants = [
      "network-online.target"
      "podman-coredns.service"
    ];
    preStart = lib.mkBefore ''
      ${pkgs.podman}/bin/podman rmi -f ${atvImage} 2>/dev/null || true
      ${pkgs.podman}/bin/podman pull ${atvImage}
    '';
  };
}
