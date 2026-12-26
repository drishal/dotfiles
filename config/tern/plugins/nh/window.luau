-- Palette entries for the NH build surface. The block itself does the work on
-- the host; this half only picks a subcommand and opens it in a tab.

local function open(cx: WindowCx, args: { string })
	local pane = cx:new_block("nh.build", args, "tab")
	if not pane then
		cx:toast("error", "NH: this host has no nh.build block", "is the plugin loaded?")
	end
end

local function command(id: string, title: string, icon: string, args: { string })
	tern.command({
		id = id,
		title = title,
		icon = icon,
		group = "NH",
		run = function(cx)
			open(cx, args)
		end,
	})
end

command("open", "NH: Open", "box", {})
command("switch", "NH: Switch NixOS", "play", { "os", "switch" })
command("build", "NH: Build NixOS", "box", { "os", "build" })
command("boot", "NH: Boot NixOS", "download", { "os", "boot" })
command("test", "NH: Test NixOS", "play", { "os", "test" })
command("dry", "NH: Dry activate", "box", { "os", "dry-activate" })
command("home-switch", "NH: Home switch", "play", { "home", "switch" })
command("home-build", "NH: Home build", "box", { "home", "build" })

tern.command({
	id = "run",
	title = "NH: Run…",
	icon = "box",
	group = "NH",
	run = function(cx)
		local answer = cx:prompt({
			value = "os build",
			placeholder = "nh arguments",
			icon = "box",
			action = "run",
		})
		answer:next(function(text, err, next_cx)
			if err or not text or text == "" then
				return
			end
			local args = {}
			for word in text:gmatch("%S+") do
				table.insert(args, word)
			end
			open(next_cx or cx, args)
		end)
	end,
})
