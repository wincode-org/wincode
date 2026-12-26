import 'dart:async';

import 'package:wincode_core/wincode_core.dart';

import 'build_pc.dart';
import 'compliance.dart';
import 'config.dart';
import 'events.dart';
import 'failure.dart';
import 'preflight.dart';
import 'redact.dart';
import 'sign.dart';
import 'store.dart';
import 'upload.dart';
import 'zsign.dart';

/// What `ship` ends with, before it does anything, when it could not ask for the confirmation of its upload: no terminal,
/// CI, `--json` or `--events`.
const shipConfirmationRequired = WincodeException(
  ExitCode.usage,
  'confirmation-required',
  'ship needs your confirmation, and cannot ask here',
  why:
      'an upload cannot be taken back: the build number is used from the moment Apple has the file. ship asks you to '
      'type the name of the app before it uploads, but only at a terminal, and not in CI, with --json or with --events.',
  next:
      'run wincode ship --dry-run to read the plan, then run it in a terminal, or give --yes. Nothing was built or '
      'uploaded.',
);

/// What a step of `wincode ship` found, and the object that the step's own command prints with `--json`.
typedef ShipStep = ({List<Finding> findings, Map<String, Object?> json});

/// `wincode ship` for one app (ADR-0019): the checks that need no IPA, then `build`, `sign`, `doctor --store` (in the pc
/// lane) and `upload`, each through the code of its own command. The first step that fails ends the run, so what is
/// uploaded was built and signed by this run: `sign` reads what `build` just wrote, and `upload` what `sign` just wrote.
class Shipper {
  Shipper({
    required this.config,
    required this.lane,
    required this.buildName,
    required this.buildNumber,
    required this.pcBuild,
    required this.pcChecks,
    required this.macBuild,
    required this.environment,
    required this.redactor,
    required this.clock,
    required this.connect,
    required this.run,
    required this.zsign,
    required this.report,
    required this.progress,
    required this.readLine,
    required this.pollInterval,
    required this.selection,
    required this.command,
    this.log,
    this.events,
  });

  final WincodeConfig config;

  /// `pc` or `mac`, and the version and build number of the command line.
  final String lane;
  final String? buildName;
  final String? buildNumber;

  /// The build of each lane. The Mac lane's makes its own checks, and asks before it starts a run.
  final PcBuild pcBuild;
  final Future<ShipStep> Function({required bool dry}) macBuild;

  /// [pcBuildChecks] for this app: what would stop the pc lane's build, found before it.
  final Future<({PcBuildPlan? plan, List<Finding> findings})> Function()
  pcChecks;

  final Map<String, String> environment;
  final Redactor redactor;
  final DateTime Function() clock;
  final AscConnect connect;
  final RunProcess run;
  final ZsignRunner zsign;

  /// Where the steps' reports go, and where the pc lane's progress goes.
  final StringSink report;
  final StringSink progress;

  /// Reads the answer to upload's confirmation.
  final FutureOr<String?> Function() readLine;
  final Duration pollInterval;

  /// The options that name the app, as another command takes them (` --config <file> --app <name>`), and this whole
  /// command, for the next step of a failure.
  final String selection;
  final String command;
  final void Function(String line)? log;
  final EventWriter? events;

  PcBuildPlan? _pcPlan;

