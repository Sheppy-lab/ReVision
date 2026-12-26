# look.sh "when": whether the companion's announcement can be seen, from the Mac and from the simulator.
echo "=== $1"; date +%T; uptime
ps -Axo pid,lstart,command | grep -E "[m]DNSResponder|[d]ns-sd -R" | cut -c1-150
echo "- from the Mac"
(dns-sd -B _revision._tcp local. & sleep 3; kill $!) 2>/dev/null | tail -n +4
(dns-sd -L "Test Mac" _revision._tcp local. & sleep 2; kill $!) 2>/dev/null | tail -n +4
if [ -f browse ]; then
  echo "- from the simulator"
  xcrun simctl spawn "$DEVICE" "$PWD/browse" 2>&1 | cut -c1-400 | head -12
fi
