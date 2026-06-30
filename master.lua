-- Master Controller for BadApple Video Wall
-- Architecture: 1 master + 24 display computers, connected via wired modem
-- Master: speaker for audio, modem for broadcasting video frames
-- Sync: audio-driven (48kHz PCM), each video frame = 3200 audio samples
--
-- Config file: /badapple_master.cfg (key=value, one per line)
--   domain=https://yangvillage.top
--   audio=BadApple.pcm
--   video=BadApple.frames
--   fps=15
--   channel=12345
--   cache=/badapple_cache

-- ==================== Configuration ====================

local CONFIG_FILE = "/badapple_master.cfg"

local defaults = {
    domain = "https://yangvillage.top",
    audio = "BadApple.pcm",
    video = "BadApple.frames",
    fps = 15,
    channel = 12345,
    cache = "/badapple_cache",
}

local function loadConfig()
    local cfg = {}
    for k, v in pairs(defaults) do cfg[k] = v end

    if fs.exists(CONFIG_FILE) then
        for line in io.lines(CONFIG_FILE) do
            local key, val = line:match("^%s*([^#=]+)%s*=%s*(.+)%s*$")
            if key and val then
                key = key:match("^%s*(.-)%s*$")
                val = val:match("^%s*(.-)%s*$")
                if defaults[key] ~= nil then
                    cfg[key] = (tonumber(val) or val)
                end
            end
        end
    else
        -- Create default config file
        local f = fs.open(CONFIG_FILE, "w")
        f.write("# BadApple Master Config\n")
        for k, v in pairs(defaults) do
            f.write(k .. "=" .. tostring(v) .. "\n")
        end
        f.close()
        print("Created default config: " .. CONFIG_FILE)
    end

    return cfg
end

local cfg = loadConfig()
local FPS = cfg.fps
local SAMPLE_RATE = 48000
local SAMPLES_PER_FRAME = SAMPLE_RATE / FPS
local FRAME_SIZE = 9600  -- 320*240 / 8 bits

local AUDIO_URL = cfg.domain .. "/" .. cfg.audio
local VIDEO_URL = cfg.domain .. "/" .. cfg.video

local BROADCAST_CHANNEL = cfg.channel
local REPLY_CHANNEL = cfg.channel + 1

-- speaker.playAudio max = 128 * 1024 = 131072 samples
-- push 4 frames of audio at a time = well within limit
local AUDIO_CHUNK_FRAMES = 4
local AUDIO_CHUNK_SAMPLES = SAMPLES_PER_FRAME * AUDIO_CHUNK_FRAMES

-- ==================== Initialization ====================

local function findPeripheral(kind)
    local name = peripheral.find(kind)
    if not name then error("No " .. kind .. " attached") end
    return peripheral.wrap(name), name
end

local speaker, speakerName = findPeripheral("speaker")
local modem, modemName = findPeripheral("modem")

modem.open(REPLY_CHANNEL)

print("=== BadApple Master Controller ===")
print("Config: " .. CONFIG_FILE)
print("Domain: " .. cfg.domain)
print("Audio:  " .. cfg.audio)
print("Video:  " .. cfg.video)
print("FPS:    " .. FPS)
print("Chan:   " .. BROADCAST_CHANNEL)
print("Speaker:" .. speakerName)
print("Modem:  " .. modemName)

-- ==================== Resource Loading ====================

local CACHE_DIR = cfg.cache

local function ensureCacheDir()
    if not fs.exists(CACHE_DIR) then
        fs.makeDir(CACHE_DIR)
    end
end

local function loadBinary(filename, url, label)
    local cachePath = fs.combine(CACHE_DIR, filename)

    -- Check local cache first
    if fs.exists(cachePath) then
        local f = fs.open(cachePath, "rb")
        local data = f.readAll()
        f.close()
        local size = #data
        print(label .. " (cached): " .. string.format("%.2f", size / 1024 / 1024) .. " MB")
        return data
    end

    -- Download from remote
    print("Downloading " .. label .. " ...")
    print("  " .. url)
    local req = http.get(url, nil, true)
    if not req then
        error("Failed to download " .. label)
    end
    local code, msg = req.getResponseCode()
    print("  HTTP " .. code .. " " .. msg)
    local data = req.readAll()
    req.close()

    -- Save to cache
    ensureCacheDir()
    local f = fs.open(cachePath, "wb")
    f.write(data)
    f.close()

    local size = #data
    print("  " .. label .. ": " .. string.format("%.2f", size / 1024 / 1024) .. " MB")
    print("  cached -> " .. cachePath)
    return data
end

local audioData = loadBinary(cfg.audio, AUDIO_URL, "audio")
local videoData = loadBinary(cfg.video, VIDEO_URL, "video")

local totalFrames = math.floor(#videoData / FRAME_SIZE)
local totalAudioFrames = math.floor(#audioData / SAMPLES_PER_FRAME)
local playableFrames = math.min(totalFrames, totalAudioFrames)
print("Total frames: " .. playableFrames)
print("Duration: " .. string.format("%.1f", playableFrames / FPS) .. "s")

-- ==================== Audio Helper ====================

-- Convert raw bytes (unsigned 0-255) to signed amplitudes (-128..127)
local function bytesToAmplitudes(data, start, len)
    local t = {}
    local finish = math.min(start + len - 1, #data)
    for i = start, finish do
        t[#t + 1] = data:byte(i) - 128
    end
    return t
end

-- ==================== Main Playback Loop ====================

local audioPos = 1
local frameNum = 0
local audioStartTime = os.clock()

local function broadcastFrame(frameData, num)
    modem.transmit(BROADCAST_CHANNEL, REPLY_CHANNEL, {
        type = "frame",
        num = num,
        data = frameData,
    })
end

print("")
print("Starting playback...")
print("Press Ctrl+T to stop")

-- Drain pending events
os.queueEvent("dummy")
os.pullEvent("dummy")

local audioDone = false
local videoDone = false

while not (audioDone and videoDone) do
    if not audioDone and audioPos <= #audioData then
        local chunkLen = math.min(AUDIO_CHUNK_SAMPLES, #audioData - audioPos + 1)
        local amplitudes = bytesToAmplitudes(audioData, audioPos, chunkLen)

        while not speaker.playAudio(amplitudes) do
            os.pullEvent("speaker_audio_empty")
        end

        local framesInChunk = math.floor(chunkLen / SAMPLES_PER_FRAME)
        for i = 1, framesInChunk do
            frameNum = frameNum + 1
            if frameNum > playableFrames then
                videoDone = true
                break
            end
            local frameStart = (frameNum - 1) * FRAME_SIZE + 1
            local frameData = videoData:sub(frameStart, frameStart + FRAME_SIZE - 1)
            broadcastFrame(frameData, frameNum)
        end

        audioPos = audioPos + chunkLen
    else
        audioDone = true
    end

    if frameNum % 15 == 0 then
        local elapsed = os.clock() - audioStartTime
        term.setCursorPos(1, 14)
        term.clearLine()
        term.write(string.format("Frame %d/%d  %.1fs/%.1fs  %.1f fps",
            frameNum, playableFrames,
            elapsed, playableFrames / FPS,
            frameNum / math.max(elapsed, 0.001)))
    end
end

print("")
print("Waiting for audio buffer to drain...")
while true do
    local _, _, _, _, _, msg = os.pullEvent("speaker_audio_empty")
    if msg == "stop" then break end
end

print("Playback complete! Frames: " .. frameNum)