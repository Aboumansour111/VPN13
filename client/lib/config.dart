class AppConfig {
  static const appName = 'VPN13';
  // Injected by CI (--dart-define=VPN13_VERSION=1.2.<run>).
  static const version = String.fromEnvironment('VPN13_VERSION', defaultValue: '1.2.0');
  static const serversJsonUrl =
      'https://script.google.com/macros/s/AKfycbyweBnmlmUIpqNN5D1-GdUxH7hqxj7FpEbwVhHkkat4ecczIml45SpqYSH3Icp49mNNBA/exec';
}
