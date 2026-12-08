# Xray (gomobile AAR): JNI binds these by name.
-keep class go.** { *; }
-keep class libv2ray.** { *; }
-keep interface libv2ray.** { *; }
-dontwarn go.**
-dontwarn libv2ray.**

# App services/activities are referenced from the manifest (kept by AGP); keep the VPN engine bridge intact.
-keep class com.vpn13.vpn13_client.XrayVpnService { *; }
-keep class com.vpn13.vpn13_client.core.** { *; }

# kotlinx.serialization
-keepattributes *Annotation*, InnerClasses, Signature, EnclosingMethod
-keepclassmembers @kotlinx.serialization.Serializable class ** {
    *** Companion;
    kotlinx.serialization.KSerializer serializer(...);
}
-keepclasseswithmembers class ** { kotlinx.serialization.KSerializer serializer(...); }
-keep,includedescriptorclasses class com.vpn13.vpn13_client.**$$serializer { *; }
-dontwarn kotlinx.serialization.**

# OkHttp / misc optional deps
-dontwarn okhttp3.**
-dontwarn okio.**
-dontwarn org.conscrypt.**
-dontwarn org.bouncycastle.**
-dontwarn org.openjsse.**

# AmneziaWG (JNI into org.amnezia.awg)
-keep class org.amnezia.awg.** { *; }
-dontwarn org.amnezia.awg.**

# SnakeYAML (Clash YAML import) uses reflection
-keep class org.yaml.snakeyaml.** { *; }
-dontwarn java.beans.**
-dontwarn org.yaml.snakeyaml.**

# security-crypto / Tink annotations
-dontwarn com.google.errorprone.annotations.**
-dontwarn javax.annotation.**
-dontwarn com.google.crypto.tink.**
-keep class com.google.crypto.tink.** { *; }
