-- NH build, diff and activation as one surface.
--
-- nh runs with its own monitor off and nix's `--log-format internal-json` on;
-- the JSON activities become rows, and everything nh prints around them (the
-- package diff, activation logs, warnings) is parsed into structured cards.

local ui = tern.ui

local TICK_MS = 250
local MAX_ROWS = 120

type Act = {
	id: string,
	parent: string?,
	text: string,
	started: number,
	ended: number?,
	stopped: boolean,
	interrupted: boolean?,
	failed: boolean,
	building: boolean,
	waiting: boolean,
	build: boolean,
	transfer: boolean,
	copy: boolean,
	substitute: boolean,
	container: string?,
	realise: boolean,
	drv: string?,
	name: string?,
	path: string?,
	url: string?,
	phase: string?,
	done: number,
	expected: number,
	last_done: number,
}

type State = {
	argv: { string },
	phase: string,
	code: number?,
	pid: number?,
	started: number,
	ended: number?,
	now: number,
	child: any?,
	cx: BlockCx?,
	acts: { [string]: Act },
	order: { string },
	output: { string },
	diff_lines: { string },
	build_output: { string },
	build_total: number,
	output_seq: number,
	parsed: any?,
	parsed_seq: number,
	dl_done: number,
	copy_done: number,
	builds_seen: number,
	builds_done_seen: number,
	plan: {
		builds_total: number,
		builds_done: number,
		builds_running: number,
		builds_failed: number,
		copies_total: number,
		copies_done: number,
		copies_running: number,
		copy_bytes_total: number,
		dl_bytes_total: number,
	},
	dirty: boolean,
	closed: boolean,
	restored: boolean,
	lens: boolean?,
	nix_events: boolean?,
	note: string?,
}

local function now(): number
	return tern.now()
end

local function base_name(path: string): string
	local trimmed = path:gsub("/+$", "")
	return trimmed:match("([^/]+)$") or trimmed
end

local function store_name(path: string?): string
	if not path or path == "" then
		return "unknown"
	end
	local base = base_name(path):gsub("%.drv$", "")
	local hash, name = base:match("^([0-9a-z]+)%-(.+)$")
	if hash and #hash == 32 then
		return name
	end
	return base
end

local function url_name(url: string): string
	local path = url:gsub("^[%a][%w+.-]*://[^/]+", "")
	path = path:gsub("[?#].*$", "")
	local name = path:match("([^/]+)$")
	if not name or name == "" then
		return url
	end
	return name
end

local function fmt_bytes(n: number): string
	if n <= 0 then
		return "0 B"
	end
	local units = { "B", "KiB", "MiB", "GiB", "TiB" }
	local i = 1
	while n >= 1024 and i < #units do
		n /= 1024
		i += 1
	end
	if i == 1 then
		return string.format("%d B", n)
	end
	return string.format("%.1f %s", n, units[i])
end

local function fmt_time(ms: number): string
	local s = math.max(0, math.floor(ms / 1000))
	if s < 60 then
		return s .. "s"
	end
	local m = math.floor(s / 60)
	s %= 60
	if m < 60 then
		return string.format("%dm %02ds", m, s)
	end
	return string.format("%dh %02dm", math.floor(m / 60), m % 60)
end

local function strs(v: any): string?
	if type(v) == "string" then
		return v
	end
	return nil
end

local function nums(v: any): number
	if type(v) == "number" then
		return v
	end
	return 0
end

local function split_args(text: string): { string }
	local args = {}
	for word in text:gmatch("%S+") do
		table.insert(args, word)
	end
	return args
end

local function add_output(state: State, line: string)
	state.output_seq += 1
	table.insert(state.output, line)
	while #state.output > 10000 do
		table.remove(state.output, 1)
	end
end

local function add_build_output(state: State, line: string)
	state.build_total += 1
	table.insert(state.build_output, line)
	while #state.build_output > 1000 do
		table.remove(state.build_output, 1)
	end
end

local function get_act(state: State, id: any): Act
	local key = tostring(id)
	local a = state.acts[key]
	if not a then
		a = {
			id = key,
			text = "",
			started = state.now,
			stopped = false,
			failed = false,
			building = false,
			waiting = false,
			build = false,
			transfer = false,
			copy = false,
			substitute = false,
			realise = false,
			done = 0,
			expected = 0,
			last_done = 0,
		}
		state.acts[key] = a
		table.insert(state.order, key)
	end
	return a
end

local function note(state: State, text: string)
	state.note = text
	add_output(state, text)
end

local function handle_start(state: State, m: any)
	local a = get_act(state, m.id)
	a.parent = m.parent and tostring(m.parent) or "0"
	local kind = nums(m.type)
	a.text = strs(m.text) or ""
	a.started = state.now
	a.stopped = false

	if kind == 102 then
		a.realise = true
	elseif kind == 103 then
		a.container = "copies"
	elseif kind == 104 then
		a.container = "builds"
	elseif kind == 105 then
		a.build = true
		local drv = a.text:match("'([^']+%.drv)'")
		a.drv = drv
		a.name = drv and store_name(drv) or a.text
		a.building = a.text:find("building", 1, true) ~= nil
		a.waiting = not a.building
		state.builds_seen += 1
	elseif kind == 101 then
		a.transfer = true
		local fields = m.fields
		a.url = (type(fields) == "table" and strs(fields[1])) or a.text
		a.name = a.url and url_name(a.url) or "download"
	elseif kind == 100 then
		a.copy = true
		local fields = m.fields
		a.path = type(fields) == "table" and strs(fields[1]) or nil
		a.name = store_name(a.path)
	elseif kind == 108 then
		a.substitute = true
		local fields = m.fields
		a.path = type(fields) == "table" and strs(fields[1]) or nil
		a.name = store_name(a.path)
	end
end

