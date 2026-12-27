{
  lib,
  stdenvNoCC,
  fetchurl,
}:

let
  # Use the same agent that the Pi Roam server deploys to SSH hosts.
  lock = lib.importJSON ./pi-roam/package-lock.json;
  agent = lock.packages."node_modules/@earendil-works/pi-env";
in
stdenvNoCC.mkDerivation {
  pname = "pi-env";
  inherit (agent) version;

  src = fetchurl {
    url = agent.resolved;
    hash = agent.integrity;
  };

  dontBuild = true;
  dontStrip = true;
  installPhase = ''
    runHook preInstall
    install -Dm755 bin/pi-env-darwin-arm64/pi-env "$out/bin/pi-env"
    runHook postInstall
  '';

  meta = {
    description = "Radius machine agent for Pi Roam";
    homepage = "https://pi.dev/roam";
    license = lib.licenses.mit;
    mainProgram = "pi-env";
    platforms = [ "aarch64-darwin" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}
