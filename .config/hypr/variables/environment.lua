hl.env("OWNER", "ELECTRO")
local osRelease = io.open("/etc/os-release", "r")
if osRelease then
    for line in osRelease:lines() do
        local prettyName = line:match('^PRETTY_NAME="?(.-)"?$')
        if prettyName then
            prettyName = prettyName:gsub("\\(.)", "%1")
            hl.env("show_distro", prettyName)
            break
        end
    end
    osRelease:close()
end
hl.env("DISPLAY", ":0")
hl.env("LIBVA_DRIVER_NAME", "nvidia")
hl.env("GBM_BACKEND", "nvidia-drm")
hl.env("__GLX_VENDOR_LIBRARY_NAME", "nvidia")
hl.env("NVD_BACKEND", "direct")
hl.env("GDK_BACKEND", "wayland")
hl.env("ELECTRON_OZONE_PLATFORM_HINT", "wayland")
hl.env("OZONE_PLATFORM", "wayland")
hl.env("XDG_SESSION_TYPE", "wayland")
hl.env("XDG_CURRENT_DESKTOP", "Hyprland")
hl.env("XDG_SESSION_DESKTOP", "Hyprland")
hl.env("MOZ_ENABLE_WAYLAND", "1")
hl.env("HYPRCURSOR_THEME", "lightning-jewel")
hl.env("HYPRCURSOR_SIZE", "24")
hl.env("XCURSOR_THEME", "lightning-jewel")
hl.env("XCURSOR_SIZE", "24")
hl.env("SSH_AUTH_SOCK", "/run/user/1000/ssh-agent.socket")
hl.env("QT_QPA_PLATFORM", "wayland")
hl.env("QT_QPA_PLATFORMTHEME", "qt6ct")
hl.env("DDCUTIL_SLEEP_MULTIPLIER", "0")
hl.env("DOTNET_TELEMETRY_OPTOUT", "1")
hl.env("DOTNET_CLI_TELEMETRY_OPTOUT", "1")
hl.env("ENABLE_GAMESCOPE_WSI", "0")
hl.env("ENABLE_HDR_WSI", "1")
