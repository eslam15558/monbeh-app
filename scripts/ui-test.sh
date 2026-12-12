#!/usr/bin/env bash
# Emulator test for منبه (com.eslam.monbeh).
#
# Covers: install, launch, create an alarm through the UI, label, enable switch,
# edit, delete, the alarm ringing on the alarm audio stream, snooze, dismiss,
# rescheduling after a reboot, and the Firestore sync line.
# Every step leaves a screenshot under artifacts/.
#
# The script keeps going after a failed check so one report lists every problem.
set -uo pipefail

PKG="com.eslam.monbeh"
ACTIVITY="$PKG/.MainActivity"
ART="${ART_DIR:-artifacts}"
APK_DIR="${APK_DIR:-apk}"
UI_XML=/tmp/ui.xml
FAILURES=0
RUN=$(date +%H%M%S)
L1="ALM-$RUN-1"
L2="ALM-$RUN-2"
L3="ALM-$RUN-3"

mkdir -p "$ART"
: > "$ART/ui-test-summary.txt"

say() { printf '%s\n' "$*"; printf '%s\n' "$*" >> "$ART/ui-test-summary.txt"; }
ok() { say "PASS: $*"; }
bad() {
 say "FAIL: $*"
 FAILURES=$((FAILURES + 1))
 if [ -f "$UI_XML" ]; then
  { echo "  what was on screen:"; python3 scripts/ui.py texts "$UI_XML" 2>/dev/null | head -22 | sed 's/^/    /'; } >> "$ART/ui-test-summary.txt"
 fi
}

shot() { adb exec-out screencap -p > "$ART/$1.png"; say "screenshot: $ART/$1.png"; }

dump() {
 local i
 for i in 1 2 3; do
 if adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1 \
 && adb pull /sdcard/ui.xml "$UI_XML" >/dev/null 2>&1; then
 return 0
 fi
 sleep 1
 done
 say "WARN: uiautomator dump failed"
 return 1
}

has() { python3 scripts/ui.py find "$1" "$UI_XML" >/dev/null 2>&1; }

tap() {
 local pos
 if ! pos=$(python3 scripts/ui.py find "$1" "$UI_XML"); then
 bad "element not on screen: $1"; return 1
 fi
 say "tap '$1' at $pos"
 adb shell input tap $pos
 sleep 1
}

close_keyboard() {
 if adb shell dumpsys input_method 2>/dev/null | grep -q "mInputShown=true"; then
 adb shell input keyevent 4
 sleep 1
 fi
}

type_into() {
 local pos
 if ! pos=$(python3 scripts/ui.py find-input "$1" "$UI_XML"); then
 bad "field not on screen: $1"; return 1
 fi
 adb shell input tap $pos
 sleep 1
 adb shell input text "$2"
 sleep 1
 close_keyboard
 sleep 1
}

# Scrolls the form until the label is on screen, then taps it. The save button
# and the ring buttons can sit below the fold on a 1080x1920 screen.
tap_scrolled() {
 local i pos
 for i in 1 2 3 4 5; do
 if pos=$(python3 scripts/ui.py find "$1" "$UI_XML"); then
 say "tap '$1' at $pos"
 adb shell input tap $pos
 sleep 1
 return 0
 fi
 adb shell input swipe 540 1400 540 600 300
 sleep 1
 dump
 done
 bad "element not on screen after scrolling: $1"
 return 1
}

