{ lib, pkgs, ... }:

let
  homeLan = import ../../modules/home-lan.nix;
  certMount = "/etc/house.leo.surf";
  nginxErrorPages = import ../../modules/nginx-error-pages.nix;
  linksCorsProbes = import ../../modules/links-cors-probes.nix;
  argusImage = "docker.house.leo.surf/argus:latest";
  mnemosyneImage = "docker.house.leo.surf/mnemosyne:latest";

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

  vpnProtectedLocation = vpnProtectedLocationFor "$janus_vpn_client";
  vpnProtectedLocationFor = requireJanus: proxyConfig: ''
    location / {
      error_page 418 = @janus_auth;
      if (${requireJanus}) {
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

      map "$remote_addr:$server_addr" $argus_agent_host {
        default "";
        "100.64.88.1:100.64.88.8" vps-prod;
      }

      map "$argus_agent_host:$request_method:$request_uri" $argus_require_janus {
        default $janus_vpn_client;
        "vps-prod:GET:/countermeasures/vps-prod" 0;
      }

      server {
        listen 80 default_server;
        server_name _;
        ${nginxErrorPages.serverSnippet}
        return 404;
      }

      server {
        listen 3100 ssl;
        server_name black.house.leo.surf;
        ssl_certificate ${certMount}/fullchain.pem;
        ssl_certificate_key ${certMount}/privkey.pem;
        auth_basic "Loki";
        auth_basic_user_file /etc/nginx/loki.htpasswd;
        client_max_body_size 10m;

        location / {
          proxy_pass http://127.0.0.1:3101;
          proxy_read_timeout 300s;
        }
      }

      ${redirectServer "argus.house.leo.surf"}
      ${redirectServer "docker.house.leo.surf"}
      ${redirectServer "black-files.house.leo.surf"}
      ${redirectServer "mnemosyne.house.leo.surf"}
      ${redirectServer "photos.house.leo.surf"}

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
        server_name docker.house.leo.surf;
        ssl_certificate ${certMount}/fullchain.pem;
        ssl_certificate_key ${certMount}/privkey.pem;
        ${nginxErrorPages.serverSnippet}
        client_max_body_size 0;

        ${vpnProtectedLocation ''
          proxy_pass http://127.0.0.1:5000;
          ${linksCorsProbes.proxyMethod}
          ${proxyHeaders}
        ''}
      }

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
        listen 443 ssl;
        server_name black-files.house.leo.surf;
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
        server_name argus.house.leo.surf;
        ssl_certificate ${certMount}/fullchain.pem;
        ssl_certificate_key ${certMount}/privkey.pem;
        ${nginxErrorPages.serverSnippet}

        location ^~ /agent/ {
          if ($argus_agent_host = "") {
            return 403;
          }
          proxy_pass http://127.0.0.1:8091;
          proxy_set_header X-Argus-Agent-Host $argus_agent_host;
          ${proxyHeaders}
        }

        ${vpnProtectedLocationFor "$argus_require_janus" ''
          proxy_pass http://127.0.0.1:8091;
          proxy_set_header X-Argus-Agent-Host "";
          ${proxyHeaders}
        ''}
      }

      server {
        listen 443 ssl;
        server_name mnemosyne.house.leo.surf;
        ssl_certificate ${certMount}/fullchain.pem;
        ssl_certificate_key ${certMount}/privkey.pem;
        ${nginxErrorPages.serverSnippet}

        ${vpnProtectedLocation ''
          proxy_pass http://127.0.0.1:8090;
          ${linksCorsProbes.proxyMethod}
          ${proxyHeaders}
        ''}
      }
    }
  '';
