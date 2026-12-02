#!/usr/bin/env bash
# Wrapper launched as a transient systemd service (sudo systemd-run), so it runs in
# the system cgroup and survives the Claude Code session / terminal closing.
# Starts the CSV compactor in the background, then runs the resumable 5-rep matrix
# in the foreground. When the matrix finishes, this exits and the compactor's
# `while pgrep run_matrix` loop ends too.
cd /home/hugo/cc-lab || exit 1
echo "[service] start $(date +%F' '%T)"
bash /home/hugo/cc-lab/compactor.sh >> /home/hugo/cc-lab/compactor.log 2>&1 &
export REPS=5 CGREPLAY_PCAP=drop
bash /home/hugo/cc-lab/run_matrix.sh
echo "[service] matrix finished $(date +%F' '%T)"
