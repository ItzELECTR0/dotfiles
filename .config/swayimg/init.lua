-- Swayimg 5.6+ configuration with parity to legacy ~/.config/swayimg/config

-- [general]
swayimg.mode = "viewer"
swayimg.decoration = false
swayimg.antialiasing = false

-- [viewer]
swayimg.viewer.set_window_background(0xff000000)
swayimg.viewer.default_scale = "fit"
swayimg.viewer.preload = 10

-- [list]
swayimg.imagelist.adjacent = true
swayimg.imagelist.recursive = false
swayimg.imagelist.order = "numeric"
swayimg.viewer.loop = true
swayimg.slideshow.loop = true

-- [info]
swayimg.text.color = 0x00000000
swayimg.text.background = 0x00000000
swayimg.text.shadow = 0x00000000
swayimg.text.visible = false
swayimg.viewer.text = {
  topleft = {},
  topright = {},
  bottomleft = {},
  bottomright = {}
}
local function force_fit_scale()
  local mode = swayimg.mode
  if mode == "viewer" then
    pcall(function()
      swayimg.viewer.set_fix_scale("fit")
    end)
  elseif mode == "slideshow" then
    pcall(function()
      swayimg.slideshow.set_fix_scale("fit")
    end)
  end
end
swayimg.on_initialized(function()
  force_fit_scale()
end)
swayimg.viewer.on_image_change(force_fit_scale)
swayimg.slideshow.on_image_change(force_fit_scale)

-- [keys.viewer]
swayimg.viewer.bind_reset()

swayimg.viewer.on_key("Left", function()
  swayimg.viewer.open("prev")
end)

swayimg.viewer.on_key("Right", function()
  swayimg.viewer.open("next")
end)

local function zoom(delta)
  local next_scale = swayimg.viewer.scale + delta
  if next_scale < 0.01 then
    next_scale = 0.01
  end
  local mouse = swayimg.get_mouse_pos()
  swayimg.viewer.set_abs_scale(next_scale, mouse.x, mouse.y)
end

swayimg.viewer.on_scroll(function(_, _, vertical)
  if vertical ~= 0 then
    zoom(vertical > 0 and -0.10 or 0.10)
  end
end)

swayimg.viewer.on_key("r", function()
  swayimg.viewer.set_fix_scale("fit")
end)

swayimg.viewer.on_key("f", function()
  swayimg.fullscreen = not swayimg.fullscreen
end)

swayimg.viewer.on_key("q", function()
  swayimg.exit()
end)

swayimg.viewer.on_key("Escape", function()
  swayimg.exit()
end)