local function handle_result(state: State, m: any)
	local a = get_act(state, m.id)
	local kind = nums(m.type)
	local fields = m.fields
	local function f(i: number): any
		if type(fields) == "table" then
			return fields[i]
		end
		return nil
	end

	if kind == 104 then
		local phase = strs(f(1))
		if phase and phase ~= "" then
			a.phase = phase
			if a.build then
				a.building = true
				a.waiting = false
			end
		end
	elseif kind == 105 then
		local done = nums(f(1))
		local expected = nums(f(2))
		a.done, a.expected = done, expected
		a.failed = nums(f(4)) > 0 or a.failed
		if a.container == "builds" then
			state.plan.builds_done = done
			state.plan.builds_total = expected
			state.plan.builds_running = nums(f(3))
			state.plan.builds_failed = math.max(state.plan.builds_failed, nums(f(4)))
		elseif a.container == "copies" then
			state.plan.copies_done = done
			state.plan.copies_total = expected
			state.plan.copies_running = nums(f(3))
		elseif a.transfer or a.copy then
			local delta = done - a.last_done
			if delta > 0 then
				if a.transfer then
				state.dl_done += delta
			else
				state.copy_done += delta
			end
				a.last_done = done
			end
		end
	elseif kind == 106 then
		local which = nums(f(1))
		local expected = nums(f(2))
		a.expected = expected
		if a.realise then
			if which == 100 then
				state.plan.copy_bytes_total = expected
			elseif which == 101 then
				state.plan.dl_bytes_total = expected
			end
		end
	elseif kind == 101 then
		local line = strs(f(1))
		if line and line ~= "" then
			add_build_output(state, line)
		end
	elseif kind == 100 then
		a.stopped = true
	elseif kind == 102 or kind == 103 then
		a.failed = true
		local path = strs(f(1))
		note(state, "error: " .. (path or "a path could not be checked"))
	end
end

local function strip_ansi(text: string): string
	text = text:gsub("\27%[[%d;?]*[%a]", "")
	text = text:gsub("\27%][^\7\27]*\7", "")
	text = text:gsub("\27%][^\7\27]*\27\\", "")
	return text
end

local function shorten_store(text: string): string
	return (text:gsub("/nix/store/([0-9a-z]+)%-", function(hash)
		if #hash == 32 then
			return "/nix/store/…-"
		end
		return "/nix/store/" .. hash .. "-"
	end))
end

local function remember_diff(state: State, line: string)
	local code = line:match("^%s*%[([^%]]+)%]")
	local note = line:match("^%s*PATHS:") or line:match("^%s*SIZE:") or line:match("^%s*NOTE:")
	if (code and code:match("^[AURC][%+%.%*%-]?$")) or note then
		table.insert(state.diff_lines, line)
		while #state.diff_lines > 1000 do
			table.remove(state.diff_lines, 1)
		end
	end
end

local function handle_msg(state: State, m: any)
	local level = type(m.level) == "number" and m.level or 3
	local text = strip_ansi(strs(m.msg) or "")
	if level <= 1 then
		if level == 0 and not text:match("^%s*error") then
			text = "error: " .. text
		elseif level == 1 and not text:match("^%s*warning") then
			text = "warning: " .. text
		end
		add_output(state, text)
	else
		for line in (text .. "\n"):gmatch("(.-)\n") do
			if line ~= "" then
				add_output(state, line)
			end
		end
	end
end

local function handle_nix(state: State, m: any)
	state.nix_events = true
	local action = strs(m.action)
	if action == "start" then
		handle_start(state, m)
	elseif action == "result" then
		handle_result(state, m)
	elseif action == "stop" then
		local a = state.acts[tostring(m.id)]
		if a then
			a.stopped = true
			a.ended = state.now
			if a.build and not a.failed then
				state.builds_done_seen += 1
			end
		end
	elseif action == "msg" then
		handle_msg(state, m)
	end
end

local function on_line(state: State, line: string, from_stdout: boolean)
	state.dirty = true
	do
		local at = line:find("@nix ", 1, true)
		if at then
			local ok, m = pcall(tern.json.decode, line:sub(at + 5))
			if ok and type(m) == "table" then
				if at > 1 then
					remember_diff(state, strip_ansi(line:sub(1, at - 1)))
					add_output(state, line:sub(1, at - 1))
				end
				handle_nix(state, m)
				return
			end
		end
	end
	remember_diff(state, strip_ansi(line))
	add_output(state, line)
end

local function alive(pane: number): boolean
	for _, p in tern.pane.list() do
		if p.pane == pane then
			return true
		end
	end
	return false
end

local function running(state: State): boolean
	return state.phase == "running" or state.phase == "starting" or state.phase == "stopping"
end

local function plan_builds(state: State): (number, number, number)
	local total = state.plan.builds_total
	local done = state.plan.builds_done
	local run = state.plan.builds_running
	if total <= 0 then
		total = state.builds_seen
		done = state.builds_done_seen
	end
	if not running(state) then
		run = 0
	elseif run <= 0 then
		for _, key in state.order do
			local a = state.acts[key]
			if a.build and not a.stopped and (a.building or a.phase) then
				run += 1
			end
		end
	end
	return done, total, run
end

local function failed_builds(state: State): number
	local failed = state.plan.builds_failed
	if failed == 0 and state.phase == "failed" then
		for _, act in pairs(state.acts) do
			if act.build and act.failed then
				failed += 1
			end
		end
	end
	return failed
end

local function running_builds(state: State): { Act }
	local out = {}
	for _, key in state.order do
		local a = state.acts[key]
		if a.build and not a.stopped and (a.building or a.phase) then
			table.insert(out, a)
		end
	end
	return out
end

local function root_rows(state: State): ({ Act }, number)
	local picked: { [string]: Act } = {}
	local function visible(a: Act): boolean
		if a.transfer and a.url and a.url:find("%.narinfo$") and not a.failed then
			return false
		end
		if a.transfer and a.parent and state.acts[a.parent] and state.acts[a.parent].copy then
			local parent = state.acts[a.parent]
			if parent.expected > 0 and not a.failed then
				return false
			end
		end
		return true
	end
	local function pick(a: Act)
		if picked[a.id] or not visible(a) then
			return
		end
		picked[a.id] = a
		local depth = 0
		local parent = a.parent
		while parent and parent ~= "0" and depth < 6 do
			local p = state.acts[parent]
			if not p then
				break
			end
			if p.build or p.copy or p.transfer then
				if not picked[p.id] then
					picked[p.id] = p
				end
				parent = p.parent
				depth += 1
			else
				break
			end
		end
	end

	local active = running_builds(state)
	for _, a in active do
		pick(a)
	end
	for _, key in state.order do
		local a = state.acts[key]
		if a and (a.transfer or a.copy or a.substitute) and not a.stopped then
			pick(a)
		end
	end
	local recent = {}
	for i = #state.order, 1, -1 do
		local a = state.acts[state.order[i]]
		if a and (a.build or a.copy or a.transfer) and a.stopped and not a.waiting and visible(a) then
			table.insert(recent, a)
			if #recent >= 12 then
				break
			end
		end
	end
	for i = #recent, 1, -1 do
		pick(recent[i])
	end
	if #active == 0 then
		for _, key in state.order do
			local a = state.acts[key]
			if a.build and not a.stopped then
				pick(a)
				break
			end
		end
	end

	local rows = {}
	for _, key in state.order do
		local a = picked[key]
		if a then
			table.insert(rows, a)
		end
	end
	local hidden = 0
	for _, key in state.order do
		local a = state.acts[key]
		if a and (a.build or a.copy or a.transfer) and not picked[key] and not a.waiting and visible(a) then
			hidden += 1
		end
	end
	if #rows > MAX_ROWS then
		hidden += #rows - MAX_ROWS
		while #rows > MAX_ROWS do
			table.remove(rows, 1)
		end
	end
	return rows, hidden
