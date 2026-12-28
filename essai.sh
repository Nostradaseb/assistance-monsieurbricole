P=$1
adb shell pm list packages | grep -i "webview\|chrome" || true
adb shell am start -a android.intent.action.VIEW -d "http://10.0.2.2:8000/$P.html" -n org.chromium.webview_shell/.WebViewBrowserActivity
for i in $(seq 1 12); do sleep 4; [ "$(timeout 15 adb get-state 2>/dev/null)" = device ] || { echo "RESULTAT $P MORT apres $i"; exit 0; }; [ $i = 6 ] && timeout 20 adb exec-out screencap -p > vue.png; [ $i -gt 6 ] && timeout 15 adb shell input swipe 500 1700 500 700 300; done
echo "RESULTAT $P VIVANT"; timeout 20 adb exec-out screencap -p > vue2.png || true
