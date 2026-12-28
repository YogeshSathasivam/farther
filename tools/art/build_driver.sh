#!/bin/sh
# Builds the driver's arms. Uses the Python that ships with Blender, because it has numpy.
cd "$(dirname "$0")/../.."
PY="$(ls -d /Applications/Blender.app/Contents/Resources/*/python/bin/python3* | head -1)"
exec "$PY" tools/art/build_driver.py "$@"
