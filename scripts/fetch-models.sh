#!/bin/sh
# Downloads the on-phone detectors (obstacle-alerts, path-hazards) and checks them against pinned checksums.
set -e
cd "$(dirname "$0")/.."
file=Sources/VoAIPhone/Models/YOLOv3Int8LUT.mlmodel
sum=0e32f297ad9cfc0ea8e67276867956488c7ee10dc87c057da4debc939e20b76d
url=https://ml-assets.apple.com/coreml/models/Image/ObjectDetection/YOLOv3/YOLOv3Int8LUT.mlmodel
check() { [ "$(shasum -a 256 "$1" | cut -d' ' -f1)" = "$sum" ]; }
# fetch <file> <url> <checksum>
fetch() {
  sum=$3
  if [ -f "$1" ] && check "$1"; then echo "already there: $1"; return; fi
  mkdir -p "$(dirname "$1")"
  curl -fsSL -o "$1.part" "$2"
  check "$1.part" || { rm -f "$1.part"; echo "checksum mismatch: the model was not installed" >&2; exit 1; }
  mv "$1.part" "$1"
  echo "installed: $1"
}

fetch "$file" "$url" "$sum"
# DETR ResNet50 semantic segmentation, Apple's Core ML release (Apache-2.0), pinned to one revision.
seg=Sources/VoAIPhone/Models/DETRSegmentation.mlpackage
from=https://huggingface.co/apple/coreml-detr-semantic-segmentation/resolve/7c771f8867a479d1441ac5fb0a8de31feea76bb6/DETRResnet50SemanticSegmentationF16P8.mlpackage
fetch "$seg/Manifest.json" "$from/Manifest.json" e7154240ddfd55b776642ae4f6b47d42bf8ad1b9425d97151d4d7b7875d0bf95
fetch "$seg/Data/com.apple.CoreML/model.mlmodel" "$from/Data/com.apple.CoreML/model.mlmodel" 3d3666837fe990d3948308e417949864b5c2ab0dd9f21091c755c8effa005c40
fetch "$seg/Data/com.apple.CoreML/weights/weight.bin" "$from/Data/com.apple.CoreML/weights/weight.bin" 8e0a22ecc1921f81611864434714ae1989f3e992ec04994ed22a8ead6deccce7
