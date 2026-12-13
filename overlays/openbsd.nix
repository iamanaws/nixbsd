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
  freebsd =
    if prev.stdenv.hostPlatform.isLinux then
      prev.freebsd.overrideScope (
        _: freebsdPrev: {
          # FreeBSD 15 makefs emits UFS1 images that OpenBSD 7.9 cannot remount
          # read-write. FreeBSD 14.2 is the newest packaged compatible release.
          makefs = (prev.freebsd.override { branch = "release/14.2.0"; }).makefs;
          # TODO(nixpkgs): upstream an explicit OpenBSD disklabel mode.
          mkimg = freebsdPrev.mkimg.overrideAttrs (old: {
            postPatch = (old.postPatch or "") + ''
              substituteInPlace "$BSDSRCDIR/usr.bin/mkimg/bsd.c" \
                --replace-fail \
                  'le32enc(&d->d_magic, BSD_MAGIC);' \
                  $'le32enc(&d->d_magic, BSD_MAGIC);\n\tle32enc(&d->d_type, DTYPE_SCSI);\n\t/* OpenBSD 7.9 only accepts v1 disklabels. */\n\tle32enc(&d->d_spare[0], 1U << 16);' \
                --replace-fail \
                  'le32enc(&dp->p_offset, part->block);' \
                  'le32enc(&dp->p_offset, part->block + relocation);'
              substituteInPlace "$BSDSRCDIR/usr.bin/mkimg/mkimg.c" \
                --replace-fail \
                  'uint32_t active_partition = 0;' \
                  $'uint32_t active_partition = 0;\nint32_t relocation = 0;' \
                --replace-fail \
                  $'\tfprintf(stderr, "\\t-s <scheme>\\n");' \
                  $'\tfprintf(stderr, "\\t-s <scheme>\\n");\n\tfprintf(stderr, "\\t-r <relocation>\\n");' \
                --replace-fail \
                  '"a:b:c:C:f:o:p:s:t:vyH:P:S:T:"' \
                  '"a:b:c:C:f:o:p:s:t:vyH:P:S:T:r:"' \
                --replace-fail \
                  $'\t\tcase LONGOPT_FORMATS:' \
                  $'\t\tcase \'r\':\n\t\t\trelocation = atoi(optarg);\n\t\t\tbreak;\n\t\tcase LONGOPT_FORMATS:'
              substituteInPlace "$BSDSRCDIR/usr.bin/mkimg/mkimg.h" \
                --replace-fail \
                  'extern uint32_t active_partition;' \
                  $'extern uint32_t active_partition;\nextern int32_t relocation;'
              substituteInPlace "$BSDSRCDIR/usr.bin/mkimg/scheme.h" \
                --replace-fail $'\tALIAS_NTFS,' \
                  $'\tALIAS_NTFS,\n\tALIAS_OPENBSD_DATA,'
              substituteInPlace "$BSDSRCDIR/usr.bin/mkimg/scheme.c" \
                --replace-fail $'\t{ "ntfs", ALIAS_NTFS },' \
                  $'\t{ "ntfs", ALIAS_NTFS },\n\t{ "openbsd-data", ALIAS_OPENBSD_DATA },'
              substituteInPlace "$BSDSRCDIR/usr.bin/mkimg/gpt.c" \
                --replace-fail \
                  'static mkimg_uuid_t gpt_uuid_mbr = GPT_ENT_TYPE_MBR;' \
                  $'static mkimg_uuid_t gpt_uuid_mbr = GPT_ENT_TYPE_MBR;\nstatic mkimg_uuid_t gpt_uuid_openbsd_data = GPT_ENT_TYPE_OPENBSD_DATA;' \
                --replace-fail \
                  $'    {\tALIAS_MBR, ALIAS_PTR2TYPE(&gpt_uuid_mbr) },' \
                  $'    {\tALIAS_MBR, ALIAS_PTR2TYPE(&gpt_uuid_mbr) },\n    {\tALIAS_OPENBSD_DATA, ALIAS_PTR2TYPE(&gpt_uuid_openbsd_data) },'
            '';
          });
        }
      )
    else
      prev.freebsd;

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

  nix =
    if prev.stdenv.hostPlatform.isOpenBSD then
      (prev.nix.overrideScope (
        _nixFinal: nixPrev: {
          nix-store = (nixPrev.nix-store.override { withAWS = false; }).overrideAttrs (old: {
            patches = (old.patches or [ ]) ++ [
              ./nix-openbsd-builder-pty.patch
              ./nix-openbsd-build-users.patch
            ];
          });
          nix-main = nixPrev.nix-main.overrideAttrs (old: {
            patches = (old.patches or [ ]) ++ [ ./nix-openbsd-atfork.patch ];
          });
          nix-util = nixPrev.nix-util.overrideAttrs (old: {
            postPatch = (old.postPatch or "") + ''
              # OpenBSD counts anonymous mappings against the data limit.
              substituteInPlace bump-memory-resource.cc \
                --replace-fail 'getrlimit(RLIMIT_AS,' 'getrlimit(RLIMIT_DATA,'
              substituteInPlace terminal.cc \
                --replace-fail '#  ifdef __APPLE__' \
                  '#  if defined(__APPLE__) || defined(__OpenBSD__)'
            '';
          });
          # With mimalloc, even nix --version aborts on exit on OpenBSD 8.0.
          nix-cli = (nixPrev.nix-cli.override { withMimalloc = false; }).overrideAttrs (old: {
            env = (old.env or { }) // {
              NIX_CFLAGS_COMPILE_x86_64_unknown_openbsd =
                (old.env.NIX_CFLAGS_COMPILE_x86_64_unknown_openbsd or "")
                + " -DBOOST_STACKTRACE_GNU_SOURCE_NOT_REQUIRED";
            };
          });
        }
      ))
    else
      prev.nix;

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

  openbsd = prev.openbsd.overrideScope (
    openbsdFinal: openbsdPrev: {
      su = openbsdPrev.su.overrideAttrs (old: {
        postPatch = (old.postPatch or "") + ''
          # Check wheel membership by name: NixBSD reserves gid 0 for root.
          substituteInPlace "$BSDSRCDIR/usr.bin/su/su.c" \
            --replace-fail 'getgrgid(0)' 'getgrnam("wheel")'
          # The auth helper symlinks into /run/wrappers, outside the unveiled directory.
          substituteInPlace "$BSDSRCDIR/usr.bin/su/su.c" \
            --replace-fail \
              'auth_verify(as, style, NULL, lc->lc_class, (char *)NULL);' \
              'if (unveil(_PATH_AUTHPROGDIR "/login_passwd", "x") == -1)
                   err(1, "unveil login_passwd");
               auth_verify(as, style, NULL, lc->lc_class, (char *)NULL);'
        '';
      });

      rc = openbsdPrev.rc.overrideAttrs (old: {
        # NixBSD runtime integration.
        postPatch = (old.postPatch or "") + ''
          substituteInPlace "$BSDSRCDIR/etc/rc" \
            --replace-fail 'stat -f ' '${openbsdFinal.stat}/bin/stat -f ' \
            --replace-fail 'stat -qf %Hr,%Lr' '${openbsdFinal.stat}/bin/stat -qf %Hr,%Lr' \
            --replace-fail 'proto icmp6' 'proto 58' \
            --replace-fail 'proto carp' 'proto 112'
          substituteInPlace "$BSDSRCDIR/etc/rc.d/rc.subr" \
            --replace-fail \
              'local _rcexec="su -fl -c ''${daemon_class} -s /bin/sh ''${daemon_user} -c"' \
              'local _rcexec="${openbsdFinal.su}/bin/su -fl -c ''${daemon_class} -s ${final.runtimeShell} ''${daemon_user} -c"' \
            --replace-fail '"''${_set_monitor}; \' \
              '"''${_set_monitor}; ''${nixbsd_environment:-:}; \' \
            --replace-fail '"$(id -R)"' '"$(${openbsdFinal.id}/bin/id -R)"' \
            --replace-fail '"$(id -u)"' '"$(${openbsdFinal.id}/bin/id -u)"'
        '';
      });

      sys = openbsdPrev.sys.overrideAttrs (old: {
        # Keep TMPFS enabled for NixBSD's /run/wrappers.
        postPatch = (old.postPatch or "") + ''
          substituteInPlace "$BSDSRCDIR/sys/conf/GENERIC" \
            --replace-fail '#option		TMPFS' 'option		TMPFS'
        '';
      });
    }
  );
}
