-- Detect EAC environment --
local function is_eac_boot()
  local file = io.open("/proc/cmdline", "r")
  if not file then return false end
  local cmdline = file:read("*a") or ""
  file:close()
  cmdline = " " .. cmdline:gsub("%s+", " ") .. " "
  return cmdline:find(" module.sig_enforce=1 ", 1, true) ~= nil
    and cmdline:find(" sysctl.kernel.kexec_load_disabled=1 ", 1, true) ~= nil
end

-- Autostart apps on Login --
hl.on("hyprland.start", function ()
  hl.exec_cmd("dbus-update-activation-environment --all")
  hl.exec_cmd("/usr/lib/hyprpolkitagent")
  hl.exec_cmd("hyprctl setcursor lightning-jewel 24")
  hl.exec_cmd("mpris-proxy")
  hl.exec_cmd(dirs.desktop .. "/hotplug-sounds.sh")
  hl.exec_cmd("wl-clip-persist --clipboard regular")
  hl.exec_cmd("xwayland-satellite :0")
  hl.exec_cmd(noctaliaBin)
  hl.exec_cmd("shineshift --daemon")
  hl.exec_cmd(spshBg)
  hl.exec_cmd(emoji .. " --daemon")
  hl.exec_cmd("gsr-ui launch-daemon")
  hl.exec_cmd(wallpaperengine)
  discord()
  hl.exec_cmd("feishin")
  hl.exec_cmd("steam -silent")
  if is_eac_boot() then
    hl.exec_cmd("heroic --no-gui")
  end
end)