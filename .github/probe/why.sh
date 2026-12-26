# why.sh "when": looks for the companion from the Mac and from the simulator, and collects what the system says about it.
bash .github/probe/look.sh "$1"
log show --last 20m --info --debug --style compact --predicate \
  '(process == "mDNSResponder" AND (eventMessage CONTAINS "ReVision" OR eventMessage CONTAINS "browse" OR eventMessage CONTAINS "dns-sd" OR eventMessage CONTAINS[c] "trust" OR eventMessage CONTAINS[c] "policy" OR eventMessage CONTAINS[c] "pending")) OR ((process == "nehelper" OR process == "UserEventAgent" OR process == "networkserviceproxy" OR process == "NetworkExtension" OR process == "UserNotificationCenter") AND (eventMessage CONTAINS[c] "local network" OR eventMessage CONTAINS "ReVision" OR eventMessage CONTAINS[c] "bonjour" OR eventMessage CONTAINS[c] "multicast"))' \
  2>/dev/null | sed -E 's/<mask[^>]*>/·/g; s/<private>( <dn:[^>]*>)?/·/g' | cut -c1-330 > why.log
wc -l why.log; grep -vE "DNSServiceQueryRecord (START|STOP)|getaddrinfo" why.log | tail -110
