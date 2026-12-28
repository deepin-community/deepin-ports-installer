import 'dart:io';

final _semverRegex = RegExp(
  r'^\d+\.\d+\.\d+(-[0-9A-Za-z]+(\.[0-9A-Za-z]+)*)?$',
);
final _cargoVersionRegex = RegExp(r'^(\s*version\s*=\s*)"([^"]+)"');
final _pubspecVersionRegex = RegExp(r'^version:\s*(\S+)\s*$');

class _VersionInfo {
  const _VersionInfo({
    required this.cargoVersion,
    required this.pubspecVersion,
    required this.buildNumber,
  });

  final String cargoVersion;
  final String pubspecVersion;
  final int buildNumber;
}

void main(List<String> args) {
  if (args.isEmpty) {
    _printUsage();
    exit(1);
  }

  final repoRoot = File.fromUri(Platform.script).parent.parent;

  switch (args.first) {
    case 'check':
      _runCheck(repoRoot, args.sublist(1));
    case 'env':
      _runEnv(repoRoot, args.sublist(1));
    case 'bump':
      _runBump(repoRoot, args.sublist(1));
    case '-h':
    case '--help':
      _printUsage();
    default:
      stderr.writeln('Unknown subcommand: ${args.first}');
      _printUsage();
      exit(1);
  }
}

void _printUsage() {
  stderr.writeln('''
Usage:
  dart scripts/version.dart check [--tag <vX.Y.Z[-pre]>] [--github-output]
  dart scripts/version.dart env [--github-env]
  dart scripts/version.dart bump <version> [--build-number <N>]
''');
}

Never _fail(String message) {
  stderr.writeln('error: $message');
  exit(1);
}

void _verifyTagMatches(String tag, String expectedVersion) {
  if (!tag.startsWith('v')) {
    _fail("release tag '$tag' must start with 'v' (e.g. v$expectedVersion)");
  }
  final tagVersion = tag.substring(1);
  if (!_semverRegex.hasMatch(tagVersion)) {
    _fail("release tag version '$tagVersion' is not valid SemVer");
  }
  if (tagVersion != expectedVersion) {
    _fail(
      "tag/manifest mismatch: tag='$tag' ($tagVersion), "
      "manifests='$expectedVersion'",
    );
  }
}

void _runCheck(Directory repoRoot, List<String> args) {
  String? tag;
  var writeGithubOutput = false;

  for (var i = 0; i < args.length; i++) {
    switch (args[i]) {
      case '--tag':
        if (i + 1 >= args.length) _fail('Missing value for --tag');
        tag = args[++i];
      case '--github-output':
        writeGithubOutput = true;
      case '-h':
      case '--help':
        _printUsage();
        return;
      default:
        _fail('Unknown argument: ${args[i]}');
    }
  }

  final info = _readVersionInfo(repoRoot);
  if (info.cargoVersion != info.pubspecVersion) {
    _fail(
      'version mismatch: Cargo.toml=${info.cargoVersion}, '
      'app/pubspec.yaml=${info.pubspecVersion}',
    );
  }

  if (tag != null) {
    _verifyTagMatches(tag, info.cargoVersion);
  }

  final version = info.cargoVersion;
  final isPrerelease = version.contains('-');
  final output = 'version=$version\nis_prerelease=$isPrerelease\n';
  stdout.write(output);

  if (writeGithubOutput) {
    final githubOutputPath = Platform.environment['GITHUB_OUTPUT'];
    if (githubOutputPath != null && githubOutputPath.isNotEmpty) {
      File(githubOutputPath).writeAsStringSync(output, mode: FileMode.append);
    }
  }
}

