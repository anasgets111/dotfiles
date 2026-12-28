
# Interactive bash becomes fish, unless fish started it or STAY is set
if [ -t 1 ] && [ "$(cat "/proc/$PPID/comm" 2>/dev/null)" != fish ] && [ -z "$STAY" ]; then
  exec fish --login
fi
