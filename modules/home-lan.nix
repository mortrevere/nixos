let
  nodeNames = [
    "red"
    "blue"
    "black"
  ];

  addresses = {
    red = "10.0.0.19";
    blue = "10.0.0.30";
    black = "10.0.0.29";
  };

  applicationHosts = {
    argus = "black";
    atv = "blue";
    cinema = "blue";
    docker = "black";
    git = "red";
    grafana = "red";
    heimdall = "red";
    hyperion = "red";
    inference = "red";
    iris = "red";
    janus = "red";
    links = "red";
    mnemosyne = "black";
    nabu = "red";
    photos = "black";
    prometheus = "red";
    "black-files" = "black";
    "blue-files" = "blue";
    "red-files" = "red";
    transmission = "blue";
  };
in
{
  inherit addresses applicationHosts nodeNames;

  domain = "house.leo.surf";

  vpnClientCidr = "100.64.88.0/24";

  publicResolvers = [
    "1.1.1.2"
    "1.0.0.2"
  ];

  peerAddresses =
    hostname:
    map (name: builtins.getAttr name addresses) (builtins.filter (name: name != hostname) nodeNames);
}
