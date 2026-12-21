# macOS privacy grants the apps this flake configures need, by display name,
# in the shape `dotfiles.darwin.privacyGrants` takes (modules/privacy-grants.nix).
# darwin-apps.nix adds an entry for each app whose cask the Brewfile lists; a
# nix-darwin consumer that installs the casks itself picks them by name:
#   dotfiles.darwin.privacyGrants = { inherit (dotfiles-core.lib.privacyGrants) Rex Thaw; };
{
  Rex = {
    # Rex asks for Full Disk Access from the server that hosts its shells, so
    # macOS records it under the helper's id.
    bundleIds = [
      "com.superlogical.rex"
      "com.superlogical.rex.server"
    ];
    services = [
      "full-disk-access"
      "app-management"
      "developer-tools"
    ];
    reason = "terminal: protected folders, brew bundle upgrades, dev builds";
  };
  Raycast = {
    bundleIds = [ "com.raycast.macos" ];
    services = [ "accessibility" ];
    reason = "window management, snippets and pasting from the launcher";
  };
  # The open-source stand-ins for Bartender, Paste and CleanShot X.
  Thaw = {
    bundleIds = [ "com.stonerl.Thaw" ];
    services = [
      "accessibility"
      "screen-recording"
    ];
    reason = "menu bar manager: hiding and showing items";
  };
  Maccy = {
    bundleIds = [ "org.p0deje.Maccy" ];
    services = [ "accessibility" ];
    reason = "clipboard history: pasting the chosen item";
  };
  "MacShot Offline" = {
    bundleIds = [ "com.sw33tlie.macshot.offline" ];
    services = [ "screen-recording" ];
    reason = "screenshots and recordings (Microphone is asked for on first use)";
  };
}
