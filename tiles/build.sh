#!/data/data/com.termux/files/usr/bin/bash
# Builds camtoggle-tiles.apk in Termux. Needs: pkg install aapt2 apksigner d8 ecj zip
# The signing key is made once in ~/.camtoggle-tiles.jks - keep it: an update signed with another key won't install over the old app.
set -e
cd "$(dirname "$0")"
# classes for ecj / d8: Termux's android.jar. Resources for aapt2: the phone's own framework-res.apk
# (Termux's jars carry no resources.arsc, aapt2 needs it to know the android: attributes)
JAR=$PREFIX/share/java/android.jar; [ -f "$JAR" ] || JAR=$PREFIX/share/java/android-24.jar
RES=$HOME/.framework-res.apk
[ -s "$RES" ] || cp /system/framework/framework-res.apk "$RES" 2>/dev/null || su -c "cat /system/framework/framework-res.apk" > "$RES"
[ -s "$RES" ] || { echo "! could not read /system/framework/framework-res.apk"; exit 1; }
command -v zip >/dev/null || { echo "! zip missing: pkg install zip"; exit 1; }
echo "- classes: $JAR · resources: framework-res.apk"
KS=${CT_KS:-$HOME/.camtoggle-tiles.jks}; KP=${CT_KSPASS:-camtoggle}; KA=${CT_KSALIAS:-ct}; VC=${1:-$(tr -d "\r\n " < version.txt 2>/dev/null)}; VC=${VC:-1}   # signing key: CT_KS / CT_KSPASS / CT_KSALIAS
rm -rf build; mkdir -p build/res build/classes build/dex
echo "- resources"
aapt2 compile --dir res -o build/res.zip
aapt2 link -I "$RES" --manifest AndroidManifest.xml -o build/base.apk build/res.zip \
  --min-sdk-version 24 --target-sdk-version 29 --version-code "$VC" --version-name "1.$VC"
echo "- java"
# Termux's ecj is a wrapper that already sets the Java level (the code is plain Java 7) and maybe the classpath
CP="-cp $JAR"; grep -q 'android.*\.jar' "$(command -v ecj)" 2>/dev/null && CP=
ecj -nowarn $CP -d build/classes $(find src -name '*.java')
echo "- dex"
d8 --min-api 24 --lib "$JAR" --output build/dex $(find build/classes -name '*.class')
cp build/base.apk build/unsigned.apk
(cd build/dex && zip -q -0 ../unsigned.apk classes.dex)
command -v zipalign >/dev/null && { zipalign -f -p 4 build/unsigned.apk build/aligned.apk && mv build/aligned.apk build/unsigned.apk; }
if [ ! -f "$KS" ]; then
  echo "- new signing key: $KS"
  keytool -genkeypair -keystore "$KS" -storepass "$KP" -keypass "$KP" -alias "$KA" -keyalg RSA -keysize 2048 \
    -validity 10000 -dname "CN=camtoggle" >/dev/null 2>&1
fi
echo "- sign"
apksigner sign --v4-signing-enabled false --ks "$KS" --ks-pass "pass:$KP" --key-pass "pass:$KP" --ks-key-alias "$KA" --out camtoggle-tiles.apk build/unsigned.apk
apksigner verify camtoggle-tiles.apk && echo "- OK: $(pwd)/camtoggle-tiles.apk ($(du -k camtoggle-tiles.apk | cut -f1) KB)"
