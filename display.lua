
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

-- Display Computer for Video Wall
-- Receives full frames from master, extracts and renders its tile
--
-- Config file: /display.cfg (key=value, one per line)
--   col=0
--   row=0
--   channel=10086

-- ==================== Configuration ====================

local CONFIG_FILE = "/display.cfg"

local defaults = {
    col = -1,
    row = -1,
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
    end

    return cfg
end

local cfg = loadConfig()

local BROADCAST_CHANNEL = cfg.channel

-- Grid configuration
-- Display: 4×4 monitors, each 82×40 chars = 328×160 total
-- Image:   320×160, centered horizontally with 4px black padding on each side
local GRID_COLS = 4
local GRID_ROWS = 4
local TILE_W = 82               -- monitor width in chars
local TILE_H = 40               -- monitor height in chars
local DISP_W = GRID_COLS * TILE_W  -- 328
local DISP_H = GRID_ROWS * TILE_H  -- 160
local IMAGE_W = 320
local IMAGE_H = 160
local PAD_LEFT = math.floor((DISP_W - IMAGE_W) / 2)  -- 4
local PAD_TOP  = math.floor((DISP_H - IMAGE_H) / 2)  -- 0

-- ==================== Load position ====================

local col, row = cfg.col, cfg.row

if col < 0 or row < 0 then
    term.clear()
    term.setCursorPos(1, 1)
    print("Display Setup")
    print("=====================")
    print("")
    write("Column (0-" .. (GRID_COLS - 1) .. "): ")
    col = tonumber(read())
    write("Row (0-" .. (GRID_ROWS - 1) .. "): ")
    row = tonumber(read())
    if col and row and col >= 0 and col < GRID_COLS and row >= 0 and row < GRID_ROWS then
        cfg.col = col
        cfg.row = row
        local f = fs.open(CONFIG_FILE, "w")
        f.write("# Display Config\n")
        for k, v in pairs(cfg) do
            f.write(k .. "=" .. tostring(v) .. "\n")
        end
        f.close()
        print("Saved to " .. CONFIG_FILE)
    end
end

if not col or not row or col < 0 or col >= GRID_COLS or row < 0 or row >= GRID_ROWS then
    error("Invalid position: col=" .. tostring(col) .. " row=" .. tostring(row))
end

-- ==================== Find peripherals ====================

local monitor = peripheral.find("monitor")
if not monitor then error("No monitor attached") end
local mw, mh = monitor.getSize()
monitor.clear()
monitor.setCursorBlink(false)

local modem = peripheral.find("modem")
if not modem then error("No modem attached") end
modem.open(BROADCAST_CHANNEL)

print("Display #" .. col .. "," .. row .. " ready")
print("Monitor: " .. mw .. "x" .. mh)
print("Tile: " .. TILE_W .. "x" .. TILE_H .. "  (image " .. IMAGE_W .. "x" .. IMAGE_H .. " centered in " .. DISP_W .. "x" .. DISP_H .. ")")

-- ==================== Frame decoder & Renderer ====================

-- Each byte = 8 pixels, MSB first, 1=white, 0=black
-- Maps global display coords → image coords with centering padding
local function readPixel(frameData, gx, gy)
    local ix = gx - PAD_LEFT
    local iy = gy - PAD_TOP
    if ix < 0 or ix >= IMAGE_W or iy < 0 or iy >= IMAGE_H then
        return 0  -- black padding
    end
    local bitIndex = iy * IMAGE_W + ix
    local byteIndex = math.floor(bitIndex / 8) + 1
    local bitOffset = 7 - (bitIndex % 8)
    local byteVal = frameData:byte(byteIndex) or 0
    return bit32.band(bit32.rshift(byteVal, bitOffset), 1)
end

local function renderFrame(frameData)
    local tileStartX = col * TILE_W
    local tileStartY = row * TILE_H

    for ty = 0, TILE_H - 1 do
        if ty + 1 > mh then break end
        local gy = tileStartY + ty
        local bgChars = {}
        for tx = 0, TILE_W - 1 do
            if tx + 1 > mw then break end
            local gx = tileStartX + tx
            bgChars[#bgChars + 1] = readPixel(frameData, gx, gy) == 1 and "0" or "f"
        end
        local bgStr = table.concat(bgChars)
        local spaces = string.rep(" ", #bgStr)
        local fgStr = string.rep("0", #bgStr)
        monitor.setCursorPos(1, ty + 1)
        monitor.blit(spaces, fgStr, bgStr)
    end
end

-- ==================== Main loop ====================

local frameCount = 0
local startTime = os.clock()

print("Waiting for frames...")

while true do
    local event, side, ch, replyCh, msg, dist = os.pullEvent("modem_message")

    if ch == BROADCAST_CHANNEL and type(msg) == "table" and msg.type == "frame" then
        frameCount = frameCount + 1
        renderFrame(msg.data)

        if frameCount % 150 == 0 then
            local elapsed = os.clock() - startTime
            term.setCursorPos(1, mh)
            term.write(string.format("F:%d %.1ffps", frameCount, frameCount / elapsed))
        end
    end
end