  /// Runs the steps. With [dryRun], only the checks that read this PC are made, and what the other steps would do is
  /// said: nothing is sent, built, signed or written. With [yes], nothing is asked. Gives the exit code, that of the
  /// step that failed, and the object of `--json`.
  Future<({ExitCode code, Map<String, Object?> json})> ship({
    required bool dryRun,
    required bool yes,
  }) async {
    final steps = <(String, Future<ShipStep> Function())>[
      ('checks', () => _checks(dryRun: dryRun)),
      (
        'build',
        () => lane == 'pc' ? _pcBuild(dryRun: dryRun) : macBuild(dry: dryRun),
      ),
      ('sign', () => _sign(dryRun: dryRun)),
      ('store', () => _store(dryRun: dryRun)),
      ('upload', () => _upload(dryRun: dryRun, yes: yes)),
    ];
    final done = <Map<String, Object?>>[];
    var code = ExitCode.ok;
    Map<String, Object?>? stopped;
    for (final (i, (name, work)) in steps.indexed) {
      if (i > 0) report.writeln();
      report.writeln('== ${i + 1} of ${steps.length}: $name ==');
      ShipStep result;
      try {
        result = await work();
      } on WincodeException catch (e) {
        // A question that could not be asked after all, such as at a terminal that cannot be read.
        result = _reported(_findings()..add(Finding.fail(name, e)), name);
      }
      done.add({'step': name, ...result.json});
      code = exitCodeOf(result.findings);
      if (code != ExitCode.ok) {
        final next = _next(name, result);
        report
          ..writeln()
          ..writeln(
            'wincode ship: stopped at step ${i + 1} of ${steps.length}, $name',
          )
          ..writeln('  next: $next');
        stopped = {
          'stoppedAt': name,
          'next': next,
          'error': result.json['error'],
        };
        break;
      }
    }
    if (stopped == null) {
      report
        ..writeln()
        ..writeln(
          dryRun
              ? 'wincode ship: dry run: nothing was sent, built, signed or uploaded'
              : 'wincode ship: passed, all ${steps.length} steps'
                    '${done.last['exportComplianceMissing'] == true ? '. The build is not in TestFlight yet: answer the export compliance question first (above)' : ''}',
        );
    }
    return (
      code: code,
      json: {
        'command': 'ship',
        'app': config.name,
        'lane': lane,
        'ok': code == ExitCode.ok,
        'exitCode': code.code,
        if (dryRun) 'dryRun': true,
        'steps': done,
        ...?stopped,
      },
    );
  }

  /// A new list for the findings of a step: with [events], each finding added to it is reported as it comes.
  List<Finding> _findings() =>
      events == null ? <Finding>[] : EventFindings(events!);

  /// What to run after [step] failed: only what is left to do, and never a second upload of a build that Apple may have.
  String _next(String step, ShipStep result) {
    final failure = result.findings.firstWhere((f) => f.status == 'FAIL');
    final problem = failure.problem!;
    final runId = result.json['runId'];
    final asked = const {
      'upload-cancelled',
      'confirmation-required',
    }.contains(problem.id);
    return switch (step) {
      // The run goes on, or its IPA was not downloaded: another build would pay for it twice.
      'build'
          when runId != null &&
              (result.json['conclusion'] == null ||
                  problem.exitCode == ExitCode.unavailable) =>
        'run wincode build$selection --run $runId, then wincode sign$selection, then wincode upload$selection',
      'sign' when failure.check != 'input' =>
        'fix what failed above, then run wincode sign$selection, then wincode upload$selection. The build is in the '
            'output folder, and does not have to be made again.',
      'upload' when asked =>
        'run wincode upload$selection to upload this build. Nothing was uploaded.',
      'upload' when problem.id == 'build-number-not-higher' =>
        'raise the build number, then run $command',
      'upload' when failure.check != 'upload' =>
        'fix what failed above, then run wincode upload$selection. Nothing was uploaded.',
      // Apple may have the build: its own next step says what is known.
      'upload' => problem.next ?? 'look at the builds of the app in App Store Connect before uploading again',
      _ => 'fix what failed above, then run $command',
    };
  }

  Preflight _preflight() => Preflight(
    config: config,
    ipa: _signer().output,
    environment: environment,
    redactor: redactor,
    clock: clock,
    connect: connect,
    log: log,
    run: run,
  );

  Signer _signer({EventWriter? events}) => Signer(
    config: config,
    environment: environment,
    redactor: redactor,
    clock: clock,
    connect: connect,
    run: run,
    zsignRunner: zsign,
    log: log,
    events: events,
  );

  /// Everything that can fail without an IPA: what the lane builds with, the keys, the profile, the certificate, App
  /// Store Connect with the build number, zsign and, in the pc lane, whether zsign can read the profile.
  Future<ShipStep> _checks({required bool dryRun}) async {
    final findings = _findings();
    if (lane == 'pc') {
      final checked = await pcChecks();
      _pcPlan = checked.plan;
      findings.addAll(checked.findings);
    }
    final preflight = _preflight();
    var requests = const <String>[];
    if (dryRun) {
      final dry = await preflight.dryRun();
      requests = [
        for (final r in dry.requests) ...[
          r,
          '    Authorization: Bearer <${dry.authorization}>',
        ],
      ];
      findings
        ..addAll(dry.failures)
        ..add(preflight.profileCheck())
        ..add(
          const Finding.info(
            'build-number',
            'App Store Connect was not asked whether the build number is free (--dry-run)',
          ),
        );
    } else {
      findings.addAll(await preflight.checkBeforeBuild(_pcPlan?.number));
    }
    // The signer reads the same profile, and would report the same failure again.
    if (exitCodeOf(findings) == ExitCode.ok) {
      findings.addAll(
        await _signer().checkBeforeBuild(
          dryRun: dryRun,
          profileForZsign: lane == 'pc',
        ),
      );
    }
    if (complianceWarning(config) case final warning?) findings.add(warning);
    writeFindings(findings, report);
    requests.forEach(report.writeln);
    return (
      findings: findings,
      json: {
        ...jsonOf(findings, command: 'ship', app: config.name),
        if (dryRun) 'requests': requests,
      },
    );
  }

