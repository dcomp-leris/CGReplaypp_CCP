#!/usr/bin/env bash
# Background CSV compactor for the 5-rep matrix. While run_matrix.sh runs, gzip the
# CSVs of COMPLETED runs (video_frames.csv older than 3 min, so the matrix's post-run
# OK check has already passed). Idempotent: once a .csv is gzipped the *.csv glob skips
# it. Keeps results/ ~5x smaller so the 800MB guard is never approached. Detached from
# any Claude session (setsid nohup), so it survives the terminal closing.
cd /home/hugo/cc-lab || exit 1
echo "compactor started $(date +%F' '%T) pid=$$"
while pgrep -f run_matrix.sh >/dev/null; do
  sudo bash -c '
    find results -name video_frames.csv -mmin +3 -type f 2>/dev/null | while IFS= read -r vf; do
      d=$(dirname "$vf"); r=$(dirname "$d")
      gzip -f "$d"/*.csv 2>/dev/null
      gzip -f "$r"/server_logs/*.csv "$r"/player_logs/*.csv 2>/dev/null
    done'
  sleep 300
done
echo "compactor exiting: matrix no longer running at $(date +%T)"
