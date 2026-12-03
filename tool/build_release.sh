#!/bin/bash
# Kept for old notes: the Android APKs only, no tests. See tool/build.sh for everything.
exec "$(dirname "$0")/build.sh" android --no-tests
