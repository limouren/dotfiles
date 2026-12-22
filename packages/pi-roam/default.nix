{
  lib,
  stdenv,
  fetchurl,
  patchelf,
}:

let
  release = lib.importJSON ./hashes.json;
  fetchPiece =
    { file, sha256, ... }:
    fetchurl {
      url = "https://dl.earendil.com/pi-roam/stable/files/${file}";
      inherit sha256;
    };
  pieces = release.pieces;
in
stdenv.mkDerivation {
  pname = "pi-roam";
  version = release.build;

  nativeBuildInputs = [ patchelf ];
  dontUnpack = true;
  # Roam copies the pi-env binaries to SSH hosts. Keep their original runtimes.
  dontFixup = true;

  installPhase = ''
    runHook preInstall

    build=$out/libexec/pi-roam
    mkdir -p "$build"/{node,pi-env} "$out/bin"
    tar -xzf ${fetchPiece pieces.pi-roam} -C "$build"
    tar -xzf ${fetchPiece pieces.node.linux-x64} -C "$build/node"
    ${lib.concatMapStringsSep "\n" (piece: ''
      tar -xzf ${fetchPiece piece} -C "$build/pi-env"
    '') (lib.attrValues pieces.piEnv)}

    patchelf --set-interpreter "${stdenv.cc.bintools.dynamicLinker}" \
      --set-rpath '$ORIGIN/../lib:${lib.makeLibraryPath [ stdenv.cc.cc.lib ]}' \
      "$build/node/bin/node"
    patchShebangs "$build/bin/pi-roam"
    ln -s "$build/bin/pi-roam" "$out/bin/pi-roam"

    runHook postInstall
  '';

  meta = {
    description = "Pi Roam server";
    homepage = "https://pi.dev/roam";
    mainProgram = "pi-roam";
    platforms = [ "x86_64-linux" ];
  };
}