end

local function depth_of(state: State, a: Act, picked: { [string]: boolean }): number
	local depth = 0
	local parent = a.parent
	while parent and parent ~= "0" and depth < 6 do
		local p = state.acts[parent]
		if not p or not picked[p.id] then
			break
		end
		depth += 1
		parent = p.parent
	end
	return depth
end

local function act_row(state: State, a: Act, picked: { [string]: boolean }): any
	local depth = depth_of(state, a, picked)
	local prefix = ""
	if depth > 0 then
		prefix = string.rep("  ", depth - 1) .. "└ "
	end
	local name = a.name or a.text or "nix"
	local phase = a.phase
	if a.transfer then
		phase = "download"
	elseif a.copy then
		phase = "copy"
	elseif a.substitute then
		phase = "substitute"
	elseif a.build then
		if a.failed then
			phase = "failed"
		elseif a.interrupted then
			phase = "interrupted"
		elseif a.stopped then
			phase = "built"
		elseif a.building or a.phase then
			phase = a.phase or "building"
		else
			phase = "waiting"
		end
	end
	local meter: any = ""
	if a.expected > 0 and (a.transfer or a.copy) then
		meter = ui.meter_cell(math.clamp(a.done / a.expected, 0, 1))
	end
	local size = ""
	if a.transfer or a.copy then
		if a.expected > 0 then
			size = fmt_bytes(a.done) .. " / " .. fmt_bytes(a.expected)
		elseif a.done > 0 then
			size = fmt_bytes(a.done)
		end
	elseif a.build then
		size = fmt_time((a.ended or state.ended or state.now) - a.started)
	end
	local dot = nil
	if a.failed then
		dot = "error"
	elseif not a.stopped and (a.building or a.phase) then
		dot = "accent"
	elseif a.stopped then
		dot = "muted"
	end
	local title = (a.name or a.text or "nix") .. " · " .. (phase or "nix")
	local menu
	if a.transfer then
		menu = { "Copy name", "Copy URL" }
	elseif a.build then
		menu = { "Copy name", "Copy drv" }
	else
		menu = { "Copy name", "Copy store path" }
	end
	return {
		id = "a" .. a.id,
		title = title,
		menu = menu,
		cells = {
			{ text = { ui.span(prefix, "muted"), ui.span(name, a.waiting and "muted" or nil) }, dot = dot },
			{ text = { ui.span(phase or "", a.failed and "error" or nil) } },
			meter,
			size,
		},
	}
end

local function stats(state: State): any
	local done, total, run = plan_builds(state)
	local failed = failed_builds(state)
	local waiting = math.max(0, total - done - run - failed)
	local copies_total = math.max(state.plan.copies_total, 0)
	local copies_done = state.plan.copies_done
	local waiting_label = running(state) and "Waiting" or "Incomplete"
	local dl_total = state.plan.dl_bytes_total
	local dl_done = state.dl_done
	local cp_total = state.plan.copy_bytes_total
	local cp_done = state.copy_done
	local transfer_label, transfer_value, transfer_sub
	if dl_total > 0 and cp_total > 0 then
		transfer_label = "Transfers"
		transfer_value = fmt_bytes(dl_done) .. " / " .. fmt_bytes(dl_total)
		transfer_sub = "copies " .. fmt_bytes(cp_done) .. " / " .. fmt_bytes(cp_total)
	elseif dl_total > 0 then
		transfer_label = "Downloads"
		transfer_value = fmt_bytes(dl_done) .. " / " .. fmt_bytes(dl_total)
	elseif cp_total > 0 then
		transfer_label = "Copies"
		transfer_value = fmt_bytes(cp_done) .. " / " .. fmt_bytes(cp_total)
	else
		transfer_label = "Transfers"
		transfer_value = tostring(copies_done) .. "/" .. tostring(copies_total)
	end
	local build_value = string.format("%d/%d", done, total)
	local build_sub = failed > 0 and (failed .. " failed") or run > 0 and (run .. " running") or nil
	if total == 0 and state.phase == "done" then
		build_value = "cached"
		build_sub = "no derivations"
	end
	if running(state) and total == 0 and copies_total == 0
		and state.plan.dl_bytes_total == 0 and state.plan.copy_bytes_total == 0 then
		return ui.stats({
			{ label = "Evaluating", value = "…", sub = "flake evaluation" },
			{
				label = "Elapsed",
				value = fmt_time((state.ended or state.now) - state.started),
				sub = state.pid and ("pid " .. state.pid) or nil,
			},
		})
	end
	local items = {
		{
			label = "Builds",
			value = build_value,
			sub = build_sub,
			tone = failed > 0 and "error" or run > 0 and "accent" or nil,
		},
	}
	if running(state) or waiting > 0 then
		table.insert(items, {
			label = waiting_label,
			value = tostring(waiting),
		})
	end
	table.insert(items, {
		label = transfer_label,
		value = transfer_value,
		sub = transfer_sub,
	})
	table.insert(items, {
		label = "Elapsed",
		value = fmt_time((state.ended or state.now) - state.started),
		sub = state.pid and ("pid " .. state.pid) or nil,
	})
	return ui.stats(items)
end

local function count_label(n: number, word: string): string
	return tostring(n) .. " " .. word .. (n == 1 and "" or "s")
end

