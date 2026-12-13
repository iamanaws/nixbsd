final: prev:
let
  # Add unversioned .so names so linker and configure probes find OpenBSD libraries.
  linkerName = output: name: ''
    libraries=("${output}/lib/${name}.so."*)
    (( ''${#libraries[@]} == 1 ))
    ln -sfn "''${libraries[0]##*/}" "${output}/lib/${name}.so"
  '';
  withLinkerName =
    package: name:
    if prev.stdenv.hostPlatform.isOpenBSD then
      package.overrideAttrs (old: {
        postInstall = (old.postInstall or "") + "\n" + linkerName "$out" name;
      })
    else
      package;

in
{
  # TODO(nixpkgs): validate and upstream the remaining cross-build fixes.
  bzip2 = withLinkerName prev.bzip2 "libbz2";
  expat = withLinkerName prev.expat "libexpat";
  libedit = withLinkerName prev.libedit "libedit";
  libunistring = withLinkerName prev.libunistring "libunistring";
  xz = withLinkerName prev.xz "liblzma";

  # The uptime example and gawk need u_int from OpenBSD's sys/time.h.
  cmocka =
    if prev.stdenv.hostPlatform.isOpenBSD then
      prev.cmocka.overrideAttrs { env.NIX_CFLAGS_COMPILE = "-D_BSD_SOURCE"; }
    else
      prev.cmocka;

  curl =
    if prev.stdenv.hostPlatform.isOpenBSD then
      (prev.curl.override {
        gssSupport = false;
        http3Support = false;
      }).overrideAttrs
        (old: {
          # libidn2 is static and requires libunistring at link time.
          buildInputs = (old.buildInputs or [ ]) ++ [ final.libunistring ];
          env = old.env // {
            LIBS = "-lunistring";
          };
          postInstall = (old.postInstall or "") + linkerName "$out" "libcurl";
        })
    else
      prev.curl;

  gawk =
    if prev.stdenv.hostPlatform.isOpenBSD then
      prev.gawk.overrideAttrs (old: {
        env = (old.env or { }) // {
          NIX_CFLAGS_COMPILE_x86_64_unknown_openbsd =
            (old.env.NIX_CFLAGS_COMPILE_x86_64_unknown_openbsd or "") + " -D_BSD_SOURCE";
        };
      })
    else
      prev.gawk;

  # Rust's cross std cannot link libc++abi or compiler_rt on OpenBSD.
  gitMinimal =
    if prev.stdenv.hostPlatform.isOpenBSD && !prev.stdenv.buildPlatform.isOpenBSD then
      prev.gitMinimal.override { rustSupport = false; }
    else
      prev.gitMinimal;

  gettext =
    if prev.stdenv.hostPlatform.isOpenBSD then
      prev.gettext.overrideAttrs (old: {
        preInstall = (old.preInstall or "") + ''
          intlLibraries=(gettext-runtime/intl/.libs/libintl.so.*)
          textstyleLibraries=(libtextstyle/lib/.libs/libtextstyle.so.*)
          gettextlibLibraries=(gettext-tools/gnulib-lib/.libs/libgettextlib-*.so)
          gettextsrcLibraries=(gettext-tools/src/.libs/libgettextsrc-*.so)
          (( ''${#intlLibraries[@]} == 1 ))
          (( ''${#textstyleLibraries[@]} == 1 ))
          (( ''${#gettextlibLibraries[@]} == 1 ))
          (( ''${#gettextsrcLibraries[@]} == 1 ))
          mkdir -p "$out/lib"
          ln -s "$PWD/''${intlLibraries[0]}" "$out/lib/libintl.so"
          ln -s "$PWD/''${textstyleLibraries[0]}" "$out/lib/libtextstyle.so"
          ln -s "$PWD/''${gettextlibLibraries[0]}" "$out/lib/libgettextlib.so"
          ln -s "$PWD/''${gettextsrcLibraries[0]}" "$out/lib/libgettextsrc.so"
        '';
        postInstall = (old.postInstall or "") + ''
          pushd "$out/lib"
          for library in intl textstyle gettextlib gettextsrc; do
            rm "lib$library.so"
            versionedLibraries=("lib$library"*.so*)
            (( ''${#versionedLibraries[@]} == 1 ))
            ln -sfn "''${versionedLibraries[0]}" "lib$library.so"
          done
          popd
        '';
      })
    else
      prev.gettext;

  boehmgc =
    if prev.stdenv.hostPlatform.isOpenBSD then
      prev.boehmgc.overrideAttrs (old: {
        preInstall = (old.preInstall or "") + ''
          gcLibraries=(.libs/libgc.so.*)
          (( ''${#gcLibraries[@]} == 1 ))
          ln -s "''${gcLibraries[0]##*/}" .libs/libgc.so
          mkdir -p "$out/lib"
          ln -s "$PWD/''${gcLibraries[0]}" "$out/lib/libgc.so"
        '';
        postInstall = (old.postInstall or "") + ''
          pushd "$out/lib"
          for library in gc gccpp gctba cord; do
            versionedLibraries=("lib$library.so."*)
            (( ''${#versionedLibraries[@]} == 1 ))
            ln -sfn "''${versionedLibraries[0]}" "lib$library.so"
          done
          popd
        '';
      })
    else
      prev.boehmgc;

  libiconv =
    if prev.stdenv.hostPlatform.isOpenBSD then
      prev.libiconv.overrideAttrs (old: {
        postInstall = (old.postInstall or "") + ''
          pushd "$out/lib"
          iconvLibraries=(libiconv.so.*)
          charsetLibraries=(libcharset.so.*)
          (( ''${#iconvLibraries[@]} == 1 ))
          (( ''${#charsetLibraries[@]} == 1 ))
          ln -s "''${iconvLibraries[0]}" libiconv.so
          ln -s "''${charsetLibraries[0]}" libcharset.so
          popd
        '';
      })
    else
      prev.libiconv;

  libarchive =
    if prev.stdenv.hostPlatform.isOpenBSD then
      prev.libarchive.overrideAttrs (old: {
        buildInputs = (old.buildInputs or [ ]) ++ [ final.libiconv ];
        postInstall = (old.postInstall or "") + linkerName "$lib" "libarchive";
      })
    else
      prev.libarchive;

  libxml2 =
    if prev.stdenv.hostPlatform.isOpenBSD then
      prev.libxml2.overrideAttrs (old: {
        buildInputs = (old.buildInputs or [ ]) ++ [ final.libiconv ];
        postInstall = (old.postInstall or "") + linkerName "$out" "libxml2";
      })
    else
      prev.libxml2;

  libxslt =
    if prev.stdenv.hostPlatform.isOpenBSD then
      prev.libxslt.overrideAttrs (old: {
        preInstall = (old.preInstall or "") + ''
          xsltLibraries=(libxslt/.libs/libxslt.so.*)
          (( ''${#xsltLibraries[@]} == 1 ))
          mkdir -p "$out/lib"
          ln -s "$PWD/''${xsltLibraries[0]}" "$out/lib/libxslt.so"
        '';
        postInstall = (old.postInstall or "") + ''
          pushd "$out/lib"
          for library in xslt exslt; do
            versionedLibraries=("lib$library.so."*)
            (( ''${#versionedLibraries[@]} == 1 ))
            ln -sfn "''${versionedLibraries[0]}" "lib$library.so"
          done
          popd
        '';
      })
    else
      prev.libxslt;

  oniguruma =
    if prev.stdenv.hostPlatform.isOpenBSD then
      prev.oniguruma.overrideAttrs (old: {
        postInstall = (old.postInstall or "") + linkerName "$lib" "libonig";
      })
    else
      prev.oniguruma;

  perl =
    if prev.stdenv.hostPlatform.isOpenBSD then
      let
        perl = (prev.perl.override { self = perl; }).overrideAttrs (old: {
          configureFlags = (old.configureFlags or [ ]) ++ [ "-Ud_clock_nanosleep" ];
        });
      in
      perl
    else
      prev.perl;

  perlPackages = if prev.stdenv.hostPlatform.isOpenBSD then final.perl.pkgs else prev.perlPackages;

  tcl =
    if prev.stdenv.hostPlatform.isOpenBSD then
      prev.tcl.overrideAttrs (old: {
        configureFlags = (old.configureFlags or [ ]) ++ [
          "tcl_cv_sys_version=OpenBSD-${final.openbsd.version}"
        ];
        postPatch = (old.postPatch or "") + ''
          dollar='$'
          substituteInPlace unix/tcl.m4 unix/configure \
            --replace-fail \
              "$dollar{TCL_TRIM_DOTS}.so$dollar{SHLIB_VERSION}" \
              "$dollar{TCL_TRIM_DOTS}.so"
        '';
        postInstall = ''
          make install-private-headers
          ln -s "$out/lib/libtcl86.so" "$out/lib/libtcl.so"
        '';
      })
    else
      prev.tcl;
}
