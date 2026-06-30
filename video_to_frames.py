#!/usr/bin/env python3
"""
Convert video to packed binary frames for BadApple CC:Tweaked video wall.
Output: single binary file, each frame = 9600 bytes (320×240 bits, MSB first).
"""

import argparse
import subprocess
import sys
import tempfile
import os
from pathlib import Path

try:
    from PIL import Image
except ImportError:
    sys.exit("Pillow not installed. Run: pip install Pillow")


def video_to_frames(video_path: str, fps: int, width: int, height: int,
                    threshold: int = 128) -> bytes:
    """Extract frames, resize, binarize, pack as bits."""

    with tempfile.TemporaryDirectory() as tmpdir:
        # Extract frames with ffmpeg
        output_pattern = os.path.join(tmpdir, "frame_%06d.png")
        cmd = [
            "ffmpeg", "-y", "-v", "error",
            "-i", video_path,
            "-r", str(fps),
            "-s", f"{width}x{height}",
            "-pix_fmt", "gray",
            output_pattern,
        ]

        print(f"Extracting frames at {fps} fps, {width}x{height}...")
        subprocess.run(cmd, check=True)

        frame_files = sorted(Path(tmpdir).glob("frame_*.png"))
        print(f"Extracted {len(frame_files)} frames")

        # Pack each frame as bits
        all_data = bytearray()
        bytes_per_frame = width * height // 8  # 9600

        for i, fpath in enumerate(frame_files):
            img = Image.open(fpath)
            pixels = list(img.getdata())  # grayscale values 0-255

            frame_bytes = bytearray(bytes_per_frame)
            for j, p in enumerate(pixels):
                bit = 1 if p >= threshold else 0
                byte_idx = j // 8
                bit_offset = 7 - (j % 8)
                frame_bytes[byte_idx] |= bit << bit_offset

            all_data.extend(frame_bytes)

            if (i + 1) % 100 == 0:
                print(f"  Packed {i + 1}/{len(frame_files)} frames")

        return bytes(all_data)


def main():
    parser = argparse.ArgumentParser(
        description="Convert video to packed binary frames for BadApple video wall."
    )
    parser.add_argument("input", help="Input video file")
    parser.add_argument("-o", "--output", default="BadApple.frames",
                        help="Output binary file (default: BadApple.frames)")
    parser.add_argument("--fps", type=int, default=15, help="Target FPS (default: 15)")
    parser.add_argument("--width", type=int, default=320, help="Frame width (default: 320)")
    parser.add_argument("--height", type=int, default=240, help="Frame height (default: 240)")
    parser.add_argument("--threshold", type=int, default=128,
                        help="Binarization threshold 0-255 (default: 128)")
    args = parser.parse_args()

    data = video_to_frames(args.input, args.fps, args.width, args.height, args.threshold)

    with open(args.output, "wb") as f:
        f.write(data)

    total_frames = len(data) // (args.width * args.height // 8)
    print(f"Output: {args.output} ({len(data)} bytes, {total_frames} frames, "
          f"~{total_frames / args.fps:.1f}s)")


if __name__ == "__main__":
    main()