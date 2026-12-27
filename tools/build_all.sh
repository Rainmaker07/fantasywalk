#!/bin/sh
# Rebuild every map and journeys.json. Needs numpy scipy numba pillow.
cd "$(dirname "$0")"; R=../Fantasywalk/Resources; T=$(mktemp -d)
python3 journeys_src.py $T/j.json
for j in mountdoom lonely edoras; do python3 maps.py $T/j.json $R/Maps $j & done; wait
for j in pelargir carthag flatlands; do python3 maps.py $T/j.json $R/Maps $j & done; wait
python3 journeys_src.py $R/journeys.json $R/Maps && rm $R/Maps/*.json
