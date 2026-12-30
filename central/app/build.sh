#!/bin/bash
# Compila o APK sem Gradle: javac -> d8 -> aapt2 -> zipalign -> apksigner (chave de debug)
set -e
BT=/opt/android/build-tools/34.0.0; AJ=/opt/android/platforms/android-25/android.jar
cd /work; rm -rf out; mkdir -p out/classes out/test keys
echo "== testes do parser"; javac -encoding UTF-8 -d out/test src/app/etios/central/Elm.java test/ElmTest.java; java -cp out/test ElmTest
echo "== teste de queda do adaptador"; javac -encoding UTF-8 -d out/test src/app/etios/central/Congelado.java test/CongeladoTest.java; java -cp out/test CongeladoTest
echo "== teste da direção"; javac -encoding UTF-8 -d out/test src/app/etios/central/Direcao.java test/DirecaoTest.java; java -cp out/test DirecaoTest
echo "== teste dos links de mapa"; javac -encoding UTF-8 -d out/test src/app/etios/central/LinkMapa.java test/LinkMapaTest.java; java -cp out/test LinkMapaTest
echo "== teste do nome da música"; javac -encoding UTF-8 -d out/test src/app/etios/central/NomeMusica.java test/NomeMusicaTest.java; java -cp out/test app.etios.central.NomeMusicaTest
echo "== teste do volume da música"; javac -encoding UTF-8 -d out/test src/app/etios/central/VolumeMusica.java test/VolumeMusicaTest.java; java -cp out/test app.etios.central.VolumeMusicaTest
echo "== compilando"; javac -encoding UTF-8 -source 8 -target 8 -bootclasspath $AJ -Xlint:-options -d out/classes $(find src -name '*.java')
$BT/d8 --min-api 21 --lib $AJ --output out $(find out/classes -name '*.class')
mkdir -p out/res && $BT/aapt2 compile --dir res -o out/res/res.zip
$BT/aapt2 link --manifest AndroidManifest.xml -I $AJ -o out/base.apk out/res/res.zip
(cd out && zip -q base.apk classes.dex)
$BT/zipalign -f 4 out/base.apk out/aligned.apk
[ -f keys/debug.keystore ] || keytool -genkeypair -keystore keys/debug.keystore -storepass android -keypass android -alias androiddebugkey -dname "CN=Android Debug,O=Android,C=US" -keyalg RSA -keysize 2048 -validity 10000 >/dev/null 2>&1
$BT/apksigner sign --ks keys/debug.keystore --ks-pass pass:android --out out/etios.apk out/aligned.apk
$BT/apksigner verify out/etios.apk && ls -l out/etios.apk && sha1sum out/etios.apk
