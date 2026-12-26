-- NH build, diff and activation as one surface.
--
-- nh runs with its own monitor off and nix's `--log-format internal-json` on;
-- the JSON activities become rows, and everything nh prints around them (the
-- package diff, activation logs, warnings) is parsed into structured cards.

local ui = tern.ui

local TICK_MS = 250
local MAX_ROWS = 200
local MAX_LIVE = 8
local MAX_DIFF = 5000
local ACT_LOG = 40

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
	log: { string }?,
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
	structured: boolean?,
	note: string?,
	error_meta: { [string]: any },
	builds_planned: number,
	filter: string?,
	selected: string?,
	root: string?,
	eval_ms: number?,
	all_changes: boolean?,
	raw_bytes: number?,
	raw_copies: number?,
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

local function strip_ansi(text: string): string
	text = text:gsub("\27%[[%d;?]*[%a]", "")
	text = text:gsub("\27%][^\7\27]*\7", "")
	text = text:gsub("\27%][^\7\27]*\27\\", "")
	return text
end

local function trim(text: string): string
	return text:match("^%s*(.-)%s*$") or ""
end

local function capital(text: string): string
	return text:sub(1, 1):upper() .. text:sub(2)
end

local function shorten_store(text: string): string
	return (text:gsub("/nix/store/([0-9a-z]+)%-", function(hash)
		if #hash == 32 then
			return ""
		end
		return "/nix/store/" .. hash .. "-"
	end))
end

-- dix rows: [Up, Down, Changed, Added, Removed] plus a selection mark.
local DIFF_CODE = "^[UDCAR][%+%.%*%-]?$"

local function diff_note(line: string): boolean
	return line:match("^%s*PATHS:") ~= nil or line:match("^%s*SIZE:") ~= nil or line:match("^%s*NOTE:") ~= nil
end

local function remember_diff(state: State, line: string)
	local code = line:match("^%s*%[([^%]]+)%]")
	if (code and code:match(DIFF_CODE)) or diff_note(line) then
		table.insert(state.diff_lines, line)
		while #state.diff_lines > MAX_DIFF do
			table.remove(state.diff_lines, 1)
		end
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
			line = strip_ansi(line)
			add_build_output(state, line)
			a.log = a.log or {}
			table.insert(a.log, line)
			if #a.log > ACT_LOG then
				table.remove(a.log, 1)
			end
		end
	elseif kind == 100 then
		a.stopped = true
	elseif kind == 102 or kind == 103 then
		a.failed = true
		local path = strs(f(1))
		note(state, "error: " .. (path or "a path could not be checked"))
	end
end

local function handle_msg(state: State, m: any)
	local level = type(m.level) == "number" and m.level or 3
	local text = strip_ansi(strs(m.msg) or "")
	if level <= 1 and not text:match("^warning: updating lock file ") and not text:match("^warning: creating lock file ") then
		if level == 0 and not text:match("^%s*error") then
			text = "error: " .. text
		elseif level == 1 and not text:match("^%s*warning") then
			text = "warning: " .. text
		end
		if level == 0 then
			state.error_meta[text] = m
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
	state.structured = true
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

-- Raw nix logs (the lens) announce totals and starts, never completions.
local function count_raw(state: State, line: string)
	if line:match("^this derivation will be built:") then
		state.builds_planned = 1
	elseif line:match("^these %d+ derivations will be built:") then
		state.builds_planned = tonumber(line:match("%d+")) or 0
	elseif line:match("will be fetched %(") then
		state.plan.copies_total = tonumber(line:match("^these (%d+)")) or 1
		state.raw_bytes = tern.parse.size(line:match("%(([%d%.]+ %a+) download") or "") or 0
	elseif line:match("^building '/nix/store/") then
		state.builds_seen += 1
	elseif line:match("^copying path '/nix/store/") then
		state.raw_copies = (state.raw_copies or 0) + 1
		state.plan.copies_done = math.max(0, state.raw_copies - 1)
	end
end

local function on_line(state: State, line: string)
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
	line = strip_ansi(line)
	remember_diff(state, line)
	if not state.structured then
		count_raw(state, line)
	end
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

