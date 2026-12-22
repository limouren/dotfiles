{
  lib,
  stdenv,
  fetchurl,
  importNpmLock,
  nodejs,
  patchelf,
}:

let
  packageLock = lib.importJSON ./package-lock.json;
  version = packageLock.packages."node_modules/@earendil-works/pi-roam".version;

  # The pinned nixpkgs has Node 26.15.0. Roam needs at least 26.15.1.
  runtime = fetchurl {
    url = "https://nodejs.org/dist/v26.15.1/node-v26.15.1-linux-x64.tar.xz";
    hash = "sha256-OC5/iklsJC/PogY9I9eQTLWwYppssFniZUjwR1EeQa4=";
  };
in
importNpmLock.buildNodeModules {
  inherit nodejs packageLock;
  package = packageLock.packages."";
  derivationArgs = {
    pname = "pi-roam";
    inherit version;
    nativeBuildInputs = [ patchelf ];
    # Roam copies the pi-env binaries to SSH hosts. Keep their original runtimes.
    dontFixup = true;

    installPhase = ''
      runHook preInstall

      mkdir -p "$out/bin" "$out/libexec"
      cp -r node_modules "$out/"
      tar -xJf ${runtime} -C "$out/libexec" --strip-components=2 --wildcards '*/bin/node'
      patchelf --set-interpreter "${stdenv.cc.bintools.dynamicLinker}" \
        --set-rpath "${lib.makeLibraryPath [ stdenv.cc.cc.lib ]}" "$out/libexec/node"

      cli="$out/node_modules/@earendil-works/pi-roam/dist/pi-roam.js"
      sed -i "1c #!$out/libexec/node" "$cli"
      ln -s "$cli" "$out/bin/pi-roam"
      "$out/bin/pi-roam" --version | grep -Fx '${version}'

      runHook postInstall
    '';

    meta = {
      description = "Pi Roam server";
      homepage = "https://pi.dev/roam";
      mainProgram = "pi-roam";
      platforms = [ "x86_64-linux" ];
    };
  };
}