apk_path=$(ls "$APK_DIR"/*.apk 2>/dev/null | head -n 1)
if [ -z "$apk_path" ]; then
 bad "no APK found in $APK_DIR"; say "RESULT: FAIL"; exit 1
fi
say "APK: $apk_path"

adb wait-for-device
adb shell wm dismiss-keyguard >/dev/null 2>&1 || true
adb shell input keyevent 82 >/dev/null 2>&1 || true

say "--- install"
if adb install -r "$apk_path" > "$ART/install.log" 2>&1; then
 ok "APK installed"
else
 bad "adb install failed (see artifacts/install.log)"; cat "$ART/install.log"; say "RESULT: FAIL"; exit 1
fi

say "--- launch"
adb shell am force-stop "$PKG" >/dev/null 2>&1
adb shell am start -n "$ACTIVITY" > "$ART/launch.log" 2>&1
sleep 6
shot "01-launch"; dump; python3 scripts/ui.py texts "$UI_XML" > "$ART/01-launch-text.txt" 2>&1
has "المنبه" && ok "home screen rendered" || bad "home screen did not render"
if has "مفيش منبهات"; then
 ok "empty state shown"
else
 say "note: the list already has alarms (the cloud copy), so the empty state is not expected"
fi

TARGET=$(( $(date +%H) * 60 + $(date +%M) + 2 ))
if [ "$TARGET" -ge 1440 ]; then TARGET=$(( TARGET - 1440 )); fi
HH=$(printf '%02d' $(( TARGET / 60 )))
MM=$(printf '%02d' $(( TARGET % 60 )))
say "--- create alarm at $HH:$MM"

tap "منبه جديد" || true
sleep 1
shot "02-edit-new"; dump; python3 scripts/ui.py texts "$UI_XML" > "$ART/02-edit-new-text.txt" 2>&1
has "التكرار" && ok "edit screen opened" || bad "edit screen did not open"

type_into "الساعة" "$HH"
dump
type_into "الدقيقة" "$MM"
dump
type_into "اسم المنبه" "$L1"
dump
shot "03-edit-filled"

close_keyboard
dump
tap_scrolled "حفظ" || true
sleep 3
shot "04-after-save"; dump; python3 scripts/ui.py texts "$UI_XML" > "$ART/04-after-save-text.txt" 2>&1
has "$L1" && ok "alarm visible after saving" || bad "alarm not visible after saving"
has "$HH:$MM" && ok "alarm time $HH:$MM shown" || bad "alarm time $HH:$MM not shown"

say "--- cloud sync line"
SYNCED=0
for i in 1 2 3 4 5 6; do
 sleep 5
 dump || true
 if python3 scripts/ui.py texts "$UI_XML" | grep -q "متزامن"; then SYNCED=1; break; fi
done
if [ "$SYNCED" = 1 ]; then
 ok "sync reached the cloud"
else
 bad "sync line does not say متزامن"
fi
shot "05-synced"

say "--- enable switch"
if pos=$(python3 scripts/row.py pos "$L1" "$UI_XML"); then
 BEFORE=$(python3 scripts/row.py state "$L1" "$UI_XML")
 say "the new alarm's switch is $BEFORE before the tap"
 adb shell input tap $pos
 FLIP=0
 for i in 1 2 3 4 5 6; do
  sleep 2
  dump || true
  NOW=$(python3 scripts/row.py state "$L1" "$UI_XML" || true)
  if [ -n "$NOW" ] && [ "$NOW" != "$BEFORE" ]; then FLIP=1; break; fi
 done
 shot "06-switched-off"
 if [ "$FLIP" = 1 ]; then ok "switch on the new alarm toggled ($BEFORE -> $NOW)"; else bad "switch on the new alarm did not toggle (still $BEFORE)"; fi
 if [ "$BEFORE" = "true" ]; then
  has "متوقف" && ok "the row shows متوقف while the alarm is off" || bad "the row does not show متوقف while off"
 else
  has "متوقف" && bad "the row still shows متوقف after switching on" || ok "the row no longer shows متوقف"
 fi
 # put it back the way it was
 pos=$(python3 scripts/row.py pos "$L1" "$UI_XML" || true)
 if [ -n "$pos" ]; then
  adb shell input tap $pos
  BACK=0
  for i in 1 2 3 4 5 6; do
   sleep 2
   dump || true
   NOW2=$(python3 scripts/row.py state "$L1" "$UI_XML" || true)
   if [ "$NOW2" = "$BEFORE" ]; then BACK=1; break; fi
  done
  if [ "$BACK" = 1 ]; then ok "switch toggled back to $BEFORE"; else bad "switch did not toggle back (now $NOW2)"; fi
 else
  bad "the switch is not on screen for the second tap"
 fi
else
 bad "no switch found on the new alarm's row"
fi

say "--- edit the label"
tap "$L1" || true
sleep 2
dump
type_into "اسم المنبه" "$L2"
dump
close_keyboard
tap_scrolled "حفظ" || true
sleep 3
dump; shot "07-edited"
has "$L2" && ok "edited label saved" || bad "edited label not saved"

say "--- wait for the ring"
RANG=0
for i in $(seq 1 40); do
 sleep 6
 dump || true
 if has "إيقاف"; then RANG=1; say "ring appeared after ~$(( i * 6 ))s"; break; fi
done
if [ "$RANG" = 1 ]; then ok "full-screen ring screen opened"; else bad "alarm did not ring within 4 minutes"; fi
shot "08-ringing"
python3 scripts/ui.py texts "$UI_XML" > "$ART/08-ringing-text.txt" 2>&1

say "--- audio stream check"
adb shell dumpsys audio > "$ART/audio-during-ring.txt" 2>&1 || true
adb logcat -d -s Monbeh:D > "$ART/logcat-ring.txt" 2>&1 || true
if grep -qi "USAGE_ALARM" "$ART/audio-during-ring.txt"; then
 ok "a player on USAGE_ALARM is registered"
elif grep -q "ring start usage=ALARM" "$ART/logcat-ring.txt"; then
 ok "the ring service started the tone on the ALARM stream (see logcat-ring.txt)"
else
 bad "no evidence of an ALARM stream player"
fi
adb shell dumpsys activity activities > "$ART/activity-during-ring.txt" 2>&1 || true
grep -q "RingActivity" "$ART/activity-during-ring.txt" && ok "RingActivity is the foreground activity" || bad "RingActivity is not foreground"

say "--- snooze"
tap_scrolled "تأجيل" || true
sleep 4
shot "09-after-snooze"; dump; python3 scripts/ui.py texts "$UI_XML" > "$ART/09-after-snooze-text.txt" 2>&1
has "إيقاف" && bad "ring screen still up after snooze" || ok "ring screen closed after snooze"
adb shell dumpsys alarm > "$ART/alarm-after-snooze.txt" 2>&1 || true
grep -q "com.eslam.monbeh" "$ART/alarm-after-snooze.txt" && ok "a snooze alarm is scheduled" || bad "no scheduled alarm after snooze"

say "--- wait for the snooze to ring, then dismiss"
RANG=0
for i in $(seq 1 70); do
 sleep 6
 dump || true
 if has "إيقاف"; then RANG=1; break; fi
done
if [ "$RANG" = 1 ]; then
 ok "snoozed alarm rang again"
 shot "10-snooze-rang"
 tap_scrolled "إيقاف" || true
 sleep 4
 shot "11-after-dismiss"; dump
 has "إيقاف" && bad "ring screen still up after dismiss" || ok "ring screen closed after dismiss"
else
 bad "snoozed alarm did not ring within 7 minutes"
fi

say "--- reboot rescheduling"
tap "منبه جديد" || true
sleep 1
dump
TARGET=$(( $(date +%H) * 60 + $(date +%M) + 40 ))
if [ "$TARGET" -ge 1440 ]; then TARGET=$(( TARGET - 1440 )); fi
HH2=$(printf '%02d' $(( TARGET / 60 ))); MM2=$(printf '%02d' $(( TARGET % 60 )))
type_into "الساعة" "$HH2"; dump
type_into "الدقيقة" "$MM2"; dump
type_into "اسم المنبه" "$L3"; dump
if ! has "$L3"; then
 say "the label did not land, typing it once more"
 close_keyboard; dump
 tap_scrolled "اسم المنبه" || true
 sleep 1
 adb shell input text "$L3"
 sleep 1
 close_keyboard; dump
fi
tap_scrolled "حفظ" || true
sleep 3
dump; shot "12-before-reboot"
has "$L3" && ok "third alarm created" || bad "third alarm not created"
adb shell dumpsys alarm > "$ART/alarm-before-reboot.txt" 2>&1 || true
grep -q "com.eslam.monbeh" "$ART/alarm-before-reboot.txt" && ok "alarm registered with AlarmManager before reboot" || bad "alarm not registered before reboot"

adb reboot >/dev/null 2>&1 || true
adb wait-for-device
for i in $(seq 1 60); do
 BOOTED=$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')
 [ "$BOOTED" = "1" ] && break
 sleep 3
done
say "boot completed after reboot"
sleep 20
adb shell wm dismiss-keyguard >/dev/null 2>&1 || true
adb shell dumpsys alarm > "$ART/alarm-after-reboot.txt" 2>&1 || true
if grep -q "com.eslam.monbeh" "$ART/alarm-after-reboot.txt"; then
 ok "alarms are back on the schedule after the reboot"
else
 bad "no alarm for the app after the reboot"
fi
adb shell am start -n "$ACTIVITY" >/dev/null 2>&1
sleep 6
shot "13-after-reboot"; dump; python3 scripts/ui.py texts "$UI_XML" > "$ART/13-after-reboot-text.txt" 2>&1
has "$L3" && ok "alarms still listed after the reboot" || bad "alarms missing from the list after the reboot"

say "--- delete an alarm"
pos=$(python3 scripts/ui.py find "$L2" "$UI_XML" || true)
if [ -n "$pos" ]; then
 adb shell input swipe ${pos% *} ${pos#* } ${pos% *} ${pos#* } 800
 sleep 2
 dump
 if has "تحذف المنبه"; then
 ok "delete confirmation shown on long press"
 tap "حذف" || true
 sleep 3
 dump; shot "14-after-delete"
 has "$L2" && bad "alarm still listed after delete" || ok "alarm deleted"
 else
 bad "long press did not open the delete confirmation"
 fi
else
 bad "second alarm not found for the delete test"
fi

say "--- screen dumps for the report"
for f in "$ART"/0*-text.txt "$ART"/1*-text.txt; do
 [ -f "$f" ] || continue
 say "== $f"
 head -20 "$f"
done
if [ -f "$ART/logcat-ring.txt" ]; then
 say "== logcat (Monbeh)"
 head -20 "$ART/logcat-ring.txt"
fi

say "--- final state"
shot "15-final"
python3 scripts/ui.py texts "$UI_XML" > "$ART/15-final-text.txt" 2>&1
adb logcat -d -s Monbeh:D > "$ART/logcat.txt" 2>&1 || true

say ""
say "RESULT: $([ "$FAILURES" -eq 0 ] && echo PASS || echo "FAIL ($FAILURES)")"
exit $([ "$FAILURES" -eq 0 ] && echo 0 || echo 1)
