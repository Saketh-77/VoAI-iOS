#!/bin/sh
# Downloads the on-phone object detector (obstacle-alerts) and checks it against the pinned checksum.
set -e
cd "$(dirname "$0")/.."
file=Sources/VoAIPhone/Models/YOLOv3Int8LUT.mlmodel
sum=0e32f297ad9cfc0ea8e67276867956488c7ee10dc87c057da4debc939e20b76d
url=https://ml-assets.apple.com/coreml/models/Image/ObjectDetection/YOLOv3/YOLOv3Int8LUT.mlmodel
check() { [ "$(shasum -a 256 "$1" | cut -d' ' -f1)" = "$sum" ]; }
if [ -f "$file" ] && check "$file"; then echo "model already there"; exit 0; fi
curl -fsSL -o "$file.part" "$url"
check "$file.part" || { rm -f "$file.part"; echo "checksum mismatch: the model was not installed" >&2; exit 1; }
mv "$file.part" "$file"
echo "model installed"
