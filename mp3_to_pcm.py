#!/usr/bin/env python3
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
    parser.add_argument("--lua", action="store_true", help="Output as Lua array instead of binary")
    args = parser.parse_args()

    audio = mp3_to_pcm(args.input)
    samples = list(audio.get_array_of_samples())
    total = len(samples)

    if args.lua:
        header = f"-- Converted from {args.input}\n-- {total} samples, ~{total / 48000:.2f}s at 48kHz\n\n"
        lines = ["local pcm = {"]
        for i in range(0, total, 16):
            chunk = samples[i : i + 16]
            line = "  " + ", ".join(str(v) for v in chunk)
            if i + 16 < total:
                line += ","
            lines.append(line)
        lines.append("}")
        text = header + "\n".join(lines)
        if args.output:
            with open(args.output, "w") as f:
                f.write(text)
        else:
            print(text)
    else:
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