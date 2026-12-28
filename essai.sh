P=$1
adb root; sleep 3; adb wait-for-device
case $P in
app:*) adb install app.apk; adb shell am start -n net.monsieurbricole.assistance/com.carriez.flutter_hbb.MbWebActivity --es mb_url "https://www.monsieurbricole.net/${P#app:}";;
*) adb shell "echo '_ --disable-fre --no-default-browser-check --no-first-run' > /data/local/tmp/chrome-command-line"; adb shell am set-debug-app --persistent com.android.chrome
 adb shell am start -n com.android.chrome/com.google.android.apps.chrome.Main -a android.intent.action.VIEW -d "http://10.0.2.2:8000/$P.html";;
esac
for i in $(seq 1 12); do sleep 4
 [ "$(timeout 15 adb get-state 2>/dev/null)" = device ] || { echo "RESULTAT $P MORT apres $i"; grep "GET /" /tmp/acces.log | head -3; exit 0; }
 [ $i = 5 ] && timeout 20 adb exec-out screencap -p > vue.png
 [ $i -gt 5 ] && timeout 15 adb shell input swipe 500 1700 500 700 300; done
echo "RESULTAT $P VIVANT"; grep "GET /" /tmp/acces.log | head -3; timeout 20 adb exec-out screencap -p > vue2.png || true