local function status_of(state: State): (string, string)
	if state.phase == "running" then
		return "running", "accent"
	elseif state.phase == "stopped" then
		return "stopped", "warning"
	elseif state.phase == "starting" then
		return "starting", "accent"
	elseif state.phase == "stopping" then
		return "stopping", "warning"
	elseif state.phase == "failed" then
		return "failed", "error"
	elseif state.phase == "interrupted" then
		return "interrupted", "warning"
	elseif state.phase == "done" then
		return "done", "success"
	end
	return "idle", "muted"
end

local function split_units(text: string): { string }
	local units = {}
	for item in text:gmatch("[^,]+") do
		local unit = item:match("^%s*(.-)%s*$")
		if unit ~= "" then
			table.insert(units, unit)
		end
	end
	return units
end

local function group_label(key: string): (string, string)
	local lower = key:lower()
	local label
	if lower:find("not restarting", 1, true) then
		label = "Not restarted"
	elseif lower:find("stopping", 1, true) then
		label = "Stopped"
	elseif lower:find("restarting", 1, true) then
		label = "Restarted"
	elseif lower:find("reloading", 1, true) then
		label = "Reloaded"
	elseif lower:find("starting", 1, true) then
		label = "Started"
	else
		label = key
	end
	if lower:find("user", 1, true) then
		label ..= " user units"
	else
		label ..= " units"
	end
	local tone = (lower:find("stopping", 1, true) or lower:find("not restarting", 1, true)) and "muted" or "success"
	return label, tone
end

local function activates(argv: { string }): boolean
	if argv[1] == "os" then
		return argv[2] == "switch" or argv[2] == "boot" or argv[2] == "test" or argv[2] == "dry-activate"
	end
	if argv[1] == "home" then
		return argv[2] == "switch"
	end
	return false
end

local function message_lines(messages: { string }, tone: string): { Node }
	local nodes = {}
	for _, message in messages do
		for line in (message .. "\n"):gmatch("(.-)\n") do
			if line ~= "" then
				table.insert(nodes, ui.text({ ui.span(line, tone) }))
			end
		end
	end
	return nodes
end

local function parse_output(state: State)
	if state.parsed and state.parsed_seq == state.output_seq then
		return state.parsed
	end
	local diff, notes, steps, groups, errors, warnings, other = {}, {}, {}, {}, {}, {}, {}
	local seen_errors, seen_warnings = {}, {}
	local have_diff = #state.diff_lines > 0
	if have_diff then
		for _, line in ipairs(state.diff_lines) do
			local code, rest = line:match("^%s*%[([^%]]+)%]%s+(.+)$")
			if code and code:match("^[AURC][%+%.%*%-]?$") then
				local name, detail = rest:match("^(%S+)%s+(.+)$")
				if not name then
					name, detail = rest, ""
				end
				table.insert(diff, { code = code, name = name, detail = detail })
			elseif line:match("^%s*PATHS:") or line:match("^%s*SIZE:") or line:match("^%s*NOTE:") then
				table.insert(notes, line)
			end
		end
	end
	local activation = false
	local activating = activates(state.argv)
	local function push_error(line: string)
		local clean = strip_ansi(line)
		if not seen_errors[clean] then
			seen_errors[clean] = true
			table.insert(errors, clean)
		end
	end
	local function push_warning(line: string)
		local clean = strip_ansi(line)
		if not seen_warnings[clean] then
			seen_warnings[clean] = true
			table.insert(warnings, clean)
		end
	end
	for _, raw in ipairs(state.output) do
		local line = strip_ansi(raw)
		local code, rest = line:match("^%s*%[([^%]]+)%]%s+(.+)$")
		if code and not activation and code:match("^[AURC][%+%.%*%-]?$") then
			if not have_diff then
				local name, detail = rest:match("^(%S+)%s+(.+)$")
				if not name then
					name, detail = rest, ""
				end
				table.insert(diff, { code = code, name = name, detail = detail })
			end
		elseif line:match("^%s*PATHS:") or line:match("^%s*SIZE:") or line:match("^%s*NOTE:") then
			if not have_diff then
				table.insert(notes, line)
			end
		elseif line:match("^%s*warning") then
			push_warning(line)
		elseif activating and line:match("^%s*>?%s*[Aa]ctivating configuration") then
			activation = true
			table.insert(steps, line)
		elseif activation then
			local key, list = line:match("^(.+):%s*(.+)$")
			if key and list then
				key = key:match("^%s*(.-)%s*$")
				local lower = key:lower()
				local group = lower:find("^stopping the following")
					or lower:find("^starting the following")
					or lower:find("^restarting the following")
					or lower:find("^reloading the following")
					or lower:find("^not restarting the following")
				if group and lower:find("units", 1, true) then
					table.insert(groups, { key = key, units = split_units(list) })
				elseif line:match("^%s*error") then
					push_error(line)
				else
					table.insert(steps, line)
				end
			elseif line:match("^%s*error") then
				push_error(line)
			else
				table.insert(steps, line)
			end
		elseif line:match("^%s*error") then
			push_error(line)
		else
			table.insert(other, line)
		end
	end
	local parsed = { diff = diff, notes = notes, steps = steps, groups = groups, errors = errors, warnings = warnings, other = other }
	state.parsed = parsed
	state.parsed_seq = state.output_seq
	return parsed
end

