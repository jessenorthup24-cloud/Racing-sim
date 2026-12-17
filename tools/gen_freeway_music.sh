#!/bin/bash
# Build 152: the Freeway Loop's hip hop playlist. Each track normalised to -15 LUFS (the soundtrack's level),
# limited at -1 dBFS, Ogg Vorbis 96 kb/s stereo, into assets/music/freeway/. Credits: data/freeway_music.json.
# Sources: Kevin MacLeod tracks (incompetech.com, CC BY 4.0); 32-bar cuts of Wikimedia Commons beats
# (Mesostic CC0; JBlanked CC BY 4.0; Antti Luode CC BY 3.0), trimmed and faded by the mp2ifsm project.
#   tools/gen_freeway_music.sh <dir with the sources>
set -euo pipefail
src=${1:?source dir}
dest=$(cd "$(dirname "$0")/.." && pwd)/assets/music/freeway
mkdir -p "$dest"
enc() {
  local in=$1 out=$2
  local i gain
  i=$(ffmpeg -nostats -hide_banner -i "$in" -af ebur128 -f null - 2>&1 | grep -E '^\s+I:' | tail -1 | awk '{print $2}')
  gain=$(python3 -c "print(round(-15-($i),2))")
  ffmpeg -v error -y -i "$in" -af "volume=${gain}dB,alimiter=limit=0.89:level=false" -ar 44100 -ac 2 -c:a libvorbis -b:a 96k "$dest/$out.ogg"
  echo "$out gain $gain dB"
}
enc "$src/km_griphop.mp3" griphop
enc "$src/km_vicious.mp3" vicious
enc "$src/km_ice_flow.mp3" ice_flow
enc "$src/gangsta.m4a" gangsta_synth
enc "$src/cookup1.m4a" cookup1
enc "$src/cookup3.m4a" cookup3
enc "$src/cookup4.m4a" cookup4
enc "$src/cookup5.m4a" cookup5
enc "$src/piano.m4a" piano_beat
enc "$src/hophip.m4a" hop_hip
