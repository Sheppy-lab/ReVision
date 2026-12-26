# why.sh "when": looks for the companion from the Mac and from the simulator, and collects what the system says about it.
bash .github/probe/look.sh "$1"
for interface in lo0 en0; do
  echo "- the details, asked for on $interface"
  (dns-sd -i $interface -L "Test Mac" _revision._tcp local. & sleep 4; kill $!) 2>/dev/null | tail -n +3
  (dns-sd -i $interface -Q "Test\\032Mac._revision._tcp.local." TXT & sleep 4; kill $!) 2>/dev/null | tail -n +3
done
log show --last 5m --info --debug --style compact --predicate 'process == "mDNSResponder"' 2>/dev/null \
  | sed -E 's/<mask[^>]*>/·/g; s/<private>( <dn:[^>]*>)?/·/g' > why.log
wc -l why.log
echo "- what became of the app's questions"
grep -E "\((ReV|browse)|PID\[[0-9]+\]\((ReV|browse)" why.log | cut -c1-300 | tail -40
grep -iE "trust|policy|pending|denied" why.log | cut -c1-260 | sort | uniq -c | sort -rn | head -20