in
{
  virtualisation.oci-containers.backend = "podman";
  virtualisation.oci-containers.containers.reverse-proxy.volumes = [
    "/run/loki-auth/htpasswd:/etc/nginx/loki.htpasswd:ro"
  ];

  systemd.services.podman-reverse-proxy.preStart = lib.mkAfter ''
    install -d -m 0700 /run/loki-auth
    umask 077
    if [ -s /etc/nixos/secrets/loki-password ]; then
      hash="$("${pkgs.openssl}/bin/openssl" passwd -apr1 -stdin < /etc/nixos/secrets/loki-password)"
      printf 'loki:%s\n' "$hash" > /run/loki-auth/htpasswd.tmp
    else
      : > /run/loki-auth/htpasswd.tmp
    fi
    chmod 0644 /run/loki-auth/htpasswd.tmp
    mv /run/loki-auth/htpasswd.tmp /run/loki-auth/htpasswd
  '';

  homeServer.irisNotify.serviceNames = [
    "podman-argus"
    "podman-docker-registry"
    "podman-filebrowser"
    "podman-mnemosyne"
  ];

  systemd.tmpfiles.rules = [
    "d /opt/argus 0700 root root -"
    "d /opt/docker-registry 0755 root root -"
    "d /opt/filebrowser 0755 root root -"
    "d /opt/filebrowser/config 0750 1000 100 -"
    "d /opt/filebrowser/database 0750 1000 100 -"
    "d /opt/mnemosyne 0755 root root -"
  ];

  homeServer.reverseProxy = {
    nginxConfig = reverseProxyNginxConf;
    after = [
      "podman-docker-registry.service"
      "podman-filebrowser.service"
      "podman-mnemosyne.service"
    ];
    wants = [
      "podman-docker-registry.service"
      "podman-filebrowser.service"
      "podman-mnemosyne.service"
    ];
  };

  virtualisation.oci-containers.containers = {
    argus = {
      image = argusImage;
      environment = {
        HOST = "127.0.0.1";
        PORT = "8091";
        SQLITE_PATH = "/opt/argus/argus.sqlite3";
        LOKI_URL = "http://127.0.0.1:3101";
      };
      volumes = [ "/opt/argus:/opt/argus" ];
      extraOptions = [ "--network=host" ];
    };

    docker-registry = {
      image = "docker.io/library/registry:2.8";
      environment = {
        REGISTRY_HTTP_ADDR = "127.0.0.1:5000";
        REGISTRY_STORAGE_FILESYSTEM_ROOTDIRECTORY = "/var/lib/registry";
      };
      volumes = [
        "/opt/docker-registry:/var/lib/registry"
      ];
      extraOptions = [
        "--network=host"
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

    mnemosyne = {
      image = mnemosyneImage;
      environment = {
        HOST = "127.0.0.1";
        PORT = "8090";
        SQLITE_PATH = "/opt/mnemosyne/mnemosyne.sqlite3";
        SALT = "mnemosyne";
      };
      volumes = [
        "/opt/mnemosyne:/opt/mnemosyne"
      ];
      extraOptions = [
        "--network=host"
      ];
    };
  };

  systemd.services.podman-argus = {
    after = [
      "network-online.target"
      "podman-coredns.service"
      "podman-loki.service"
      "podman-reverse-proxy.service"
    ];
    wants = [
      "network-online.target"
      "podman-coredns.service"
      "podman-loki.service"
      "podman-reverse-proxy.service"
    ];
    preStart = lib.mkBefore ''
      ${pkgs.podman}/bin/podman pull ${argusImage}
    '';
  };

  systemd.services.podman-filebrowser = {
    after = [ "mount-data-drives.service" ];
    wants = [ "mount-data-drives.service" ];
  };

  systemd.services.podman-mnemosyne = {
    after = [
      "network-online.target"
      "podman-coredns.service"
    ];
    wants = [
      "network-online.target"
      "podman-coredns.service"
    ];
    preStart = lib.mkBefore ''
      ${pkgs.podman}/bin/podman rmi -f ${mnemosyneImage} 2>/dev/null || true
      ${pkgs.podman}/bin/podman pull ${mnemosyneImage}
    '';
  };
}
