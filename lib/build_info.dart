/// Build info — CI `--dart-define BUILD_SHA=<sha7>` bhejta hai, warna "local".
const String kAppVersion = '2.36.0+2066';
const String kBuildSha = String.fromEnvironment('BUILD_SHA', defaultValue: 'local');