local function lines_of(list: { string }, count: number, tone: string?): { Node }
	local from = math.max(1, #list - count + 1)
	local nodes = {}
	for i = from, #list do
		table.insert(nodes, ui.text({ ui.span(strip_ansi(list[i]), tone) }))
	end
	return nodes
end


local function render_alerts(state: State, parsed: any): { Node }
	local nodes = {}
	if #parsed.errors > 0 then
		table.insert(nodes, ui.card({ ui.span(#parsed.errors == 1 and "Error" or "Errors", "strong") }, {
			ui.lines(message_lines(parsed.errors, "error")),
		}, {
			key = "error",
			tone = "error",
			collapsible = true,
			collapsed = false,
			meta = count_label(#parsed.errors, "error"),
		}))
	end
	if #parsed.warnings > 0 then
		table.insert(nodes, ui.card({ ui.span("Warnings", "strong") }, {
			ui.lines(message_lines(parsed.warnings, "warning")),
		}, {
			key = "warnings",
			tone = "warning",
			collapsible = true,
			collapsed = true,
			meta = count_label(#parsed.warnings, "warning"),
		}))
	end
	return nodes
end

local function render_output(state: State, skip_alerts: boolean?): { Node }
	local parsed = parse_output(state)
	local nodes = {}
	if not skip_alerts then
		for _, node in render_alerts(state, parsed) do
			table.insert(nodes, node)
		end
	end

	if activates(state.argv) and (#parsed.steps > 0 or #parsed.groups > 0) then
		local children = {}
		if #parsed.steps > 0 then
			local step_nodes = {}
			local succeeded = state.phase == "done" or state.code == 0
			for _, step in parsed.steps do
				local full = strip_ansi(step)
				local text = shorten_store(full):gsub("^%s*>%s*", "")
				local tone = text:find("^error") and "error" or text:find("^warning") and "warning" or nil
				local mark = tone == "error" and "! " or tone == "warning" and "! " or succeeded and "✓ " or "• "
				local mark_tone = tone or (succeeded and "success" or "muted")
				local node = ui.text({ ui.span(mark, mark_tone), ui.span(text, tone) })
				local props = node.p or {}
				props.title = full
				node.p = props
				table.insert(step_nodes, node)
			end
			table.insert(children, ui.lines(step_nodes))
		end
		for _, group in parsed.groups do
			if #group.units > 0 then
				local label, tone = group_label(group.key)
				local unit_nodes = {}
				for _, unit in group.units do
					table.insert(unit_nodes, ui.text({ ui.span("• ", "muted"), ui.span(unit, "mono") }))
				end
				local section = ui.section({
					ui.span(label, tone),
					ui.span(" (" .. #group.units .. ")", "muted"),
				}, {
					ui.lines(unit_nodes),
				})
				local props = section.p or {}
				props.collapsible = true
				props.collapsed = #group.units > 8
				section.p = props
				table.insert(children, section)
			end
		end
		local collapsed = #parsed.steps + #parsed.groups > 12 or (state.phase == "failed" and #parsed.diff > 0)
		table.insert(nodes, ui.card({ ui.span("Activation", "strong") }, children, {
			key = "activation",
			meta = count_label(#parsed.steps, "step") .. " · " .. count_label(#parsed.groups, "group"),
			collapsible = true,
			collapsed = collapsed,
		}))
	end

	if #parsed.diff > 0 then
		local shown = math.min(#parsed.diff, 500)
		local rows = {}
		for i = 1, shown do
			local item = parsed.diff[i]
			local head = item.code:sub(1, 1)
			local tone = head == "A" and "success" or head == "R" and "error" or "warning"
			rows[i] = {
				id = "d" .. i,
				cells = {
					{ badge = { text = item.code, tone = tone } },
					{ text = { ui.span(item.name, "mono") } },
					{ text = { ui.span(item.detail, "muted") } },
				},
			}
		end
		local children = {
			ui.table({
				{ id = "change", head = "", priority = 2 },
				{ id = "package", head = "Package", grow = 1, truncate = "end", mono = true },
				{ id = "detail", head = "Change", grow = 2, truncate = "middle" },
			}, rows, { selectable = false }),
		}
		if #parsed.notes > 0 then
			table.insert(children, ui.lines(lines_of(parsed.notes, #parsed.notes, "muted")))
		end
		if #parsed.diff > shown then
			table.insert(children, ui.overflow(#parsed.diff - shown))
		end
		local added, removed, changed = 0, 0, 0
		for _, item in parsed.diff do
			local head = item.code:sub(1, 1)
			if head == "A" then
				added += 1
			elseif head == "R" then
				removed += 1
			else
				changed += 1
			end
		end
		local meta = count_label(#parsed.diff, "package")
		if added + removed + changed > 0 then
			meta ..= " · " .. changed .. " changed · " .. added .. " added · " .. removed .. " removed"
		end
		table.insert(nodes, ui.card({ ui.span("Package diff", "strong") }, children, {
			key = "diff",
			meta = meta,
			collapsible = true,
			collapsed = #parsed.diff > 30 or (running(state) and #parsed.diff > 0),
		}))
	end

	if #parsed.diff == 0 and #parsed.notes > 0 then
		table.insert(nodes, ui.card({ ui.span("Notes", "strong") }, {
			ui.lines(lines_of(parsed.notes, #parsed.notes, "muted")),
		}, { key = "notes", meta = count_label(#parsed.notes, "line") }))
	end

	if #state.build_output > 0 then
		local children = { ui.lines(lines_of(state.build_output, #state.build_output)) }
		if state.build_total > #state.build_output then
			table.insert(children, ui.overflow(state.build_total - #state.build_output))
		end
		local meta = count_label(#state.build_output, "line")
		if state.build_total > #state.build_output then
			meta = "last " .. #state.build_output .. " of " .. count_label(state.build_total, "line")
		end
		table.insert(nodes, ui.card({ ui.span("Build log", "strong") }, children, {
			key = "buildlog",
			collapsible = true,
			collapsed = true,
			meta = meta,
		}))
	end

	if #parsed.other > 0 then
		local shown = math.min(#parsed.other, 200)
		local children = { ui.lines(lines_of(parsed.other, shown, "muted")) }
		if #parsed.other > shown then
			table.insert(children, ui.overflow(#parsed.other - shown))
		end
		table.insert(nodes, ui.card({ ui.span("Nix output", "strong") }, children, {
			key = "other",
			collapsible = true,
			collapsed = true,
			meta = count_label(#parsed.other, "line"),
		}))
	end
	return nodes
end

local function needs_elevation(argv: { string }): boolean
	if argv[1] ~= "os" then
		return false
	end
	local verb = argv[2]
	if verb ~= "switch" and verb ~= "boot" and verb ~= "test" then
		return false
	end
	for _, arg in argv do
		if arg == "--target-host" or arg:find("^%-%-target%-host=") or arg == "--elevation-strategy" or arg:find("^%-%-elevation%-strategy=") then
			return false
		end
	end
	return true
end

local function view(state: State, cx: BlockCx?): BlockView
	local label, tone = status_of(state)
	local parsed_now = parse_output(state)
	local narrow = cx ~= nil and cx.cols < 60
	local function action_button(text: string, icon: string, props: any)
		if narrow then
			props.icon = icon
			props.title = text
			return ui.button(nil, props)
		end
		return ui.button(text, props)
	end
	local header_children = {
		ui.badge(label, tone),
		ui.text({ ui.span(" "), ui.span("nh " .. table.concat(state.argv, " "), "strong") }),
	}
	if needs_elevation(state.argv) then
		table.insert(header_children, ui.text({ ui.span(" (pkexec)", "muted") }))
	end
	if #parsed_now.errors > 0 then
		table.insert(header_children, ui.badge(count_label(#parsed_now.errors, "error"), "error"))
	end
	if #parsed_now.warnings > 0 then
		table.insert(header_children, ui.badge(count_label(#parsed_now.warnings, "warning"), "warning"))
	end
	table.insert(header_children, ui.node("spacer"))
	if not state.lens then
		table.insert(header_children, action_button("Stop", "stop", {
			variant = "danger",
			disabled = not running(state) or not state.child,
			actions = { click = "stop" },
		}))
		table.insert(header_children, action_button("Rerun", "repeat", {
			disabled = running(state) or #state.argv == 0,
			actions = { click = "rerun" },
		}))
		table.insert(header_children, action_button("Close", "x", {
			disabled = running(state),
			actions = { click = "close" },
		}))
	end
	local header = ui.row(header_children)
	local children = { header }
	if state.note and not state.note:match("^error") then
		table.insert(children, ui.text({ ui.span(state.note, "warning") }))
	end
	if #state.argv == 0 then
		table.insert(children, ui.text({ ui.span("Choose what nh should do.", "muted") }))
		table.insert(children, ui.row({
			ui.button("Switch", { variant = "primary", icon = "play", actions = { click = "start=os switch" } }),
			ui.button("Build", { icon = "box", actions = { click = "start=os build" } }),
			ui.button("Boot", { icon = "download", actions = { click = "start=os boot" } }),
			ui.button("Test", { actions = { click = "start=os test" } }),
		}))
		table.insert(children, ui.row({
			ui.button("Home switch", { actions = { click = "start=home switch" } }),
			ui.button("Home build", { actions = { click = "start=home build" } }),
			ui.button("Dry activate", { actions = { click = "start=os dry-activate" } }),
		}))
	else
		table.insert(children, stats(state))
		local bdone, btotal = plan_builds(state)
		local build_bar = nil
		if btotal > 0 then
			build_bar = ui.progress(math.clamp(bdone / btotal, 0, 1), {
				ui.span("builds ", "muted"),
				ui.span(bdone .. " / " .. btotal, "strong"),
			})
		elseif running(state) then
			build_bar = ui.progress(nil, { ui.span("evaluating…", "muted") })
		end
		if build_bar and failed_builds(state) > 0 then
			local props = build_bar.p or {}
			props.tone = "error"
			build_bar.p = props
		end
		if build_bar then
			table.insert(children, build_bar)
		end
		local byte_total = state.plan.dl_bytes_total
		local byte_done = state.dl_done
		local transfer_bar_label = "downloads "
		if byte_total <= 0 then
			byte_total = state.plan.copy_bytes_total
			byte_done = state.copy_done
			transfer_bar_label = "copies "
		end
		if byte_total > 0 then
			local transfer_bar = ui.progress(math.clamp(byte_done / byte_total, 0, 1), {
				ui.span(transfer_bar_label, "muted"),
				ui.span(fmt_bytes(byte_done) .. " / " .. fmt_bytes(byte_total), "strong"),
			})
			table.insert(children, transfer_bar)
		end
		if state.plan.dl_bytes_total > 0 and state.plan.copy_bytes_total > 0 then
			table.insert(children, ui.progress(math.clamp(state.copy_done / state.plan.copy_bytes_total, 0, 1), {
				ui.span("copies ", "muted"),
				ui.span(fmt_bytes(state.copy_done) .. " / " .. fmt_bytes(state.plan.copy_bytes_total), "strong"),
			}))
		end
		if state.phase == "failed" then
			for _, node in render_alerts(state, parsed_now) do
				table.insert(children, node)
			end
		end
		local rows, hidden = root_rows(state)
		local picked: { [string]: boolean } = {}
		for _, a in rows do
			picked[a.id] = true
		end
		local table_rows = {}
		for _, a in rows do
			table.insert(table_rows, act_row(state, a, picked))
		end
		table.insert(children, ui.table({
			{ id = "name", head = "Derivation", grow = 1, truncate = "middle", mono = true },
			{ id = "phase", head = "Phase", priority = 3, truncate = "end" },
			{ id = "prog", head = "", priority = 1, align = "end" },
			{ id = "size", head = "Size", align = "end", priority = 2, mono = true },
		}, table_rows, {
			selectable = false,
			empty = state.restored
				and {
					ui.span(
						#state.output > 0 and "Output restored; press Rerun for a live table."
							or "Output was cleared on reload; press Rerun.",
						"muted"
					),
				}
				or state.phase == "done"
					and { ui.span("Nothing to build; nix reused the store.", "muted") }
				or state.phase == "failed"
					and { ui.span("No derivations; see the log.", "muted") }
				or state.phase == "interrupted"
					and { ui.span("Output was cleared on reload; press Rerun.", "muted") }
				or { ui.span("Waiting for nix to say what it builds…", "muted") },
		}))
		if hidden > 0 then
			table.insert(children, ui.text({ ui.span("… " .. hidden .. " more (completed or waiting)", "muted") }))
		end
		for _, node in render_output(state, state.phase == "failed") do
			table.insert(children, node)
		end
	end
	local dock = ui.row({
		ui.text({
			ui.span(
				state.phase == "idle" and "nh runs in this pane"
					or ("exit " .. tostring(state.code or "…") .. " · " .. fmt_time((state.ended or state.now) - state.started)),
				"muted"
			),
			ui.span(
				narrow and "" or (state.child and "  ·  s stop" or (not running(state) and "  ·  r rerun · q close" or "")),
				"muted"
			),
		}),
	})
	return { main = ui.col(children), dock = dock }
end

local function find_nh(): string
	local override = tern.getenv("NH_BIN")
	if override and override ~= "" and tern.fs.exists(override) then
		return override
	end
	local home = tern.getenv("HOME") or ""
	local user = tern.getenv("USER") or ""
	local candidates = {
		"/run/current-system/sw/bin/nh",
		home .. "/.nix-profile/bin/nh",
		"/etc/profiles/per-user/" .. user .. "/bin/nh",
		"/usr/local/bin/nh",
		"/usr/bin/nh",
	}
	for _, path in candidates do
		if path ~= "" and tern.fs.exists(path) then
			return path
		end
	end
	return "nh"
end

local function path_env(): string
	local path = tern.getenv("PATH") or ""
	local prefix = ""
	if not path:find("/run/wrappers/bin", 1, true) then
		prefix = "/run/wrappers/bin:"
	end
	if not path:find("/run/current-system/sw/bin", 1, true) then
		prefix = prefix .. "/run/current-system/sw/bin:"
	end
	return prefix .. path
end


local function complete_args(argv: { string }, rom: boolean): { string }
	local args = { find_nh() }
	for _, arg in argv do
		table.insert(args, arg)
	end
	table.insert(args, rom and "--no-rom" or "--no-nom")
	table.insert(args, "--log-format=internal-json")
	if needs_elevation(argv) then
		table.insert(args, "--elevation-strategy=pkexec")
	end
	return args
end

local children: { [any]: boolean } = {}

local function finish_run(state: State, status: number)
	state.ended = now()
	state.code = status
	state.plan.builds_running = 0
	state.plan.copies_running = 0
	if state.phase == "stopping" then
		state.phase = "stopped"
	elseif status == 0 then
		state.phase = "done"
	else
		state.phase = "failed"
	end
	local stamp = now()
	for _, act in pairs(state.acts) do
		if not act.stopped then
			act.stopped = true
			act.ended = stamp
			if state.phase == "failed" and act.build then
				act.failed = true
			end
		end
	end
	state.dirty = true
end

local function start(state: State, cx: BlockCx, argv: { string })
	if running(state) then
		return
	end
	state.argv = argv
	state.phase = "starting"
	state.code = nil
	state.pid = nil
	state.started = now()
	state.now = state.started
	state.ended = nil
	state.acts, state.order = {}, {}
	state.output, state.diff_lines, state.build_output, state.build_total = {}, {}, {}, 0
	state.output_seq, state.parsed, state.parsed_seq = 0, nil, 0
	state.dl_done, state.copy_done = 0, 0
	state.builds_seen, state.builds_done_seen = 0, 0
	state.plan = {
		builds_total = 0,
		builds_done = 0,
		builds_running = 0,
		builds_failed = 0,
		copies_total = 0,
		copies_done = 0,
		copies_running = 0,
		copy_bytes_total = 0,
		dl_bytes_total = 0,
	}
	state.note = nil
	state.closed = false
	state.restored = false
	state.dirty = true
	state.cx = cx

	local ok_run = pcall(tern.process.run, { find_nh(), "--version" }, { timeout_ms = 5000 }, function(res)
		if state.closed or state.phase ~= "starting" then
			return
		end
		local text = (res and res.stdout or "") .. (res and res.stderr or "")
		local major_s, minor_s = text:match("nh%s+(%d+)%.(%d+)")
		local rom = false
		if major_s then
			local major = tonumber(major_s) or 0
			local minor = tonumber(minor_s) or 0
			rom = major > 4 or (major == 4 and minor >= 5)
		end
		local args = complete_args(argv, rom)
		local spawned = nil
		local ok, err = pcall(function()
			spawned = tern.process.spawn(args, {
				cwd = cx.cwd,
				env = {
					PATH = path_env(),
					NH_ROM = "0",
					NH_NOM = "0",
				},
				split = "lines",
				stdout = function(line)
					on_line(state, line, true)
				end,
				stderr = function(line)
					on_line(state, line, false)
				end,
				exit = function(r)
					if state.child then
						children[state.child] = nil
					end
					state.child = nil
					state.pid = nil
					finish_run(state, r.status)
					if state.cx then
						state.cx:status(nil)
						state.cx:render()
						if state.phase == "done" then
							state.cx:toast("success", "nh finished", table.concat(state.argv, " "))
						end
					end
				end,
			})
		end)
		if not ok or not spawned then
			state.phase = "failed"
			state.note = "could not start nh: " .. tostring(err)
			state.dirty = true
			cx:render()
			return
		end
		state.child = spawned
		children[spawned] = true
		state.pid = spawned.pid
		state.phase = "running"
		state.dirty = true
		cx:status("working", { msg = "nh " .. table.concat(argv, " ") })
		cx:render()
		local function tick()
			if state.closed or not running(state) then
				return
			end
			if not state.cx or not alive(state.cx.pane) then
				state.closed = true
				if state.child then
					pcall(function()
						state.child:kill("terminate")
					end)
				end
				return
			end
			state.now = now()
			if state.dirty then
				state.dirty = false
				state.cx:render()
			end
			local done = state.plan.builds_done + state.plan.copies_done
			local total = state.plan.builds_total + state.plan.copies_total
			if total > 0 then
				state.cx:status("working", {
					msg = "nh " .. table.concat(state.argv, " "),
					progress = math.floor(math.clamp(done / total, 0, 1) * 100),
				})
			end
			tern.timer(TICK_MS, tick)
		end
		tern.timer(TICK_MS, tick)
	end)
	if not ok_run then
		state.phase = "failed"
		state.note = "could not run nh --version"
		state.dirty = true
		cx:render()
	end
end

local function stop(state: State)
	if not running(state) or not state.child then
		return
	end
	state.phase = "stopping"
	state.dirty = true
	local child = state.child
	pcall(function()
		child:kill("interrupt")
	end)
	tern.timer(3000, function()
		if state.child == child then
			pcall(function()
				child:kill("kill")
			end)
		end
	end)
end

local function blank(argv: { string }?): State
	return {
		argv = argv or {},
		phase = "idle",
		code = nil,
		pid = nil,
		started = now(),
		now = now(),
		acts = {},
		order = {},
		output = {},
		diff_lines = {},
		build_output = {},
		build_total = 0,
		output_seq = 0,
		parsed_seq = 0,
		dl_done = 0,
		copy_done = 0,
		builds_seen = 0,
		builds_done_seen = 0,
		plan = {
			builds_total = 0,
			builds_done = 0,
			builds_running = 0,
			builds_failed = 0,
			copies_total = 0,
			copies_done = 0,
			copies_running = 0,
			copy_bytes_total = 0,
			dl_bytes_total = 0,
		},
		dirty = false,
		closed = false,
	}
end

local build: BlockDef<State> = {
	init = function(cx, args, saved)
		local state = blank(args)
		if saved then
			state.argv = saved.argv or args
			state.phase = saved.phase or "idle"
			state.code = saved.code
			state.note = saved.note
			state.dl_done = tonumber(saved.dl_done) or 0
			state.copy_done = tonumber(saved.copy_done) or 0
			state.builds_seen = tonumber(saved.builds_seen) or 0
			state.builds_done_seen = tonumber(saved.builds_done_seen) or 0
			state.started = tonumber(saved.started) or now()
			state.ended = tonumber(saved.ended)
			local elapsed = tonumber(saved.elapsed) or 0
			if elapsed <= 0 and state.ended and state.started then
				elapsed = state.ended - state.started
			end
			state.now = now()
			-- `tern.now()` is monotonic per process; shift saved activity times onto
			-- this worker's clock so restored rows keep their durations.
			local shift = state.now - state.started
			if type(saved.acts) == "table" then
				for _, act in pairs(saved.acts) do
					if type(act.started) == "number" then
						act.started += shift
					end
					if type(act.ended) == "number" then
						act.ended += shift
					end
				end
			end
			state.started = state.now
			state.ended = elapsed > 0 and (state.now + elapsed) or nil
			if type(saved.plan) == "table" then
				for key, value in pairs(saved.plan) do
					if type(value) == "number" then
						state.plan[key] = value
					end
				end
			end
			state.output = saved.output or {}
			state.diff_lines = saved.diff_lines or {}
			state.build_output = saved.build_output or {}
			state.build_total = tonumber(saved.build_total) or #state.build_output
			if type(saved.acts) == "table" then
				state.acts = saved.acts
			end
			if type(saved.order) == "table" then
				state.order = saved.order
			end
			state.output_seq, state.parsed, state.parsed_seq = 0, nil, 0
			if running(state) then
				state.phase = "interrupted"
				local previous = state.note
				state.note = "nh stopped when the plugin reloaded; press Rerun"
				if previous and previous ~= "" then
					state.note ..= " · " .. previous
				end
				for _, act in pairs(state.acts) do
					if not act.stopped then
						act.stopped = true
						act.interrupted = true
						act.ended = state.now
					end
				end
			end
			state.restored = true
			state.cx = cx
			return state
		end
		if #args > 0 then
			state.cx = cx
			start(state, cx, args)
		end
		return state
	end,

	title = function(state)
		if #state.argv == 0 then
			return "NH build"
		end
		local label = status_of(state)
		return "nh " .. table.concat(state.argv, " ") .. " · " .. label
	end,

	view = view,

	key = function(state, key, cx)
		if key.name == "r" and state.phase ~= "running" and #state.argv > 0 then
			start(state, cx, state.argv)
			return true
		elseif key.name == "s" and running(state) and state.child then
			stop(state)
			return true
		elseif key.name == "q" and not running(state) then
			state.closed = true
			cx:exit(0)
			return true
		end
		return false
	end,

	event = function(state, ev, cx)
		if ev.ev ~= "action" then
			return
		end
		if ev.act == "start" and type(ev.value) == "string" then
			start(state, cx, split_args(ev.value))
		elseif ev.act == "stop" then
			stop(state)
		elseif ev.act == "rerun" then
			start(state, cx, state.argv)
		elseif ev.act == "close" then
			if running(state) then
				return
			end
			state.closed = true
			cx:exit(0)
		elseif ev.act == "Copy name" or ev.act == "copy_name" then
			local id = tostring(ev.item or ""):gsub("^a", "")
			local a = state.acts[id]
			if a and a.name then
				cx:copy(a.name)
			end
		elseif ev.act == "Copy drv" or ev.act == "Copy URL" or ev.act == "Copy store path"
			or ev.act == "copy_drv" or ev.act == "copy_url" or ev.act == "copy_store_path" then
			local id = tostring(ev.item or ""):gsub("^a", "")
			local a = state.acts[id]
			if a and a.url then
				cx:copy(a.url)
			elseif a and (a.drv or a.path) then
				cx:copy(a.drv or a.path)
			end
		end
	end,

	save = function(state)
		local kept, order = {}, {}
		local rows = root_rows(state)
		for _, act in rows do
			kept[act.id] = act
		end
		for _, key in state.order do
			if kept[key] then
				table.insert(order, key)
			end
		end
		local from = math.max(1, #state.output - 2000 + 1)
		local output = {}
		for i = from, #state.output do
			table.insert(output, state.output[i])
		end
		return {
			argv = tern.json.array(state.argv),
			phase = state.phase,
			code = state.code,
			plan = state.plan,
			acts = kept,
			order = tern.json.array(order),
			dl_done = state.dl_done,
			copy_done = state.copy_done,
			builds_seen = state.builds_seen,
			builds_done_seen = state.builds_done_seen,
			started = state.started,
			ended = state.ended,
			elapsed = (state.ended or state.now) - state.started,
			note = state.note,
			output = tern.json.array(output),
			diff_lines = tern.json.array(state.diff_lines),
			build_output = tern.json.array(state.build_output),
			build_total = state.build_total,
		}
	end,
}

local function lens_args(args: { string }): { string }
	local clean = {}
	for _, arg in args do
		if arg ~= "--no-nom" and arg ~= "--no-rom"
			and arg ~= "--log-format=internal-json"
			and arg ~= "--elevation-strategy=pkexec" then
			table.insert(clean, arg)
		end
	end
	return clean
end

local lens: LensDef<State> = {
	open = function(run)
		local args = lens_args(run.args)
		local state = blank(args)
		state.argv = args
		state.lens = true
		state.phase = "running"
		state.started = now()
		state.now = state.started
		return state
	end,
	line = function(state, line)
		on_line(state, line.text)
	end,
	finish = function(state, status)
		finish_run(state, status)
	end,
	view = function(state)
		if not state.nix_events then
			return nil
		end
		return view(state, nil).main
	end,
	event = function(state, ev, cx)
		if ev.ev ~= "action" then
			return
		end
		local id = tostring(ev.item or ""):gsub("^a", "")
		local act = state.acts[id]
		if not act then
			return
		end
		if ev.act == "Copy name" or ev.act == "copy_name" then
			cx:copy(act.name or act.text or "nix")
		elseif ev.act == "Copy URL" or ev.act == "copy_url" then
			cx:copy(act.url or act.name or "nix")
		elseif ev.act == "Copy drv" or ev.act == "copy_drv" then
			cx:copy(act.drv or act.name or "nix")
		elseif ev.act == "Copy store path" or ev.act == "copy_store_path" then
			cx:copy(act.path or act.drv or act.url or act.name or "nix")
		end
	end,
}

tern.lens.define("run", lens)

tern.block.define("build", build)

tern.on("unload", function()
	for child in pairs(children) do
		pcall(function()
			child:kill("terminate")
		end)
	end
	children = {}
end)
