# macOS privacy grants (TCC) an account's apps need to work.
#
# Nix cannot grant these: macOS takes them only from the user in System
# Settings or from device management. What Nix can do is say which ones each
# account needs and check them. List the apps in
# `dotfiles.darwin.privacyGrants` (lib/privacy-grants.nix has the ones this
# flake configures; darwin-apps.nix adds those whose cask the Brewfile lists),
# and the account gets a `privacy-grants` command that reports each grant as
# granted, denied or missing and, with `--open`, opens the Settings pane for
# each one still missing.
#
# The status comes from the system TCC database, which only a process with
# Full Disk Access can read. Without it the command still lists what the
# account needs, with the status unknown, and `--open` opens every pane.
#
# Activation runs the same check quietly: it prints only when it could read
# the database and something is missing, and never fails the switch.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.dotfiles.darwin.privacyGrants;

  # Service name -> TCC service key and System Settings pane anchor. All of
  # these live in the system database (/Library/Application Support).
  services = {
    accessibility = {
      key = "kTCCServiceAccessibility";
      pane = "Privacy_Accessibility";
      label = "Accessibility";
    };
    screen-recording = {
      key = "kTCCServiceScreenCapture";
      pane = "Privacy_ScreenCapture";
      label = "Screen Recording";
    };
    full-disk-access = {
      key = "kTCCServiceSystemPolicyAllFiles";
      pane = "Privacy_AllFiles";
      label = "Full Disk Access";
    };
    app-management = {
      key = "kTCCServiceSystemPolicyAppBundles";
      pane = "Privacy_AppBundles";
      label = "App Management";
    };
    developer-tools = {
      key = "kTCCServiceDeveloperTool";
      pane = "Privacy_DevTools";
      label = "Developer Tools";
    };
    input-monitoring = {
      key = "kTCCServiceListenEvent";
      pane = "Privacy_ListenEvent";
      label = "Input Monitoring";
    };
  };

  grantType = lib.types.submodule {
    options = {
      bundleIds = lib.mkOption {
        type = lib.types.nonEmptyListOf lib.types.str;
        description = ''
          Bundle identifiers macOS may record the grant under. Some apps
          request it from a helper: Rex's Full Disk Access is recorded for
          com.superlogical.rex.server, the process that hosts its shells.
        '';
      };
      services = lib.mkOption {
        type = lib.types.listOf (lib.types.enum (builtins.attrNames services));
        description = "Privacy & Security panes the app must be allowed in.";
      };
      reason = lib.mkOption {
        type = lib.types.str;
        description = "What breaks without the grants, shown beside the app.";
      };
    };
  };

  # One line per (app, service): app|service key|pane|label|bundle ids|reason
  rows = lib.concatStringsSep "\n" (
    lib.concatLists (
      lib.mapAttrsToList (
        app: grant:
        map (
          service:
          let
            s = services.${service};
          in
          lib.concatStringsSep "|" [
            app
            s.key
            s.pane
            s.label
            (lib.concatStringsSep "," grant.bundleIds)
            grant.reason
          ]
        ) grant.services
      ) cfg
    )
  );

  command = pkgs.writeShellApplication {
    name = "privacy-grants";
    # macOS's own sqlite3 and open; nothing from the store is needed.
    runtimeInputs = [ ];
    text = ''
      usage() {
        cat <<'EOF'
      privacy-grants [--open] [--quiet]

      List the macOS privacy grants this account's apps need, with their status
      in the system TCC database.

        --open   open System Settings at each grant that is missing (or at every
                 grant when the status cannot be read)
        --quiet  print nothing unless the database was readable and a grant is
                 missing (used by activation)
      EOF
      }

      open_panes=0
      quiet=0
      for arg in "$@"; do
        case "$arg" in
          --open) open_panes=1 ;;
          --quiet) quiet=1 ;;
          -h | --help) usage; exit 0 ;;
          *) usage >&2; exit 2 ;;
        esac
      done

      db="/Library/Application Support/com.apple.TCC/TCC.db"
      readable=0
      if /usr/bin/sqlite3 "$db" 'select 1;' >/dev/null 2>&1; then
        readable=1
      fi

      # auth_value: 0 denied, 2 allowed, 3 limited. Any allowed id counts.
      status_of() {
        local key=$1 ids=$2 clients values
        clients="'$(printf '%s' "$ids" | sed "s/,/','/g")'"
        values=$(/usr/bin/sqlite3 "$db" \
          "select auth_value from access where service = '$key' and client in ($clients);" 2>/dev/null)
        if grep -qxE '2|3' <<<"$values"; then
          echo granted
        elif grep -qx 0 <<<"$values"; then
          echo denied
        else
          echo missing
        fi
      }

      rows=${lib.escapeShellArg rows}
      missing=0
      report=""
      panes=()
      while IFS='|' read -r app key pane label ids reason; do
        [ -n "$app" ] || continue
        if [ "$readable" -eq 1 ]; then
          status=$(status_of "$key" "$ids")
        else
          status=unknown
        fi
        if [ "$status" != granted ]; then
          missing=$((missing + 1))
          panes+=("$pane")
        fi
        report+=$(printf '  %-9s %-17s %-16s %s' "$status" "$label" "$app" "$reason")$'\n'
      done <<<"$rows"

      if [ "$quiet" -eq 1 ]; then
        if [ "$readable" -eq 1 ] && [ "$missing" -gt 0 ]; then
          echo "privacy-grants: $missing macOS privacy grant(s) missing for $(id -un):"
          printf '%s' "$report" | grep -v '^  granted'
          echo "Run 'privacy-grants --open' in that account to fix them."
        fi
        exit 0
      fi

      echo "macOS privacy grants for $(id -un) (System Settings > Privacy & Security):"
      printf '%s' "$report"
      if [ "$readable" -eq 0 ]; then
        echo
        echo "Status unknown: this terminal lacks Full Disk Access, so it cannot read"
        echo "$db."
      fi

      if [ "$open_panes" -eq 1 ] && [ "''${#panes[@]}" -gt 0 ]; then
        # Developer Tools lists terminals only after this; it needs no sudo.
        if printf '%s\n' "''${panes[@]}" | grep -qx Privacy_DevTools; then
          /usr/sbin/spctl developer-mode enable-terminal >/dev/null 2>&1 || true
        fi
        printf '%s\n' "''${panes[@]}" | awk '!seen[$0]++' | while read -r pane; do
          /usr/bin/open "x-apple.systempreferences:com.apple.preference.security?$pane"
          # Settings shows one pane at a time: wait before opening the next.
          if [ -t 0 ]; then
            read -r -p "Opened $pane. Press Return for the next pane. " </dev/tty
          fi
        done
        echo "Quit and reopen each app you changed (Rex too) so it picks up the grant."
      fi
    '';
  };
in
{
  options.dotfiles.darwin.privacyGrants = lib.mkOption {
    type = lib.types.attrsOf grantType;
    default = { };
    description = ''
      Apps this account runs, keyed by display name, with the macOS privacy
      grants each needs. Checked and opened by the `privacy-grants` command.
      `dotfiles-core.lib.privacyGrants` holds the apps this flake configures.
    '';
  };

  config = lib.mkIf (pkgs.stdenv.hostPlatform.isDarwin && cfg != { }) {
    home.packages = [ command ];

    home.activation.privacyGrants = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      ${lib.getExe command} --quiet || true
    '';
  };
}
