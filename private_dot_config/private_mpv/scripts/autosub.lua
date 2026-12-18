-- Download subtitles with subliminal when a local video has none.
-- Subtitles go to <video dir>/Subs when the video sits at least `min_depth` folders below $HOME
-- (e.g. ~/Downloads/Show/) or anywhere on a mounted drive (`media_dirs`), otherwise to `cache_dir`.
-- Both are searched via sub-file-paths. Matches for the wrong episode are dropped.
-- Options: script-opts/autosub.conf.
-- Manual (forced) download: script-binding autosub/download, which re-downloads every subtitle and
-- syncs it to the audio with alass, hash matches included

local mp = require("mp")
local msg = require("mp.msg")
local options = require("mp.options")
local utils = require("mp.utils")

local opts = {
	auto = true, -- download on file load when no subtitle track exists
	languages = "en", -- comma-separated IETF codes, e.g. "en,ru"
	providers = "", -- comma-separated, empty = subliminal defaults
	min_score = 0, -- 0..100
	subs_dir = "Subs", -- folder next to the video, must also be in sub-file-paths
	min_depth = 2, -- Minimum depth from home to create subs_dir
	media_dirs = "/run/media,/media,/mnt", -- comma-separated mount roots, videos below them always use subs_dir
	cache_dir = "~~cache/subs", -- fallback for videos in shallow or non-home folders
	strict = true, -- drop subtitles not matching season+episode (or title for movies)
	sync = true, -- sync subtitles with alass on manual (forced) download
}
options.read_options(opts, "autosub")

local cache_dir = mp.command_native({ "expand-path", opts.cache_dir })
if not cache_dir or cache_dir:sub(1, 1) ~= "/" then
	-- ~~ paths don't expand without a config dir (e.g. --no-config)
	local base = os.getenv("XDG_CACHE_HOME") or ((os.getenv("HOME") or "/tmp") .. "/.cache")
	cache_dir = base .. "/mpv/subs"
end

-- sub-file-paths doesn't expand ~~ paths, so register the cache folder here
local sub_paths = mp.get_property_native("sub-file-paths", {})
table.insert(sub_paths, cache_dir)
mp.set_property_native("sub-file-paths", sub_paths)

local running = false