  Future<ShipStep> _pcBuild({required bool dryRun}) async {
    // The version and the number that the checks compared, not those that pubspec.yaml may say by now.
    final plan = _pcPlan!;
    if (dryRun) {
      return _would(
        'build',
        'would build version ${plan.name}, build ${plan.number}, on this PC from the checked-out commit, with the '
            'Flutter SDK ${config.flutterVersion}, as wincode build --lane pc does. $pcLaneLicence',
      );
    }
    final findings = await pcBuild(
      config,
      buildName: plan.name,
      buildNumber: plan.number,
      environment: environment,
      progress: progress,
      host: run,
    );
    return _reported(
      _findings()..addAll(findings),
      'build',
      more: {'lane': 'pc'},
    );
  }

  Future<ShipStep> _sign({required bool dryRun}) async {
    final signer = _signer(events: events);
    if (dryRun) return _would('sign', signer.wouldSign().what);
    return _reported(
      await signer.sign(signer.defaultInput, offline: false, dryRun: false),
      'sign',
    );
  }

  /// `doctor --store` on the signed IPA, in the pc lane. Its rules describe what that lane builds, and refuse what Xcode
  /// makes of an ordinary Flutter app: a launch storyboard, for one, which Apple takes (ADR-0019).
  Future<ShipStep> _store({required bool dryRun}) async {
    if (lane != 'pc') {
      return _said(
        'doctor',
        const Finding.info(
          'store',
          'not run: the store rules describe what the pc lane builds. The IPA of the cloud Mac lane is Xcode\'s, and '
              'was checked when it was downloaded',
        ),
      );
    }
    if (dryRun) {
      return _would(
        'doctor',
        'would check the signed IPA with the store rules, as wincode doctor --store does',
      );
    }
    return _reported(
      _findings()..addAll(
        storeFindings(config, environment: environment, ipa: _signer().output),
      ),
      'doctor',
    );
  }

  Future<ShipStep> _upload({required bool dryRun, required bool yes}) async {
    if (dryRun) {
      return _would(
        'upload',
        'would check the signed IPA against App Store Connect, print its version, size and hashes, '
            '${yes ? '' : 'ask for the name of the app, '}and upload it. The requests name its size and MD5: once it '
            'is signed, wincode upload --dry-run prints them',
      );
    }
    final result = await Uploader(
      config: config,
      environment: environment,
      redactor: redactor,
      clock: clock,
      connect: connect,
      run: run,
      report: report,
      readLine: readLine,
      pollInterval: pollInterval,
      log: log,
      events: events,
    ).upload(_signer().output, dryRun: false, yes: yes);
    return (
      findings: result.findings,
      json: {
        ...jsonOf(result.findings, command: 'upload', app: config.name),
        ...result.json,
      },
    );
  }

  /// The step of [command] in a dry run: [what] it would do.
  ShipStep _would(String command, String what) =>
      _said(command, Finding.info('dry-run', what));

  /// The step of [command] when it only says something.
  ShipStep _said(String command, Finding finding) {
    final findings = _findings()..add(finding);
    writeFindings(findings, report);
    return (
      findings: findings,
      json: jsonOf(findings, command: command, app: config.name),
    );
  }

  /// Prints [findings] as [command] does, and gives them with its object.
  ShipStep _reported(
    List<Finding> findings,
    String command, {
    Map<String, Object?> more = const {},
  }) {
    writeReport(findings, report, command: command);
    return (
      findings: findings,
      json: {
        ...jsonOf(findings, command: command, app: config.name),
        ...more,
      },
    );
  }
}