void _runEnv(Directory repoRoot, List<String> args) {
  var writeGithubEnv = false;

  for (final arg in args) {
    switch (arg) {
      case '--github-env':
        writeGithubEnv = true;
      case '-h':
      case '--help':
        _printUsage();
        return;
      default:
        _fail('Unknown argument: $arg');
    }
  }

  final info = _readVersionInfo(repoRoot);
  if (info.cargoVersion != info.pubspecVersion) {
    _fail(
      'version mismatch: Cargo.toml=${info.cargoVersion}, '
      'app/pubspec.yaml=${info.pubspecVersion}',
    );
  }

  final version = info.cargoVersion;
  final env = Platform.environment;
  final isTag = env['GITHUB_REF_TYPE'] == 'tag';

  final String pkgVersion;
  final String debVersion;
  final String debFileVersion;
  if (isTag) {
    final refName = env['GITHUB_REF_NAME'] ?? '';
    _verifyTagMatches(refName, version);
    pkgVersion = version;
    debVersion = version.replaceFirst('-', '~');
    debFileVersion = debVersion;
  } else {
    final fullSha = env['GITHUB_SHA'] ?? '';
    final sha = fullSha.length >= 7 ? fullSha.substring(0, 7) : 'dev';
    pkgVersion = sha;
    debVersion = '0~git.$sha';
    debFileVersion = sha;
  }

  final flutterBuildName = version.split('-').first;
  final output =
      [
        'PKG_VERSION=$pkgVersion',
        'DEB_VERSION=$debVersion',
        'DEB_FILE_VERSION=$debFileVersion',
        'FLUTTER_BUILD_NAME=$flutterBuildName',
      ].join('\n') +
      '\n';
  stdout.write(output);

  if (writeGithubEnv) {
    final githubEnvPath = env['GITHUB_ENV'];
    if (githubEnvPath != null && githubEnvPath.isNotEmpty) {
      File(githubEnvPath).writeAsStringSync(output, mode: FileMode.append);
    }
  }
}

void _runBump(Directory repoRoot, List<String> args) {
  String? rawVersion;
  int? explicitBuildNumber;

  for (var i = 0; i < args.length; i++) {
    switch (args[i]) {
      case '--build-number':
        if (i + 1 >= args.length) _fail('Missing value for --build-number');
        final parsed = int.tryParse(args[++i]);
        if (parsed == null) _fail('Build number must be an integer');
        explicitBuildNumber = parsed;
      case '-h':
      case '--help':
        _printUsage();
        return;
      default:
        if (args[i].startsWith('-')) _fail('Unknown argument: ${args[i]}');
        if (rawVersion != null) _fail('Unexpected extra argument: ${args[i]}');
        rawVersion = args[i];
    }
  }

  if (rawVersion == null || rawVersion.isEmpty) {
    _fail('Missing version argument');
  }

  final newVersion = rawVersion.startsWith('v')
      ? rawVersion.substring(1)
      : rawVersion;
  if (!_semverRegex.hasMatch(newVersion)) {
    _fail("'$rawVersion' is not valid SemVer (expected X.Y.Z or X.Y.Z-pre)");
  }

  final info = _readVersionInfo(repoRoot);
  final newBuildNumber =
      explicitBuildNumber ??
      (newVersion != info.pubspecVersion
          ? info.buildNumber + 1
          : info.buildNumber);
  _validateBuildNumber(newBuildNumber);

  _writeCargoVersion(File('${repoRoot.path}/Cargo.toml'), newVersion);
  _writePubspecVersion(
    File('${repoRoot.path}/app/pubspec.yaml'),
    newVersion,
    newBuildNumber,
  );
  _updateCargoLock(repoRoot);

  stdout.writeln('Updated version to $newVersion+$newBuildNumber.');
  stdout.writeln('Next steps:');
  stdout.writeln('  git diff');
  stdout.writeln('  git commit -am "chore(release): v$newVersion"');
  stdout.writeln(
    '  git tag -a "v$newVersion" -m "v$newVersion" && '
    'git push origin main "v$newVersion"',
  );
}