local function has_arg(argv: { string }, ...: string): boolean
	for _, arg in argv do
		for _, want in { ... } do
			if arg == want or arg:sub(1, #want + 1) == want .. "=" then
				return true
			end
		end
	end
	return false
end

local function activates(argv: { string }): boolean
	if argv[1] == "os" then
		return argv[2] == "switch" or argv[2] == "boot" or argv[2] == "test" or argv[2] == "dry-activate"
	end
	return argv[1] == "home" and argv[2] == "switch"
end

local function needs_elevation(argv: { string }): boolean
	if argv[1] ~= "os" or not (argv[2] == "switch" or argv[2] == "boot" or argv[2] == "test") then
		return false
	end
	return not has_arg(argv, "--target-host", "--elevation-strategy")
end

local function plan_builds(state: State): (number, number)
	if state.plan.builds_total > 0 then
		return state.plan.builds_done, state.plan.builds_total
	end
	return state.builds_done_seen, math.max(state.builds_seen, state.builds_planned)
end

-- Activities -----------------------------------------------------------------

local function visible(state: State, a: Act): boolean
	if a.transfer and not a.failed then
		if a.url and a.url:find("%.narinfo$") then
			return false
		end
		local parent = a.parent and state.acts[a.parent]
		return not (parent and parent.copy)
	end
	return a.build or a.copy or a.transfer
end

local function pick_acts(state: State, want: (Act) -> boolean): { Act }
	local out = {}
	for _, key in state.order do
		local a = state.acts[key]
		if a and visible(state, a) and want(a) then
			table.insert(out, a)
		end
	end
	return out
end

local function live_builds(state: State): { Act }
	return pick_acts(state, function(a)
		return a.build and not a.stopped and not a.waiting
	end)
end

local function live_transfers(state: State): { Act }
	return pick_acts(state, function(a)
		return (a.copy or a.transfer) and not a.stopped
	end)
end

local function finished_acts(state: State): { Act }
	return pick_acts(state, function(a)
		return a.stopped
	end)
end

local function phase_label(a: Act): string
	if a.failed then
		return "Failed"
	elseif a.interrupted then
		return "Interrupted"
	elseif a.stopped then
		return a.build and "Built" or "Fetched"
	elseif a.phase then
		return capital((a.phase:gsub("Phase$", "")))
	end
	return a.build and "Starting" or "Fetching"
end

-- Parsing what nix and nh print ------------------------------------------------

local function parse_diff_row(code: string, rest: string): any
	local name, detail = rest:match("^(%S+)%s+(.+)$")
	name, detail = name or rest, detail or ""
	local body, size = detail:match("^(.-),?%s*([%+%-]?[%d%.]+ [KMGT]?i?B)$")
	if not size then
		body = detail:match("^(.-),?%s*%(?0 bytes%)?$") or detail
	end
	local kind = code:sub(1, 1)
	local old, new = body:match("^(.-)%s+%->%s+(.+)$")
	if not old then
		old, new = kind == "R" and body or "", kind == "R" and "" or body
	end
	-- One readable version per side: drop counts, `<unchanged>` and output variants (`1.2-dev`).
	local function versions(list: string): (string, number)
		local seen, kept = {}, {}
		for item in list:gmatch("[^,]+") do
			local v = trim((item:gsub("%s*×%d+", "")))
			local variant = false
			for _, k in kept do
				if v:sub(1, #k + 1) == k .. "-" then
					variant = true
				end
			end
			if v ~= "" and v:sub(1, 1) ~= "<" and not seen[v] and not variant then
				seen[v] = true
				table.insert(kept, v)
			end
		end
		return kept[1] or "", math.max(0, #kept - 1)
	end
	local from, from_more = versions(old)
	local to, to_more = versions(new)
	return {
		kind = kind,
		selected = code:sub(2, 2) == "*" or code:sub(2, 2) == "+",
		name = name,
		from = from,
		from_more = from_more,
		to = to,
		to_more = to_more,
		size = size,
		raw = detail,
	}
end

local DIFF_KINDS = {
	{ id = "U", label = "Updated", icon = "arrow-up", tone = "success" },
	{ id = "D", label = "Downgraded", icon = "arrow-down", tone = "warning" },
	{ id = "C", label = "Changed", icon = "repeat", tone = "info" },
	{ id = "A", label = "Added", icon = "plus", tone = "success" },
	{ id = "R", label = "Removed", icon = "minus", tone = "error" },
}

local function numbered(text: string): (number?, string?)
	local first, last, body = nil, nil, {}
	for line in (text .. "\n"):gmatch("(.-)\n") do
		local n, code = line:match("^%s*(%d+)%s?|%s?(.*)$")
		local at = tonumber(n)
		if at and (last == nil or at == last + 1) then
			first = first or at
			last = at
			table.insert(body, code or "")
		end
	end
	local indent = math.huge
	for _, code in body do
		if code:find("%S") then
			indent = math.min(indent, #(code:match("^ *") or ""))
		end
	end
	if indent > 0 and indent < math.huge then
		for i, code in body do
			body[i] = code:sub(indent + 1)
		end
	end
	return first, #body > 0 and table.concat(body, "\n") or nil
end

local function source_path(path: string): string
	return (path:gsub("^/build/[^/]+/", ""):gsub("^/nix/store/[0-9a-z]+%-source/", ""))
end

local function find_error(log: { string }): any?
	for i, line in log do
		local path, at, col, message = line:match("^(%S-):(%d+):(%d+): [%a ]*error: (.+)$")
		if path then
			local first, code = numbered(table.concat(log, "\n", i + 1, math.min(#log, i + 4)))
			return { message = message, path = source_path(path), line = tonumber(at), col = tonumber(col), first = first, code = code }
		end
		local rust = line:match("^error%[?%w*%]?: (.+)$")
		if rust then
			for j = i + 1, math.min(#log, i + 3) do
				local rpath, rline, rcol = log[j]:match("^%s*%-%-> (%S-):(%d+):(%d+)")
				if rpath then
					local first, code = numbered(table.concat(log, "\n", j + 1, math.min(#log, j + 6)))
					return { message = rust, path = source_path(rpath), line = tonumber(rline), col = tonumber(rcol), first = first, code = code }
				end
			end
		end
	end
	for i = #log, 1, -1 do
		if log[i]:lower():find("error[:%s]") then
			return { message = trim(log[i]) }
		end
	end
	return nil
end

-- One nix error message (possibly many lines) into something worth reading.
local function parse_error(state: State, text: string, meta: any?): any
	local err: any = { raw = text }
	local drv = text:match("[Cc]annot build '([^']+%.drv)'") or text:match("builder for '([^']+%.drv)' failed")
	if drv then
		err.drv = drv
		err.name = store_name(drv)
		err.reason = text:match("Reason: ([^\n]-)%.?\n") or text:match("Reason: ([^\n]-)%.?$") or text:match("(failed with exit code %d+)")
		err.blocked = err.reason ~= nil and err.reason:find("dependenc", 1, true) ~= nil
		local log = {}
		for line in (text .. "\n"):gmatch("(.-)\n") do
			local entry = line:match("^%s+> ?(.*)$")
			if entry then
				table.insert(log, entry)
			end
		end
		for _, a in pairs(state.acts) do
			if a.drv == drv and a.log and #a.log > #log then
				log = a.log
			end
		end
		err.log = log
		err.found = find_error(log)
		return err
	end
	local at_path, at_line, at_col, tail
	for path, line, col, rest_at in text:gmatch("at ([^\n]-):(%d+):(%d+):()") do
		at_path, at_line, at_col, tail = path, tonumber(line), tonumber(col), rest_at
	end
	local message = meta and strs(meta.raw_msg) and strip_ansi(meta.raw_msg)
	if not message then
		for line in (text .. "\n"):gmatch("(.-)\n") do
			message = line:match("^%s*error:%s*(.+)$") or message
		end
	end
	err.message = trim(message or text:gsub("^%s*error:%s*", ""))
	if at_path then
		local first, code = numbered(text:sub(tail))
		err.found = { message = err.message, path = at_path, line = at_line, col = at_col, first = first, code = code }
	end
	return err
end

local UNIT_WORDS = {
	{ "failed", "Failed", "error" },
	{ "not restart", "Not restarted", "warning" },
	{ "not stop", "Not stopped", "warning" },
	{ "restart", "Restarted" },
	{ "reload", "Reloaded" },
	{ "stop", "Stopped" },
	{ "new units", "New" },
	{ "start", "Started" },
}

local function unit_group(line: string): any?
	local key, list = line:match("^%s*(.-the following.-units.-):%s*(.+)$")
	if not key then
		return nil
	end
	local lower = key:lower()
	for _, word in UNIT_WORDS do
		if lower:find(word[1], 1, true) then
			local units = {}
			for item in list:gmatch("[^,]+") do
				local unit = trim(item)
				if unit ~= "" then
					table.insert(units, unit)
				end
			end
			local label = word[2]
			if lower:find("^would") then
				label = "Would be " .. label:lower()
			end
			if lower:find("user units", 1, true) then
				label ..= " (user)"
			end
			return { label = label, tone = word[3], units = units }
		end
	end
	return nil
end

-- "github:owner/repo/<rev>" or a git+https URL, as a short name and revision.
local function flake_source(url: string): { name: string, rev: string }
	local base, query = url:match("^([^?]*)%??(.*)$")
	local path = base:gsub("^[%w+]+:/*", "")
	local rev = query:match("rev=(%x+)")
	local head, tail = path:match("^(.+)/(%x+)$")
	if head and #tail >= 12 then
		path, rev = head, tail
	end
	return { name = path, rev = rev and rev:sub(1, 8) or "" }
end

local function parse_output(state: State): any
	if state.parsed and state.parsed_seq == state.output_seq then
		return state.parsed
	end
	local p: any = {
		updates = {}, diff = {}, counts = {}, steps = {}, groups = {},
		errors = {}, warnings = {}, other = {}, nh_errors = {}, unpacked = {},
	}
	for _, line in state.diff_lines do
		local code, rest = line:match("^%s*%[([^%]]+)%]%s+(.+)$")
		if code then
			local row = parse_diff_row(code, trim(rest))
			table.insert(p.diff, row)
			p.counts[row.kind] = (p.counts[row.kind] or 0) + 1
		elseif line:match("SIZE:") then
			p.size_from, p.size_to, p.size_delta = line:match("SIZE:%s*(.-)%s+%->%s+(.-)%s+%((.-)%)")
		elseif line:match("PATHS:") then
			p.paths_from, p.paths_to = line:match("PATHS:%s*(%d+)%s+%->%s+(%d+)")
		elseif line:match("NOTE:") then
			p.hidden = tonumber(line:match("(%d+) hidden"))
		end
	end

	local activating = activates(state.argv)
	local seen = {}
	local function push(list: { any }, key: string, value: any)
		if not seen[key] then
			seen[key] = true
			table.insert(list, value)
		end
	end
	local lock_report, current_input, open_error, eyre = false, nil, nil, false
	local function update_line(line: string): boolean
		local stage = line:match("^%s*>%s+(.+)$")
		if stage then
			p.updating = stage == "Updating all flake inputs" or stage:match("^Updating flake input ") ~= nil
			if p.updating then
				p.update_label = stage
				return true
			end
		end
		if line:match('^warning: updating lock file ".+":%s*$') or line:match('^warning: creating lock file ".+":%s*$') then
			lock_report, current_input = true, nil
			p.update_label = p.update_label or "Flake inputs"
			return true
		end
		if lock_report then
			local change, name = line:match("^%s*• (%a+) input '(.+)':?%s*$")
			if name and (change == "Updated" or change == "Added" or change == "Removed") then
				current_input = { name = name, change = change, refs = {} }
				table.insert(p.updates, current_input)
				return true
			end
			if current_input and (line:match("^%s+'") or line:match("^%s+→") or line:match("^%s+[Ff]ollows ")) then
				table.insert(current_input.refs, trim(line))
				return true
			end
			lock_report, current_input = false, nil
		end
		return false
	end

	local function close_error()
		if open_error then
			local text = table.concat(open_error, "\n")
			push(p.errors, text, parse_error(state, text, state.error_meta[text]))
			open_error = nil
		end
	end

	for _, raw in ipairs(state.output) do
		local line = strip_ansi(raw)
		if open_error then
			if line:match("^%s%s%s+%S") or line:match("^%s*$") then
				table.insert(open_error, line)
				continue
			end
			close_error()
		end
		if update_line(line) then
			continue
		end
		local source = line:match("^unpacking '(.+)' into the Git cache")
		if source then
			table.insert(p.unpacked, flake_source(source))
			continue
		end
		local code = line:match("^%s*%[([^%]]+)%]%s+")
		local group = activating and unit_group(line)
		if (code and code:match(DIFF_CODE)) or diff_note(line) then
			p.compared = true
		elseif line:match("^%s*>%s+Comparing changes") then
			p.compared = true
		elseif line:match("^%s*<<<") or line:match("^%s*>>>") or line:match("^%s*%u[%u ]+ %(%d+%)%s*$") or line:match("^%s*$") then
			continue
		elseif line:match("^%s*>%s+Building ") then
			continue
		elseif line:match("^Error:%s*") then
			eyre = true
			local text = line:match("^Error:%s*(.+)$")
			if text then
				table.insert(p.nh_errors, trim(text))
			end
		elseif eyre and line:match("^%s+%d+: ") then
			table.insert(p.nh_errors, trim((line:gsub("^%s+%d+:", ""))))
		elseif group then
			table.insert(p.groups, group)
		elseif line:match("^%s*error:") then
			open_error = { line }
		elseif line:match("warning:") and line:match("^%s*[%a ]*warning:") then
			local text = trim((line:gsub("^%s*[%a ]*warning:%s*", ""):gsub("^[%a ]*warning:%s*", "")))
			push(p.warnings, text, text)
		elseif activating and line:match("^%s*>%s+[Aa]ctivating ") then
			p.activation = true
			table.insert(p.steps, trim((line:gsub("^%s*>%s*", ""))))
		elseif p.activation then
			local system = line:match("^Done%. The new configuration is (%S+)")
			local text = trim((line:gsub("^%s*>%s*", ""):gsub("%.%.%.$", "")))
			if system then
				p.system = system
			elseif text:lower() ~= "activating the configuration" then
				table.insert(p.steps, capital(text))
			end
		else
			table.insert(p.other, line)
		end
	end
	close_error()
	state.parsed = p
	state.parsed_seq = state.output_seq
	return p
end

-- Pieces ---------------------------------------------------------------------

local function prop(node: Node, props: { [string]: any }): Node
	local p = node.p or {}
	for key, value in props do
		p[key] = value
	end
	node.p = p
	return node
end

local function muted(text: string): Node
	return ui.text({ ui.span(text, "muted") })
end

-- A titled part of the page; it folds only when `fold` says how it starts.
local function group(key: string, title: string, meta: string?, children: { Node }, fold: boolean?): Node
	local head = { ui.span(title, "strong") }
	if meta then
		table.insert(head, ui.span("  " .. meta, "muted"))
	end
	if fold == nil then
		return ui.node("col", { key = key, gap = "sm" }, {
			prop(ui.text(head), { key = "head" }),
			ui.node("col", { key = "body", gap = "md" }, children),
		})
	end
	return prop(ui.section(head, children), { key = key, collapsible = true, collapsed = fold })
end

local function log_view(key: string, lines: { string }, rows: number): Node
	local marks = {}
	for i, line in lines do
		if line:lower():find("error:", 1, true) or line:match("^FAILED") then
			table.insert(marks, { line = i, tone = "error" })
		end
	end
	return ui.node("scroll", { key = key, stick = "end", max = { h = rows .. "lines" } }, {
		ui.node("code", { key = "text", text = table.concat(lines, "\n"), marks = #marks > 0 and marks or nil }),
	})
end

local function plural(n: number, word: string): string
	return n .. " " .. word .. (n == 1 and "" or "s")
end

local VERBS: { [string]: { string } } = {
	["os switch"] = { "Switching NixOS", "NixOS switched", "NixOS switch failed" },
	["os boot"] = { "Preparing the next boot", "Ready for the next boot", "Boot setup failed" },
	["os test"] = { "Testing NixOS", "Test configuration active", "NixOS test failed" },
	["os build"] = { "Building NixOS", "NixOS built", "NixOS build failed" },
	["os dry-activate"] = { "Previewing activation", "Activation previewed", "Preview failed" },
	["os build-vm"] = { "Building the NixOS VM", "NixOS VM built", "VM build failed" },
	["home switch"] = { "Switching Home Manager", "Home Manager switched", "Home Manager switch failed" },
	["home build"] = { "Building Home Manager", "Home Manager built", "Home Manager build failed" },
}

local function status_of(state: State): string
	return state.phase
end

local function headline(state: State): string
	local names = VERBS[(state.argv[1] or "") .. " " .. (state.argv[2] or "")]
	if state.phase == "stopping" then
		return "Stopping…"
	elseif state.phase == "stopped" then
		return "Stopped"
	elseif state.phase == "interrupted" then
		return "Interrupted"
	elseif not names then
		return "nh " .. table.concat(state.argv, " ")
	elseif running(state) then
		return names[1]
	end
	return state.phase == "done" and names[2] or names[3]
end

local function head_view(state: State, narrow: boolean): Node
	local mark
	if running(state) then
		mark = ui.node("spinner", { key = "mark", tone = state.phase == "stopping" and "warning" or "accent" })
	elseif state.phase == "done" then
		mark = ui.node("icon", { key = "mark", name = "check", tone = "success" })
	elseif state.phase == "failed" then
		mark = ui.node("icon", { key = "mark", name = "x-circle", tone = "error" })
	else
		mark = ui.node("icon", { key = "mark", name = "stop", tone = "warning" })
	end
	local span = (state.ended or now()) - state.started
	local left = { mark, prop(ui.text({ ui.span(headline(state), "title") }), { key = "title" }) }
	if not narrow and VERBS[(state.argv[1] or "") .. " " .. (state.argv[2] or "")] then
		table.insert(left, prop(muted("nh " .. table.concat(state.argv, " ")), { key = "command", truncate = "end" }))
	end
	local right = {}
	-- A lens rebuilt from saved output has no real duration.
	if running(state) or span >= 1000 then
		table.insert(right, ui.node("elapsed", running(state) and { key = "time", age = span } or { key = "time", stopped = span }))
	end
	if not state.lens then
		if running(state) then
			table.insert(right, ui.button("Stop", {
				key = "stop", icon = "stop", size = "sm", variant = "danger", disabled = not state.child, actions = { click = "stop" },
			}))
		else
			table.insert(right, ui.button("Close", { key = "close", size = "sm", variant = "quiet", actions = { click = "close" } }))
			table.insert(right, ui.button("Rerun", {
				key = "rerun", icon = "repeat", size = "sm", variant = "primary", actions = { click = "rerun" },
			}))
		end
	end
	return ui.node("row", { key = "head", justify = "between", align = "center", gap = "md" }, {
		ui.node("row", { key = "left", gap = "sm", align = "center", shrink = 1, min = { w = 0 } }, left),
		ui.node("row", { key = "right", gap = "sm", align = "center", shrink = 0 }, right),
	})
end

type Stage = { id: string, label: string, status: string, value: number?, detail: string }

local function stages_of(state: State, p: any): { Stage }
	local plan = state.plan
	local live = running(state)
	local bdone, btotal = plan_builds(state)
	local bytes = plan.dl_bytes_total > 0 and plan.dl_bytes_total or plan.copy_bytes_total
	local got = plan.dl_bytes_total > 0 and state.dl_done or state.copy_done
	local fetching = plan.copies_total > 0 or bytes > 0
	local planned = btotal > 0 or fetching
	local built = p.compared or p.activation or state.phase == "done"
	local list: { Stage } = {}
	local function add(id: string, label: string, status: string, detail: string, value: number?)
		table.insert(list, { id = id, label = label, status = status, detail = detail, value = value })
	end

	if p.update_label or has_arg(state.argv, "--update", "-u", "--update-input", "-U") then
		local busy = p.updating or not (p.update_label or planned or built)
		add("update", "Update", busy and "running" or "done", #p.updates > 0 and plural(#p.updates, "input") or busy and (#p.unpacked > 0 and #p.unpacked .. " fetched" or "checking inputs") or "no changes")
	end
	local evaluated = planned or built
	local updating = list[1] and list[1].status == "running"
	add("evaluate", "Evaluate", evaluated and "done" or updating and "pending" or "running", evaluated and ((state.eval_ms or 0) >= 1000 and fmt_time(state.eval_ms) or "done") or updating and "" or "reading the flake")

	if fetching then
		local all = built or (plan.copies_total > 0 and plan.copies_done >= plan.copies_total)
		local detail = bytes > 0 and (all and fmt_bytes(bytes) or fmt_bytes(got) .. " of " .. fmt_bytes(bytes))
			or plan.copies_done .. " of " .. plural(plan.copies_total, "path")
		add("fetch", "Fetch", all and "done" or "running", detail, bytes > 0 and got / bytes or plan.copies_done / math.max(1, plan.copies_total))
	else
		add("fetch", "Fetch", evaluated and "skipped" or "pending", evaluated and "nothing new" or "")
	end

	if btotal > 0 then
		local all = built or bdone >= btotal
		local detail = all and plural(btotal, "derivation") or bdone .. " of " .. btotal
		if state.lens and not state.structured and not all then
			detail = state.builds_seen .. " of " .. btotal .. " started"
			bdone = math.max(0, state.builds_seen - 1)
		end
		add("build", "Build", all and "done" or "running", detail, bdone / btotal)
	else
		add("build", "Build", evaluated and "skipped" or "pending", evaluated and "nothing new" or "")
	end

	if activates(state.argv) then
		local verb = state.argv[2]
		local label = verb == "boot" and "Install" or verb == "dry-activate" and "Preview" or "Activate"
		local units = 0
		for _, g in p.groups do
			units += #g.units
		end
		local status = state.phase == "done" and "done" or p.activation and "running" or "pending"
		add("activate", label, status, status == "pending" and "" or units > 0 and plural(units, "unit") or status == "done" and "done" or "applying")
	end

	if not live and state.phase ~= "done" then
		local broken = 0
		for i, stage in list do
			if stage.status == "running" then
				broken = i
			end
		end
		if broken == 0 and state.phase == "failed" then
			for i, stage in list do
				if stage.status == "done" or stage.status == "skipped" then
					broken = i
				end
			end
		end
		for i, stage in list do
			if i == broken then
				stage.status = state.phase == "failed" and "error" or "stopped"
				stage.detail = stage.value and stage.detail or stage.status == "error" and "failed" or "stopped"
			elseif stage.status == "running" then
				stage.status = "stopped"
			end
		end
	end
	return list
end

local STAGE_TONE = { done = "success", running = "accent", error = "error", stopped = "warning" }

local function pipeline(state: State, p: any, narrow: boolean): Node
	local cells = {}
	local stages = stages_of(state, p)
	for _, stage in stages do
		local tone = STAGE_TONE[stage.status]
		local bar
		if stage.status == "running" and not stage.value then
			bar = ui.node("progress", { key = "wait", tone = "accent", grow = 1 })
		else
			local full = stage.status == "done" or (stage.status == "error" and not stage.value)
			bar = ui.node("meter", {
				key = "bar", tone = tone or "muted", value = full and 1 or math.clamp(stage.value or 0, 0, 1),
			})
		end
		local quiet = stage.status == "pending" or stage.status == "skipped"
		local text = { prop(ui.text({ ui.span(stage.label, quiet and "muted" or stage.status == "error" and "strong error" or "strong") }), { key = "name", truncate = "end" }) }
		if not narrow then
			table.insert(text, prop(muted(stage.detail == "" and " " or stage.detail), { key = "detail", truncate = "end" }))
		end
		table.insert(cells, ui.node("col", { key = stage.id, gap = "sm", grow = 1, shrink = 1, basis = 1 / #stages, min = { w = 0 } }, {
			ui.node("row", { key = "track", align = "center" }, { bar }),
			ui.node("col", { key = "text" }, text),
		}))
	end
	return ui.node("row", { key = "stages", gap = "md", align = "start" }, cells)
end

local function builds_view(state: State): Node?
	local live = live_builds(state)
	if #live == 0 then
		return nil
	end
	local lines, bodies = {}, {}
	for i, a in live do
		if i > MAX_LIVE then
			break
		end
		local id = "a" .. a.id
		local log = a.log or {}
		table.insert(lines, {
			id = id,
			title = a.name or a.text,
			target = phase_label(a),
			detail = log[#log],
			status = "running",
			age = math.max(0, now() - a.started),
		})
		local body = {}
		if #log > 0 then
			table.insert(body, log_view("log", log, 10))
		end
		if a.drv then
			table.insert(body, ui.node("row", { key = "acts", gap = "sm" }, {
				ui.button("Copy derivation", { key = "drv", icon = "copy", size = "sm", variant = "quiet", actions = { click = "copy=" .. a.drv } }),
			}))
		end
		if #body > 0 then
			table.insert(bodies, ui.node("col", { key = id, gap = "sm" }, body))
		end
	end
	local done, total = plan_builds(state)
	local waiting = math.max(0, total - done - #live)
	local children = { ui.node("trace", { key = "live", variant = "rail", status = "running", lines = lines }, bodies) }
	if #live > MAX_LIVE then
		table.insert(children, muted("and " .. (#live - MAX_LIVE) .. " more"))
	end
	return group("building", "Building", #live .. " now" .. (waiting > 0 and " · " .. waiting .. " waiting" or ""), children)
end

local function act_menu(a: Act): { string }
	return { "Copy name", a.transfer and "Copy URL" or a.build and "Copy drv" or "Copy store path" }
end

local function transfers_view(state: State): Node?
	local live = live_transfers(state)
	if #live == 0 then
		return nil
	end
	local rows = {}
	for i, a in live do
		if i > MAX_LIVE then
			break
		end
		table.insert(rows, {
			id = "a" .. a.id,
			title = a.path or a.url or a.name,
			menu = act_menu(a),
			cells = {
				{ text = { ui.span(a.name or a.text) } },
				a.expected > 0 and ui.meter_cell(math.clamp(a.done / a.expected, 0, 1)) or "",
				{ text = { ui.span(a.expected > 0 and fmt_bytes(a.done) .. " of " .. fmt_bytes(a.expected) or a.done > 0 and fmt_bytes(a.done) or "", "muted") } },
			},
		})
	end
	local meta = #live .. " now"
	if state.plan.copies_total > 0 then
		meta ..= " · " .. state.plan.copies_done .. " of " .. plural(state.plan.copies_total, "path") .. " done"
	end
	return group("fetching", "Fetching", meta, {
		prop(ui.table({
			{ id = "name", head = "Package", grow = 1, truncate = "middle", priority = 3 },
			{ id = "bar", head = "", priority = 1 },
			{ id = "size", head = "Size", align = "end", mono = true, priority = 2 },
		}, rows, { selectable = false }), { key = "rows" }),
	})
end

local function finished_view(state: State): Node?
	local acts = finished_acts(state)
	if #acts == 0 then
		return nil
	end
	local rows = {}
	local from = math.max(1, #acts - MAX_ROWS + 1)
	for i = #acts, from, -1 do
		local a = acts[i]
		local size = a.build and fmt_time((a.ended or state.now) - a.started) or a.expected > 0 and fmt_bytes(a.expected) or ""
		table.insert(rows, {
			id = "a" .. a.id,
			title = a.drv or a.path or a.url,
			menu = act_menu(a),
			cells = {
				{ text = { ui.span(a.name or a.text) }, dot = a.failed and "error" or a.interrupted and "warning" or "success" },
				{ text = { ui.span(phase_label(a), a.failed and "error" or "muted") } },
				{ text = { ui.span(size, "muted") } },
			},
		})
	end
	local children = { prop(ui.table({
		{ id = "name", head = "Derivation", grow = 1, truncate = "middle", priority = 3 },
		{ id = "state", head = "Result", priority = 1 },
		{ id = "size", head = "Time or size", align = "end", mono = true, priority = 2 },
	}, rows, { selectable = false }), { key = "rows" }) }
	if from > 1 then
		table.insert(children, muted((from - 1) .. " earlier ones are not shown"))
	end
	return group("finished", "Finished", tostring(#acts), children, true)
end

-- The new version with only the part that changed at full strength.
local function version_spans(row: any): { Span }
	local spans = {}
	local function more(n: number)
		if n > 0 then
			table.insert(spans, ui.span(" +" .. n, "muted"))
		end
	end
	if row.from ~= "" and row.to ~= "" and row.from ~= row.to then
		table.insert(spans, ui.span(row.from, "muted"))
		more(row.from_more)
		table.insert(spans, ui.span(" → ", "dim"))
		local same = 0
		local limit = math.min(#row.from, #row.to)
		while same < limit and row.from:byte(same + 1) == row.to:byte(same + 1) do
			same += 1
		end
		-- Break at a separator so a whole component lights up.
		while same > 0 and not row.to:sub(same, same):match("[%.%-_+=]") do
			same -= 1
		end
		if same > 0 then
			table.insert(spans, ui.span(row.to:sub(1, same), "muted"))
		end
		table.insert(spans, ui.span(row.to:sub(same + 1), "strong"))
		more(row.to_more)
	elseif (row.kind == "U" or row.kind == "D" or row.kind == "C") and (row.from == "") ~= (row.to == "") then
		-- One copy among several came or went.
		table.insert(spans, ui.span((row.from == "" and "+ " .. row.to or "− " .. row.from), "muted"))
		more(math.max(row.to_more, row.from_more))
	else
		table.insert(spans, ui.span(row.to ~= "" and row.to or row.from ~= "" and row.from or "–", "muted"))
		more(math.max(row.to_more, row.from_more))
	end
	return spans
end

local function changes_view(state: State, p: any, narrow: boolean): Node?
	if #p.diff == 0 then
		return nil
	end
	local kinds = {}
	for _, kind in DIFF_KINDS do
		if (p.counts[kind.id] or 0) > 0 then
			table.insert(kinds, kind)
		end
	end
	local filter = p.counts[state.filter or ""] and state.filter or "all"
	local rows, total = {}, 0
	local short = #p.diff <= 40 and 40 or 30
	local limit = state.all_changes and MAX_DIFF or short
	for _, kind in kinds do
		if filter == "all" or filter == kind.id then
			for i, row in p.diff do
				if row.kind == kind.id then
					total += 1
					if total > limit then
						continue
					end
					table.insert(rows, {
						id = "d" .. i,
						title = kind.label .. " · " .. row.name .. " " .. row.raw,
						cells = {
							{ text = { ui.span(row.name, row.selected and "strong" or nil) }, icon = kind.icon, tone = kind.tone },
							{ text = version_spans(row) },
							{ text = { ui.span(row.size and row.size:gsub("^%-", "−") or "", "muted") } },
						},
					})
				end
			end
		end
	end
	local children = {}
	if #kinds > 1 and #p.diff > 8 then
		local items = { { id = "all", label = { ui.span("All") }, badge = not narrow and tostring(#p.diff) or nil } }
		for _, kind in kinds do
			table.insert(items, { id = kind.id, label = { ui.span(kind.label) }, badge = not narrow and tostring(p.counts[kind.id]) or nil })
		end
		table.insert(children, ui.node("tabs", { key = "filter", variant = "segmented", active = filter, items = items }))
	end
	table.insert(children, prop(ui.table({
		{ id = "package", head = "Package", grow = 1, truncate = "middle", priority = 3 },
		{ id = "version", head = "Version", grow = 1, truncate = "middle", mono = true, priority = 2 },
		{ id = "size", head = "Size", align = "end", mono = true, priority = 1 },
	}, rows, { selectable = false }), { key = "rows" }))
	if total > short then
		local label = state.all_changes and "Show fewer" or "Show all " .. total
		table.insert(children, ui.node("row", { key = "more" }, {
			ui.button(label, { key = "all", size = "sm", actions = { click = "all-changes" } }),
		}))
	end
	if p.hidden then
		table.insert(children, muted(p.hidden .. " packages with only size changes are not listed"))
	end
	return group("changes", "Package changes", tostring(#p.diff), children, running(state) or state.phase == "failed" or nil)
end

-- The inputs nix has fetched so far, until its lock file report replaces them.
local function unpacked_view(p: any): Node
	local rows = {}
	for i = math.max(1, #p.unpacked - 7), #p.unpacked do
		local source = p.unpacked[i]
		table.insert(rows, {
			id = "source" .. i,
			cells = {
				{ text = { ui.span(source.name) }, icon = "check", tone = "success" },
				{ text = { ui.span(source.rev, "muted") } },
			},
		})
	end
	return group("fetched", "Flake inputs", #p.unpacked .. " fetched", {
		prop(ui.table({
			{ id = "input", head = "Input", grow = 1, truncate = "middle", priority = 2 },
			{ id = "revision", head = "Revision", grow = 1, mono = true, priority = 1 },
		}, rows, { selectable = false }), { key = "rows" }),
	})
end

local function inputs_view(state: State, p: any): Node?
	if #p.updates == 0 then
		local _, total = plan_builds(state)
		local early = running(state) and total == 0 and state.plan.copies_total == 0 and not p.compared and not p.activation
		return early and #p.unpacked > 0 and unpacked_view(p) or nil
	end
	local rows = {}
	for i, entry in p.updates do
		local spans = {}
		for j, ref in entry.refs do
			local rev = ref:match("[?&]rev=(%x+)") or ref:match("/(%x+)[?']")
			local date = ref:match("%((%d%d%d%d%-%d%d%-%d%d)%)")
			local label = rev and #rev >= 12 and rev:sub(1, 8) or trim((ref:gsub("^→%s*", "")))
			if j > 1 then
				table.insert(spans, ui.span(" → ", "dim"))
			end
			local last = j == #entry.refs
			table.insert(spans, ui.span(date or label, last and "strong" or "muted"))
			if date and last then
				table.insert(spans, ui.span("  " .. label, "muted"))
			end
		end
		local kind = entry.change == "Added" and DIFF_KINDS[4] or entry.change == "Removed" and DIFF_KINDS[5] or DIFF_KINDS[1]
		rows[i] = {
			id = "input" .. i,
			title = entry.change .. " · " .. table.concat(entry.refs, " "),
			cells = { { text = { ui.span(entry.name) }, icon = kind.icon, tone = kind.tone }, { text = spans } },
		}
	end
	local fold = nil
	if #rows > 12 or not p.updating then
		fold = not p.updating
	end
	return group("inputs", "Flake inputs", tostring(#rows), {
		prop(ui.table({
			{ id = "input", head = "Input", grow = 1, truncate = "middle", priority = 2 },
			{ id = "revision", head = "Revision", grow = 1, truncate = "middle", mono = true, priority = 1 },
		}, rows, { selectable = false }), { key = "rows" }),
	}, fold)
end

local function activation_view(state: State, p: any): Node?
	if #p.steps == 0 and #p.groups == 0 then
		return nil
	end
	local live = running(state)
	local children = {}
	if #p.groups > 0 then
		local items = {}
		for _, g in p.groups do
			local names = {}
			for i, unit in g.units do
				if i > 24 then
					table.insert(names, "and " .. (#g.units - 24) .. " more")
					break
				end
				table.insert(names, (unit:gsub("%.service$", "")))
			end
			table.insert(items, { { ui.span(g.label, g.tone) }, { ui.span(table.concat(names, ", ")) } })
		end
		if p.system then
			table.insert(items, { { ui.span("System") }, { ui.span(store_name(p.system), "muted") } })
		end
		table.insert(children, prop(ui.kv(items), { key = "units" }))
	end
	if #p.steps > 0 then
		local lines = {}
		for i, step in p.steps do
			local last = i == #p.steps
			local status = "done"
			if last and live then
				status = "running"
			elseif last and state.phase == "failed" then
				status = "error"
			end
			lines[i] = { id = "s" .. i, title = shorten_store(step), status = status }
		end
		table.insert(children, ui.node("trace", {
			key = "steps",
			variant = live and "rail" or "summary",
			status = live and "running" or state.phase == "failed" and "error" or "done",
			summary = "All steps",
			lines = lines,
		}))
	end
	return group("activation", "Activation", nil, children)
end

local function failure_card(state: State, err: any, index: number): Node
	local found = err.found
	local build = err.drv ~= nil
	local body = {}
	local message = found and found.message or err.message or err.reason or "The build failed without a message"
	table.insert(body, prop(ui.text({ ui.span(message, "strong") }), { key = "message" }))
	if found and found.path then
		local where = found.path
		local spans = nil
		if not build then
			local rel = source_path(where)
			for _, root in { strs(state.root) or "", tern.getenv("NH_FLAKE") or "", (tern.getenv("HOME") or "") .. "/dotfiles" } do
				if rel ~= where and root ~= "" and tern.fs.exists(root .. "/" .. rel) then
					where = root .. "/" .. rel
					break
				end
			end
			if tern.fs.exists(where) then
				spans = { ui.path(where), ui.span(":" .. found.line .. ":" .. found.col, "muted") }
			end
		end
		table.insert(body, prop(ui.text(spans or { ui.span(where .. ":" .. found.line .. ":" .. found.col, "muted") }), { key = "where", truncate = "middle" }))
	end
	if found and found.code then
		table.insert(body, ui.node("code", {
			key = "code",
			text = found.code,
			lang = found.path:match("%.(%w+)$"),
			numbers = true,
			start = found.first,
			marks = { { line = found.line, tone = "error" } },
		}))
	end
	local log = err.log or {}
	if #log > 0 then
		table.insert(body, group("log", "Build log", "last " .. plural(#log, "line"), { log_view("text", log, 14) }, found ~= nil and found.code ~= nil))
	end
	local buttons = {}
	if build then
		table.insert(buttons, ui.button("Copy log command", {
			key = "cmd", icon = "terminal", size = "sm", title = "nix log " .. err.drv, actions = { click = "copy=nix log " .. err.drv },
		}))
	end
	table.insert(buttons, ui.button("Copy error", { key = "raw", icon = "copy", size = "sm", variant = build and "quiet" or nil, actions = { click = "copy-error=" .. index } }))
	table.insert(body, ui.node("row", { key = "acts", gap = "sm", wrap = true }, buttons))
	return ui.card({ ui.span(build and err.name or "Evaluation error", "strong") }, { ui.node("col", { key = "body", gap = "md" }, body) }, {
		key = "error" .. index,
		icon = "x-circle",
		tone = "error",
		meta = build and err.reason or nil,
	})
end

local function failures(state: State, p: any): { Node }
	local nodes, blocked = {}, {}
	for i, err in p.errors do
		if err.blocked then
			table.insert(blocked, err.name)
		elseif #nodes < 4 then
			table.insert(nodes, failure_card(state, err, i))
		end
	end
	if #nodes == 0 and state.phase == "failed" then
		local text = #p.nh_errors > 0 and table.concat(p.nh_errors, "\n") or state.note or "nh exited with status " .. tostring(state.code)
		table.insert(nodes, ui.card({ ui.span("nh stopped", "strong") }, { ui.text({ ui.span(text) }) }, {
			key = "nh-error", icon = "x-circle", tone = "error", meta = state.code and "exit " .. state.code or nil,
		}))
	end
	if #blocked > 0 then
		table.insert(nodes, prop(ui.text({ ui.span("Not built because of this: ", "muted"), ui.span(table.concat(blocked, ", "), "muted") }), { key = "blocked" }))
	end
	return nodes
end

local function summary_view(state: State, p: any): Node?
	local _, built = plan_builds(state)
	local same = p.size_delta == nil or p.size_delta:match("^%s*0 ") ~= nil
	if built == 0 and state.plan.copies_total == 0 and #p.diff == 0 and same then
		if state.lens and not state.structured and not p.compared then
			return nil
		end
		return ui.node("empty", {
			key = "same", variant = "inline", frame = true, icon = "check",
			title = "Already up to date", text = "Nothing to build or fetch, and no package changed.",
		})
	end
	local items = {}
	if p.size_delta then
		table.insert(items, {
			label = "Closure",
			value = same and "Same size" or (p.size_delta:gsub("^%-", "−")),
			sub = same and p.size_to or p.size_from .. " → " .. p.size_to,
		})
	end
	if #p.diff > 0 then
		local kinds = {}
		for _, kind in DIFF_KINDS do
			if (p.counts[kind.id] or 0) > 0 then
				table.insert(kinds, kind)
			end
		end
		table.sort(kinds, function(a, b)
			return p.counts[a.id] > p.counts[b.id]
		end)
		local parts = {}
		for i = 1, math.min(3, #kinds) do
			parts[i] = p.counts[kinds[i].id] .. " " .. kinds[i].label:lower()
		end
		table.insert(items, { label = "Packages", value = tostring(#p.diff), sub = table.concat(parts, " · ") })
	end
	if p.paths_from and p.paths_from ~= p.paths_to then
		local delta = (tonumber(p.paths_to) or 0) - (tonumber(p.paths_from) or 0)
		table.insert(items, {
			label = "Store paths",
			value = (delta > 0 and "+" or "−") .. math.abs(delta),
			sub = p.paths_from .. " → " .. p.paths_to,
		})
	end
	return #items > 0 and prop(ui.stats(items), { key = "stats" }) or nil
end

local LAUNCHER = {
	{ target = "os", title = "NixOS", items = {
		{ "build", "Build", "Build it without activating", "box" },
		{ "switch", "Switch", "Activate now and make it the boot default", "rocket" },
		{ "boot", "Boot", "Use it from the next boot", "power" },
		{ "test", "Test", "Activate now, forget it on reboot", "flame" },
		{ "dry-activate", "Dry activate", "Show which units would change", "activity" },
	} },
	{ target = "home", title = "Home Manager", items = {
		{ "build", "Build", "Build it without activating", "box" },
		{ "switch", "Switch", "Activate the new generation", "rocket" },
	} },
}

local function launcher_ids(): { string }
	local ids = {}
	for _, section in LAUNCHER do
		for _, item in section.items do
			table.insert(ids, section.target .. " " .. item[1])
		end
	end
	return ids
end

local function launcher_view(state: State): Node
	local children = {
		ui.node("row", { key = "head", gap = "sm", align = "center" }, {
			ui.text({ ui.span("NixOS and Home Manager", "title") }),
			muted(tern.getenv("NH_FLAKE") or ""),
		}),
	}
	local selected = state.selected or "os build"
	for _, section in LAUNCHER do
		local rows = {}
		for _, item in section.items do
			local id = section.target .. " " .. item[1]
			local on = id == selected
			table.insert(rows, ui.node("item", {
				key = item[1], label = { ui.span(item[2], "strong") }, detail = item[3], icon = item[4],
				hint = on and { "enter" } or nil, actions = { click = "start=" .. id },
			}))
		end
		local target, verb = selected:match("^(%S+) (%S+)$")
		table.insert(children, group(section.target, section.title, nil, {
			ui.node("list", {
				key = "verbs",
				selected = target == section.target and ("main.page." .. section.target .. ".body.verbs." .. verb) or nil,
			}, rows),
		}))
	end
	return ui.node("col", { key = "page", gap = "lg" }, children)
end

local function legend(state: State): Node
	local keys
	if state.phase == "idle" then
		keys = { { "↑↓", "choose" }, { "enter", "run" }, { "q", "close" } }
	elseif running(state) then
		keys = { { "s", "stop" } }
	else
		keys = { { "r", "rerun" }, { "q", "close" } }
	end
	local spans = {}
	for i, entry in keys do
		if i > 1 then
			table.insert(spans, ui.span("   "))
		end
		table.insert(spans, ui.span(entry[1], "key"))
		table.insert(spans, ui.span(" " .. entry[2], "muted"))
	end
	return ui.row({ ui.text(spans) })
end

local function view(state: State, cx: BlockCx?): BlockView
	if #state.argv == 0 then
		return { main = ui.col({ launcher_view(state) }), dock = legend(state) }
	end
	local narrow = cx ~= nil and cx.cols < 64
	local p = parse_output(state)
	local live = running(state)
	local children: { Node } = { head_view(state, narrow), pipeline(state, p, narrow) }
	local function add(node: Node?)
		if node then
			table.insert(children, node)
		end
	end

	if state.note and state.phase ~= "failed" then
		add(prop(ui.text({ ui.span(state.note, "warning") }), { key = "note" }))
	end
	if state.phase == "failed" or #p.errors > 0 then
		for _, node in failures(state, p) do
			add(node)
		end
	end
	if state.phase == "done" then
		add(summary_view(state, p))
	end
	if live then
		add(builds_view(state))
		add(transfers_view(state))
		local _, total = plan_builds(state)
		if total == 0 and state.plan.copies_total == 0 and not p.compared and not p.activation and #p.updates == 0 and #p.unpacked == 0 and not state.lens then
			add(ui.node("empty", {
				key = "evaluating", icon = "layers",
				title = p.updating and "Updating flake inputs" or "Evaluating the configuration",
				text = p.updating and "New revisions show up here as nix locks them." or "Nix lists what it will build and fetch when this is done.",
			}))
		end
		add(activation_view(state, p))
		add(inputs_view(state, p))
		add(changes_view(state, p, narrow))
	else
		add(changes_view(state, p, narrow))
		add(activation_view(state, p))
		add(inputs_view(state, p))
	end

	local extra = {}
	if #p.warnings > 0 then
		local nodes = {}
		for i, warning in p.warnings do
			nodes[i] = ui.text({ ui.span(warning) })
		end
		table.insert(extra, group("warnings", "Warnings", tostring(#p.warnings), { ui.node("col", { key = "list", gap = "sm" }, nodes) }, true))
	end
	local finished = finished_view(state)
	if finished then
		table.insert(extra, finished)
	end
	if #state.build_output > 0 then
		table.insert(extra, group("buildlog", "Build log", plural(state.build_total, "line"), { log_view("text", state.build_output, 24) }, true))
	end
	if #p.other > 0 and state.lens and live and not state.structured then
		local tail = {}
		for i = #p.other, 1, -1 do
			if #tail == 3 then
				break
			elseif not p.other[i]:match("^Using saved setting for ") then
				table.insert(tail, 1, prop(ui.text({ ui.span(p.other[i], "muted") }), { key = "line" .. i, truncate = "end" }))
			end
		end
		if #tail > 0 then
			table.insert(extra, ui.node("col", { key = "tail" }, tail))
		end
	elseif #p.other > 0 then
		local from = math.max(1, #p.other - 400 + 1)
		table.insert(extra, group("other", "Nix output", plural(#p.other, "line"), {
			log_view("text", table.move(p.other, from, #p.other, 1, {}), 24),
		}, true))
	end
	if #extra > 0 then
		add(ui.node("col", { key = "extra", gap = "sm" }, extra))
	end
	return { main = ui.col({ ui.node("col", { key = "page", gap = "lg" }, children) }), dock = legend(state) }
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
	if state.phase == "done" and (state.raw_bytes or 0) > 0 then
		state.plan.dl_bytes_total = state.raw_bytes
	end
	local broken = {}
	if state.phase == "failed" then
		for _, err in parse_output(state).errors do
			if err.drv and not err.blocked then
				broken[err.drv] = true
			end
		end
	end
	local stamp = now()
	for _, act in pairs(state.acts) do
		act.failed = act.failed or broken[act.drv or ""] == true
		if not act.stopped then
			act.stopped = true
			act.interrupted = state.phase ~= "done" and not act.failed
			act.ended = stamp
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
	state.error_meta, state.builds_planned, state.filter = {}, 0, nil
	state.eval_ms, state.all_changes = nil, nil
	state.root = cx.cwd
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
					on_line(state, line)
				end,
				stderr = function(line)
					on_line(state, line)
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
			if not state.eval_ms then
				local _, builds = plan_builds(state)
				if builds > 0 or state.plan.copies_total > 0 then
					state.eval_ms = state.now - state.started
				end
			end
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
		builds_planned = 0,
		error_meta = {},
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

local function view_event(state: State, ev: UiEvent, cx: any)
	local text: string? = nil
	if ev.act == "all-changes" then
		state.all_changes = not state.all_changes
	elseif ev.act == "copy" then
		text = strs(ev.value)
	elseif ev.act == "copy-error" then
		local err = parse_output(state).errors[tonumber(ev.value) or 0]
		text = err and err.raw
	else
		local a = state.acts[(tostring(ev.item or ""):gsub("^a", ""))]
		if a and ev.act == "Copy name" then
			text = a.name
		elseif a and (ev.act == "Copy URL" or ev.act == "Copy drv" or ev.act == "Copy store path") then
			text = a.url or a.drv or a.path
		end
	end
	if text then
		cx:copy(text)
		cx:toast("success", "Copied", text:match("^[^\n]*"):sub(1, 80))
	end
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
			state.filter = strs(saved.filter)
			state.eval_ms = tonumber(saved.eval_ms)
			state.root = cx.cwd
			if type(saved.error_meta) == "table" then
				state.error_meta = saved.error_meta
			end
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

	font = "sans",

	title = function(state)
		if #state.argv == 0 then
			return "NH"
		end
		local label = status_of(state)
		return "nh " .. table.concat(state.argv, " ") .. " · " .. label
	end,

	view = view,

	key = function(state, key, cx)
		if #state.argv == 0 then
			local ids = launcher_ids()
			local at = table.find(ids, state.selected or ids[1]) or 1
			if key.name == "down" or key.name == "j" then
				state.selected = ids[at % #ids + 1]
				return true
			elseif key.name == "up" or key.name == "k" then
				state.selected = ids[(at - 2) % #ids + 1]
				return true
			elseif key.name == "enter" then
				start(state, cx, split_args(ids[at]))
				return true
			end
		end
		if key.name == "r" and not running(state) and #state.argv > 0 then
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
		if ev.ev == "select" then
			state.filter = strs(ev.item)
			return
		elseif ev.ev ~= "action" then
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
		else
			view_event(state, ev, cx)
		end
	end,

	save = function(state)
		local kept, order = {}, {}
		local finished = finished_acts(state)
		for i = math.max(1, #finished - MAX_ROWS + 1), #finished do
			kept[finished[i].id] = finished[i]
		end
		for _, live in { live_builds(state), live_transfers(state) } do
			for _, act in live do
				kept[act.id] = act
			end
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
			filter = state.filter,
			eval_ms = state.eval_ms,
			error_meta = state.error_meta,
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
		state.now = now()
		on_line(state, line.text)
	end,
	finish = function(state, status)
		finish_run(state, status)
	end,
	view = function(state)
		return view(state, nil).main
	end,
	event = function(state, ev, cx)
		if ev.ev == "select" then
			state.filter = strs(ev.item)
		elseif ev.ev == "action" then
			view_event(state, ev, cx)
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
