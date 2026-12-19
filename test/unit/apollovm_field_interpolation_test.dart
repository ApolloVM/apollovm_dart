@Tags(['dart'])
library;

import 'package:apollovm/apollovm.dart';
import 'package:test/test.dart';

/// A class whose methods read its fields bare — plain reads, `$name` and
/// `${name}` interpolations — the shape of a script that a host loads and
/// then drives method by method.
const _formulaCode = r'''
class ApacheFormula {
    String name = 'apache';
    String hostname = 'apache';
    int port = 80;
    String getVersion() { return '1.1'; }
    String getName() { return name; }
    String describe() {
      return 'create-container $name httpd latest --port $port --hostname ${hostname}';
    }
    String braced() { return '${name}:${port}'; }
    void install() {
      cmd('create-container $name httpd latest --port $port --hostname $hostname');
      start();
    }
    void start() { cmd('start $name'); }
    void stop() { cmd('stop $name'); }
    void uninstall() { stop(); cmd('remove-container $name --force'); }
}
''';

/// The fields are read only in interpolations, never plainly: the shape that
/// failed to load from 2.36.1, while plain reads went through the same path
/// before.
const _interpolationOnlyCode = r'''
  class ApacheFormula {
      String name = 'apache';
      String hostname = 'apache';
      int port = 80;
      String getVersion() {
        return '1.1';
      }
      void install() {
        cmd('create-container $name httpd latest --port $port --hostname $hostname');
        start();
      }
      void start() {
        cmd('start $name');
      }
      void stop() {
        cmd('stop $name');
      }
      void uninstall() {
        stop();
        cmd('remove-container $name --force');
      }
   }
''';

/// Loads [code] into a fresh VM from inside a method running in another VM,
/// so that the running VM's context is `VMContext.getCurrent()` during the
/// load. Returns the result of `loadCodeUnit`.
Future<bool> _loadWhileRunning(String code) async {
  var host = await _load(r'''
class Host {
    void run() { load('formula'); }
}
''');

  Future<bool>? loading;
  var runner = host.createRunner('dart')!;
  runner.externalFunctionMapper = ApolloExternalFunctionMapper()
    ..mapExternalFunction1(
      ASTTypeVoid.instance,
      'load',
      ASTTypeString.instance,
      'id',
      // Called by `Host.run`, so the host's context is the current one.
      (String id) => loading = ApolloVM().loadCodeUnit(
        SourceCodeUnit('dart', code, id: id),
      ),
    );
  await runner.executeClassMethod(
    '',
    'Host',
    'run',
    classInstanceFields: const {},
  );

  expect(loading, isNotNull);
  return loading!;
}

/// Loads [code], failing the test when it doesn't load.
Future<ApolloVM> _load(String code) async {
  var vm = ApolloVM();
  var ok = await vm.loadCodeUnit(SourceCodeUnit('dart', code, id: 'test'));
  expect(ok, isTrue, reason: 'Failed to load the source');
  return vm;
}

/// Runs [className].[methodName] on a fresh instance and returns its result,
/// recording each `cmd(...)` call in [commands].
Future<Object?> _call(
  ApolloVM vm,
  String className,
  String methodName, {
  List<String>? commands,
}) async {
  var runner = vm.createRunner('dart')!;
  runner.externalFunctionMapper = ApolloExternalFunctionMapper()
    ..mapExternalFunction1(
      ASTTypeVoid.instance,
      'cmd',
      ASTTypeString.instance,
      'command',
      (String c) => commands?.add(c),
    );
  var result = await runner.executeClassMethod(
    '',
    className,
    methodName,
    classInstanceFields: const {},
  );
  return result.getValueNoContext();
}

void main() {
  group('Class fields read bare from methods', () {
    test('a class reading its fields in interpolations loads', () async {
      await _load(_formulaCode);
    });

    test('a class reading its fields only in interpolations loads', () async {
      await _load(_interpolationOnlyCode);
    });

    test('plain and interpolated field reads see the field values', () async {
      var vm = await _load(_formulaCode);

      expect(await _call(vm, 'ApacheFormula', 'getVersion'), equals('1.1'));
      expect(await _call(vm, 'ApacheFormula', 'getName'), equals('apache'));
      expect(
        await _call(vm, 'ApacheFormula', 'describe'),
        equals(
          'create-container apache httpd latest --port 80 --hostname apache',
        ),
      );
      expect(await _call(vm, 'ApacheFormula', 'braced'), equals('apache:80'));
    });

    test('methods pass interpolated fields to an external function', () async {
      var vm = await _load(_formulaCode);

      var commands = <String>[];
      await _call(vm, 'ApacheFormula', 'install', commands: commands);
      await _call(vm, 'ApacheFormula', 'uninstall', commands: commands);

      expect(
        commands,
        equals([
          'create-container apache httpd latest --port 80 --hostname apache',
          'start apache',
          'stop apache',
          'remove-container apache --force',
        ]),
      );
    });

    // Regression (2.36.1): loading resolves `$name` through the scope chain,
    // which walks the method's descendant nodes. That walk deduplicated the
    // nodes by value equality, and `ASTValue.==` evaluates a value in
    // `VMContext.getCurrent()` — a static, still set while another VM runs.
    // Loading a source while a VM runs (as a host does when it loads several
    // scripts concurrently) then evaluated `$name` at load time and failed
    // with "Can't find variable: 'name'".
    test('interpolated fields load while another VM is running', () async {
      expect(await _loadWhileRunning(_interpolationOnlyCode), isTrue);
    });

    // The same walk ran for a plain field read before 2.36.1.
    test('plain field reads load while another VM is running', () async {
      expect(await _loadWhileRunning(_formulaCode), isTrue);
    });

    test('a local or parameter still shadows the field', () async {
      var vm = await _load(r'''
class Shadow {
    String name = 'field';
    String local() { var name = 'local'; return 'x-$name-${name}'; }
    String param(String name) { return 'p-$name'; }
    String both() { var a = 1, name = 'list'; return '$name$a'; }
    String call() { return param('arg'); }
}
''');

      expect(await _call(vm, 'Shadow', 'local'), equals('x-local-local'));
      expect(await _call(vm, 'Shadow', 'call'), equals('p-arg'));
      expect(await _call(vm, 'Shadow', 'both'), equals('list1'));
    });
  });
}