local function split(s)
	local out = {}
	for item in s:gmatch("[^,%s]+") do
		out[#out + 1] = item
	end
	return out
end

local function has_track(kind)
	for _, track in ipairs(mp.get_property_native("track-list", {})) do
		if track.type == kind and not (kind == "video" and (track.albumart or track.image)) then
			return true
		end
	end
	return false
end

local function local_path()
	local path = mp.get_property("path")
	if not path or path:find("^%a[%w+.-]*://") then
		return nil
	end
	return mp.command_native({ "normalize-path", path })
end

local function is_below(dir, root)
	root = root:gsub("/+$", "")
	return root ~= "" and dir:sub(1, #root + 1) == root .. "/"
end

-- <video dir>/Subs if the video is on a mounted drive or deep enough below $HOME, else the cache folder
local function target_dir(path)
	local dir = utils.split_path(path):gsub("/+$", "")
	for _, root in ipairs(split(opts.media_dirs)) do
		if is_below(dir, root) then
			return utils.join_path(dir, opts.subs_dir)
		end
	end
	local home = (os.getenv("HOME") or ""):gsub("/+$", "")
	if home ~= "" and dir:sub(1, #home + 1) == home .. "/" then
		local _, depth = dir:sub(#home + 2):gsub("[^/]+", "")
		if depth >= opts.min_depth then
			return utils.join_path(dir, opts.subs_dir)
		end
	end
	return cache_dir
end

local function run(args)
	return mp.command_native({
		name = "subprocess",
		args = args,
		capture_stdout = true,
		capture_stderr = true,
		playback_only = false,
	})
end

-- language code -> { alpha3 = "ukr", name = "Ukrainian" }, via babelfish (a subliminal dependency)
local lang_info = {}
local function resolve_languages(codes)
	local args = {
		"python3",
		"-c",
		"import sys, babelfish\nfor c in sys.argv[1:]:\n    l = babelfish.Language.fromietf(c)\n    print(c, l.alpha3, l.name)",
	}
	for _, code in ipairs(codes) do
		if not lang_info[code] then
			table.insert(args, code)
		end
	end
	if #args == 3 then
		return
	end
	local res = run(args)
	if res.status ~= 0 then
		msg.warn("cannot resolve languages: " .. (res.stderr or res.error_string or ""))
		return
	end
	for line in res.stdout:gmatch("[^\n]+") do
		local code, alpha3, name = line:match("^(%S+) (%S+) (.+)$")
		if code then
			lang_info[code] = { alpha3 = alpha3, name = name }
		end
	end
end

-- "  - [ 96.0] English subtitle from opensubtitlescom (match on series, season, ...)" -> { English = { series = true, ... } }
local function parse_matches(stdout)
	local results = {}
	for name, list in stdout:gmatch("%] ([^\n]-) subtitle from %S+ %(match on ([^\n]-)%)") do
		local set = {}
		for m in list:gmatch("[^,%s]+") do
			set[m] = true
		end
		results[name] = set
	end
	return results
end

local function plausible(m)
	if m.hash then
		return true
	elseif m.series then
		return m.season and m.episode
	end
	return m.title or false
end

-- subtitle files for `base` in `dir` written since `since`
local function new_files(dir, base, since)
	local out = {}
	for _, f in ipairs(utils.readdir(dir, "files") or {}) do
		if f:sub(1, #base + 1) == base .. "." then
			local full = utils.join_path(dir, f)
			local info = utils.file_info(full)
			if info and info.mtime >= since then
				table.insert(out, { path = full, code = f:sub(#base + 2):match("^([^.]+)%.") })
			end
		end
	end
	return out
end

-- audio track in the subtitle's language, else the selected one, else the first
local function find_audio(tracks, code)
	local info = lang_info[code] or {}
	local selected, first
	for _, t in ipairs(tracks) do
		if t.type == "audio" then
			if t.lang and (t.lang == code or t.lang == info.alpha3) then
				return t
			end
			if t.selected then
				selected = t
			end
			first = first or t
		end
	end
	return selected or first
end

-- sync `file` in place against an audio track of `video`; wavs caches extracted tracks
local function sync_file(video, file, track, wavs)
	if not track then
		return false
	end
	local index = track["ff-index"]
	if not wavs[index] then
		local tmp = os.tmpname()
		os.remove(tmp)
		local wav = tmp .. ".wav"
		local res = run({
			"ffmpeg",
			"-v",
			"error",
			"-y",
			"-i",
			video,
			"-map",
			"0:" .. index,
			"-vn",
			"-ac",
			"1",
			"-ar",
			"16000",
			wav,
		})
		if res.status ~= 0 then
			msg.warn("ffmpeg failed: " .. (res.stderr or res.error_string or ""))
			os.remove(wav)
			return false
		end
		wavs[index] = wav
	end
	local out = file:gsub("(%.[^.]+)$", ".synced%1")
	local res = run({ "alass", wavs[index], file, out })
	if res.status ~= 0 then
		msg.warn(res.error_string == "init" and "alass not found" or ("alass failed: " .. (res.stderr or "")))
		os.remove(out)
		return false
	end
	local shifts = {}
	for line in res.stdout:gmatch("shifted block[^\r\n]*") do
		table.insert(shifts, line)
	end
	msg.info(("synced %s to audio track %d: %s"):format(file, track.id, table.concat(shifts, "; ")))
	return os.rename(out, file) ~= nil
end

local function download(force)
	if running then
		mp.osd_message("autosub: already searching")
		return
	end
	local path = local_path()
	if not path then
		if force then
			mp.osd_message("autosub: not a local file")
		end
		return
	end

	local dir = target_dir(path)
	local created = not utils.file_info(dir)
	if created then
		mp.command_native({ name = "subprocess", args = { "mkdir", "-p", dir }, playback_only = false })
		if not utils.file_info(dir) then
			msg.warn("cannot create " .. dir .. ", using " .. cache_dir)
			dir, created = cache_dir, false
		end
	end
	local base = select(2, utils.split_path(path)):gsub("%.[^.]*$", "")
	local tracks = mp.get_property_native("track-list", {})
	local languages = split(opts.languages)

	-- -n: drop [...] tags (except [01x02]) before guessing, they get mistaken for the title,
	-- e.g. "Show [Ukr, Eng] [Group]/Season 01 [Ukr, Eng]/[01x01] Name [Ukr, Eng].mkv"
	local args = { "subliminal", "download", "-vv", "-d", dir, "-n", [=[s/\[(?!\d+x\d+\])[^]]*\]//g]=] }
	for _, lang in ipairs(languages) do
		table.insert(args, "-l")
		table.insert(args, lang)
	end
	for _, provider in ipairs(split(opts.providers)) do
		table.insert(args, "-p")
		table.insert(args, provider)
	end
	if opts.min_score > 0 then
		table.insert(args, "-m")
		table.insert(args, tostring(opts.min_score))
	end
	if force then
		table.insert(args, "-f")
	end
	table.insert(args, path)

	running = true
	local started = os.time()
	mp.osd_message("autosub: searching subtitles…", 3)
	msg.info("running: " .. table.concat(args, " "))

	mp.command_native_async({
		name = "subprocess",
		args = args,
		capture_stdout = true,
		capture_stderr = true,
		playback_only = false,
	}, function(success, res)
		local function finish(text)
			running = false
			if created then
				os.remove(dir) -- only succeeds while still empty
			end
			if text and local_path() == path then
				mp.osd_message("autosub: " .. text)
			end
		end
		if not success or res.error_string == "init" then
			return finish("subliminal not found")
		end
		if res.status ~= 0 then
			msg.error(res.stderr)
			return finish("subliminal failed (see console)")
		end
		msg.verbose(res.stdout)

		resolve_languages(languages)
		local matches = parse_matches(res.stdout or "")
		local kept, dropped, synced, wavs = 0, 0, 0, {}
		for _, f in ipairs(new_files(dir, base, started)) do
			local m = matches[(lang_info[f.code] or {}).name]
			if m and opts.strict and not plausible(m) then
				msg.warn("dropping " .. f.path .. ": no season/episode or title match")
				os.remove(f.path)
				dropped = dropped + 1
			else
				kept = kept + 1
				if opts.sync and force then
					mp.osd_message("autosub: syncing " .. f.code .. "…", 10)
					if sync_file(path, f.path, find_audio(tracks, f.code), wavs) then
						synced = synced + 1
					end
				end
			end
		end
		for _, wav in pairs(wavs) do
			os.remove(wav)
		end

		if kept == 0 then
			return finish(dropped > 0 and "only wrong-episode subtitles found" or "no subtitles found")
		end
		finish()
		if local_path() == path then
			-- rescan skips files already loaded, so reload the ones rewritten in place (forced re-download).
			-- Reload after the rescan: a reloaded track no longer counts as loaded and would be added twice.
			local rewritten = {}
			for _, t in ipairs(mp.get_property_native("track-list", {})) do
				if t.type == "sub" and t.external and t["external-filename"] then
					local info = utils.file_info(t["external-filename"])
					if info and info.mtime >= started then
						table.insert(rewritten, t.id)
					end
				end
			end
			mp.command("rescan-external-files reselect")
			for _, id in ipairs(rewritten) do
				mp.commandv("sub-reload", id)
			end
			if opts.sync and force then
				mp.osd_message(("autosub: %d loaded, %d synced"):format(kept, synced))
			else
				mp.osd_message(("autosub: %d loaded"):format(kept))
			end
		end
	end)
end

mp.register_event("file-loaded", function()
	if opts.auto and has_track("video") and not has_track("sub") then
		download(false)
	end
end)

mp.add_key_binding(nil, "download", function()
	download(true)
end)
