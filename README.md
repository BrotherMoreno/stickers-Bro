# StickerSonido (Flutter)

Editor de stickers animados con sonido para WhatsApp + biblioteca de sonidos.

## Compilar el APK con GitHub (sin instalar nada)
1. Crea un repositorio en GitHub y sube esta carpeta:
   ```bash
   git init && git add . && git commit -m "StickerSonido"
   git branch -M main
   git remote add origin https://github.com/<tu-usuario>/<tu-repo>.git
   git push -u origin main
   ```
2. En el repo: **Actions → Build APK** se ejecuta solo con cada push (o con *Run workflow*).
3. Al terminar, entra a la ejecución y descarga **StickerSonido-apk** (sección *Artifacts*).
   Para casi todos los celulares el archivo es `StickerSonido-arm64-v8a-release.apk`.
4. Para publicar una versión descargable: `git tag v0.1.0 && git push origin v0.1.0` y el APK aparece en **Releases**.

El workflow genera la parte nativa de Android, sube `minSdk` a 24, agrega el permiso del micrófono y compila.
El APK sale firmado con la clave de depuración: sirve para instalar y probar, no para Google Play.
En el celular activa "instalar apps de orígenes desconocidos" para abrirlo.

## Puesta en marcha en local (opcional)
```bash
cd stickersonido
flutter create --project-name stickersonido --org com.tuorg .   # genera android/ e ios/ (no pisa lib/ ni pubspec.yaml)
flutter pub get
```
**Android** – `android/app/build.gradle(.kts)`: `minSdk = 24` (requerido por FFmpeg).
`android/app/src/main/AndroidManifest.xml`: añade `<uses-permission android:name="android.permission.RECORD_AUDIO"/>`.
**iOS** – `ios/Runner/Info.plist`: `NSMicrophoneUsageDescription` y `NSPhotoLibraryUsageDescription`.

```bash
flutter run            # probar en el celular
flutter build apk      # APK
```
Si falta `libwebp` o `libx264` al exportar, usa la variante completa (full-gpl) de `ffmpeg_kit_flutter_new`.

## Fases
1. Exportación: video → WebP animado 512×512 ≤ 500 KB (baja calidad/fps automáticamente).
2. Editor: recorte (máx. 10 s), recorte cuadrado, texto, vista previa con sonido.
3. Audio: grabar voz, importar, elegir de la biblioteca, mezclar con el audio original, inicio y volumen.
4. Biblioteca: 12 sonidos propios (libres de derechos), buscador, categorías, favoritos, importados.
5. Packs: "Mis stickers" agrupados por pack, compartir sticker(+audio), video con sonido o pack completo.

## Pendiente / límites
- Sticker **nativo** con sonido: depende de que WhatsApp lo permita a apps externas (sin confirmar). Hoy se comparte el WebP + audio, o el video con sonido.
- No incluye quitar fondo (requiere ML, p. ej. `google_mlkit_selfie_segmentation`).
- Código sin compilar aún: ajusta versiones de paquetes si `pub get` lo pide.
