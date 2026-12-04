# VPN13 Android client (native Kotlin + Jetpack Compose)

Replaces the former Flutter client (same `applicationId` `com.vpn13.vpn13_client`,
same signing env vars / `key.properties`, same versionCode scheme, so it updates in place).

```
client/
  app/src/main/kotlin/com/vpn13/vpn13_client/
    MainActivity.kt, XrayVpnService.kt, AetherProcessManager.kt, DiagnosticsStore.kt   # native layer (kept)
    core/VpnEngine.kt          # direct replacement of the old MethodChannel/EventChannel
    engine/                    # Kotlin port of xray_profile_parser + EngineRouter/AetherProfile/ConnectionDiagnostics
    data/Repositories.kt       # DataStore settings, encrypted access code, servers.json (OkHttp), Flutter-prefs migration
    ui/                        # Compose: theme, components, login/home/server sheet/settings/diagnostics
  app/src/test/...             # ported Dart unit tests
```

Build: put `libv2ray.aar` in `app/libs/` (see `.github/workflows/aether-android.yml`), optional
`libaether.so` / `libpsiphon-tunnel-core.so` in `app/src/main/jniLibs/arm64-v8a/`, then `./gradlew :app:assembleRelease`.
