# Why didn't the app find the Mac? Looks at the Mac's own screen, answers what's asked there, and collects what the
# system noted about the app.
say() { echo "=== $1"; date +%T; }
windows() {
  osascript <<'END' 2>&1 | cut -c1-600
tell application "System Events"
  set found to ""
  repeat with someone in (every process)
    try
      repeat with pane in (every window of someone)
        set found to found & (name of someone) & ": " & (name of pane as text) & " | "
        try
          repeat with piece in (every static text of pane)
            set found to found & (value of piece as text) & " | "
          end repeat
          repeat with piece in (every button of pane)
            set found to found & "[" & (name of piece as text) & "] "
          end repeat
        end try
        set found to found & linefeed
      end repeat
    end try
  end repeat
  return found
end tell
END
}
say "windows on the Mac's own screen"
windows
screencapture -x mac-screen.png && sips --resampleHeightWidthMax 1200 -s format jpeg -s formatOptions 50 mac-screen.png --out small.jpg > /dev/null \
  && { echo "PICTURE mac-screen"; base64 -b 4000 -i small.jpg; echo "END PICTURE"; }
say "from the simulator, as a plain program"
[ -f browse ] && xcrun simctl spawn "$DEVICE" "$PWD/browse"
say "answering"
for process in UserNotificationCenter "Problem Reporter" SystemUIServer CoreServicesUIAgent; do
  osascript -e "tell application \"System Events\" to tell process \"$process\" to click button \"Allow\" of window 1" 2>&1 | cut -c1-200
done
sleep 2
windows
say "once more"
xcodebuild test-without-building -only-testing:ReVisionTests/SavingTests -project ReVision.xcodeproj -scheme ReVision \
  -destination "platform=visionOS Simulator,id=$DEVICE" -derivedDataPath build | grep -E "✔|✘"
say "what the system noted"
log show --last 25m --info --debug --style compact --predicate 'process == "mDNSResponder" OR process == "nehelper" OR process == "nesessionmanager" OR process == "UserNotificationCenter" OR subsystem == "com.apple.networkextension"' 2>/dev/null \
  | sed -E 's/<mask[^>]*>/·/g; s/<private>( <dn:[^>]*>)?/·/g' > why.log
wc -l why.log
grep -E "ReVision" why.log | cut -c1-330 | head -60
echo "- about the local network"
grep -iE "local ?network|trust|pending|policy.?denied" why.log | grep -v ReVision | cut -c25-300 | sed -E 's/0x[0-9a-f]+//g; s/\[[0-9]+:[0-9a-f]+\]//g' | sort | uniq -c | sort -rn | head -50
