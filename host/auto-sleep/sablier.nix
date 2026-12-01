{ buildGo127Module, fetchurl, unzip }:
buildGo127Module rec {
  pname = "sablier";
  version = "1.21.1";
  src = fetchurl {
    url = "https://proxy.golang.org/github.com/sablierapp/sablier/@v/v${version}.zip";
    hash = "sha256-bdLbUepCks3i7ENfC3yYU2cGFD9AhyDmynFqY2v78ks=";
  };
  nativeBuildInputs = [ unzip ];
  sourceRoot = "github.com/sablierapp/sablier@v${version}";
  vendorHash = "sha256-OFeFoecLve/widj1xjFvrJNbI+HMgKhp/VqSjVnTgFk=";
  subPackages = [ "cmd/sablier" ];
  env.CGO_ENABLED = "0";
  ldflags = [
    "-s"
    "-w"
  ];
  doCheck = false;
}
