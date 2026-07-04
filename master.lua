--  CcBadApple - Display Array Cluster Driver in CC:Tweaked
--  Copyright (C) 2026  Qzlzdy
--
--  This program is free software: you can redistribute it and/or modify
--  it under the terms of the GNU Affero General Public License as published
--  by the Free Software Foundation, either version 3 of the License, or
--  (at your option) any later version.
--
--  This program is distributed in the hope that it will be useful,
--  but WITHOUT ANY WARRANTY; without even the implied warranty of
--  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
--  GNU Affero General Public License for more details.
--
--  You should have received a copy of the GNU Affero General Public License
--  along with this program.  If not, see <https://www.gnu.org/licenses/>.

-- Architecture: 1 master + 16 display computers, connected via wired modem
-- Master: speaker for audio, modem for broadcasting video frames
-- Sync: audio-driven (48kHz PCM), each video frame = 3200 audio samples
--
-- Resource files should be placed in computer storage.
-- Config file: /master.cfg (key=value, one per line)
--   audio=/BadApple.pcm
--   video=/BadApple.frames
--   fps=10
--   channel=10086

-- ==================== Configuration ====================

local CONFIG_FILE = "/master.cfg"

local defaults = {
    audio = "/BadApple.pcm",
    video = "/BadApple.frames",
    fps = 10,
    channel = 10086,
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
        local f = fs.open(CONFIG_FILE, "w")
        f.write("# Master Config\n")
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
local FRAME_SIZE = 6400  -- 320*160 / 8 bits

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
    return name
end

local speaker = findPeripheral("speaker")
local modem = findPeripheral("modem")

modem.open(REPLY_CHANNEL)

print("=== Master Controller ===")
print("Config: " .. CONFIG_FILE)
print("Audio:  " .. cfg.audio)
print("Video:  " .. cfg.video)
print("FPS:    " .. FPS)
print("Chan:   " .. BROADCAST_CHANNEL)

-- ==================== Resource Loading ====================

local function loadBinary(path, label)
    if not fs.exists(path) then
        error(label .. " not found: " .. path)
    end
    local f = fs.open(path, "rb")
    local data = f.readAll()
    f.close()
    print(label .. ": " .. string.format("%.2f", #data / 1024 / 1024) .. " MB")
    return data
end

local audioData = loadBinary(cfg.audio, "audio")
local videoData = loadBinary(cfg.video, "video")

local totalFrames = math.floor(#videoData / FRAME_SIZE)
local totalAudioFrames = math.floor(#audioData / SAMPLES_PER_FRAME)
local playableFrames = math.min(totalFrames, totalAudioFrames)
print("Total frames: " .. playableFrames)
print("Duration: " .. string.format("%.1f", playableFrames / FPS) .. "s")

-- ==================== Audio Helper ====================

-- Convert signed bytes (two's complement) to Lua numbers (-128..127)
local function bytesToAmplitudes(data, start, len)
    local t = {}
    local finish = math.min(start + len - 1, #data)
    for i = start, finish do
        local b = data:byte(i)
        t[#t + 1] = b > 127 and (b - 256) or b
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
