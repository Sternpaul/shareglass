#!/usr/bin/env bash
# Prints the UDID of the newest available iPhone simulator.
set -euo pipefail
xcrun simctl list devices available -j | jq -r '
  [.devices | to_entries[]
   | select(.key | test("iOS"))
   | .value[]
   | select(.name | startswith("iPhone"))]
  | last | .udid'
