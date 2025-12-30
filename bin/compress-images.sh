#!/bin/bash

# bin/compress-images.sh
# Usage: ./bin/compress-images.sh image1.heic image2.jpg --out ./output_dir --text "Watermark" --copyright "© 2024 Bruce Felt"

set -e

IMAGES=()
OUT_DIR=""
WATERMARK_TEXT=""
CURRENT_YEAR=$(date +%Y)
COPYRIGHT_TEXT="© $CURRENT_YEAR Bruce Felt"
AUTHOR_NAME="Bruce Felt"
MAX_WIDTH=""
MAX_HEIGHT=""
POINT_SIZE="48"
EXPORT_METADATA=false

while [[ $# -gt 0 ]]; do
  case $1 in
    --out)
      OUT_DIR="$2"
      shift 2
      ;;
    --text)
      WATERMARK_TEXT="$2"
      shift 2
      ;;
    --copyright)
      COPYRIGHT_TEXT="$2"
      shift 2
      ;;
    --author)
      AUTHOR_NAME="$2"
      shift 2
      ;;
    --width)
      MAX_WIDTH="$2"
      shift 2
      ;;
    --height)
      MAX_HEIGHT="$2"
      shift 2
      ;;
    --pointsize)
      POINT_SIZE="$2"
      shift 2
      ;;
    --export-metadata)
      EXPORT_METADATA=true
      shift
      ;;
    *)
      IMAGES+=("$1")
      shift
      ;;
  esac
done

# Validation
if [[ -z "$OUT_DIR" ]]; then
  echo "Error: --out directory is required."
  exit 1
fi

if [[ ${#IMAGES[@]} -eq 0 ]]; then
  echo "Error: No images provided."
  exit 1
fi

if [[ -n "$MAX_WIDTH" && -n "$MAX_HEIGHT" ]]; then
  echo "Error: Cannot set both --width and --height. Please choose one to maintain aspect ratio."
  exit 1
fi

# Default to 2560 width if neither is set
if [[ -z "$MAX_WIDTH" && -z "$MAX_HEIGHT" ]]; then
  MAX_WIDTH="2560"
fi

# Build the resize geometry string
if [[ -n "$MAX_WIDTH" ]]; then
  RESIZE_GEOM="${MAX_WIDTH}x>"
else
  RESIZE_GEOM="x${MAX_HEIGHT}>"
fi

mkdir -p "$OUT_DIR"

for img in "${IMAGES[@]}"; do
  if [[ ! -f "$img" ]]; then
    echo "Warning: File $img not found, skipping."
    continue
  fi

  filename=$(basename "$img")
  filename_no_ext="${filename%.*}"
  out_path="$OUT_DIR/$filename_no_ext.webp"
  json_path="$OUT_DIR/$filename_no_ext.json"

  echo "Processing $img -> $out_path (Resize: $RESIZE_GEOM)"

  # 0. Optional: Export original metadata to JSON
  if [[ "$EXPORT_METADATA" = true ]]; then
    echo "Exporting metadata to $json_path"
    # Using the json: prefix is the most robust way to export metadata in ImageMagick 7
    magick "$img" json:"$json_path"
  fi

  # Build the magick command
  # -resize {GEOM} ensures it's resized to max dimension but only if larger
  # -strip removes all profiles and comments (EXIF/IPTC/XMP)
  
  CMD=(magick "$img" -resize "$RESIZE_GEOM" -strip)

  # 1. Add visible watermark text if provided
  if [[ -n "$WATERMARK_TEXT" ]]; then
    CMD+=(-fill "rgba(255,255,255,0.5)" -pointsize "$POINT_SIZE" -gravity SouthEast -annotate +20+20 "$WATERMARK_TEXT")
  fi

  # 2. Inject professional metadata (IPTC/XMP/EXIF)
  # We use -set to define the metadata fields that professional tools recognize
  
  # Generic Comment/Copyright
  CMD+=(-set "comment" "$COPYRIGHT_TEXT")
  CMD+=(-set "copyright" "$COPYRIGHT_TEXT")
  
  # IPTC Tags (Used by Lightroom, Photo Mechanic, etc.)
  CMD+=(-set "iptc:copyrightnotice" "$COPYRIGHT_TEXT")
  CMD+=(-set "iptc:by-line" "$AUTHOR_NAME")
  
  # XMP Tags (Modern standard)
  CMD+=(-set "xmp:Rights" "$COPYRIGHT_TEXT")
  CMD+=(-set "xmp:Creator" "$AUTHOR_NAME")

  CMD+=("$out_path")

  "${CMD[@]}"
done

echo "Done."
