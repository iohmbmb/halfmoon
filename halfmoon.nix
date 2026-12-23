# The whole desktop: import this one file on both computers, then set
#   halfmoon.user = "YOU";
# The login screen is off until you set halfmoon.greeter.enable (see greeter.nix).
{ config, lib, pkgs, ... }:
let
  on = lib.mkDefault true;
in
{
  imports = [ ./greeter.nix ];

  options.halfmoon.user = lib.mkOption {
    type = lib.types.nullOr lib.types.str;
    default = null;
    description = "Your user name, so the shell may set the brightness of desktop monitors.";
  };

  options.halfmoon.search = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = "Run SearXNG on this computer, so the assistant can search the web.";
  };

  config = {
    # "qs -c halfmoon" finds it here.
    environment.etc."xdg/quickshell/halfmoon".source = ./.;

    environment.systemPackages = with pkgs; [
      quickshell
      brightnessctl # laptop screen
      ddcutil # desktop monitors
      wl-clipboard
      cliphist # clipboard history
      hyprsunset # night light
      wf-recorder # recording
      grim
      slurp # screenshots
      hyprpicker # colour picker
      glib # moves files to the Trash
      xdg-utils # opens files
      udisks # USB drives
      file
      curl # reads web pages
      bubblewrap # the sandbox the assistant writes files in
      (pkgs.poppler-utils or pkgs.poppler_utils) # reads PDFs you give the assistant
      unzip # and Word files
    ];

    fonts.packages = [
      (pkgs.google-fonts.override { fonts = [ "Figtree" "IBMPlexMono" ]; })
    ];

    # Lets ddcutil talk to desktop monitors.
    hardware.i2c.enable = on;
    users.users = lib.mkIf (config.halfmoon.user != null) {
      ${config.halfmoon.user}.extraGroups = [ "i2c" "networkmanager" ];
    };

    # Your own settings win over these.
    hardware.bluetooth.enable = on;
    networking.networkmanager.enable = on;
    security.rtkit.enable = on;
    services.pipewire.enable = on;
    services.pipewire.alsa.enable = on;
    services.pipewire.pulse.enable = on;
    services.upower.enable = on;
    services.udisks2.enable = on;
    # Only this computer can reach it. The key signs nothing of value here.
    services.searx = lib.mkIf config.halfmoon.search {
      enable = on;
      settings.server = {
        bind_address = lib.mkDefault "127.0.0.1";
        port = lib.mkDefault 8899;
        secret_key = lib.mkDefault (builtins.hashString "sha256" "halfmoon ${config.networking.hostName}");
      };
      settings.search.formats = lib.mkDefault [ "html" "json" ];
    };
    # TLP and this one cannot run together. With TLP, only the power modes stop working.
    services.power-profiles-daemon.enable = lib.mkDefault (!config.services.tlp.enable);
  };
}
