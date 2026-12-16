# Sourced by the scripts that run the detector. Sets CACHE and provides
# fetch(), and downloads the model and the photo they all use.

CACHE="${TMPDIR:-/tmp}/duet_media_native_bench"
mkdir -p "$CACHE"

# fetch url file: keeps a file that is already there.
fetch() {
  [ -s "$2" ] && return
  curl -sfL --retry 3 --max-time 300 -o "$2.part" "$1"
  mv "$2.part" "$2"
}

fetch "https://storage.googleapis.com/download.tensorflow.org/models/tflite/task_library/object_detection/android/lite-model_efficientdet_lite0_detection_metadata_1.tflite" "$CACHE/model.tflite"
# NASA portrait, public domain, as distributed with scikit-image.
fetch "https://raw.githubusercontent.com/scikit-image/scikit-image/v0.24.0/skimage/data/astronaut.png" "$CACHE/photo.png"

# The raw pixels that detector_bench reads. Needs ffmpeg.
raw_photo() {
  ffmpeg -loglevel error -y -i "$CACHE/photo.png" -vf scale=640:640 \
    -pix_fmt bgra -f rawvideo "$CACHE/photo.bgra"
}
