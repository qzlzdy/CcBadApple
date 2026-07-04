#!/usr/bin/env python3
#  CcBadApple - Display Array Cluster Driver in CC:Tweaked
#  Copyright (C) 2026  Qzlzdy
#
#  This program is free software: you can redistribute it and/or modify
#  it under the terms of the GNU Affero General Public License as published
#  by the Free Software Foundation, either version 3 of the License, or
#  (at your option) any later version.
#
#  This program is distributed in the hope that it will be useful,
#  but WITHOUT ANY WARRANTY; without even the implied warranty of
#  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
#  GNU Affero General Public License for more details.
#
#  You should have received a copy of the GNU Affero General Public License
#  along with this program.  If not, see <https://www.gnu.org/licenses/>.
"""
Convert MP3 to 8-bit signed PCM (48kHz, mono) for CC:Tweaked speaker.playAudio().
Output: raw binary 8-bit PCM or Lua-compatible array.
"""

import argparse
import sys

try:
    from pydub import AudioSegment
except ImportError:
    sys.exit("pydub not installed. Run: pip install pydub")


def mp3_to_pcm(input_path: str) -> AudioSegment:
    audio = AudioSegment.from_file(input_path, format="mp3")
    audio = audio.set_frame_rate(48000).set_channels(1).set_sample_width(1)
    return audio


def main():
    parser = argparse.ArgumentParser(
        description="Convert MP3 to 8-bit signed PCM (48kHz mono) for CC:Tweaked speaker."
    )
    parser.add_argument("input", help="Input MP3 file path")
    parser.add_argument("-o", "--output", help="Output file path (prints to stdout if omitted)")
    args = parser.parse_args()

    audio = mp3_to_pcm(args.input)
    samples = list(audio.get_array_of_samples())
    total = len(samples)

    data = audio.raw_data
    if args.output:
        with open(args.output, "wb") as f:
            f.write(data)
    else:
        sys.stdout.buffer.write(data)

    src = args.output or "stdout"
    print(f"{total} samples, ~{total / 48000:.2f}s → {src}", file=sys.stderr)


if __name__ == "__main__":
    main()
