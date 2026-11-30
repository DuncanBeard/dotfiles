-- Rex config migrated from tmux, Herdr, Ghostty and iTerm2.

-- Ghostty (~/.config/ghostty/config)
rex.bind("cmd+l", "com.superlogical.terminal.clear")      -- :6 keybind = super+l=clear_screen
rex.bind("cmd+f", "client.window.fullscreen.toggle")      -- :7 keybind = super+f=toggle_fullscreen
rex.bind("cmd+left", "client.tab.previous")               -- :8 keybind = super+arrow_left=previous_tab
rex.bind("cmd+right", "client.tab.next")                  -- :9 keybind = super+arrow_right=next_tab

-- iTerm2 (GlobalKeyMap)
-- 0xd-0x20000-0x24: shift+Return, Action 12 (send text "\n", a line feed = ctrl+j)
rex.bind("shift+enter", "pane.send_key", { key = "ctrl+j" })