_VersionInfo _readVersionInfo(Directory repoRoot) {
  final cargoFile = File('${repoRoot.path}/Cargo.toml');
  final pubspecFile = File('${repoRoot.path}/app/pubspec.yaml');

  final cargoVersion = _readCargoVersion(cargoFile);
  if (!_semverRegex.hasMatch(cargoVersion)) {
    _fail("Cargo.toml version '$cargoVersion' is not valid SemVer");
  }

  final pubspecRaw = _readPubspecRawVersion(pubspecFile);
  final plusIndex = pubspecRaw.indexOf('+');
  if (plusIndex == -1) {
    _fail(
      "app/pubspec.yaml version '$pubspecRaw' must be '<semver>+<build_number>'",
    );
  }

  final pubspecVersion = pubspecRaw.substring(0, plusIndex);
  final buildRaw = pubspecRaw.substring(plusIndex + 1);
  if (!_semverRegex.hasMatch(pubspecVersion)) {
    _fail("app/pubspec.yaml version '$pubspecVersion' is not valid SemVer");
  }

  final buildNumber = int.tryParse(buildRaw);
  if (buildNumber == null) {
    _fail("app/pubspec.yaml build number '$buildRaw' must be an integer");
  }
  _validateBuildNumber(buildNumber);

  return _VersionInfo(
    cargoVersion: cargoVersion,
    pubspecVersion: pubspecVersion,
    buildNumber: buildNumber,
  );
}

void _validateBuildNumber(int buildNumber) {
  if (buildNumber < 1 || buildNumber > 65535) {
    _fail('Build number $buildNumber must be between 1 and 65535');
  }
}

String _readCargoVersion(File file) {
  var inWorkspacePackage = false;
  for (final line in file.readAsLinesSync()) {
    final trimmed = line.trim();
    if (trimmed == '[workspace.package]') {
      inWorkspacePackage = true;
      continue;
    }
    if (trimmed.startsWith('[')) {
      inWorkspacePackage = false;
      continue;
    }
    if (inWorkspacePackage) {
      final match = _cargoVersionRegex.firstMatch(line);
      if (match != null) return match.group(2)!;
    }
  }
  _fail('Could not find [workspace.package].version in Cargo.toml');
}

String _readPubspecRawVersion(File file) {
  for (final line in file.readAsLinesSync()) {
    final match = _pubspecVersionRegex.firstMatch(line);
    if (match != null) return match.group(1)!;
  }
  _fail('Could not find version in app/pubspec.yaml');
}

void _writeCargoVersion(File file, String newVersion) {
  final lines = file.readAsLinesSync();
  var inWorkspacePackage = false;
  var updated = false;

  for (var i = 0; i < lines.length; i++) {
    final trimmed = lines[i].trim();
    if (trimmed == '[workspace.package]') {
      inWorkspacePackage = true;
      continue;
    }
    if (trimmed.startsWith('[')) {
      inWorkspacePackage = false;
      continue;
    }
    if (inWorkspacePackage && !updated) {
      final match = _cargoVersionRegex.firstMatch(lines[i]);
      if (match != null) {
        lines[i] = lines[i].replaceFirst(
          _cargoVersionRegex,
          '${match.group(1)}"$newVersion"',
        );
        updated = true;
      }
    }
  }

  if (!updated) {
    _fail('Could not update [workspace.package].version in Cargo.toml');
  }
  file.writeAsStringSync('${lines.join('\n')}\n');
}

void _writePubspecVersion(File file, String newVersion, int newBuildNumber) {
  final lines = file.readAsLinesSync();
  var updated = false;

  for (var i = 0; i < lines.length; i++) {
    if (!updated && _pubspecVersionRegex.hasMatch(lines[i])) {
      lines[i] = 'version: $newVersion+$newBuildNumber';
      updated = true;
    }
  }

  if (!updated) {
    _fail('Could not update version in app/pubspec.yaml');
  }
  file.writeAsStringSync('${lines.join('\n')}\n');
}

void _updateCargoLock(Directory repoRoot) {
  var result = Process.runSync('cargo', [
    'update',
    '--workspace',
    '--offline',
  ], workingDirectory: repoRoot.path);
  if (result.exitCode != 0) {
    result = Process.runSync('cargo', [
      'update',
      '--workspace',
    ], workingDirectory: repoRoot.path);
  }
  stdout.write(result.stdout);
  stderr.write(result.stderr);
  if (result.exitCode != 0) {
    _fail('cargo update --workspace failed with exit code ${result.exitCode}');
  }
}
