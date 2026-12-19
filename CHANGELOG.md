## 2.36.3

- **Fix: a class reading its fields in string interpolations failed to load
  while another VM was running** (regression in 2.36.1). Since 2.36.1, `$name`
  is resolved through the scope chain at load time, which walks the method's
  descendant nodes. That walk deduplicated nodes by `==`, and `ASTValue.==`
  evaluates values in the static `VMContext.getCurrent()`, which is set while
  a VM runs. Loading such a class concurrently with a running VM (a host
  loading several scripts with `Future.wait`) then failed with
  `[SyntaxError] Can't parse code: Bad state: Can't find variable: 'name'`.
  `ASTNode.descendantChildren` now tracks nodes by identity, which also fixes
  the same failure for plain field reads (present before 2.36.1) and keeps two
  equal literals in one subtree as two nodes.

## 2.36.2

- **A failed constructor call now says why.** `User("foo@mail.com")` against
  a constructor that doesn't match used to fail with
  `Can't find function "User" …`, as if there were no constructor. It now
  reports the constructor that exists:
  - When a parameter's type doesn't exist (often a typo in a field type behind
    an initializing formal, `final Sring email; User(this.email);`), the
    error names it, as Dart does: `Type 'Sring' not found: it is the type of
    the parameter email of the constructor User(Sring email) (the type of the
    field User.email) …`.
  - Otherwise it shows the arguments and the declared constructor:
    `No constructor of P matches the arguments {positionalTypes: [String]}:
    declared P(int x).`

  A call to a missing function that is not a class keeps the old message.

## 2.36.1

Translation fixes for a Dart class whose constructor initializes its fields
with initializing formals (`User(this.email);`). The interpreter and the Wasm
backend already ran such a class; translated, it lost its field values.

- **Initializing formals in generated constructors.** `this.x` and `super.x`
  parameters are now written as assignments at the top of the constructor
  body, where Dart runs them: `this.email = email;` (JavaScript, TypeScript),
  `this.email = email` (Kotlin) and `self.email = email` (Python). Before,
  these constructors were emitted empty. Java and C# wrote the Dart form
  `User(this.email) { }`, which neither language accepts; they now write
  `User(String email) { this.email = email; }`. A private named formal
  (`{required this._id}`) assigns the private field (`this._id = id`).
- **Implicit field reads in JavaScript, TypeScript and Python.** A field read
  inside a member without a receiver (`"User[$email]"`, `count++`,
  `sum = x + y`) is written `this.email` / `self.email`, inherited fields
  included. Before, it was written bare, which those languages read as an
  unbound variable. The read is resolved by a lexical-scope walk, so a
  parameter, a local declared earlier in an enclosing block, a `for` /
  `for-in` loop variable or a `catch` variable that shadows the field is left
  alone. A static field is not qualified, and neither is a Python class-body
  field initializer, which has no `self`.
- **Go and Lua string interpolation** now qualifies fields as well
  (`"User[" + o.email + "]"`, `"User[" .. self.email .. "]"`). Both
  generators now use the same scope walk, so they stop qualifying a local,
  loop or catch variable that shadows a field (they only checked
  parameters).
- **AST:** the targets of `x++` / `x--` and of string interpolation (`$x`) are
  now linked to their parent node, as an assignment target already was, so
  they resolve through the scope chain.

## 2.36.0

New Dart syntax, run by the interpreter and compiled to Wasm: labeled loops,
collection `if` / `for` / spread, user operators, generic functions, `static`
and top-level getters, mixins and member chains on calls and literals. The
Wasm backend gains catches of what a called function throws, recursive local
functions, lists of instances, `static` access from outside a class and number
methods. Several interpreter bugs are fixed too.

### Dart syntax

- **Labeled loops.** `outer: for (…)` with `break outer;` / `continue outer;`,
  from nested loops and from inside a `switch`. Generated for Dart, Java, Go,
  JS/TS (`outer: for`) and Kotlin (`outer@ for`, `continue@outer`). C#, Lua and
  Python refuse them with `UnsupportedSyntaxError`, and Go and Kotlin refuse a
  labeled block (`b: { … break b; }`), which they can't express.
- **Collection elements** in list and set literals: `if (c) a else b`,
  `for (var i = 0; i < n; i++) i`, `for (var e in l) e`, `...l` and `...?l`,
  nested in each other. Regenerated as Dart and kept by the binary format
  (new tags 131–137). Other targets and Wasm refuse them.
- **User operators.** `V operator +(V o)`, and the same for
  `- * / ~/ % < > <= >= == & | ^ << >>`. They dispatch on the left operand's
  class, and `!=` negates a user `==`. Dart output keeps them; JS/TS/Kotlin and
  the other targets refuse them instead of emitting invalid code.
- **Generic functions and methods**: `T first<T>(List<T> l)`, called as
  `first<int>(l)` or `first(l)`. Erased at run time, like generic classes.
- **`static` and top-level getters**: `static int get three => 3;` (read as
  `C.three`) and `int get two => 2;`. Dart output keeps `static`; Kotlin
  refuses a `static` getter.
- **Mixins.** `mixin M { … }` and `class A with M1, M2` (after an `extends`,
  too). The mixin's fields, methods and accessors are copied into each class
  that doesn't declare them; a later mixin wins over an earlier one.
- **Member chains on calls and literals**: `P(3).twice().x`, `P.zero().x`,
  `g()?.x`, `[1, 2].length`, `{1, 2}.length`, `'abc'.length`.
- **Parser fix.** A declaration such as `List<String> log` is first tried as a
  generic function named `List`. That attempt erased `String` as a type, so a
  later `String f()` parsed with a `dynamic` return.

### Wasm

- **A `catch` of what a called function throws.** An untyped `catch (e)`
  whose `try` calls a throwing function binds the value boxed from its
  runtime tag. It used to bind the raw value as an `int`, printing a String's
  pointer (e.g. `24`).
  - `return 'ok ${g(a)}'` inside a `try` compiles. The value is computed
    first, and the handler runs if the call threw.
  - `var r = g(a);` inside a `try` no longer produces an invalid module.
- **A recursive local function** passes its environment to itself. The module
  failed to validate.
- **Lists of class instances** (`[P(1), P(2)]`, `List<Shape>`, `m.add(P(2))`).
  A `var` list or loop variable takes the element type, and printing uses a
  user `toString()`.
- **`static` members from outside the class**: `C.n`, `C.n = v`, `C.n += v`,
  `C.m(args)` and `static` getters. A `static` field initializer that isn't a
  literal number runs in `__init_globals`; before, the field started at 0.
- **Number methods**: `toString`, `toDouble`, `toInt`, `round`, `floor`,
  `ceil`, `truncate`, `abs`, `clamp`, `isEven`, `isOdd`, `isNegative`,
  `int.parse`. Call chains (`a.abs().toString()`, `(a - b).abs()`) used to be
  ignored after the first call.
- **New syntax compiled:** labeled `break` / `continue`, user operators, mixins,
  top-level getters and member chains. A user operator that returns `bool`
  works as a condition.
- **Invalid modules fixed:**
  - two `for (var i …)` loops in one function declared an extra local, which
    shifted the types of the scratch locals;
  - a `var` typed `dynamic` in one loop and as a class in another clashed.
- **Wrong results fixed:**
  - nested `for-each` loops shared their iteration locals, so after the inner
    loop the outer one resumed over the inner list;
  - `n.clamp(0, m.clamp(1, 5))` clamped `m` instead of `n`;
  - a closure calling a *different* capturing local function passed its own
    environment.
- A chain of user operators (`a + b + c + …`) compiles each operand once; it
  used to compile them again at every level. `a == null` doesn't call a user
  `operator ==`.

### Interpreter

- **Core methods.**
  - List: `join`, `sort` (with a comparator), `map`, `where`, `any`, `every`,
    `fold`, `reduce`, `forEach`, `toList`, `reversed`.
  - Map: `forEach`, `putIfAbsent`, `entries` (each entry reads `e.key` /
    `e.value`).
  - int: `isEven`, `isOdd`, `isNegative`.
- **A user `toString()`** is used by string interpolation and `print`, also for
  instances inside a List, Set or Map, and through `print('$l')`.
- **A `double` prints as one** (`5.0`) in the browser too, where JavaScript
  formats a whole double without its `.0`.
- **Left-to-right evaluation.**
  - `a() + b()` ran `b()` first.
  - `x += e` reads `x` before `e`.
  - Interpolation parts run in order: `'${c.b()} ${c.count}'` read `count`
    before `b()`.
- **`static` fields.** Concurrent first reads of a class's `static` fields no
  longer see a half-initialized store (`'${C.n} ${C.s}'` read `null`). A
  `static` initializer can read another `static` of its class
  (`static int b = C.a + 1;`, or a `static final C instance = C();` whose
  constructor updates `C.count`).
- **A receiver runs once.** `make().bump()`, `make().bump().v` and
  `make().g` used to call `make()` two to seven times.
- **`p == null`** is `false` without calling a user `operator ==`.
- **Spreading a `Map`** (`{...m}`) is refused: map literals don't take spreads
  yet, so `{...m}` silently built a `Set` of entries.
- **Other fixes:**
  - `s += '…$x'` on a `String`, and compound assignment with a `dynamic`
    operand.
  - A `dynamic` / `var` value keeps its class instance: a `for (var p in l)`
    over `List<P>` lost `p`'s class.
  - `h.fn(4)` calls a function stored in the field `fn`.
  - `try { return g(); } catch …` and `try { return 'ok ${g()}'; } catch …`
    catch what `g()` throws.

## 2.35.0

The Wasm backend now compiles every Dart example of the web playground:
nullable values, top-level variables, setters, extensions, records and set
literals, plus fixes to `async` methods.

### Nullable values

- **`int?`, `double?`, `num?` and `bool?` are stored boxed.** They use the
  same representation as an `Object`: a pointer, where 0 is `null`.
  `String?`, `List?`, `Map?` and class types are already pointers, and 0 is
  their `null`. This applies to locals, parameters, fields, returns and
  globals.
- **Silently wrong results fixed:**
  - a `String?` holding `null` came back as `""`, so `??` never fell back;
  - `s?.length` and `l?[0]` on `null` gave `0` instead of `null`.
- **`null` crosses the host boundary.** A `null` argument for a nullable
  parameter used to fail with `Cannot convert null to a BigInt`. A `null`
  return now reaches the caller as `null`.
- **`??=`** compiles, and is assigned only when the target is `null`. Before,
  it failed with `Wasm Operator not supported: nullCoalesce`.
- **`??`** unboxes `int? ?? int` to a plain `int`, and tests a nullable
  pointer against 0.
- **`== null`** works on a nullable pointer. Before, it was constant `false`.
- **`!`** unboxes the value. On `null` it raises
  `ApolloVMNullPointerException: Null check operator used on a null value`,
  which a `catch` inside the function catches; elsewhere it traps. It used to
  pass `null` through.
- **`?.`, `?[`, `!.` and member-access chains** work on any receiver
  expression: `a.next.name`, `a.next?.next?.name`, `a.next!.name`,
  `head.next.value = 20`, and on top-level variables and fields. Nullable
  class-typed fields (`Node? next`) compile.
- **Printing** a `null` `String?` or instance gives `null`.

### Top-level variables

Top-level variables compile to module globals. Before, compilation crashed
with `Can't find local variable`. A literal number seeds its global. Any
other initializer (`final List<String> log = [];`) runs in an exported
`__init_globals`, which the runner calls once per module instance before the
entry function. An exported function also calls it on entry (it runs only
once), so another host sees the globals initialized. Functions lowered for
`try`/`catch` or `async` don't make that call yet, and rely on the runner.
Locals and fields shadow them, and `g++`, compound assignment,
interpolation and method calls (`log.add(…)`) work on them, and on `static`
fields too.

### Setters

A setter compiles to a method named `x=`. `obj.x = v`, compound assignment
(which reads through the getter) and a bare `x = v` inside the class call it.
A bare getter name inside the class reads through the getter. Static setters
are still refused.

### Extensions

Extension methods and getters on a core type (`int`, `String`, …) or a user
class compile to functions that take the receiver first. A call picks the
extension by the receiver's static type; a member the class declares itself
wins. Inside an extension, `this.toUpperCase()` and other implicit-`this`
calls work. Extension setters and `static` extension members are refused.

### Records and set literals

- **A record compiles to a heap struct:** positional fields first, then named
  ones sorted by name. Supported: literals, `r.$1` / `r.name`, structural
  `==` (nested records too), printing in Dart's format (`(1,)`,
  `(a: 1, b: 2)`), and records as list and set elements. A record converts
  to a declared layout: `return (1, 2);` from a `(double, int)` or an
  `(int?, int)` function.
- **A set literal compiles to the list layout,** skipping elements equal to
  one already in (boxed values compare by value), and keeping insertion
  order. Supported: `length`,
  `isEmpty` / `isNotEmpty`, printing (`{1, 2}`).

### Fixes

- **`async` methods:** `var x = await doubleIt(n)` on a sibling `static`
  method typed `x` as `Future<int>`. With a typed local, Chrome rejected the
  module. The class-method wrappers dropped the `async` modifier, so their
  Wasm return type was `Future<T>`. Inside an `async` method, an awaited
  sibling `static` is now resolved as a module function, not a host import.
- **A call used as a statement inside a loop** (`next('x');`) left its result
  on the stack, and the module failed to validate.
- **`?:`** takes its type from its arms when the static type is `dynamic`,
  e.g. inside a setter. Before, it could produce an `i32` block for `int`
  arms.
- **A `double` field initialized with an int literal** (`double c = 0;`) is
  converted. Before, the module failed to validate. Field assignments convert
  too.
- **A list literal whose element type is unknown statically** (`[a, 5]`,
  where `a` is a parameter) takes its type from the elements. Before, it
  stored boxes that a `List<int>` parameter misread.
- **Printing a boxed number** (`print(x)` with `Object x = 5`) exports the
  `__alloc` its host conversion needs. Before, it failed at run time.
- **Interpreter: a field shadows a top-level variable for writes too.**
  Inside a method, `count = 7` and `count++` wrote the top-level `count`,
  while reads used the field `count`.

## 2.34.0

Two gaps from [`doc/dart_language_gaps.md`](doc/dart_language_gaps.md):
top-level variables, and records.

### Top-level variables and lexical scope

Names now resolve **lexically**: a function or method sees the module it is
declared in, not its caller.

```dart
int count = 0;
int next() { count++; return count; }

int run() {
  var count = 100; // a local: `next()` still uses the top-level `count`
  next();
  return next();   // 2
}
```

- **A function no longer sees its caller's locals, or its caller's `this`.**
  Before, a call resolved names through the caller's scope (dynamic scoping).
  So a caller's local shadowed a top-level variable inside the callee, and a
  function could read a variable that only its caller declared.
- **A class-method entry point sees the top-level variables.**
  `executeClassMethod` failed with `Can't find variable` when a member read
  one.
- **Imported top-level variables:** `import 'lib.dart';` makes `lib`'s
  variables readable and writable. An imported function or class uses its
  own module's variables. An imported module runs its variable initializers
  on first use.
- **Generated code declares top-level variables before the functions.** This
  makes generated Lua valid: a `local` declared after the functions that use
  it is invisible to them.
- **Python output declares `global x`** in a function that assigns a
  module-level variable, which Python requires. The Python parser reads
  `global` back.
- Initialization is eager and in order: a variable whose initializer reads a
  variable declared *after* it fails, where Dart initializes lazily.

### Records

```dart
(int, {String name}) make(int n) => (n, name: 'r$n');

var r = make(3);
print('${r.$1} ${r.name}');  // 3 r3
print((1, x: 2) == (1, x: 2)); // true
```

- **Literals:** `(1, 'a')`, `(x: 1, y: 2)`, positional and named fields
  interleaved, and `(1,)`. Fields are evaluated in source order.
- **Types:** `(int, String)`, `({int x, int y})`, `(int, {String name})`,
  `(int,)`, nullable `(int, int)?`, and inside collection types
  (`List<(int, int)>`, `<(int, int)>{}`, `<String, (int, int)>{}`). A record type accepts a record of the same shape whose
  fields it accepts, so `(num, num)` accepts `(1, 2.5)`.
- **Field access:** `r.$1`, `r.name`. A missing field is a runtime error.
- **Equality and `toString` are Dart's:** structural `==` and `hashCode`, so
  records work as set elements and map keys, and `'$r'` renders as
  `(1, a, x: 2)`.
- **`is`:** `r is (int, int)` tests the shape and the field types.
- A record reaches the host as a `VMRecord`.
- Records survive the binary AST (node tag 130, type-table kind `0x18`) and
  are generated as Dart. The other targets, and Wasm, refuse them. The
  rest of Dart 3's record features need patterns, which aren't supported yet:
  destructuring, and `switch` on records.

### Other fixes

- **`return null` from a nullable function returned the wrong value.** From a
  `String?` function or getter it gave `void`, and from a `List<int>?`
  function a non-null value. It now returns `null`.
- **`var x = C().m()` was typed as `C`** (the receiver), so the first
  assignment failed. It now has the call's return type.
- **`var x = f([a, 2])` failed** when `f` takes a `List<int>` and `a` has no
  static type, because inferring `x` matched `List<dynamic>` against
  `List<int>` strictly. An argument whose type arguments are unknown now
  matches; the call is still checked against the actual values when it runs.
- **`l[0].field` didn't parse,** and a field read off an instance kept in a
  collection failed. Both work now, including `pairs[i].$2`.

## 2.33.1

Fixes from a review of 2.33.0.

- **Casts as receivers lost their parentheses in generated code.**
  `(x as A).v` came out as `x as A.v` in Dart, TypeScript and Kotlin, and as
  `(A) x.v` in Java and C#. A compound receiver is now always parenthesized,
  which also fixes `(a + b).field`.
- **`v++` / `--v` on a bare getter/setter pair was silently lost.** It wrote
  to a temporary. It now goes through the setter, and with a getter but no
  setter it is an error.
- **A super argument could go to the wrong parameter.** This happened when an
  initializing formal for an inherited field came first:
  `B(this.x, super.y)` passed `x` as `y`. A formal the superclass constructor
  has no parameter for is no longer passed to it.
- **Java, JavaScript, TypeScript: `super(v);` as a constructor's first
  statement now delegates.** It runs on the same instance and replaces the
  implicit `super()`, which had been added on top of it and failed with an
  error about arguments the program never omitted. Java `this(v);` redirects,
  and Java constructor overloads are resolved by argument signature.
- **`x as int ?? 5` didn't parse.** The `?` of `??` was read as a nullable
  type.
- **JavaScript/TypeScript `x is double` was true for integers.** It is now
  false, matching the VM: an `int` is not a `double`.
- **Java `instanceof` on a primitive operand didn't compile.** A test against
  `Integer`, `Double`, `Number` or `Boolean` now boxes the operand:
  `((Object) (1 + 2)) instanceof Integer`.
- **Less repeated work.** The superclass-constructor policy and a missing
  bare-getter lookup are now cached instead of being recomputed on every
  instantiation or read.

## 2.33.0

Four gaps from [`doc/dart_language_gaps.md`](doc/dart_language_gaps.md):
subtyping, type tests and casts, the implicit superclass constructor call,
and bare getter reads.

### Subtype polymorphism

```dart
A a = B();          // was: Can't cast value type (B) to variable type (A)
Shape s = Square(); // through `implements` too
```

Type checks now follow the class hierarchy (superclasses and implemented
interfaces, at any depth). This covers variables, parameters, return values
and fields, and `on A catch` now catches a `B`. A supertype is still rejected
in a subtype slot.

### `is`, `is!` and `as`

`if (a is B) return (a as B).onlyB();` now parses and runs, at Dart's
relational precedence: `a + b is int` tests the sum, and `x is int ? a : b`
stays a conditional. The semantics are Dart's:
- `null` passes only a nullable type.
- An `int` is not a `double`.
- A failed `as` throws `ApolloVMCastException`.

Every target generates its own idiom: Kotlin `is`/`!is`/`as`, Java
`instanceof` and `(T) x`, C# `is` and `(T) x`, JS/TS
`typeof`/`Array.isArray`/`instanceof`, and Python `isinstance`. Go, Lua and
Wasm refuse.

### The implicit superclass constructor call — per language

A subclass constructor without `super(…)` never ran its superclass
constructor. What should happen differs per language, so the AST now records
the language it was parsed from (`ASTRoot.language`, kept by the binary AST):

- **Dart, Java, C#:** an implicit `super()`, from a declared constructor and
  from the default one. Dart passes its super parameters to it.
- **JavaScript, TypeScript, Python:** a subclass without a constructor
  *inherits* its parent's, every argument forwarded. A declared constructor
  makes no implicit call; in Python, the parent's `__init__` is not called.
- **Kotlin, Go, Lua:** nothing implicit.

**Behaviour change:** in Dart, Java and C#, a superclass constructor body now
runs where it was skipped before. A superclass constructor that requires
arguments now makes an implicit call an error, as it would be at compile time.

### Bare getter reads

`return value;` for `int get value => …` now works inside a class or extension
member. Before, only `this.value` did. The read dispatches on the receiver,
and a local or parameter of the same name still shadows it.

## 2.32.0

The Dart constructor kinds beyond the plain unnamed one. All four were
syntax errors; they now parse, run, generate back to Dart and survive the
binary AST. See [`doc/dart_language_gaps.md`](doc/dart_language_gaps.md).

### Named constructors

```dart
class Point {
  int x;
  int y;
  Point(this.x, this.y);
  Point.origin() : x = 0, y = 0;
}
var p = Point.origin();   // was: [SyntaxError] "$" expected
```

Declared with `this.x` formals, an initializer list and/or a body (private
ones such as `Point._()` included), and called as `Point.origin()`,
`new Point.origin()` or `const Point.origin()`. As in Dart, a class that
declares only named constructors has no unnamed one.

### Initializer lists

`R(int w, int h) : assert(w > 0), w = w, this.h = h, area = w * h;` —
field initializers and `assert`s run in order, after the `this.x` formals and
before the body.

### `super(…)` and `this(…)`

`B(int v) : super(v + 1)` and `: super.named(v)` now run the superclass
constructor **in full, body included**, before the subclass body. Until now
the superclass constructor never ran. Super parameters (`B(super.x)`) are
passed along to the explicit `super(…)`. A redirecting constructor
(`Point.diagonal(int v) : this(v, v);`) hands the same instance to the target.

What is still missing is the *implicit* superclass call that Dart makes when a
subclass constructor has no `super(…)`. Without an explicit one, the
superclass constructor still does not run.

### Factory constructors

`factory Shape(String kind) { … }` and `factory Shape.square() => …;` run their
body like a static method; the instance is whatever it returns, an existing one
included. Redirecting factories (`factory A() = B;`) are not supported yet.

### Translation and the binary AST

- **Other targets refuse.** Every target except Dart, Wasm included, throws
  `UnsupportedSyntaxError` for a class that uses these forms. Most of them emit
  only one constructor per class, so the alternative was dropping constructors
  or initializers silently.
- **Old images still load.** A factory, or a constructor with an initializer
  list, is written under its own node tag (`123`). Its initializers use new
  tags `124`–`127`. Every other constructor, named ones included, keeps its
  original layout, so an image without these forms still loads in an older
  build. To allow this, `ASTNodeCodec` gained a `when:` predicate: one class
  can have a second, content-selected layout.

## 2.31.1

Dependency refresh only; no API or behavior changes.

**Minimum Dart SDK is now 3.13.0** (was 3.10.0): `petitparser 7.1.0` and
`web 1.1.2` require it, so the old floor could no longer resolve.

- `crypto: ^3.0.8`
- `petitparser: ^7.1.0`
- `web: ^1.1.2`
- `archive: ^4.6.0`
- `pub_semver: ^2.2.1`
- `yaml: ^3.1.4`
- dev: `dependency_validator: ^5.1.0`, `test: ^1.33.0`,
  `build_web_compilers: ^4.8.12`, `build_runner: ^2.16.2`

## 2.31.0

Five features from the [Dart language evolution](https://dart.dev/resources/language/evolution)
that the Dart front end did not support yet. All five are parsed, interpreted
and translated; see [`doc/dart_language_gaps.md`](doc/dart_language_gaps.md)
for what is still missing.

### Dart 2.2: set literals

`{1, 2}` was a syntax error, and `Set` was not a type ApolloVM knew:

```dart
var s = {1, 2, 2};   // was: [SyntaxError] ";" expected
```

Set literals now parse (`{1, 2}`, `<int>{}`, and `Set<T>` as a declared type),
with the Dart disambiguation kept intact: a bare `{}` is still an empty **map**,
and `{k: v}` is still a map literal, so an empty set has to be written `<T>{}`.

At run time a set answers to `length`, `isEmpty`/`isNotEmpty`, `first`/`last`,
`contains`, `add`/`addAll`, `remove`, `clear`, `toList` and `for-in`, and
duplicate elements collapse to the first occurrence.

Every target can be generated, using each language's own set — or, for the two
that have none, its idiom:

```dart
var s = {1, 2};
```

```java
new HashSet<int>(){{ add(1); add(2); }}   // Java
```
```kotlin
mutableSetOf<Int>(1, 2)                   // Kotlin
```
```csharp
new HashSet<int>(){1, 2}                  // C#
```
```typescript
new Set<number>([1, 2])                   // TypeScript / JavaScript
```
```python
{1, 2}                                    # Python (`set()` when empty)
```
```go
map[int]struct{}{1: {}, 2: {}}            // Go
```
```lua
{ [1] = true, [2] = true }                -- Lua
```

Only the Dart grammar *parses* a set literal so far. The Wasm backend refuses to
compile one (`UnsupportedSyntaxError`) rather than lower it to a list and
silently drop the uniqueness the program relies on.

### Dart 2.17: getters and setters in an enum body

Rich enums accepted fields, a `const` constructor and methods, but an accessor
in the body was a syntax error:

```dart
enum Level {
  low(1), high(10);
  final int weight;
  const Level(this.weight);
  int get doubled => this.weight * 2;   // was: [SyntaxError] "=" expected
}
```

An enum body now takes the same members a class body does. Dart round-trips
them, Kotlin emits `val doubled: Int get() { … }`, and every other target
refuses an enum accessor exactly as it refuses a class accessor, instead of
dropping it.

### Dart 2.17: super parameters

A constructor could not initialize a field it inherits: `this.x` is only legal
for a field of the class itself, and `super.x` — the form Dart 2.17 added for
exactly this — was a syntax error.

```dart
class Shape {
  final int x;
  Shape(this.x);
}

class Square extends Shape {
  final int border;
  Square(super.x, this.border);   // was: [SyntaxError] "$" expected
}
```

Super parameters now parse and run, positionally, named (with `required`), with
a default, in a primary constructor header, and through however many levels of
inheritance the field is declared at. The value is assigned to the inherited
field on the instance being built.

Dart output spells it `super.` again, and `this.` for a field the class owns.
The distinction is re-derived from the class hierarchy when a binary AST is
decoded — an initializing formal may only name a field of its own class, so one
that names an inherited field is a super parameter by construction — which is
why the image format is unchanged. Targets with no equivalent name the
parameter and drop the qualifier.

Still missing, and unchanged by this: the rest of the initializer list (an
explicit `: super(v)` call), and running the superclass constructor's **body**
— no subclass instantiation does that yet.

### Dart 3.12: private named parameters

An initializing formal for a private field could only be called by its private
name, which is not what Dart 3.12 means:

```dart
class Point {
  final int _x;
  Point({required this._x});
}

Point(x: 1);    // was: Can't find function "Point" ... {namedTypes: [x: int]}
```

The leading `_` is now stripped from the *parameter* name, so the call site uses
the public name while the parameter keeps writing the private field. Only named
parameters are renamed (a positional `this._x` has no call-site name), and only
when what is left is a valid public name — `__x` and `_` have none and are left
alone. The declaration keeps `this._x` in generated Dart, and the rename is
re-derived when a binary AST is decoded, so images stay readable by builds that
predate the feature.

### Dart 3.13: primary constructors

A constructor can now be declared in the class header:

```dart
class Point(final int x, var int y) {
  int sum() => this.x + this.y;
}

class Counter(var count);
```

A parameter marked `var` or `final` is a *declaring* parameter: it also declares
the field it initializes (mutable for `var`, `final` for `final`). A parameter
with neither is an ordinary constructor parameter and declares no field. Named
`{…}` and optional `[…]` groups, `required` and default values all work, the
body may be replaced by `;`, and the class may still declare members, `extends`
and `implements`.

The header is **desugared as it is parsed** into the classic form — the induced
fields plus a constructor taking `this.x` formals — so every runner, generator
and codec sees a shape it already handles, and Dart output comes back classic:

```dart
class Point {
  final int x;
  int y;
  Point(this.x, this.y);
  int sum() { return this.x + this.y; }
}
```

Not supported yet: a named primary constructor (`class Point.custom(…)`),
`class const Point(…)`, and the in-body `this : …` form — each needs a
constructor feature ApolloVM does not have (named constructors, compile-time
constants, initializer lists).

### Fixed

- `List.valueOf(x)` — the static conversion Java-shaped source uses — failed the
  *parse* with `type 'Null' is not a subtype of type 'ASTClass'`. Resolving the
  core `List` class asked for the element type, and a `List` named in source
  carries none, so the lookup returned `null` into a cast. It now falls back to
  the element-type-less `List` class and the call resolves (`List.valueOf(5)` →
  `[5]`, a list passes through, `null` becomes `[]`).

- An empty map literal with explicit type arguments (`<K,V>{}`) threw
  `type 'String' is not a subtype of type 'ASTType?'` while parsing, because the
  value type was read from the comma's position. That is the form an empty `{}`
  is *generated* as, so a program containing one could not re-parse its own
  translated Dart.

## 2.30.0

### Dart: multiple variables per declaration

A declaration could only introduce one variable, so the ordinary Dart form of
declaring several at once was a syntax error:

```dart
void main() {
  num nr = 0.96, ng = 0.24, nb = 0.56;  // was: [SyntaxError] ";" expected

  print(nr);
  print(ng);
  print(nb);
}
```

Every declarator is now accepted, in a function body and at the top level,
sharing the declared type and the `final` / `const` / `late` modifier of the
first one. A declarator may omit its initializer (`int a, b = 5;`) and may read
the ones before it (`int p = 1, q = p + 1;`), matching Dart's left-to-right
initialization.

The declarators are expanded into one declaration each as the code is parsed,
so translation emits the form every target already supports:

```dart
num nr = 0.96;
num ng = 0.24;
num nb = 0.56;
```

```python
nr: float = 0.96
ng: float = 0.24
nb: float = 0.56
```

A `for` initializer still takes a single declarator: a `for` header has no
place for the extra declarations the expansion produces, and the
comma-separated form does not exist in every target language.

## 2.29.0

### `int` and `double` now expose the same `num` interface

Each primitive only carried the conversion that changed its type: `int` had
`toDouble()` and `double` had `toInt()`, so the identity half of the pair was
missing on both. `3.toInt()` and `1.5.toDouble()` — both valid Dart, since
`num.toInt()` / `num.toDouble()` return `this` — failed with
`Bad state: Can't find core function: int.toInt(...)`.

The same gap covered the rest of the `num` interface on `int`, which had none
of the members that only `double` had been given:

| on `int` | before | now |
|---|---|---|
| `toInt()` | ✗ | ✓ (identity) |
| `round()`, `floor()`, `ceil()`, `truncate()` | ✗ | ✓ (identities) |
| `toStringAsFixed()`, `toStringAsExponential()`, `toStringAsPrecision()` | ✗ | ✓ |
| `toDouble()` | ✓ | ✓ |

and on `double`, `toDouble()` is added as the matching identity.

This mattered most for a `num`-typed variable. ApolloVM has no `num` core
class, so `num n = ...` dispatches on the *runtime* value's class — meaning
`n.toInt()` worked or failed depending on whether `n` happened to hold a
`double` or an `int`. Both now work either way:

```dart
num n = 3;      // was: Can't find core function: int.toInt
n.toInt();      // 3
n.toDouble();   // 3.0
```

`toNum()` remains unsupported, as it is not a method on `num`, `int` or
`double` in Dart.

## 2.28.1

### Fixed: `compile <file> --target=ast` silently compiled to Wasm

An option written after the source file was not parsed at all. The
source-file commands shared a parser built with `allowTrailingOptions: false`,
so `apollovm compile foo.dart --target=ast` left the flag sitting in the
leftover positional arguments, `--target` kept its `wasm` default, and the
command compiled to WebAssembly without saying that it had ignored anything.

It surfaced as an unrelated Wasm codegen crash — `UnimplementedError: Wasm
maps with value type dynamic are not supported yet` — for a program that was
never meant to reach the Wasm backend. `2.28.0`'s own `compile --help` showed
that exact ordering.

Trailing options are now parsed for `compile` and `translate`, whose only
positional argument is the source file, so both orderings work. `run` keeps
them unparsed, because everything after the file there belongs to the program
being executed and must reach it untouched — including arguments that look
like `apollovm`'s own flags.

A leftover positional argument is now reported rather than ignored:
`apollovm compile foo.dart oops` fails with `Unexpected argument after the
source file: oops`.

### `compile`: target inferred from the output extension, and `-t`

`--output` now selects the target when `--target` is omitted, so naming the
file is enough:

```sh
apollovm compile foo.dart -o foo.avma   # binary AST
apollovm compile foo.dart -o foo.wasm   # WebAssembly
```

`.avma` means the AST target and `.wasm` means Wasm; any other extension falls
back to the `wasm` default as before. An explicit `--target` always wins, so
`-t ast -o out.bin` still writes an image under that name. The extension is
read from the final path segment, so a `.` in a parent directory
(`build.v2/out`) is not mistaken for it.

`--target` also gained the abbreviation `-t`, on both `compile` and
`translate`.

## 2.28.0

### Binary AST serialization

A parsed AST can now be saved as a compact binary image and loaded back without
running a parser. Parsing dominates the cost of loading code, so an application
can parse once — at build time, or on first run — and afterwards load the same
code unit by decoding bytes.

Such an image is an `.avma` file: an **A**pollo **V**irtual **M**achine
**A**rchive. It holds one parsed code unit, or a whole VM's worth of them.

Measured on a ~4 KB Dart program: decoding is about **11× faster** than parsing
and the image is about **two thirds** the size of the source. For a very small
unit the fixed header and pools cost more than the source is worth; the saving
appears once there is a program to speak of.

```dart
import 'package:apollovm/apollovm_serialization.dart';

var image = vm.saveCodeUnitAST(codeUnit);   // Uint8List
await ApolloVM().loadCodeUnitAST(image);    // no parser involved
```

`vm.saveAllAST()` / `vm.loadAllAST()` do the same for a whole VM, bundling every
loaded code unit into one archive. The CLI gained
`apollovm compile --target=ast`, and `apollovm run` recognizes an image by its
magic bytes — not its extension — taking the language from the image itself.

Everything is `Uint8List` in and `Uint8List` out, so file access stays with the
caller and the whole feature works unchanged on the web. The Chrome suite covers
it, including the places where a JavaScript double behaves unlike a VM `int`.

Loading a decoded unit needs no new path: `ApolloVM.loadCodeUnit` only reaches
for a parser when a unit has no AST yet, so namespace registration, the
null-safety check and incremental-resolution invalidation all behave exactly as
they do for parsed source. Nothing derivable is stored — parent links,
scope-variable resolution, superclass and extension targets and the `this.field`
constructor-parameter promotion are re-established by one `resolveNode` call
after decoding, exactly as every grammar does after a parse.

Nodes holding live Dart state are refused with an error naming where in the
program they were found: external functions and getters, which carry a closure,
and runtime values such as a class instance or a pending future. All of them are
injected by the VM at run time rather than produced by a parser, so a parsed AST
never contains them and the same bindings are re-injected after a binary load.

Coverage is enforced by a test that scans `lib/src/ast/` and requires every
concrete `AST*` class to be registered, pooled as a type, encoded inline by a
parent, or listed as refused with a written reason — so adding a node kind and
forgetting its codec fails the build rather than silently dropping a field.

### Binary AST integrity

Every image carries a CRC-32, verified on load. **It detects corruption, not
tampering:** anyone who can modify a file can recompute the checksum in
microseconds. Only a signature made with a key the attacker does not have makes
an image tamper-evident, and an unsigned image deserves exactly as much trust as
the source it came from — loading one and running it is equivalent to running
arbitrary code from that source.

Signing is optional and pluggable (`ASTBinarySigner` / `ASTBinaryVerifier`), so
an HMAC, a public-key signature or a hardware key store all fit;
`HmacSha256Signer` is built in, which is why `crypto` becomes a direct
dependency — it was already present transitively. The signature covers
everything up to and including the CRC, so an attacker who edits a section and
recomputes the checksum still fails verification.

### Binary AST compatibility

An image records two version numbers: the container revision that wrote it, and
the oldest revision that can decode it correctly. Every section is
length-prefixed, so a reader skips any section it does not recognize, and every
section is decoded from a bounded view, so fields appended by a newer writer are
ignored rather than misread. A newer ApolloVM's output therefore keeps loading
in an older ApolloVM for as long as the new information is purely additive, and
an older image keeps loading in every future ApolloVM — the reader retains the
decode path for every format version it has ever supported. When a change
genuinely cannot be understood by an older reader, the writer raises the minimum
reader version and that older reader fails immediately with an
`ASTBinaryException` naming both versions, rather than silently producing a
wrong AST. Raising it is a breaking change and will only ever ship in a major
release, announced here.

A real image written by format version 1 is committed in the test suite and must
keep loading; it is the only check that can catch an accidental incompatible
change, since an image synthesized by the current writer would move with it.

### Requires `data_serializer` 1.2.3

The dependency is raised to `^1.2.3`, and this is a requirement rather than a
preference: earlier versions decode LEB128 incorrectly, which silently
corrupts a binary AST image.

Building this format surfaced four bugs there, fixed in 1.2.3:

- `BytesBuffer.readLeb128SignedInt` sign-extended from the wrong byte on every
  platform, so `-2` decoded as `126` and `64` as `-16320`. The binary AST format
  sidesteps it anyway by writing a form byte plus an unsigned magnitude — which
  also removes any sign-extension difference between the VM and `dart2js` — but
  the remaining three could not be sidestepped.
- On the web, `shiftLeftInt`/`shiftRightInt` fell back to a 32-bit `<<`/`>>`,
  so any shift of 32 or more produced `0`.
- On the web, the LEB128 accumulator used `|=`, also a 32-bit operation, and
  dropped the high bits of any value past 2^32.
- On the web, signed decoding lost precision above roughly 2^49, because a
  negative's *unsigned* intermediate is about `2^shift` — the range
  `DateTime.microsecondsSinceEpoch` occupies.

Together those meant an integer literal of 2^32 or more decoded to the wrong
number on the web: `4294967296` came back as `0`, and `1000000000000000` as
`2764472320`. A test now covers literals from 2^28 upwards, positive and
negative, and it runs under `--platform chrome`.

## 2.27.0

### Dart setters

`set name(T value) { … }` is implemented. It was the last accessor with no
support at all — no grammar rule, no AST node, no dispatch. `2.26.0` made it a
clean parse error instead of a silent misparse into a method named `name`
returning a type named `set`; it now works.

Parsed on classes and extensions, with a typed or untyped parameter and an
arrow or block body:

```dart
class Box {
  int _v = 0;
  int get value => _v;
  set value(int x) { _v = x; }
  set scaled(v) => _v = v * 10;
}
```

A setter runs on every write position: `obj.x = v`, `this.x = v`, and an
unqualified `x = v` inside the class — the write-side mirror of an unqualified
getter read. A real variable in scope still wins, so a setter's own parameter
cannot re-enter it. Compound assignment (`obj.x += 1`) reads through the getter
when there is one and falls back to the backing field; `??=` short-circuits, so
the setter does not run when the current value is non-null. Inherited and
overridden setters resolve through the superclass chain, and extension setters
work like extension getters.

Only Dart **generates** setters. Every other target refuses with
`UnsupportedSyntaxError`, and Wasm refuses rather than letting an assignment
silently write the backing field instead of running the setter body.

An arrow-bodied setter regenerates as an arrow: emitting it as a block would
produce `set x(v) { return …; }`, which Dart rejects because a setter returns
void. The generated output is checked with the real `dart analyze`.

### Fixed: getters silently dropped when translating to Python, Go and Lua

Those three generators never iterated the class's accessors, so a class with a
getter translated to any of them **lost the accessor entirely** while the method
bodies kept referencing the property — broken code that looked fine, rather than
the honest `UnsupportedSyntaxError` Java/C#/JS/TS already produced. They now
refuse, like the others.

### Fixed: `ASTBlock.set` dropped setters

It copied functions, getters and statements, so every class member survived the
temporary parse block except the new ones.

### Still missing

For getters and setters alike: `static` accessors, top-level accessors, and an
*unqualified read* of a getter (`return value;` inside a method — `this.value`
works). Kotlin generates getters but not setters.

## 2.26.0

### Control-flow bodies no longer require braces

`for (var e in l) print('- $e');` is ordinary Dart, and it did not parse. Only
the plain `if` accepted an unbraced single-statement body — every loop, every
`if`/`else` and every `else if` demanded `{ }`.

All seven remaining rules now accept either form, in **Dart, Java 11, Kotlin,
C#, JavaScript and TypeScript**: `for`, `for-in`/`for-each`, `while`,
`do`/`while`, `if`/`else`, the `else if` chain, and the final `else`. A braced
body is still tried first, so nothing about existing sources changes.

`singleLineStatement` was also far too narrow — `return …;` or an expression
statement, nothing else — so even the `if` that already supported it rejected
`if (x) break;`, `if (x) throw e;` and a nested `if`. It is now the language's
full statement set minus declarations and bare blocks.

A dangling `else` binds to the **nearest** `if`, matching every target
language. Python gets the equivalent construct, the **inline suite**
(`if x: return 1`, `def f(): pass`, `while c: i += 1; j += 1`), for every
`suite()` position: `if`/`elif`/`else`, `for`, `while`, `try`, `def`, `class`
and `case`.

**Go is deliberately excluded** — its spec defines `Block = "{" StatementList "}"`
and every control-flow statement takes a `Block` — and Lua has no such form. A
single-statement body translated to either is emitted braced / `do`…`end`.

Not supported, on purpose: the *empty* statement as a body (`while (c) ;`),
`for (;;)`, and `;`-separated statements on an ordinary (non-suite) Python line.

### Fixed: a `else`-prefix miscompile, latent until now

`BaseGrammarLexer.token()` is a prefix matcher with no word-boundary guard, so
`string('else')` matches the start of an identifier such as `elseCount`. That
was unreachable while every `else` arm was preceded by a mandatory braced
block, and would have become a **silent miscompile** the moment bodies could be
unbraced:

```dart
if (a) x();
elseCount = 1;   // `else` matches; `Count = 1;` becomes the else arm
```

The branch and loop rules of all six C-style grammars now use whole-word
keyword tokens. Also covers Kotlin's `when` entry labels and `if` expression.

### Other grammar fixes

- **Java and C#**: `if (a) {} else if (b) {}` with no trailing `else` failed to
  parse — both made the final `else` non-optional, unlike every other language.
- **Python**: a `do`/`while` translated to Python emitted literal
  `do { … } while (c);`. It now lowers to `while True: … if not (c): break`.
- **Lua**: compound assignment was emitted verbatim (`a += 1`), which is not
  valid Lua. It now lowers to `a = a + 1`.
- **Go**: removed a dead `codeBlockOrSingleLineBlock` cluster that was defined
  but never referenced.

### New Dart syntax

- **Interpolation inside triple-quoted strings**. `'''Hello $name'''` yielded
  the *literal* text `$name` — wrong output, not an error. Raw `r'''…'''` is
  unaffected.
- **`assert(c)` / `assert(c, m)`** as a real statement. It previously parsed as
  a call to a user function named `assert` and failed later with a confusing
  message. A failed assertion throws and is catchable. Every target emits its
  own idiom (Java `assert c : m;`, Python `assert c, m`, Kotlin
  `assert(c) { m }`, C# `Debug.Assert`, Lua's built-in, JS/TS/Go lowered to an
  explicit check). Wasm refuses to compile it rather than mis-compile it.
- **`required` named parameters** on plain, constructor-typed and `this.`
  forms. `({required int a})` was a hard parse failure. Dart output keeps the
  modifier; other targets express required-ness by the absence of a default.
- **Annotations** — `@override`, `@Deprecated('x')`, `@pragma(...)`, `@a.B(1)`
  — at every position Dart allows. There was no `@` in any grammar in the repo,
  so one `@override` broke the whole class body; this matters beyond
  hand-written sources, since `lib/src/pub` loads real pub packages. Parsed and
  discarded for now.
- **`late`** on locals and fields (accepted and dropped).
- **`const` at use sites**: `const Foo()`, `const []`, `const {}`. `const [1]`
  used to *silently misparse* as an index read on a variable named `const`.
- **Arrow and `async` bodies on local and anonymous functions**:
  `int f(int x) => x * 2;` inside a function, and `(x) async => …`.
- **`catch (e, s)`** now binds the stack trace. It was parsed and thrown away,
  so any handler that referenced `s` failed. ApolloVM has no stack traces, so
  it binds to an empty string; targets whose `catch` header has no second
  variable declare it as the handler's first statement.
- **Compound assignment `%= &= |= ^= <<= >>=`**. In JS/TS `%=` was already in
  the grammar but missing from the shared operator enum, so it surfaced as a
  `SyntaxError`.
- **Untyped getters** (`get twice => …`) now parse. They failed because
  `type().optional()` greedily ate `get` and petitparser's `optional()` cannot
  backtrack.

### Fixed: `set` no longer misparses into a method

`simpleType()` accepted any identifier, so `set value(int v) {}` silently became
a **method** named `value` returning a type named `set`, failing much later with
a confusing error. `get`/`set` are now rejected in a type position, turning that
into a parse error at the `set`.

Full setter support remains unimplemented: it would mirror the entire getter
subsystem plus assignment dispatch, and getters are generated for only 2 of 9
targets. This change converts a silent misparse into a clear error.

## 2.25.1

### apollovm_wasm 1.2.0: the runtime now tracks the core it decodes

No change to this package's code — this release exists to carry the
`apollovm_wasm` bump, the way `2.23.2` carried `apollovm_wasm 1.1.0`.

`apollovm_wasm` declared `apollovm: ^2.0.0`, but it is not a loosely-coupled
consumer: it *decodes* what this package's Wasm generator encodes. The
boxed-`Object` cell layout and its `_boxTag*` values are a contract, and both
`wasm_runner.dart` and `wasm_generator.dart` carry a comment saying the
constants must match.

That constraint let pub pair the runtime with any 2.x, including releases whose
box encoding it was never built against — a mismatch that shows up as a wrong
value or a trap at run time, not as a resolution failure. It is now
`apollovm: ^2.25.0`, widened deliberately rather than by default. Its `wasm_run`
also moves to `^0.2.0+2` (patch, no API change).

## 2.25.0

### Wasm: `?.` on a boxed slot no longer refuses to compile

`var x = null; x?.length` was an `UnimplementedError` — *"Wasm getter `.length`
on Null is not supported yet"*. That was reachable from ordinary code, and the
advice the neighbouring error gives ("declare the variable as `var` / `Object?`
/ `dynamic`") led straight into it.

A boxed slot is the only Wasm representation that can hold `null`, so it is also
the only place `?.` has anything to do — on a concrete slot the receiver cannot
be null and the null-awareness is vacuous. `.length` / `.isEmpty` / `.isNotEmpty`
on a boxed receiver now dispatch on the box tag at runtime:

```dart
var missing = null;
var n = missing?.length;   // -> null
return n ?? -1;            // -> -1
```

Only a boxed **String** carries these members — `List`/`Map` have no boxed form
at all, and the int/double/bool/instance tags have no length — so any other tag
traps rather than reading a length word out of a payload that is not a string
pointer. A *plain* `.` on a null box traps too, matching the interpreter's
`ApolloVMNullPointerException`.

The null-aware result is itself boxed, because it can be `null` and a nullable
value has no unboxed encoding. That is what lets it flow into `??` and
`== null`, which already understand boxes. The plain form still yields an
unboxed `int`/`bool`.

### Known gap this exposed

An explicitly-declared `Object?` local initialized from a *concrete* value keeps
the initializer's type instead of being boxed, so `Object? s = ''` makes `s` a
String slot. `s?.isEmpty` then takes the concrete-String path and stores its i32
boolean into a slot sized i64, producing a module that compiles but fails Wasm
validation. That reproduces byte-identically on 2.24.0, so it is a separate
defect in the declaration path rather than a consequence of this change; it is
pinned as a skipped test in `test/wasm/apollovm_wasm_boxed_member_test.dart`.

## 2.24.0

### Null-aware access is now really checked on every target, not dropped

`a?.b` was emitted as a plain `a.b` on Java, C#, JavaScript, Lua and Python: the
generated code compiled, but the null check was gone — it threw on exactly the
input `?.` exists to handle. The README's null-safety matrix marked those cells
⚠️ *lossy*.

Java, Lua and Python now lower the access to an explicit guard, and the guard
wraps the **whole** chain rather than the null-aware link alone:

```dart
// Dart source
int chain(A? a) { return a?.m().toInt(); }
```

```java
// Java, before: threw when `a` was null
return a.m().toInt();
// Java, now
return (a != null ? a.m().toInt() : null);
```

```python
# Python
return (a.m().toInt() if a is not None else None)
```

C# and JavaScript were lossy for a simpler reason — both have had the operator
all along (C# 6, ES2020) and merely never declared it — so they now emit `a?.b`
natively. JavaScript uses `?.[i]` for element access, and its postfix `!` is
handled separately: JavaScript has no null-assertion operator (a postfix `!` is
logical NOT), so `a!` is emitted as plain `a` rather than negating the value.

Go continues to report `?.` / `?[` as unsupported: it represents a nullable `T?`
as `*T`, so a degraded access would both skip the nil check and yield the wrong
type.

### `??`, `&&`, `||` and `x == null` are AST nodes of their own

These four were shapes encoded on the generic binary-operation node and
special-cased ahead of its operator switch, because each of them short-circuits.
Every consumer had to re-detect them by inspecting operands — the null-safety
analyzer reconstructed `x != null` to promote a variable, the Go backend probed
for a null literal to compare the pointer instead of dereferencing it, and the
Wasm backend re-tested the operator — and the enum's exhaustiveness forced
`throw StateError('unreachable')` arms in three places.

`ASTExpressionNullCoalesce`, `ASTExpressionLogicalAnd`, `ASTExpressionLogicalOr`
and `ASTExpressionNullCheck` now carry those shapes, built by the new
`astExpressionOperation()` factory that the shared grammar reduction uses, so
all nine front-ends get them. Consumers dispatch on the node type instead of
pattern-matching, and evaluating `x == null` no longer concretizes both operands
and runs them through equality dispatch.

This is internal structure — the generated source is unchanged, except where a
target has a better idiom that the dedicated node makes reachable. Python is the
one such case:

```python
# before
if a == None:
# now
if a is None:
```

`==` dispatches through `__eq__`, which a class can redefine to return `True`
for `None`; `is` cannot be intercepted, and is the form PEP 8 mandates.

The Python **grammar** learned `is None` / `is not None` to match, so the
generated source still round-trips — ApolloVM can now read back what it writes.
This is deliberately limited to the `None` comparison: general `a is b` is
identity, and mapping it to `==` would silently turn it into equality, so it
stays unparsed as before.

Building a binary operation directly with `ASTExpressionOperation` still works
for the ordinary operators. Constructing one with `??`, `&&` or `||` now throws
rather than silently evaluating both operands, which would no longer be a
short-circuit.

## 2.23.3

### A signature mismatch is no longer reported as a missing entry function

Calling `apollovm.execute` with arguments that no declaration of the entry name
accepts reported the same thing as a typo in the name — `Entry function not
found: main` — leaving the caller with nothing to correct:

```shell
$ apollovm mcp call apollovm.execute --language dart --args '[1,2,3]' \
    --source 'int main(int a, String b){ return 1; }'
{
  "diagnostics": [
    { "severity": "error", "message": "Entry function not found: main" }
  ],
  "isError": true
}
```

`ApolloRuntime.execute` now separates the two causes. When the name exists but
no overload matches, the diagnostic shows the call that was attempted and every
declared signature of that name (qualified with the class when it is a method,
including one reached by the auto-discovery order):

```
No entry function matching the passed arguments: `main(int, int, int)`.
A function named `main` exists, but with a different signature:
`int main(int a, String b)`. Adjust the arguments to match a declared signature.
```

An explicit `className` that does not exist now reports `Entry class not found:
Bar (looking for the method `run`)` instead of blaming the method. A name that
is genuinely absent from the source still reports `Entry function not found`.

## 2.23.2

### The native Wasm runtime no longer has an install step

`apollovm_wasm` 1.1.0 moves to `wasm_run` 0.2, which dropped `dart run wasm_run:setup` in favor
of the SDK's build hooks: the native library is downloaded automatically by `dart run`,
`dart test` and `dart compile`. `mcp doctor` and the Wasm test suite said otherwise, so they now
just point at `package:apollovm_wasm`.

Nothing changes for `package:apollovm` itself — it still compiles Wasm everywhere and pulls in no
native toolchain. See the [`apollovm_wasm` changelog][apollovm_wasm_changelog] for the details,
including a macOS/Apple-Silicon issue in the upstream 0.2.0 binary.

[apollovm_wasm_changelog]: https://pub.dev/packages/apollovm_wasm/changelog

## 2.23.1

### A blank `className`/`function` no longer breaks execution

A client that fills in every field rather than omitting the optional ones sends
`""` — and `""` was taken as a real name to look up, so nothing matched:

```shell
$ apollovm mcp call apollovm.execute --language dart --class-name "" \
    --source 'int main(List a){ return 7; }'
{
  "result": null,
  ...
  "diagnostics": [
    { "severity": "error", "message": "Entry function not found: .main" }
  ],
  "isError": true
}
```

`ApolloRuntime.execute` now normalizes both entry names: they are trimmed, and a
name that is empty after trimming means "not specified" — `className` falls back
to the full discovery order (top-level function, then any class method) and
`function` falls back to `main`. Trimming also makes `" main "` resolve, which
previously did not. A name that is genuinely absent from the source still
reports `Entry function not found`, now with the trimmed name in the message.

Class lookup is guarded at the source as well, so an empty name can never match
an entry regardless of the caller: `LanguageNamespaces.getClass`,
`CodeNamespace.getClass`/`containsClass`, `ASTRoot.getClass` and
`ApolloRunner.getClassMethod` return early for a blank class name.

### Dart tooling ignores the LSP fixtures

`lsp/example_workspace/broken.dart` is intentionally unparseable (it is what
makes the language server emit a parse diagnostic), which made `dart format .`
fail with exit 65 and made the analyzer report it whenever it was opened in an
editor. The root `analyzer: exclude:` did not cover either case, and the
formatter has no exclude option at all.

The fixture is now `lsp/example_workspace/.broken.dart`: both `dart format` and
`dart analyze` skip dot-prefixed paths during a directory walk, while the editor
still sees a `.dart` file and hands it to the ApolloVM language server, so the
demo is unchanged. A local `analysis_options.yaml` silences the remaining
fixture diagnostics. No published code is affected — `lsp/` is `.pubignore`d.

## 2.23.0

### `nullSafetyChecks` is reachable from the CLI and MCP

2.22.0 added `ApolloVM(nullSafetyChecks: true)`, but the only way to turn it on
was to construct the VM in Dart. It is now exposed at every entry point that
actually loads code.

**CLI** — `--null-safety` on `run`, `translate` and `compile` (added once on the
shared `CommandSourceFileBase`, like `--pub`):

```shell
$ apollovm run --null-safety foo.dart
** NULL SAFETY: Can't load `foo.dart` (dart): 1 null-safety error(s).
   - The operand 'b' can be 'null', so it can't be used in an operation
     unconditionally. Use '??', '!' or a null check.
$ echo $?
1
```

The rejection is printed as a report rather than escaping as an unhandled error
with a stack trace, and it is not restated as a parse failure. `main` now maps a
command result of `false` to exit status 1, so a check can gate a build; no
existing command path returns `false`.

**MCP** — every source tool takes an optional `nullSafety` argument, and
`--null-safety` on both `apollovm mcp serve` and `apollovm mcp call` sets the
default (a per-call value always wins). The two tool kinds behave differently,
by design:

- the tools that **load** — `apollovm.execute`, `apollovm.translate`,
  `apollovm.wasm` — reject the source, returning the findings as diagnostics
  rather than throwing;
- the **parse-based** tools — `apollovm.parse`, `apollovm.ast`,
  `apollovm.symbols`, `apollovm.types` — never load anything, so a "fail the
  load" flag would be meaningless. They add the findings to `diagnostics` and
  still succeed, which is the useful form for inspection.

The server default is merged into the tool arguments at the single dispatch
point shared by the in-process and isolate paths. That matters: `_IsolateJob`
carries only the arguments and limits, so a field on the server object would
never reach a spawned isolate — and `apollovm.execute` runs in one by default.
It is deliberately *not* stored in `McpLimits`, which is documented as resource
and security limits.

Adds `mcpCoerceBool` beside `mcpCoerceInt`, so a client sending `"true"` or `1`
is handled rather than crashing the tool on a hard cast — the same class of bug
2.16.0 fixed for the integer arguments.

### Not changed

The LSP was checked and deliberately left alone: its `Analyzer` uses its VM only
for `getParser` and never loads a code unit, and it already reports null-safety
findings as diagnostics. An editor must report, not refuse to open a file.

## 2.22.0

### The null-safety analyzer had never seen a class method

`NullSafetyAnalyzer.analyze` walked `root.descendantChildren` looking for
invocables. But `ASTBlock.children` is only `[functions, statements]`, and
`ASTRoot` keeps its classes in a separate map — so the traversal never entered a
class body. `ASTClass` compounds it by keeping constructors and getters outside
`children` too.

The effect: **every method, constructor and getter of every class went
unanalyzed**, including in the LSP/Problems panel. Only top-level functions were
ever checked, which is also why the existing tests — all written against
top-level functions — never caught it.

```dart
class Foo {
  static void main(int a, int? b) {
    var c = a + b;   // reported no diagnostic at all
  }
}
```

`analyze` now walks each class and extension explicitly, plus their constructors
and getters. The reported case produces `unchecked-nullable-operand` with no rule
changes — the rules were fine, nothing was reaching them.

### Opt-in: fail the load instead of failing mid-run

`ApolloVM(nullSafetyChecks: true)` makes `loadCodeUnit` throw the new
`NullSafetyError` when the AST has null-safety **errors**, before the unit is
registered:

```dart
var vm = ApolloVM(nullSafetyChecks: true);
await vm.loadCodeUnit(unit); // throws — nothing printed, nothing executed
```

Without it, the snippet above prints `5` and `null` and *then* throws
`ApolloVMNullPointerException` from the `+`, having already produced output.

- **Off by default**, so existing behaviour is unchanged unless you opt in.
- Only `NullSafetySeverity.error` blocks; warnings (e.g. `null!`) and info stay
  diagnostic-only, exactly as in the LSP.
- A `BinaryCodeUnit` (Wasm) carries no AST and is skipped.
- The analysis is best-effort: an internal analyzer failure never becomes a load
  failure.
- The thrown `NullSafetyError` carries the offending `findings`.

No language gate is needed — only the Dart grammar parses `?`, so every other
language's types are non-nullable and produce no findings. There is a test
asserting that rather than assuming it.

## 2.21.0

### Two invalid-output fixes found while documenting null safety

Writing the README's null-safety matrix meant generating every construct into
every target and reading the result. Two cells were emitting source that is not
valid in the target language:

- **Kotlin's null-aware index was `xs?[0]`.** Kotlin has no `?[` operator — its
  null-aware element access is the call `xs?.get(0)`. The shared
  `nullAwareIndexOpen` hook gained a matching `nullAwareIndexClose`, so a target
  can close with `)` instead of `]`.
- **Lua's null literal was `null`.** Lua's is `nil`, so the generated code
  referenced an undefined global: `a == null` was always false rather than a nil
  test. Both null-rendering hooks are now overridden for Lua.

### README: the null-safety surface is documented

The feature tables covered control flow, operators and OOP, but nothing of the
null-safety work from 2.16.0 onwards. A new **Null safety** section carries a
per-language table for nullable types, `??` / `??=`, `?.` / `?[`, `!`, cascades,
`== null` and the static analyzer — each cell verified by generating the
construct and reading the output, not from memory.

It adds a **⚠️ lossy** marker for targets that emit a form which compiles but
drops the null check (`a?.x` → `a.x`), distinguishing those from a faithful
idiom (`🧩`) such as Java's ternary for `??` or Go's pointer dereference for `!`.
A **Member-access chains** section covers the 2.17.0 chain support, the `null`
row in the operators table now points at the Wasm limits, and the Wasm status
paragraph mentions the boxed-`null` domain.

## 2.20.0

### Go: a nullable `T?` is generated as a pointer `*T`

Go had no representation for nullability at all. A nullable local was emitted as
`var s string = nil` — source that does not compile — and `??` was reported as
unsupported because a plain Go value type cannot be compared to `nil`. 2.19.0
turned the broken output into an explicit error; this release implements the
representation.

A nullable `T?` now becomes a Go pointer `*T`, which is the one Go form that can
hold `nil`:

- **Declarations and parameters** carry the pointer type — `int? a` is `a *int`,
  a `String? name` field is `name *string`.
- **Reads deref** (`(*a)`), including a bare `return x`, which takes its own
  generation path.
- **Null checks compare the pointer** — `x == null` is `x == nil`, not a deref.
- **A non-null value takes its address** through a generated
  `func goPtr[T any](v T) *T` helper, since Go cannot write `&5`. The helper is
  emitted only in modules that need it.
- **`a ?? b`** lowers to an inline function that nil-checks the pointer:
  `func() int { if a != nil { return *a }; return b }()`. Go has no conditional
  *expression*, so this is the only correct form.
- **Types already nilable in Go are left alone** — a `List<int>?` stays `[]int`,
  not `*[]int`, and likewise for maps and interfaces.

Every shape above is verified by compiling the generated source with a real Go
toolchain (`go build`), not by asserting on text — which is what let
`var s string = nil` ship in the first place.

Two constructs remain unsupported in Go, and both now *report* rather than emit
something wrong:

- **`?.`** — the shared fallback degrades it to `.`, which was merely lossy when
  a nullable was a plain `T`. Against a `*T` it would skip the nil check *and*
  yield a value where a pointer is expected. Lowering it needs the accessed
  member's type at generation time, which the generator does not resolve yet.
- **`??=`** — lowering it to `t = t ?? v` needs the target's element type to
  build the inline function's return type, and the text-level assignment hook
  does not have it. Plain `??` is unaffected.

## 2.19.0

### `x == null` no longer throws

`x == null` — the most common null check in Dart — threw for **any** typed left
operand:

```dart
int? a = 1;  if (a == null) { … }
// _TypeError: type 'Null' is not a subtype of type 'FutureOr<int>' in type cast
```

No ternary, nullable slot or `?.` was needed; `String s = 'x'; s == null` failed
the same way. Only the reversed `null == x` worked, because `ASTValueNull.equals`
type-tests instead of casting.

`ASTValue.equals` read the other operand through `_getValue`, which casts it to
*this* value's `T`. That is right for arithmetic — a mismatched operand there is
a real error — but wrong for equality, where a different type must compare
`false`. Equality now reads both operands uncast, so `x == null` is `false`,
`x == 'other type'` is `false`, and neither throws. The three `equals` overrides
(`ASTValueStatic`, `ASTValuePrimitive`, `ASTValueNum`) had the same cast and were
fixed with it.

This predates the null-safety work — it is in the base `ASTValue` — but 2.16.0
made `x == null` the idiom people reach for, so it went from obscure to
prominent.

### Wasm: `== null` / `!= null` against the null box

With `null` representable since 2.18.0, the equality paths had to learn about it.
A comparison against a `null` literal is now recognised **before** the String and
numeric paths:

- a **boxed** operand compares its pointer against the null box, so
  `a[0] == null` on a `List<Object>` answers correctly (it previously took the
  `__streq` route and compared *contents* against address 0, reporting a non-null
  String as null);
- a **concrete** operand (`int`, `double`, `String`, an instance) can never be
  the null box, so the result is a constant — and, importantly, a *valid* module.
  `String s; s == null` previously pushed two i32 handles into an `i64.eq` and
  produced a module that failed to validate.

### Grammar: `(expr).m().field`

A group *invocation* followed by member access did not parse — the
group-invocation rule chains only further invocations, so a trailing `.field` had
nothing to match it. A new rule reuses that rule for the head and folds the
trailing segments. It requires at least one trailing segment, so `(expr).m()`
keeps its own rule and parenthesized arithmetic is untouched (reordering the
rules instead changes how the operation chain groups and breaks round-trip
generation).

### Go: no more `var s string = nil`

The Go generator emitted `var s string = nil` for a nullable local — source that
does not compile. It now reports an `UnsupportedSyntaxError` naming the type,
consistent with how `??` is already handled. A `List`/`Map` still accepts `nil`,
since those become a Go slice/map, which are nilable.

Go's nullable representation remains the open item: supporting `T?` properly
means generating `*T` throughout — declarations, zero values, every dereference,
and parameter/return types.

## 2.18.0

### Wasm: `null` in the boxed-`Object` domain

Compiling a `null` literal to Wasm threw a bare
`UnimplementedError: generateASTExpressionNullValue` — a leftover `TODO` — so an
ordinary Dart idiom such as `var a = args.length > 0 ? args[0] : null;` could
not be compiled at all.

`null` is now a real value in the backend's *boxed* domain: **the boxed-`Object`
pointer 0**. The heap never allocates at address 0, so it needs no cell, costs no
allocation, and is distinguishable from every real box.

- **Ternary arms unify.** Both arms of a conditional are now coerced to the
  block's result type, and an arm that is `null` forces that type to a boxed
  `Object` — otherwise `c ? 1 : null` mixed an i64 with an i32 and produced a
  module that failed to validate.
- **`??` tests a boxed operand.** It previously always yielded its left operand
  ("a Wasm value is never null"), which remains correct in the *numeric* domain.
  A boxed operand is now compared against the null box, so `a ?? 99` falls back
  when `a` is null.
- **String interpolation prints `null`.** The box-to-string helper checks the
  null box before dereferencing a tag.
- **`__alloc` look-ahead.** Boxing allocates, but the alloc export is decided
  *before* the Code section while the boxing is only discovered while writing
  it — so `[1, null, 3]` and `a ?? 99` aborted at run time with
  `No exported Wasm function __alloc`. The generator now scans function bodies
  for a `null` literal up front.
- **An `Object?` return decodes to `null`** instead of the raw pointer `0`. Two
  causes: the return path had no `Object` case, and `_typeTag`'s fallback gave
  tag `5` to *both* `Object` and a class instance, so the runner could not tell
  a box from a bare instance pointer. A class instance now carries tag `8`,
  leaving `5` unambiguously "boxed value".

Where `null` genuinely has no representation — a slot whose Wasm type is
concrete, such as `int` (i64) or `String` (a string pointer) — the compiler now
reports an `UnsupportedSyntaxError` naming the type and suggesting `var` /
`Object?` / `dynamic`, rather than emitting a module that fails to validate.

### Null-safety analyzer: operands and nullable-to-non-nullable assignment

The analyzer checked unconditional *member/method/index* access on a nullable,
and the `null` *literal* assigned to a non-nullable slot. Two adjacent mistakes
went unreported:

- **A nullable operand in an operation** (`x + (y ?? 0)` where `x` is `int?`)
  now reports `unchecked-nullable-operand`. `??`, `==` and `!=` are exempt — a
  nullable operand is exactly what they exist to handle — and `!` or a preceding
  null check still suppress it.
- **A nullable *value* assigned to a non-nullable slot** (`int x = a;` where `a`
  is `int?`) now reports `nullable-to-non-nullable`. Previously only a literal
  `null` was caught, so the same error one step removed passed silently.

## 2.17.0

### Null-safety fixes: nullable parameters, null-aware typing, access chains

Four gaps found by exercising the 2.16.0 null-safety surface end-to-end.

- **A `T?` parameter now accepts a `T` argument.** Calling a method with a
  `String?` parameter and a non-null `String` failed with `parameters signature
  not compatible`, though passing `null` worked. Argument passing is an
  assignment, so `ASTFunctionParameters.parameterAcceptsType` now uses
  `ASTType.acceptsAssignment` instead of `acceptsType`. (`int?`/`double?` only
  appeared to work because `StrictType` ignores `nullable` in `==`, while
  `ASTTypeString` compares it — so `String?` and `String` were unequal and
  `ASTTypeString.acceptsType` rejected the argument.) A non-nullable parameter
  still rejects `null`.
- **A null-aware access now reports a nullable static type.** Storing a
  short-circuited result in a local failed: `var v = s?.length` on a `null`
  receiver threw ``Class not set for type: Null``, and `var v = xs?[0]` threw
  ``Can't cast initial (null) value to type: int``. `?.` (getter and method) and
  `?[` now resolve to `T?`, and resolving the type of an access whose receiver
  is `null` reports `Null` instead of trying to find a class for it. Using the
  result in a `return`, inline with `??`, or in a string interpolation already
  worked and is unchanged.
- **Member-access chains parse.** `a.b.c`, `a.b?.c`, `a.b!.c`, `a.b.m()`,
  `a.b?.m(x)` and chained writes (`a.b.c = v`) previously failed — the grammar
  accepted only a *single* identifier receiver, so `a.next?.value` reported
  ``SyntaxError: digit expected`` (the `?` was read as the start of a number)
  and even plain `a.next.value` reported ``"(" expected``. A new chain rule
  folds each segment onto the previous one, wrapping it in the new
  `ASTExpressionVariable` (an `ASTVariable` backed by an expression) so the
  existing object-access nodes supply the runtime, null-aware and
  code-generation behaviour. Chains of any depth work, in any mix of `.`, `?.`
  and `!`. Single-segment access keeps its own rules — the chain rule requires
  two or more segments — so enum entries, static fields and import prefixes
  resolve exactly as before. A field read off a parenthesized receiver
  (`(a).v`, `(a)?.v`) also parses now; only `(expr).m().field` remains
  unsupported.
- **`??` and `??=` no longer leak into targets that cannot compile them.**
  Java, Lua, Python and Go emitted `a ?? b` verbatim, and `??=` leaked into
  *every* target — including Kotlin, which had a correct `?:` for `??` but no
  hook for the assignment form. `??` now goes through an overridable
  `renderNullCoalesce`, and `??=` is lowered to `t = t ?? v` wherever
  `supportsNullCoalesceAssignment` is false, so each target defines only one
  desugaring:
  - Java: `(a != null ? a : b)`
  - Python: `(a if a is not None else b)` — an `is not None` test, so `0`/`''`/
    `False` are preserved
  - Lua: an immediately-invoked function with an explicit `nil` test, because
    both `a or b` and the `a ~= nil and a or b` idiom return `b` for a non-nil
    `false`; it also binds `a` to a local, so it is evaluated once
  - Kotlin: `?:` for `??`, and `t = t ?: v` for `??=`
  - Dart, C#, JavaScript, TypeScript: unchanged, they have both operators
  - Go: reports an `UnsupportedSyntaxError`. Go has neither a null-coalescing
    operator nor a conditional *expression*, and this generator maps a nullable
    `T?` onto a plain Go `T`, which for a value type cannot be compared to
    `nil` — any rendering would be code that does not compile. Representing
    `T?` as `*T` throughout the Go generator is separate work.

Also adds an overridable `resolveASTAssignmentOperatorText`, which lets the
Python generator drop its whole `generateASTExpressionVariableAssignment`
override (it existed only to spell integer division `//=`).

## 2.16.0

### Dart null-safety support

- **Nullable type syntax (`T?`).** The Dart grammar now parses the `?` suffix on
  simple, generic, collection and function types (`String?`, `List<String?>`,
  `Map<String, User?>`, `Future<User?>`, `void Function()?`,
  `String? Function(int)`). `ASTType` carries an `isNullable`/`nullable` flag
  (via `asNullable()` / `withoutNullability()`), and the Dart/Kotlin generators
  round-trip the `?` suffix (TypeScript renders nullable *types* without the
  suffix — `T?` on a member isn't valid TS — and other targets drop it,
  best-effort).
- **Null-aware operators.** Added full parse + runtime + Dart round-trip support
  for `??` (null-coalescing), `??=` (null-coalescing assignment), `?.`
  (null-aware getter and method invocation), `?[` (null-aware indexing), postfix
  `!` (null assertion — standalone `x!` and before access: `x!.f`, `x!.m()`,
  `x![i]` — throwing `ApolloVMNullPointerException` on null), and cascades
  `..` / `?..` (null-aware). `??` is wired into the operator-precedence
  reducer as the loosest binary operator (relational/equality/logical tiers were
  made explicit at the same time).
- **Assignability is nullability-aware.** `ASTType.acceptsAssignment` (used by the
  runtime declaration/instance-of checks) accepts `null` only for nullable slots
  and lets a `T?` slot accept a `T` value.
- **Static null-safety analysis pass.** A new pragmatic, flow-aware analyzer
  (`NullSafetyAnalyzer`) reports assigning `null` to a non-nullable
  declaration/parameter and unconditional member/method/index access on a
  nullable local, with flow promotion for `if (x != null) { … }` /
  `if (x == null) … else { … }` and suppression via `?.`/`!`. Its diagnostics are
  surfaced through the LSP analyzer for Dart documents.
- **Cross-language generation.** Kotlin emits the Elvis operator `?:` for `??`
  and `!!` for `!`; TypeScript emits `??`, `?.`, `?.[` (element access) and `!`.
  Java, JavaScript, C#, Go, Python and Lua are best-effort (C#/JS keep native
  `??`; the rest render the closest form without failing).
- **Wasm compilation.** The Wasm backend lowers null-safety syntax within its
  non-null numeric domain: `x!` compiles to `x`, `a ?? b` to its left operand,
  `?.`/`?[` to plain access, and a nullable `T?` to the underlying numeric type.
  A `null` *literal* stays an explicit unsupported-construct error (Wasm has no
  null value) rather than a silent miscompilation.

### LSP & MCP correctness fixes

- **LSP `textDocument/references` now honors `context.includeDeclaration`.** The
  flag was plumbed through every layer but discarded, so the declaration
  occurrence was always returned. When `includeDeclaration` is `false`, the
  occurrence that coincides with the symbol's declaration is now excluded.
- **LSP field/variable `documentSymbol` range covers the whole declaration.** A
  field/variable range previously stopped at the name; it now extends to the
  terminating `;` (skipping over any `(`/`[`/`{ }` in an initializer), matching
  how methods and enum members already cover their full entry.
- **MCP tools coerce client arguments instead of hard-casting them.** Decoded
  JSON numbers may arrive as `double` (e.g. `1000.0`) or as strings, so
  `timeoutMs`/`maxDepth`/`args`/`className` were coerced via new
  `mcpCoerceInt`/`_strOrNull`/`_listOrEmpty` helpers rather than an unsafe
  `as int?`/`as List?` that threw a raw `TypeError` and crashed the tool. Applies
  to `apollovm.execute`/`apollovm.ast` and both isolate executors.
- **MCP HTTP/SSE transport answers CORS preflight.** `HttpSseTransport` now
  responds to `OPTIONS` with `Access-Control-Allow-Origin/Methods/Headers`
  (`204`) instead of a `404`, unblocking cross-origin browser POSTs.

### Go & Lua generator correctness fixes

- **Go `&^` (AND NOT / bit clear) now computes `a & (~b)`.** It was mapped to a
  plain bitwise-AND (`a & b`), silently producing wrong results and corrupting
  Go→Go round-trips. It is now desugared at parse time to a bitwise-AND whose
  right operand is the bitwise complement of the right-hand side, at the same
  precedence as `&`.
- **Lua string-variable concatenation emits `..`.** A `+` whose operands are
  statically `String`-typed (e.g. `s1 + s2`, with no string *literal* to trip
  the old heuristic) now generates Lua `..` instead of an invalid `+`.
- **Lua list indexing is shifted to Lua's 1-based convention.** A list index
  coming from a 0-based source language (`list[0]`) now generates `list[1]`
  (`list[i]` → `list[(i) + 1]`). Map/table key access is left unchanged. The Lua
  grammar does not parse index-access expressions, so no Lua→Lua round-trip is
  double-shifted.
- **Lua string-interpolation subexpressions are parenthesized.** An interpolated
  expression that binds looser than `..` (e.g. `"${a < b}"`) is now wrapped in
  parentheses (`"x" .. (a < b)`) so it no longer mis-associates under Lua's
  concatenation precedence.

## 2.14.0

### Wasm: `String ==` / `String !=` content equality

The on-the-fly WebAssembly compiler now compiles `String == String` and
`String != String` to content equality via the `__streq` synth helper (the same
byte-comparison already used for `switch` cases and `Map<String, …>` key
lookups), instead of leaving the two String handles to flow into a numeric
comparison — which tested pointer identity and, when the handles reached an
`i64.eq`, produced invalid Wasm. The result is a proper `bool`, so it can be
returned directly, used as an `if`/`&&`/`||` condition, or otherwise combined
logically. `!=` inverts the helper's result with `i32.eqz`. Covers
literal/variable operands and the empty string.

## 2.13.0

### Wasm: generic-class fields (`Box<T>`) + aggregate-return coverage

The on-the-fly WebAssembly compiler now supports a generic class with a
type-parameter field (`class Box<T> { T value; ... }`). The field is stored boxed
(the constructor boxes the argument), and reading it back at the instantiation
type unboxes to the concrete representation. Two fixes closed this: the
return-expression path now threads its context into the value-conversion helper
(it previously hit a module-less path and threw), and that helper gained an
`Object → String` / `bool` / instance unbox case alongside the existing numeric
one. Covers `Box<int|double|String|bool>`, generic fields in arithmetic, and
multi-parameter classes such as `Pair<int, String>`.

Also adds regression tests confirming that returning a `List`/`Map` across the
module boundary works (`List<int|double|String>` via literal, arrow, or
built-with-`.add`, and `Map<String,int>`).

With this, every lettered gap in `WASM_BACKEND_PLAN.md` (A–G) is closed.

## 2.12.0

### String index `s[i]` (interpreter + Wasm)

Adds `String[i]` — Dart's index operator, which returns the character at `i` as a
length-1 String — to the AST interpreter core (which was missing it, throwing a
null-pointer error) and to the on-the-fly WebAssembly compiler. Both backends now
agree. This restores functionality briefly dropped in 2.11.0, where `s[i]` had
been mistaken for invalid Dart; it is valid, so it is now supported end to end.

## 2.11.0

### Wasm: String `split`

The on-the-fly WebAssembly compiler now supports `String.split(sep)`, returning a
`List<String>`. It is compiled as two passes over the `[len][utf8]` layout: the
first counts the separators to size the list (`pieces = count + 1`), the second
allocates each piece as a fresh String and stores its pointer in the list buffer.
Handles multi-char separators and leading/trailing empty pieces; an empty `sep`
yields a single whole-string piece (Dart's char-split for `''` is a follow-up).

With this, the String method surface in Wasm is broadly complete (case, length,
slice/search, trim/pad, replace, compareTo, split). The main remaining Wasm
backend gaps are value-representation ones: generic-typed fields and returning a
`List`/`Map` across the module boundary.

## 2.10.0

### String `compareTo` (interpreter + Wasm)

Adds `String.compareTo(other)` to the AST interpreter core (which was missing it)
and to the on-the-fly WebAssembly compiler, so it now works on both backends with
matching results. The Wasm implementation is a lexicographic byte comparison over
the `[len][utf8]` layout, returning `-1` / `0` / `1` (a shorter string that is a
prefix of the other sorts first).

Still to come for String in Wasm: `split` (returns a `List`) and index `[]`.

## 2.9.0

### Wasm: String `replaceAll` / `replaceFirst`

The on-the-fly WebAssembly compiler now supports `replaceAll(from, to)` and
`replaceFirst(from, to)` over its `[len][utf8]` layout. Each is compiled as two
passes — the first counts non-overlapping matches to size the output buffer, the
second builds it (copying `to` for a match, else one byte). Handles a replacement
that grows, shrinks, or removes the match, and matches at either end; an empty
`from` returns a copy (avoiding a non-terminating scan).

Still to come for String: `split` (returns a `List`), index `[]`, and `compareTo`
(which also needs `String.compareTo` in the interpreter core first).

## 2.8.0

### Wasm: String trim & pad methods

The on-the-fly WebAssembly compiler now supports the String trim and pad methods
over its `[len][utf8]` layout: `trim()` / `trimLeft()` / `trimRight()` (ASCII
whitespace stripping) and `padLeft(width, [pad])` / `padRight(width, [pad])`
(single-byte pad, default space). These join the slice/search methods added in
2.7.0. Byte-indexed, so exact for ASCII text.

Still to come: `split`, `replaceAll` / `replaceFirst`, index `[]`, and
`compareTo` (which also needs `String.compareTo` in the interpreter core first).

## 2.7.0

### Wasm: String slice & search methods

The on-the-fly WebAssembly compiler now supports the common String slice/search
methods over its `[len][utf8]` layout: `substring(start, [end])` (a fresh-buffer
`memory.copy` slice), `codeUnitAt(i)`, `startsWith` / `endsWith`, `indexOf`, and
`contains` (byte scans, guarded against out-of-bounds reads). These join the
already-supported `length` / `isEmpty` / `isNotEmpty` getters and
`toUpperCase` / `toLowerCase`. Methods are byte-indexed, so results are exact for
ASCII text.

Still to come: `trim`, `split`, `replaceAll` / `replaceFirst`, `padLeft` /
`padRight`, `compareTo`, and index `[]`; chaining a method onto a method result
(the receiver must be a named local).

## 2.6.0

### Wasm: nested collections & chained indexing (`m[0][1]`)

The on-the-fly WebAssembly compiler now supports collections nested inside
collections and chained subscript access. A nested collection is stored as a
pointer to the inner header, so a `List`/`Map` literal can hold `List`/`Map`
elements (`[[1, 2], [3, 4]]`, `{'a': {'b': 5}}`), and chained subscripts read and
write through every level (`m[0][1]`, `m['a']['b']`, `m[0]['x']`, `m['k'][1]`),
including compound assignment (`m[0][1] += 5`) and multi-level nesting. Nested
literals use depth-offset scratch locals so an inner literal never clobbers the
enclosing one's buffers; single-level collections stay byte-identical.

Writing into an *innermost* `Map` (`list[0]['k'] = v`) — reads of that shape
already work — and a subscript/method on a non-variable receiver (`getList()[0]`,
`m[1].length`) remain follow-ups.

## 2.5.0

### Wasm: custom instance getters

The on-the-fly WebAssembly compiler now supports user-declared instance getters
(`int get x { ... }`). A getter is synthesized as a zero-argument instance method,
so an access via a receiver (`c.x`) lowers to a 0-arg method call — reusing the
whole instance-method path (argument marshalling, return conversion) and the
superclass-chain resolution, so inherited and overridden getters resolve just like
methods. Covers `int`/`double`/`bool`/`String` getters, a computed-expression
getter body, and a getter used inside an expression (read once or twice), plus
inherited and overridden getters.

Bare getter access inside a method body (`x` resolving to `this.x`, no receiver)
and setters remain follow-ups (bare access is not resolved by the interpreter yet
either).

## 2.4.0

### Wasm: class inheritance (`extends` / `super`)

The on-the-fly WebAssembly compiler now supports single inheritance, matching the
interpreter. A subclass instance carries its superclass's fields **first** in its
heap layout, so an inherited field sits at the same offset as on the superclass —
a superclass method, compiled once, reads/writes the correct slot when invoked on
a subclass instance. Method resolution walks the `extends` chain (an override on
the subclass wins, otherwise the inherited superclass method), the subclass
constructor runs inherited field initializers, and `super.method(args)` keeps the
current instance as the receiver while dispatching to the superclass (skipping the
override). Covers inherited method calls (bare and via a receiver, with
arguments), inherited field read/write (including `double`), own+inherited fields
at distinct offsets, override-wins, `super.method()`/`super.method(args)`, and
multi-level `extends` chains.

Dispatch is static (by the receiver's declared type); virtual dispatch through an
upcast receiver, `super.field`/`super.getter`, and inherited user-getters remain
follow-ups. Static members are intentionally not inherited (matching Dart).

## 2.3.0

### Wasm: `static` class fields

The on-the-fly WebAssembly compiler now supports `static` class fields (bringing
it toward parity with the interpreter, which gained them in 2.1.1). Each static
field becomes a typed, mutable module **global** seeded with its literal
`int`/`double`/`bool` initializer; a bare reference inside a `static` method
reads and writes it (including compound assignment like `c += 1`), and values
persist across calls. Qualified `Class.field` from another class, inherited
static fields, and non-literal initializers remain follow-ups.

## 2.2.0

### Nested / chained index access (`m[0][1]`)

Indexing into a nested collection now works for both reads and writes:
`m[0][1]`, `m['a']['b']`, `m['a'][0]`, and deeper chains, including compound
assignment (`m[1][0] += 5`). Previously only a single `[...]` on a bare variable
was supported. Single-index access is unchanged.

### Class inheritance (`extends`) is now functional

`extends` was parsed but had no runtime effect — inherited methods and fields
were invisible and `super` was unresolved. Now:

- **Inherited methods** resolve through the superclass chain, for both bare calls
  (`base()` inside a subclass) and receiver calls (`obj.base()`); a subclass
  override still wins over the inherited method.
- **Inherited fields** are initialized onto instances (superclass-first) and are
  readable/writable from a subclass.
- **Inherited getters** resolve through the superclass chain (a subclass getter
  override still wins), and **inherited `static` fields** read/write the base
  class that declares them (`Sub.staticField`).
- **`super`** dispatches to the parent: `super.method()` calls the overridden
  parent method (resolved relative to the class where the call is written, so it
  is correct for multi-level hierarchies), `super.getter` reads the parent
  getter, and `super.field` reads/writes the inherited field.
- The **Java** (`extends`), **C#** (`: Base`) and **JavaScript** (`extends`)
  grammars now record the superclass they were previously dropping, so
  inheritance works across those languages (and TypeScript / Python) too.
  (Kotlin's `class B : A()` base clause is not parsed yet.)

Not yet supported: constructor initializer lists with an explicit
super-constructor call (`B(v) : super(v)`) — inherited fields are still set from
a constructor body or a `this.param`.

## 2.1.1

### `static` class fields are now supported

`static` fields previously had no class-level storage — they were initialized
onto every instance, and reading one (`ClassName.field`, or a bare reference
inside a `static` method) threw at runtime. Now each class has a lazily
initialized static-field store, shared by qualified `ClassName.field` access and
bare references inside the class's own `static` methods, for read, write and
compound assignment. The Java and C# grammars also now record the `static` field
modifier (they were dropping it), so this works across those languages too.

### Correctness fixes (parser & interpreter)

- **Compound assignment `~/=` no longer crashes the parser.** `~/=` (Dart) and
  `//=` (Python) matched the grammar but had no handler, so parsing threw an
  uncaught error out of `loadCodeUnit` instead of building the AST. `~/=`/`//=`
  are now fully supported, and any *other* still-unsupported compound operator
  (e.g. JavaScript/TypeScript `%=`) now surfaces as a clean `SyntaxError`
  instead of an uncaught crash.
- **`Enum.values` can be assigned to a typed or inferred list.** It was built
  with a `dynamic` element type while its declared type is `List<Enum>`, so
  `var v = Color.values;` / `List<Color> v = Color.values;` failed the
  declaration cast. It now carries the enum's own element type.
- **`ASTValue.fromValue<int>` on a non-whole double** now throws a clean
  `ApolloVMCastException` instead of a raw Dart `TypeError`.

Division semantics are unchanged and remain intentionally per-language
(Dart/JS/TS/Python `/` yields a `double`; Java/C#/Go/Kotlin `/` on ints is
truncating integer division); regression guards now pin both.

## 2.1.0

### Wasm backend — loop increment fix and initial String methods

- **Fixed: a `++`/`--` statement inside a `while`/`do-while` body produced an
  invalid module.** A bare increment/decrement (`i++`, `++i`, `i--`, `--i`) used
  as a statement left the operator's value on the operand stack; inside a loop's
  void block that value reached the block end and the compiled module failed
  WebAssembly validation ("values remaining on stack at end of block"). Only
  explicitly `int`-typed counters written as `i = i + 1` happened to avoid it.
  The discarded value is now dropped in statement position; the expression form
  (`x = i++`) still yields its value, and `for`-header updates are unchanged.
- **New: `String.length`, `.isEmpty`, `.isNotEmpty` compile to Wasm.** They read
  the string's `[len:i32][utf8]` header length word.
- **New: `String.toUpperCase()` / `.toLowerCase()` compile to Wasm** for ASCII
  text — a fresh buffer is allocated and each ASCII letter is shifted by the
  case bit; other bytes are copied unchanged.

The stored String length is the UTF-8 byte count, so these match Dart semantics
for ASCII input. See `WASM_BACKEND_PLAN.md` for the re-verified backend status
(8 of the 9 previously documented gaps already work) and the remaining gaps.

### Tests

- Substantially expanded coverage: AST values/types/variables/annotations, the
  core library, external-function/getter mapping, runner `tryExecute*`
  fallbacks, in-memory code storages, cross-language translation and generator
  emit paths, native parse+execute across every non-Dart language, and a
  transpile-then-execute integration matrix (Dart → Java/JS/TS/C#).

## 2.0.1

### LSP — an enum constant now selects its whole entry, not just its name

A Dart enum constant is a constructor invocation, but the language server's
declaration scanner recorded its range as the name alone: `earth(5.97, 6371)`
selected only `earth`, dropping the arguments. Every other declaration kind has
its range extended past the name — a class member's covers its parameters and
body — so enum constants were the one exception, and folding, hover and the
document outline all saw a truncated span.

- **An enum constant's range now covers the whole entry**: a `.named`
  constructor, `<T>` type arguments, the argument list, or an `= value`
  (`Red = 1`). Its *name* span is unchanged, so go-to-definition and rename
  still target the name alone.
- **Named arguments are no longer reported as extra constants.** The scan that
  skipped past a constant stopped at the first `,` even when nested inside the
  argument list, so scanning resumed mid-arguments and read the argument label
  as another constant: `earth(mass: 5.97, radius: 6371)` emitted a phantom
  `radius` enum member into the outline. Entry consumption is now depth-aware —
  only a `,`/`;`/`}` outside brackets ends an entry — which fixes both the
  truncated range and the phantom symbols.

Constructors *declared* in an enum body (`const Planet(this.mass);`) were
already correct and are unchanged.

## 2.0.0

### `apollovm` no longer drags a native/FFI toolchain into every consumer

Executing a compiled Wasm module on the Dart VM needs a native engine
(`package:wasm_run`), which brings an FFI/Rust toolchain and a long-abandoned
`flutter_rust_bridge` 1.x with it. That dependency was paid by *every* consumer
of `apollovm` — including the many that only parse, translate or generate code
and never execute Wasm at all. Worse, `flutter_rust_bridge` 1.x pins
`shelf_web_socket ^1.0.2` and `web_socket_channel ^2.2.0`, so anything depending
on `apollovm` (however indirectly) could not also use a modern shelf/WebSocket
stack.

The native runtime now lives in its own package, **`apollovm_wasm`**. Nothing
else moved: Wasm **compilation is unchanged and still in core**.

### Breaking

- **`package:wasm_run` is no longer a dependency.** On the Dart VM,
  `WasmRuntime()` now returns an unsupported runtime
  (`isSupported == false`) unless the native engine is registered. Wasm still
  compiles; it just cannot be *executed* out of the box.

  To execute Wasm on the VM, add `apollovm_wasm` and register it once:

  ```dart
  import 'package:apollovm/apollovm.dart';
  import 'package:apollovm_wasm/apollovm_wasm.dart';

  void main() {
    registerApolloVMWasmRuntime();

    final runtime = WasmRuntime()..ensureBooted();
    print(runtime.isSupported); // true
  }
  ```

  Browsers are unaffected — they have a Wasm engine built in, and the browser
  runtime remains in core.

- **`createWasmRuntime()` is no longer part of the VM conditional-import
  chain.** The platform default is now resolved through
  `WasmRuntime.registerProvider()`, which `apollovm_wasm` calls.

### Added

- `WasmRuntime.registerProvider()` — installs the implementation that
  `WasmRuntime()` instantiates, so an engine can be supplied from outside the
  package.

## 1.10.0

### Parse errors now point at the real mistake, not the top of the file

Every ApolloVM grammar's top rule is `compilationUnit().star().trim().end()`.
When a syntax error appeared deep in a file, the last top-level definition failed
*deep* in the input, but `star()` treated that as "stop, success" and discarded
the failure, so `end()` reported a generic **`end of input expected` at offset 0
(line 1)** — technically correct, useless in an editor. petitparser's plain
`parse()` does not track the farthest failure, so the deep position was lost.

Parsers now record the **farthest point the grammar actually reached** and report
the error there, at or immediately adjacent to the real mistake:

- New opt-in `ApolloSourceCodeParser.trackFarthestFailure`. When a parse fails,
  the source is re-parsed with a copy of the grammar (built via petitparser's
  `transformParser` + `callCC`) in which every parser records each `Failure` it
  produces if it is the deepest seen. This captures failures that `star()` /
  `optional()` would otherwise swallow. The deeper of the two positions is used,
  so the reported position never gets *worse*. The happy path is untouched — the
  fast plain parser still runs first; the tracking re-parse only runs on failure.
- Enabled for **Dart, Java 11, Kotlin, Go, C#, JavaScript, TypeScript and Lua**.
  For an invalid token mid-expression on line N, all eight now report the error
  exactly at that token on line N instead of at line 1.
- **Python is intentionally excluded.** Its source is rewritten by the
  indentation preprocessor before the grammar sees it, so grammar offsets are in
  *preprocessed* coordinates — dropped blank/comment lines shift the reported
  line and INDENT/DEDENT markers would leak into messages. Enabling it needs a
  source map from preprocessed offsets back to the original (future work).

### LSP

- `locateParseError` now runs its structural heuristics (bracket-imbalance,
  missing `;`) *before* trusting the raw parser position, then falls back to the
  now-precise parser position. Editor-friendly locations (a missing `;` reported
  at the end of the offending value; `'(' is never closed`) are preserved, while
  the fallback for every other failure is far better than the old offset 0.

## 1.9.2

### Go — a class with a field-initializing constructor now survives Dart -> Go

Three defects made `Dart -> Go -> parse -> run` fail (or, worse, silently
produce the wrong answer) for programs the 1.9.1 fixtures did not cover.

- **A field-initializing constructor parameter was dropped.** Dart's
  `Point(this.x, this.y)` shorthand generated
  `func NewPoint(x int, y int) *Point { o := &Point{}; return o }` — the
  arguments were never assigned, so every field stayed zero-valued and the
  program ran to a wrong result rather than failing. The factory now emits
  `o.x = x` for each `this.` parameter, after the field's declared initial
  value so an explicit argument wins. The long-hand form
  (`Point(int x, int y) { this.x = x; }`) was already correct.
- **A source identifier colliding with a Go keyword emitted invalid Go.** A
  Dart `var map = ...` or a field named `type` became `map := ...` /
  `o.type`, which does not parse — `map` and `type` are two of Go's 25
  reserved words. Such a name is now escaped with a trailing `_`
  (`map_`, `type_`) at every site: declarations, reads, parameters, struct
  fields, methods and the members written after a `.`.
- **Structs were emitted after the functions that call them.** ApolloVM's Go
  parser resolves `NewPoint(...)` against the declarations it has already
  seen, so a top-level function emitted first could not resolve the struct.
  `generateASTRoot` now emits structs (and their factories) before the
  top-level function block.

Supporting change:

- New `ApolloGenerator.normalizeIdentifier(String)` hook, applied by the base
  generator to the member names written after a `.` (fields, getters, setters
  and methods). It is the identity for every language except Go, which uses it
  to escape reserved words, so a declaration and its uses always agree.

#### Known gap

ApolloVM's Go parser remains order-dependent: hand-written Go that calls
`NewPoint(...)` *before* declaring `type Point struct` still fails to resolve,
though Go itself is order-independent. The generator no longer produces that
shape.

## 1.9.1

### Core-library, Java 11 and Go fixes found by a coverage pass

Line coverage of `lib/` went from 83.4% to 84.7%. The number is the least
interesting part: writing the tests surfaced seven real defects, all fixed here.

#### Core library

- **`String.length`, `String.isEmpty`, `String.isNotEmpty` and the `sign` of
  `int`/`double` only worked when *called*.** `s.length()` worked and `s.length`
  threw — the opposite of how Dart, Kotlin and C# source reads. `List` and `Map`
  already exposed theirs as getters. They are now getters *and* methods, so
  Java-style `s.length()` keeps working.

#### Java 11

- **The grammar crashed on the diamond form of a collection literal.**
  `new HashMap<>(){{ put("a", 1); }}` — exactly what the Java generator emits for
  a Dart map literal — handed the `'>'` character to a cast expecting an
  `ASTType` and threw a raw `TypeError`. A separate typo made the map literal's
  diamond alternative match `<<` instead of `<>`. Generic type arguments are now
  picked out by type rather than by position, in all four list/map literal rules.
  A Dart map literal now round-trips through Java.

#### Go — constructors did not work at all, in either direction

- **The grammar had no `&T{}` composite literal**, so *any* Go source containing
  a `func NewFoo() *Foo { o := &Foo{} ... }` factory — the exact shape the Go
  generator emits — failed to parse. The zero-valued form now parses as the
  struct's no-argument constructor. Field-initializing literals (`&Foo{x: 1}`)
  remain unsupported.
- **A `NewFoo(...)` call site resolved to a top-level function that no longer
  existed**, since the declaration had already been folded into the struct's
  constructor. It now resolves to the constructor.
- **Inside a factory, `o` was a plain local**, so `o.x = x` failed with "Can't
  find variable: 'o'". It is now bound as the receiver before the body parses,
  which the factory-to-constructor conversion already assumed.
- **The generator rewrote a shadowing parameter as a field.**
  `Point(int x) { this.x = x; }` emitted `o.x = o.x`, silently assigning the
  field to itself. A parameter now shadows a same-named field.
- **The generator emitted `p := Point(a, 1)`, which is not Go.** Instantiation
  now emits the factory call `p := NewPoint(a, 1)`, and every struct gets a
  factory (a field-less struct used to get none) so the call always resolves.
  This is the only change to the expected output of the `go_*.test.xml`
  fixtures.

Dart -> Go -> parse -> run now works end to end.

#### Cleanup

- **`ApolloGenerator` carried ~140 lines of dead dispatch** (`generateASTNode`,
  `generateASTRoot`, `generateASTType`, `generateASTStatement`,
  `generateASTBranch`, `generateASTExpression`, `generateASTValue`). Every one
  was shadowed by both subclasses, and they had already drifted: the base
  `generateASTRoot` never learned to emit extensions, so a future third
  generator would have silently dropped them. They are now abstract, or removed
  where nothing dispatches through the base.

#### Tests

- The core runtime library: `dart:math`, and every `String`, `int`, `double`,
  `List` and `Map` member, in both getter and method form where both exist.
- Go constructors: the factory and its composite literal, running a factory, the
  shadowing fix, and a full Dart -> Go -> parse -> run round-trip.
- A generator matrix asserting that a program exercising most AST node kinds
  generates in all nine languages and that the generated source parses back.
  This is what found the Java 11 and Go defects.

#### Known gaps, documented but not fixed

Several grammars parse only a subset of what their own generator emits: the Lua
generator emits `a + b` for string concatenation and `s.m()` for method calls,
where Lua wants `a .. b` and `s:m()` (Lua classes are already marked unsupported
in the README matrix, so that generator is outside the stated contract); Python
cannot parse the lambda it generates; JS and TS cannot parse the map literal
they generate. Each is listed in
`test/unit/apollovm_generator_matrix_test.dart`.

## 1.9.0

### Extensions — add methods and getters to an existing type

Three of the supported languages have a native extension construct, and they now
share one: parse in any of them, run, and translate to the others.

- **Dart**: `extension NumExt on int { int doubled() { return this * 2; } int get twice { … } }`
  (the name is optional).
- **Kotlin**: top-level `fun Int.doubled(): Int { … }` and `val Int.twice: Int get() = …`;
  members are grouped by receiver into one extension.
- **C#**: `static class NumExt { public static int Doubled(this int self) { … } }`; the
  self-parameter and `this` are translated in both directions. C# has no extension property,
  so an extension with a getter cannot be emitted as C#.

Extensions apply to core types (`int`, `String`, …) as well as user classes, support
overloads, and may call one another (`this.doubled()` or plain `doubled()`). A class member
always wins over an extension member. Extensions are module-local: they are not carried across
`import`. Java, JavaScript, TypeScript, Python, Go and Lua have no equivalent construct, so
asking for one throws `UnsupportedSyntaxError` instead of emitting a shim that would mean
something else.

Supporting changes:

- Dart now parses **instance getters** (`int get x { … }` / `=> …`) in class bodies too; the
  `ASTClassGetterDeclaration` node existed but no grammar reached it.
- New `ASTExtension` node and `ASTRoot.extensions` registry, consulted as a fallback when a
  receiver's own class lookup misses.
- Fixed: expressions interpolated into a string (`'${a.doubled()}'`) were never linked into the
  AST `parentNode` chain, so they could not resolve anything reached through it.
- Extensions appear in LSP document symbols and in the MCP AST serialization.
- MCP: an `ASTGetterDeclaration` now serializes its name, return type and
  modifiers instead of appearing as an anonymous node.

## 1.8.0

### Remote repository backend — edit and version-control a project from the browser

The 1.7.0 repository features left "room for a remote/web backend"; this release
adds it, so a web IDE (or any Dart host) can drive a real project over the wire.

- **New `RemoteRepositoryAdapter`** (web-safe, in
  `package:apollovm/apollovm_repository.dart`): a `RepositoryAdapter` that talks
  to a repository server over HTTP, implementing the full interface (filesystem,
  search, git). Connect with
  `RemoteRepositoryAdapter.connect('http://host:port')`; it reports
  `RepoCapabilities.isRemote`. Backed by `package:http`, so it runs in the
  browser.
- **New `RepositoryRpc`** (web-safe): a transport-agnostic JSON dispatcher that
  maps `{op, ...args}` requests to a `RepositoryService`. A shared `Op` constant
  set is the single source of truth for the wire contract, so server and client
  can't drift.
- **`fromJson` on every repository value type** (`RepoFile`, `RepoEntry`,
  `RepoStat`, `RepoEdit`, `TextMatch`, `RepoCapabilities`, and the git types),
  completing the JSON round-trip alongside the existing `toJson`.
- **New `tool/repository_server.dart`**: a lightweight HTTP server exposing a
  local checkout (via `LocalRepositoryAdapter`) over `POST /rpc`, with reflected,
  permissive CORS so a browser app on another origin can reach it. Flags:
  `--workspace`, `--allow-write`, `--allow-git-write`, `--port`, `--address`.
  The server remains the authority on permissions regardless of what a client
  requests.

## 1.7.0

### Repository features — read, search, navigate, edit and version-control a codebase

- **New standalone libraries `package:apollovm/apollovm_repository.dart`
  (web-safe) and `apollovm_repository_io.dart` (adds the on-disk adapter).** The
  repository features are **not MCP-exclusive** — a web IDE, a desktop editor, an
  agent or a test can use them directly via **`RepositoryService`**, a typed
  façade returning typed results (no MCP/JSON). It bundles the filesystem/search/
  git operations of a pluggable `RepositoryAdapter` with **language-aware** code
  navigation (`outline`/`definition`/`references`/`hover`/`diagnostics`/
  `workspaceSymbols`/`searchSymbols`) powered by ApolloVM's parsers via an
  in-process `LspService`.
- **Pluggable backend.** `RepositoryAdapter` implementations: `LocalRepositoryAdapter`
  (`dart:io` + `git`), `InMemoryRepositoryAdapter` (web-safe), plus room for a
  remote/web backend — enabling file edits and git commands from the browser. A
  `PermissionGuard` decorator enforces a `RepoConfig` uniformly across backends.

### MCP — the same features as agent tools

- **New `apollovm.fs.*`, `apollovm.search.*`, `apollovm.code.*` and
  `apollovm.git.*` tools** are a thin JSON layer over `RepositoryService`, letting
  an agent read, search, navigate, edit and version-control real files instead of
  shelling out to POSIX (`cat`, `ls`, `find`, `grep`, `sed`, `git`). Enabled by
  serving with `--workspace <dir>` (or by passing a `RepositoryAdapter` to
  `ApolloMcpServer`/`serveStdio`/`HttpSseTransport`); with no workspace the server
  stays inline-source-only exactly as before.
- **Security.** Read-only by default; filesystem writes and git mutations are
  opt-in (`--allow-write` / `--allow-git-write`). Paths are confined to the
  workspace root (`..`/absolute rejected), `git` is invoked with an argument list
  (never a shell) pinned to the root, and `fs.edit` accepts an `atLine` safety
  anchor (made mandatory by `--require-line-match`).
- The repository tools are surfaced **only when a workspace/adapter is
  configured**: the server registers them only when given a `RepositoryAdapter`,
  and the `apollovm mcp list`/`schema`/`info` CLI advertise them only with
  `--workspace`. `mcp call` invokes them via `--json-args` + `--workspace`.

## 1.6.3

### Language Server — body-less constructor/method ranges

- **A member with no `{ ... }` body is now fully covered by its `documentSymbol`
  range.** A `;`-terminated constructor (`const Foo(this.x);`, a redirecting
  `Foo.zero() : this(0);`) or an abstract method previously stopped its range at
  the name, so selecting it excluded the parameters. The range now extends to
  the terminating `;`, covering the whole signature — parameters and any
  initializer list. Applies to class and enum constructors alike; bodied and
  expression-bodied members are unchanged.

## 1.6.2

### Language Server — expression-body member ranges

- **Members with an expression body are now fully covered by their
  `documentSymbol` range.** A `=> expr;` member (Dart/C#) previously stopped at
  its name, and a brace-less `= expr` member (Kotlin) even swallowed the next
  member because the scanner never recovered. The token indexer now consumes the
  expression: the `=>` form extends to its terminating `;`, and the brace-less
  `=` form is bounded to the end of its line (so the following member is still
  recognized). Balanced `()`/`[]`/`{}` inside the expression (e.g. a map literal
  body `=> {1: 2}`) are handled without corrupting brace tracking. Works for
  both class and enum members.

## 1.6.1

### Language Server — enum members after the constant list

- **Enum members declared after the constant list are now recognized as real
  members.** Everything after the `;` that ends an enum's constant list (fields,
  constructors, methods) was being swallowed as bogus enum constants (named
  `int`, `const`, `final`, …), so `documentSymbol` gave enum methods no body
  range and did not recognize enum constructors at all. The token indexer now
  tracks the constant-list terminator per enum: after it, identifiers in the
  enum body are parsed like class members — real kinds and full-body ranges.
  Pure-constant enums (`enum E { a, b, c }`) are unaffected; class constructors
  were already handled correctly.

## 1.6.0

### Language Server — member-aware completion and full-body symbol ranges

- **`documentSymbol` ranges now span a member's whole body, not just its
  signature.** Previously only class/enum declarations had their `range`
  extended to the closing `}`; a function/method/constructor stopped at the end
  of its name, so an editor "select symbol" or outline action only highlighted
  the signature. The token indexer now tracks member bodies too — skipping the
  parameter list first, so Dart named-parameter braces (`{ ... }`) are not
  mistaken for the body — and extends `fullEnd` to the body's closing `}`.
  Bodyless members (abstract/`;`-terminated) are left unchanged. The narrower
  `selectionRange` (the name) is untouched.
- **Completion on `this.` / `super.` proposes the enclosing type's members.**
  A member-access position is now recognized and answered with just that type's
  fields and methods (with their real kinds), instead of the full grab-bag of
  every identifier plus keywords.
- **Completion keeps real symbol kinds even when the buffer does not parse.**
  The `this.` case leaves the source unparseable, which had emptied the AST
  symbol table and degraded every proposal to a plain identifier. Completion now
  also draws on the token-index declarations (which survive a failed parse), so
  methods and fields keep their proper kinds mid-edit. Local variables and
  parameters continue to be surfaced from the raw token stream.

## 1.5.0

### Language Server — better completion and parse-error locations

- **Completion now surfaces in-scope identifiers, and works while the buffer does
  not parse.** Previously `textDocument/completion` only offered AST symbols
  (top-level/members) plus keywords — so mid-edit, when the parse fails (the
  common case), it fell back to keywords only. It now also harvests identifiers
  from the raw token stream, which survives a failed parse and includes local
  variables and parameters the symbol table omits. Results are de-duplicated and
  ranked: local-scope symbols, then other symbols, then harvested identifiers,
  then keywords. The partial token under the cursor is skipped.
- **Parse-error diagnostics locate a missing `;`.** ApolloVM's PEG parser reports
  a generic "end of input expected" at offset `0` for most structural mistakes;
  the LSP layer already recovered the real position for bracket imbalances, and
  now also for a missing statement terminator in `;`-required languages (Dart,
  Java, C#). A balanced-but-unterminated statement is pinned to the end of the
  offending value (with an `expected ';'` hint) instead of defaulting to the top
  of the file. The heuristic is conservative — it skips continuation shapes
  (operators, `.`, `?`, `:`, `,`, open brackets, continuation keywords like
  `return`, and annotations) and does not apply to languages where `;` is
  optional/absent (Kotlin, JavaScript, Lua, Python).

## 1.4.2

- Docs: fix the **ApolloVM Web Demo** link — the live playground is served at the
  site root (`https://apollovm.github.io/apollovm_web_example/`), not the old
  `/www/` path.

## 1.4.1

### MCP — web compatibility

- **`package:apollovm/apollovm_mcp.dart` is now fully web-safe** — it imports no
  `dart:io` and no `dart:isolate`, so the MCP server and every `apollovm.*` /
  `apollovm.lsp.*` tool compile and run in a browser (dart2js / DDC). Construct
  `ApolloMcpServer` on any `StreamChannel<String>` (e.g. a web `MessageChannel`)
  and drive all tools in-process. (In 1.4.0 the `apollovm.lsp.*` tools were
  documented as web-safe, but `apollovm_mcp.dart` still transitively imported
  `dart:io`/`dart:isolate`, so a web build failed to compile.)
- The `dart:io`-only pieces moved to a new **`package:apollovm/apollovm_mcp_io.dart`**
  (which re-exports `apollovm_mcp.dart`): `serveStdio`, `HttpSseTransport` and
  the `CommandMcp` CLI group. Native embedders and the `apollovm` CLI import
  this. **Migration:** if you imported `serveStdio` / `HttpSseTransport` /
  `CommandMcp` from `apollovm_mcp.dart`, switch that import to
  `apollovm_mcp_io.dart` (a one-line change).
- The per-tool timeout executor is now platform-selected (mirroring
  `wasm_runtime.dart`): a killable-isolate executor on native, and an in-process
  executor with a cooperative timeout on the web (no `dart:isolate`). Tools in
  `McpLimits.isolateTools` therefore still run, degrading to a soft timeout on
  the web.
- New cross-platform test `test/mcp/web_compat_test.dart` runs the tools, the
  in-process `LspClient` and the server under `dart test --platform chrome`,
  guarding the web-safe surface against future `dart:io`/`dart:isolate` leaks.

## 1.4.0

### MCP — code-inspection tools (LSP)

- **The MCP server now exposes ApolloVM's LSP features as `apollovm.lsp.*`
  tools**, so an AI agent can inspect code the way an editor does. Results carry
  precise LSP line/character ranges.
  - `apollovm.lsp.diagnostics` — errors/warnings with ranges.
  - `apollovm.lsp.symbols` — document outline (nested symbols + ranges).
  - `apollovm.lsp.hover` — signature, type and documentation at a position.
  - `apollovm.lsp.definition` — declaration location at a position.
  - `apollovm.lsp.references` — all references at a position.
  - `apollovm.lsp.completion` — completion proposals at a position.
  - `apollovm.lsp.workspaceSymbols` — symbol search across multiple in-memory
    files (codebase-wide lookup).
- Each tool is stateless and web-safe (backed by the in-process `LspService`;
  no socket, no `dart:io`), runs in-process or inside an isolate like the other
  bounded tools, and honors the existing `maxSourceChars` limit. The parser is
  selected from the `language` argument, so a mismatched URI cannot change it.
- New public API in `package:apollovm/apollovm_mcp.dart`: `LspRuntime`,
  `buildLspTools`, `computeLspTool`, `isLspTool`, `lspToolNames`. The CLI
  `apollovm mcp call` gained `--line`, `--character` and `--query` flags.
- New example
  [`example/apollovm_example_mcp_lsp.dart`](example/apollovm_example_mcp_lsp.dart).

### Language Server Protocol — in-process API (no socket)

- **New `LspService`** in `package:apollovm/apollovm_lsp.dart`: a
  document-oriented facade that embeds an in-process `LspServer` and exposes the
  language features as plain typed Dart calls — **no transport, no socket and no
  `initialize`/`initialized` handshake to run by hand**. Being `dart:io`-free it
  runs unchanged in a browser (compiled to JS) or an AI agent.
  - One-shot `analyze(uri, text)` returns the buffer's diagnostics directly;
    `open`/`change`/`close` manage documents (versions tracked automatically);
    every query resolves against the current buffer.
  - Typed helpers: `hover`, `definition`, `documentSymbols`, `completion`,
    `references`, `documentHighlight`, `prepareRename`, `rename`,
    `workspaceSymbols`, plus a `diagnostics` stream and a `ready`
    (`InitializeResult`) future.
  - `LspService.wrap(client)` layers the same convenience over an existing
    `LspClient` (e.g. one connected to a remote server).
- New example
  [`example/apollovm_example_lsp_api.dart`](example/apollovm_example_lsp_api.dart)
  drives the whole flow through `LspService` with no transport wiring.

## 1.3.0

### Language Server Protocol — new server features

- **`textDocument/documentHighlight`** — highlights every occurrence of the
  identifier under the cursor, marking the declaration site as `Write` and other
  uses as `Read` (`documentHighlightProvider` capability).
- **`textDocument/prepareRename`** — validates a rename target, returning its
  range and placeholder, or null when the cursor is not on an identifier
  (advertised via the rename provider's `prepareProvider`).

### Language Server Protocol — client

- **New `LspClient`** in `package:apollovm/apollovm_lsp.dart`: a JSON-RPC client
  that consumes the ApolloVM `LspServer`. It correlates responses to the
  requests it sends, streams server-pushed diagnostics
  (`Stream<PublishDiagnosticsParams> get diagnostics`), and exposes typed
  helpers — `initialize`, `didOpen`/`didChange`/`didClose`, `hover`,
  `definition`, `documentSymbol`, `completion`, `references`,
  `documentHighlight`, `prepareRename`, `rename`, `workspaceSymbol`,
  `shutdown`/`exit` — plus low-level `sendRequest`/`sendNotification`.
- **`LspClient.inProcess()`** pairs a client with a fresh `LspServer` over a
  linked `MessageLspEndpoint` pair, all in one isolate — no subprocess, no
  `dart:io`. The client works over any `LspEndpoint`, so an out-of-process
  server can be driven with `LspClient(StreamLspEndpoint(out, in))`.
- `LspEndpoint` now routes JSON-RPC *responses* (previously ignored) to a new
  `onResponse` hook, enabling the client role. Pure-server usage is unchanged.
- Protocol data types gained `fromJson` factories (`Hover`, `Location`,
  `Diagnostic`, `DocumentSymbol`, `CompletionItem`, `TextEdit`, `WorkspaceEdit`),
  and new types were added: `InitializeResult`, `ServerInfo`,
  `PublishDiagnosticsParams`, `WorkspaceSymbol`, `CompletionList`,
  `DocumentHighlight`/`DocumentHighlightKind`, `PrepareRenameResult`.
- New example [`example/apollovm_example_lsp.dart`](example/apollovm_example_lsp.dart)
  drives a full session (handshake, diagnostics, symbols, hover, definition,
  completion, highlight, prepare-rename, rename) through
  `LspClient.inProcess()`.

## 1.2.1

- Fix broken 1.2.0 package on pub.dev: the `.pubignore` pattern `lsp/` was
  unanchored, so besides the intended root `lsp/` dev-tooling directory it also
  stripped `lib/src/lsp/` (the LSP implementation) from the published archive,
  making `dart pub global activate apollovm` fail to compile. The pattern is
  now anchored as `/lsp/`.
- `.pubignore` now also repeats the relevant `.gitignore` exclusions
  (`*.exe`, `*.iml`, etc.), since a `.pubignore` file *replaces* `.gitignore`
  for publishing — 1.2.0 accidentally shipped a 7 MB `bin/apollovm.exe`.

## 1.2.0

### Language Server Protocol (LSP 3.17) server

- **A Dart-first language server is now part of the `apollovm` package**, exposed
  as a separate library `package:apollovm/apollovm_lsp.dart` (the existing
  `package:apollovm/apollovm.dart` exports are unchanged). Source lives in
  `lib/src/lsp/`.
- **Runnable two ways.** Locally over stdio via a new CLI subcommand
  `apollovm lsp`; and **embedded / web** — the library imports no `dart:io`, so a
  browser IDE or an AI agent can drive it with decoded JSON-RPC messages via
  `MessageLspEndpoint` (no byte framing). `StreamLspEndpoint` provides
  `Content-Length` framing for stdio/sockets. Both share a transport-agnostic
  `LspEndpoint`.
- The server keeps the ApolloVM core **read-only**: because the AST carries no
  source positions and the parser discards comments, a small self-contained
  scanner re-scans raw text for identifier/declaration positions and correlates
  them back to the AST (the source of truth for semantics). Four strictly
  separated layers keep LSP logic out of the parser — transport, protocol (LSP
  3.17 types), analysis (parse/index/resolve), and server (handlers).
- Implemented: `initialize`/`shutdown`, incremental diagnostics (parse +
  unresolvable core imports), `documentSymbol`, `hover` (kind/signature/type/
  documentation), `definition`; plus single-file `references`/`rename` and a
  basic ranked `completion`.
- Parse-error diagnostics are located precisely: since the core parser reports a
  generic "end of input expected" at offset 0 for most structural mistakes, the
  server runs a bracket-balance analysis to underline the real culprit (e.g. an
  unclosed `(`/`{`) with a hint, instead of pointing at the top of the file.
- Companion assets live under `lsp/` (excluded from the published package via
  `.pubignore`): a VS Code client (`lsp/vscode`), an example workspace
  (`lsp/example_workspace`), and a latency benchmark (`lsp/benchmark`).
- Verified with `dart analyze` (clean), 17 passing tests in `test/lsp/`
  (including full stdio and message-level protocol sessions), and a benchmark
  comfortably under its latency targets (open, hover, completion).
### Optional Dart package importer (pub.dev / pubspec-compatible)

- **`package:` imports can now be resolved against real pub packages**, via an
  **optional** importer exposed at `package:apollovm/apollovm_pub.dart` (kept out
  of the web-safe `apollovm.dart`).
  - Pluggable `PackageProvider`: `PackageConfigProvider` (default, VM-only, zero
    extra deps — resolves through `.dart_tool/package_config.json`, exact pub
    semantics) and **`PubDevProvider` (web-compatible)** — downloads archives
    from pub.dev or a configurable/private/mirror host, extracts them in memory,
    caches them (`MemoryPackageCache` by default, `FilePackageCache` on the VM),
    and honors pubspec version constraints. Built on web-safe libraries only
    (`http`, `archive`, `pub_semver`, `yaml` — no `dart:io`), so it runs on the
    VM **and** in the browser.
  - **Web/CORS**: `PubDevProvider` accepts an injectable `http.Client`, a custom
    host, and a `rewriteUrl` hook to route requests through a CORS proxy — a
    ready-made proxy ships in `tool/pub_cors_proxy.dart`.
  - `DartPackageLoader` + `DartPackageImporter.provision()` fetch each reachable
    `package:` import transitively and load its source into the VM; injected via
    the new settable `ApolloVM.moduleLoader`. A generic `CompositeModuleLoader`
    chains loaders.
  - CLI: `apollovm run/translate --pub` (with `--pub-host` / `--pub-cache`)
    resolves `package:` imports before executing.
  - Promotes `http`, `archive`, `pub_semver`, `yaml` to direct dependencies
    (all web-safe); only the filesystem members (`PackageConfigProvider`,
    `FilePackageCache`) are behind conditional imports with web stubs.
  - See `doc/module_resolution.md` and `example/apollovm_example_pub_importer.dart`.

### Language-agnostic package/module import system

- **Cross-module imports now resolve and execute.** A source file can import
  symbols (classes, functions, enums, type aliases) from other loaded modules,
  normalized into a single canonical AST regardless of language.
  - Enriched `ASTStatementImport` (named/`show`/`hide`, wildcard, whole-module
    prefix alias, per-symbol alias) plus new `ASTStatementExport` and
    `ASTTypeAlias` nodes.
  - New web-safe resolution layer (`lib/src/resolution/`): pluggable
    `ModuleLoader` (in-memory `VMModuleLoader`), four-level `SymbolTable`s +
    `ImportScope`, `ModuleResolver`, a `DependencyGraph` (Tarjan cycle
    detection, Kahn topological order, incremental `affectedBy` invalidation),
    structured `ImportDiagnostic`s (missing module/symbol, duplicate symbol,
    circular import, invalid export), a `ResolutionCache`, and the
    `ModuleResolutionEngine` facade.
  - `ApolloVM.resolve()` returns aggregated diagnostics; resolution is triggered
    lazily by the runner and invalidated incrementally on `loadCodeUnit`.
  - Parse + generate wired for **Dart, TypeScript, and Python** (named/`show`/
    `hide`/wildcard/alias/re-export/`typedef`); other languages keep basic
    imports and compile unchanged against the additive AST.
  - Golden-test harness extended for multi-`<source>` (cross-module) tests.
  - See `doc/module_resolution.md` and `example/apollovm_example_imports.dart`.

### New language: `Go`

- **Added first-class Go support** — ApolloVM can now **parse**, **execute**, and
  **translate** Go source (`.go` / `go`, alias `golang`) through the shared AST,
  bidirectionally with every other supported language (and on-the-fly Wasm).
- Implemented under `lib/src/languages/go/` (`go_grammar_lexer.dart`,
  `go_grammar.dart`, `go_generator.dart`, `go_parser.dart`, `go_runner.dart`) and
  wired into `ApolloVM` (`getParser`/`createRunner`/`createCodeGenerator` and the
  `.go` file-extension mapping).
- Supported: top-level and struct **receiver methods** (`func (o *Name) m(...)`),
  `struct` types with fields and factory constructors (`func NewName(...) *Name`),
  `var`/`:=` type inference, `if`/`else if`/`else`, the four `for` forms (C-style,
  condition-only as `while`, `range` as for-each, infinite / `do`-`while`), Go
  `switch` (no fall-through), slices/maps (`[]T{…}`, `map[K]V{…}`), closures, all
  arithmetic/comparison/logical/bitwise operators, string `+` concatenation, and
  `fmt.Println` (normalized to the VM's `print`).
- Go has no classes: a class is modeled as a `struct` + receiver methods (the same
  idiom Lua uses for tables), so OOP code round-trips across all languages. See the
  README feature tables for the full per-feature matrix; `try`/`catch`/`throw`,
  inheritance/interfaces, rich enums and generics are not yet implemented for Go.

### MCP-native runtime: expose ApolloVM to AI agents over the Model Context Protocol

- **New `apollovm mcp` command group** exposes ApolloVM as an MCP (Model Context
  Protocol) server and tools, turning it into a programmable, sandboxed execution
  engine for AI agents. Built on the official `dart_mcp` SDK. Subcommands:
  `mcp serve` (run the server over **stdio** or **HTTP/SSE** via `--http <port>`),
  `mcp list` (tool definitions), `mcp call <tool>` (one-shot tool invocation for
  scripting/CI), `mcp info`, `mcp schema`, and `mcp doctor`.
- **Seven tools**: `apollovm.parse`, `apollovm.execute`, `apollovm.translate`,
  `apollovm.ast`, `apollovm.symbols`, `apollovm.types`, `apollovm.wasm` — parse, run,
  translate, compile to Wasm, and inspect AST / symbol graph / type table across
  all supported languages.
- **Security model**: file/network access denied by construction (only `print` is
  exposed; inputs are inline source only); `apollovm.execute` runs in a **killable
  isolate** so a hard timeout is enforced even against runaway synchronous loops
  (per-tool configurable via `--isolate-tools`); input/output size caps
  (`--max-source-chars`, `--max-output-chars`); best-effort process-level memory.
- **New public library** `package:apollovm/apollovm_mcp.dart` (`ApolloMcpServer`,
  `serveStdio`, `HttpSseTransport`, `McpLimits`, `computeTool`).
- Added dependency `dart_mcp: ^0.5.2` (and `stream_channel`). New `mcp`-tagged
  integration tests under `test/mcp/`. See `doc/MCP.md`.

## 0.1.48

### CLI: `run` executes `.wasm` files through the Wasm runtime

- **`apollovm run foo.wasm` now runs the binary module** via the Wasm runtime
  (`ApolloRunnerWasm`) instead of trying to decode it as UTF-8 source. The file
  is loaded as a `BinaryCodeUnit`, parsed for its exported functions by
  `ApolloParserWasm`, and its entry function (e.g. `main`) is invoked — closing
  the `compile` → `run` loop from the command line.
- The `.wasm` file extension now maps to the `wasm` language in
  `ApolloVM.parseLanguageFromFilePathExtension`.

## 0.1.47

### Wasm backend: integer division semantics (`/` on ints) + division-by-zero

- **`/` on integer operands is now integer (truncating) division** in
  Java/Kotlin/C# — where the expression resolves to `int` — instead of an f64
  quotient (so `10 / 3` is `3`, not `3.33`). Dart's `/` keeps its `double`
  result; `~/` is unchanged.
- **Integer division by zero raises a catchable exception** whose message
  matches the interpreter (`IntegerDivisionByZeroException` for `/`,
  `Unsupported operation: Infinity or NaN toInt` for `~/`). Applies to both `~/`
  and integer `/`.
- A `print` whose argument is built from a value that just raised (e.g. the
  quotient in `print('q = ${a ~/ b}')`) is **skipped when an exception is
  pending**, matching the interpreter, which never reaches the print.

These fix the Dart, Java and Kotlin exception (try/catch/finally) examples.

## 0.1.46

### Wasm backend: `num` (TypeScript/JS `number`) + switch on a boxed scrutinee

- **`num` (a TypeScript/JavaScript `number`) is now supported** in the Wasm
  backend. A plain `num` has no fixed width; the VM treats integer-valued
  numbers as `int`, so `num` is represented as i64. This fixes string
  interpolation/concatenation of a `num` (e.g. `"sum=" + (a + b)`), `switch` on
  a `num` scrutinee, and `num` arithmetic — unblocking the TypeScript Class,
  Conditional, Exceptions and Switch examples.
- **`switch` on a boxed `dynamic`/`Object` scrutinee** (e.g. a `List<Object>`
  element) now compiles: the scrutinee is unboxed to a concrete i64 to drive
  the integer branch table.
- **Scalar `Object`/`dynamic` entry-point parameters are now marshalled.** An
  untyped parameter (e.g. a JavaScript/Python `main(a, b)`, or an explicit Dart
  `dynamic` parameter) is passed as a host-allocated box instead of a raw scalar
  the module would read as a garbage pointer — fixing the JavaScript, Lua and
  Python Class/Conditional/Switch examples, which previously ran with all
  arguments seen as `0`. (The `apollovm_sig` section is now emitted whenever a
  public function has an `Object`/`dynamic` parameter, and a plain `num` is
  tagged as `int` so it is passed as a raw i64 rather than boxed.)
- **Anonymous functions with an untyped parameter** (`n => n * 2` from
  C#/Lua/Python) now compile: the parameter type is inferred from its body. A
  nested closure's `return` no longer makes the enclosing (void) function
  non-void.
- **Named nested function declarations** (`let twice = (n) => …`, which
  JavaScript/TypeScript parse as a function declaration rather than a `var`) are
  hoisted and lowered to a direct `call`.
- **A boxed value flows into and out of an `Object`/`dynamic` slot.** A concrete
  value passed to a generic `T` field/parameter (represented as a boxed
  `Object`) is boxed; a boxed value used in arithmetic or passed to a typed
  numeric parameter is unboxed. This makes generic `Box<T>` (Dart, Java, Kotlin,
  C#, TypeScript) work.
- **More boxed-operand operations.** A `var` whose initializer is a boxed-operand
  expression (e.g. `var s = a + b` where `a`/`b` are `Object[]`/`List<Object>`
  elements) is refined to the result's concrete type, and the `== 0` fast path
  (`i64.eqz`) unboxes a boxed operand first. Fixes the Java Class example and the
  JavaScript try/catch example.

## 0.1.45

### Wasm backend: collection-to-String + dynamic arithmetic on boxed values

- **`Map`/`List` → `String` coercion** in `print(...)` / string interpolation
  (e.g. `print('Map: $m')`, `'$list'`). Renders Dart's `{k: v, …}` / `[e, …]`
  form by scanning the runtime key/value (or element) buffers and coercing each
  entry through the existing string-coercion path. (Nested collections inside a
  `Map`/`List` `toString` still throw a clear `UnimplementedError`.)
- **Arithmetic and comparison on boxed `Object`/`dynamic` operands**, such as
  values read from a `List<Object>` (`args[1] + 5`, `args[2] ~/ 2`,
  `args[3] * 3`, `c > 120`). These carry a box pointer, not a number; they are
  now unboxed to a concrete numeric value (dispatching on the runtime box tag:
  `int`→i64, `double`→f64) before the operation, instead of feeding the pointer
  into `i64.add`/`f64.div` (which produced invalid Wasm).
- A boxed `Object` value flowing into a typed numeric `Map`/`List` slot (e.g.
  `<String,int>{'a': a}` where `a` is dynamic) is unboxed to match the slot's
  `i64`/`f64` width.

### Wasm backend: anonymous functions assigned to a `var` and called directly

- **Lambdas stored in a `var` and invoked by name** now compile (e.g.
  `var twice = (int n) => n * 2; … twice(x)`). The return type is inferred from
  the body when no typed call context provides it, and the variable adopts the
  closure's concrete function signature so the call resolves.
- Fixed a latent bug where anonymous functions were exported with an empty name;
  two closures then collided on the same `""` export name, producing an invalid
  module. Anonymous functions are internal (table-dispatched) and are no longer
  exported.
- **Optimization:** a capture-free closure assigned to a `var` that is only ever
  *called* (never used as a value, reassigned, or captured) is lowered to a
  direct `call` — no environment heap allocation, no `call_indirect`, and the
  function-table / element sections are omitted entirely. Closures used as
  first-class values or that capture variables keep the environment + table
  path.

## 0.1.44

### Wasm backend: rich-enum field/method reads in a `print` context

- Fixed garbage values when a rich-enum instance field or method result was
  passed through `print(...)` / string interpolation (e.g. `print(p.gravity)`
  or `print('${p.mult(2)}')`). The lazily-generated enum-entry initializer
  baked its constructor `call` index during an early discovery pass, before the
  `print`/`double_to_str` host imports were registered; those imports then
  shifted every function index, so the cached call landed on a host import
  instead of the enum constructor. Enum-entry initializer bodies are now
  generated lazily (after the import count is final), so the call indices are
  correct. Reading the same field/method outside a `print` (e.g. `return
  p.gravity`) was already correct.

## 0.1.43

### Wasm backend: close several Dart → WebAssembly gaps

- **Unqualified sibling class-method calls** now resolve: a method can call a
  sibling `static` method by bare name (`dbl(x)` instead of `Foo.dbl(x)`),
  including with named arguments and omitted default parameters.
- **`String + <number>`** concatenation (from Java/Kotlin/C#/JS/TS, e.g.
  `"n=" + n`) compiles, coercing the numeric operand to a String.
- **`switch` on a `String`** scrutinee (content equality) and **`switch` on an
  `enum`** scrutinee (compared by ordinal). `switch` on `int` already worked.
  Also fixes a general function-end edge case: a control construct
  (`switch`/`if`/`while`) that returns on all paths as the last statement (e.g.
  after a `var` declaration) compiled to a function that fell off its end
  without a return value.
- **Rich-enum methods that take an enum-typed parameter** (`double ratio(Planet
  p)`) compile; **C#/TypeScript explicit-value enums** expose `.value`.
- **Typed catch-all clauses** (`on Exception catch (e)` / `catch (Exception
  e)`) compile instead of failing on the declared exception type.
- Known remaining gaps (documented, with skipped reproduction tests): `Map`/
  `List` → String coercion, generic (`Box<T>`) primitive fields, lambdas, and
  `switch` on a boxed `dynamic`/`Object` scrutinee.

## 0.1.42

### Named / keyword arguments

- Function, method **and constructor** calls can now pass arguments **by name**,
  bound to parameters by name rather than position (so call-site order is free):
  Dart `foo(a: 1, b: 2)`, Kotlin `foo(a = 1)`, C# `foo(a: 1)`, Python
  `foo(a=1)`.
- Dart also parses explicit **named-parameter declarations** (`int f({int a,
  int b})`), optional-positional groups (`[int b]`), and the same forms in
  constructors (`Box({this.w, this.h})`); the other languages declare parameters
  positionally and allow any of them to be passed by name, matching each
  language's semantics.
- Runtime, parsing and code generation all round-trip: a call's named arguments
  regenerate in each language's syntax (`a: v` / `a = v` / `a=v`) and re-parse
  to the same result. Languages without a native named-argument concept (Java,
  JavaScript, TypeScript, Lua) are unaffected and keep positional calls.
- **Wasm**: the on-the-fly WebAssembly compiler accepts named-argument calls,
  reordering them into the callee's positional parameter slots.

### Default values for optional and named parameters

- Optional and named parameters can declare a **default value** that is used
  when the argument is omitted: Dart `int f({int a = 5})` / `[int b = 3]`,
  Kotlin `fun f(a: Int = 5)`, C# `void F(int a = 5)`, Python `def f(a=5)`
  (including default-bearing constructor parameters, e.g. `Box({this.w = 2})`).
  Defaults are evaluated at call time, round-trip through code generation, and
  are overridden by any supplied positional or named argument. The Wasm compiler
  also fills omitted parameters with their (constant) default expressions.

### CLI: `compile` command (WebAssembly)

- New `apollovm compile [-o out.wasm] [--target wasm] <source>` command compiles
  a source file to a WebAssembly binary via the on-the-fly Wasm compiler,
  writing one `.wasm` file per generated module (alongside `run` and
  `translate`).

### Tests reorganized by concern

- The `test/` suite is grouped into `unit/`, `features/`, `languages/`,
  `wasm/`, `integration/` and `meta/` subdirectories (no behavior change).

## 0.1.41

### Rich enums (enum entries are `const` class instances)

- Enums are redesigned: an enum is a class and each entry is a cached `const`
  instance — a singleton, so `==` is identity — replacing the int-ordinal model.
  Every entry carries `index` (ordinal) and `name`, and `EnumName.values` lists
  them. **Dart enhanced enums** work: entries with constructor arguments, fields,
  and methods (`Planet.earth.gravity()`). Explicit-value entries (C#/TypeScript
  `Medium = 5`) expose the value via `.value`.
- Parsing: Dart, Java and Kotlin parse rich-enum entry args + members.
- Generation: Java/Kotlin emit native rich enums; C#/TypeScript/Python emit a
  class + `static`-const-instances idiom (simple enums are unchanged).
- Wasm: enum entries compile to heap instances (lazily built, cached per entry);
  `.index`/`.name`/fields/methods and `EnumName.values` all work.
- **Breaking change**: an enum entry is no longer an `int` — use
  `Color.blue.index` (and `.value` for explicit `= N` entries) instead of
  `int x = Color.blue`.

### Constructors & instantiation for JavaScript and Python

- **JavaScript**: a `constructor(...)` class method is now parsed as a real
  constructor, and `new Foo(...)` / `Foo(...)` instantiate the class (running the
  constructor, which can assign `this.x = …`). Round-trips to `constructor(...)`
  and translates to other languages.
- **Python**: `self.x = …` attribute assignment is now parsed, `__init__` is
  treated as the constructor, and `Foo(...)` instantiates the class. The
  generator emits `def __init__(self, …)`. (Previously instance-field assignment
  was unimplemented, so `__init__` wasn't usable end-to-end.)
- Both round-trip across languages (e.g. a JS/Python class with a constructor
  translates to a runnable Dart class). The README OOP table marks JS and Python
  "Constructors & instantiation" as supported.

### `async`/`await` for JavaScript, TypeScript, C# and Python

- These languages now **parse** `async` functions/methods (and `async` arrows /
  lambdas) and the `await` expression, joining Dart. Parsed code executes on the
  shared async runtime, round-trips back to its source language, and translates
  across languages (e.g. C# `async Task<int>` ⇄ Dart `Future<int> … async`).
- C# and Python also gained `async` code generation (`async`/`async def`); the
  JavaScript and TypeScript generators already emitted it.
- `await` now unwraps any awaitable type — `Future<T>`, `Promise<T>` (TypeScript)
  and `Task<T>` (C#) — to its value type `T`, so awaiting a typed result infers
  the correct type. A shared word-boundary keyword token keeps identifiers like
  `awaiter` from being read as `await` + `er`.
- The README "Control flow & operators" table gains an `async`/`await` row.

### Wasm: static methods + boxed `Object`

- The WebAssembly compiler now supports `static` class methods: each is
  synthesized as an exported module function under the qualified `Class.method`
  name (no `this`), generated like a top-level function. `ApolloRunnerWasm`
  gains `executeClassMethod`, resolving the export by that name.
- New boxed representation for `Object`/`dynamic` values: an i32 pointer to a
  16-byte heap cell `[tag@0][typeId@4][payload@8]`. Concrete values flowing into
  an `Object` slot are boxed, and `toString()` dispatches on the box tag
  (int/double/bool/String, plus boxed instances by `typeId`). Enables
  `List<Object>`/`List<dynamic>` literals and arguments with mixed element
  types, marshalled host-side by `ApolloRunnerWasm`.
- A *homogeneous* list literal initializing a `List<Object>`/`List<dynamic>`
  variable (e.g. `List<Object> x = [1, 2, 3]`) now boxes its elements. The
  literal infers a concrete element type (`List<int>`) and previously stored
  unboxed values that the boxed read path misread (garbage output or an
  out-of-bounds trap); the declared target element type is now honored.
- Validated against both the AST interpreter and the compiled+executed Wasm
  module.

### Only static methods are callable without an instance

- A non-static class method now requires a class instance to run. The
  interpreter's `executeClassMethod` (and any internal call that reaches a
  non-static method with no `this` in context, e.g. a `static` method calling an
  instance sibling) throws `ApolloVMRuntimeError` instead of silently running
  against an auto-created instance. Pass `classInstanceObject` /
  `classInstanceFields` to run a non-static method, or mark the entry method
  `static`. This matches the Wasm backend, where only static methods are
  exported.
- `ApolloRunnerWasm.executeClassMethod` now reports a clear error for a
  non-static target (only static methods are exported) and rejects being given a
  class instance (the Wasm backend has no instance-method entry points).
- The Wasm generator rejects a receiver-less call to a non-static method (e.g. a
  `static` method calling an instance sibling) with a clear `UnsupportedError`.
- Examples and the README run entry methods as `static` where they hold no
  instance state, or supply an instance otherwise.

### Tests

- Test files now carry `dart test` tags: a backend tag (`wasm`, plus
  `wasm-gc`/`wasm-chrome` for browser-only Wasm tests) and per-source-language
  tags (`dart`, `java`, `kotlin`, `javascript`, `typescript`, `lua`, `csharp`,
  `python`). E.g. `dart test -t wasm`, `dart test -t kotlin`, or
  `dart test -x wasm-gc` for the native `wasm_run` CI.

## 0.1.40

### Wasm: control flow + bitwise

- The WebAssembly compiler now supports `do`/`while`, `switch`/`case` (integer,
  C-style fall-through), `break`, `continue`, and the bitwise operators
  `& | ^ << >>` and unary `~`. Loops now wrap their body in a `continue` block
  and `WasmContext` tracks structured-control depth so `break`/`continue` emit
  correct relative branch labels. Each construct is validated against both the
  AST interpreter and the compiled+executed Wasm module.

### Bitwise operators: Kotlin and Lua

- **Kotlin**: infix `and`/`or`/`xor`/`shl`/`shr` and `x.inv()` (bitwise NOT).
- **Lua**: `&`/`|`/`~` (xor)/`<<`/`>>` and unary `~`, leaving `~=` (not-equals)
  and `^` (exponent) intact.

### Kotlin member visibility

- Parse and generate member modifiers (`private`/`public`/`internal`/
  `protected`, plus `open`/`override`/`abstract`/`final`/`const`) on Kotlin
  methods/fields/constructors; method visibility round-trips.

### Fixes

- **Java**: `private` members no longer fail with "Can't be private and public"
  (the modifiers parser derived `isPublic` from `private`).

### Docs

- New "Supported Features" section in the README: per-language control-flow /
  operator matrix (with a Wasm column) and a Classes/types/OOP matrix.

## 0.1.39

### enum runtime value access

- `EnumType.entry` now resolves at runtime to the entry's value: its explicit
  value when present (C# `Level.Medium` → `5`), otherwise its ordinal index
  (Dart `Color.blue` → `2`). `ASTRoot.getNodeIdentifier` resolves user
  classes/enums by name; enum entry access short-circuits in
  `ASTExpressionObjectGetterAccess`.

### Generics

- Parse generic type annotations in Java and C# (`List<Integer>`,
  `Map<String,Integer> m`, `Box<T>`); well-known collections map to the shared
  array/map types, other generic types keep their type arguments and round-trip.
- Support generic class declarations and instantiation across the languages that
  have generics: `class Wrapper<T> { T value; … }` plus `new Wrapper<int>(10)` /
  `Wrapper<int>(10)`. Class type parameters are erased to `dynamic` in member
  types; generic type arguments on calls are parsed. Runs end-to-end in Dart,
  Java, C#, Kotlin and TypeScript.
- Type system: generic erasure in `ASTType.acceptsType` — a raw type and a
  parameterized one of the same name are mutually compatible (so a `Wrapper`
  instance binds to a `Wrapper<int>` variable).

### Fixes

- Java for-each now generates the colon form `for (Type x : coll)` instead of the
  invalid `for (var x in coll)`, so generated Java re-parses.
- Kotlin `val`/`var` keywords now require a word boundary, so identifiers like
  `value` are no longer mangled (e.g. a constructor parameter `value` was read as
  `ue`).
- Kotlin and TypeScript class instantiation/constructors now execute: a
  constructor with an omitted class name (`constructor(...)`) resolves its type
  from the enclosing class, and TypeScript `constructor(...)` is parsed as a real
  constructor so `new Foo(...)` works.

## 0.1.38

### Language: C# — lambda parsing

- Parse C# lambda expressions (`x => x * 2`, `(a, b) => a + b`, `(int a) => { ... }`,
  `() => 0`); previously C# could only *generate* lambda syntax, not read it.
- Delegate type names (`Func`, `Action`, `Delegate`, `Function`) map to the shared
  function type, so a lambda value binds to a delegate-typed parameter.

### Control flow: `switch`/`case`, `break`, `continue`, `do`/`while`

- New shared AST/runtime nodes (`ASTStatementBreak`, `ASTStatementContinue`,
  `ASTStatementDoWhileLoop`, `ASTStatementSwitch`/`ASTSwitchCase`). `break`/
  `continue` propagate through `ASTBlock` and are consumed by the enclosing
  loop/switch; `for` still runs its increment on `continue`.
- `switch` uses C-style fall-through (`break` ends a case; `default` runs when no
  case matches). An `ASTStatementSwitch.fallThrough` flag disables fall-through
  for languages whose construct has none.
- Parsing + code generation added to the C-style languages: **Dart, Java, C#,
  JavaScript, TypeScript** (each `case` body accepts a braced block or a bare run
  of statements).
- Mapped to each non-C-style language's idiom:
  - **Kotlin**: `break`/`continue`, `do { } while (c)`, and `when (e) { v -> …;
    else -> … }` (no fall-through).
  - **Python**: `break`/`continue`, and `match`/`case` (`case _:` is the
    default; no fall-through). Python has no `do`/`while`.
  - **Lua**: `break`, and `repeat … until <cond>` mapped to a do-while (the
    condition is negated; the generator unwraps it to emit `until <cond>`).
- New golden tests under `test/tests_definitions/*_control_flow*.test.xml` for
  all eight languages.

### Bitwise operators

- New operators `&`, `|`, `^`, `<<`, `>>` (binary) and `~` (unary complement),
  with shared AST/runtime evaluation (`int` operands) and precedence (shift,
  then AND/XOR/OR, between arithmetic and comparison).
- Parsed and generated in **Dart, Java, C#, JavaScript, TypeScript, Python**.
  Java additionally gains the previously-missing `%`, `&&` and `||` operators.
- Not added for Kotlin (bitwise are infix functions `and`/`or`/`shl`/`inv`) or
  Lua (`~` is xor and `^` is exponentiation) — their non-symbolic forms need
  bespoke handling.
- New golden tests `test/tests_definitions/*_bitwise.test.xml`.

### enum (Java, C#, Kotlin, Python)

- Enum declaration parsing + generation extended to **Java** (`enum E { … }`),
  **C#** (`enum E { A = 1, … }`), **Kotlin** (`enum class E { … }`) and
  **Python** (`class E(Enum): …`), joining the existing Dart/TypeScript support.
- Declaration + round-trip only (matching the prior Dart/TS level); runtime
  enum-value access is a separate future enhancement.
- New golden tests `test/tests_definitions/*_enum.test.xml`.

## 0.1.37

### Language: C#

- New self-contained C# language support (`csharp`, also accepting `cs` and
  `c#`) able to parse, run and translate, at the same level of compatibility as
  Dart and Java: classes, fields (incl. initial values), constructors, methods
  and modifiers (`public`/`private`/`static`/`readonly`/…), `using` directives,
  variable declarations (`var` and typed), the full expression set
  (arithmetic/comparison/logical operators, ternary `?:`, `++`/`--`, negation),
  string concatenation, `if`/`else if`/`else`, `for`, `foreach (T x in coll)`,
  `while`, `try`/`catch`/`finally`, `throw`, lambdas (`=>`), and `List<T>` /
  `Dictionary<K,V>` collection initializers.
- C# types map to the shared AST (`int`/`long`/`short` → int, `double`/`float`/
  `decimal` → double, `bool`, `string`, `object`, …) so code translates
  cleanly to/from every other supported language.
- Registered in `ApolloVM` (`getParser`, `createRunner`, `createCodeGenerator`)
  and exported from `apollovm.dart`; `.cs` files resolve to the `csharp`
  language.
- New golden tests under `test/tests_definitions/csharp_*.test.xml`.

### Lambda / anonymous-function input parsing (Java, Kotlin, Lua)

- **Java**: parse lambdas as expressions — `(a, b) -> expr`, `(int a) -> { ... }`,
  `x -> x * 2`, `() -> 0` (typed or untyped parameters).
- **Kotlin**: parse lambdas `{ x -> x * 2 }`, `{ x: Int, y: Int -> x + y }`,
  `{ 42 }`; the last expression is the implicit return value.
- **Lua**: parse anonymous functions `function(x) ... end`.
- Closures now round-trip (parse → execute → regenerate) in these languages, not
  just generate.

### Wasm: host imports no longer corrupt module-function call indices

- A module-function `call` index is `importCount + position`, but host imports
  (`env.print`, `env.int_to_str`, …) are registered lazily while bodies are
  generated. A call emitted *before* an import was registered (e.g. calling a
  function and then `print`-ing, including across `await` points) got a stale
  index and produced invalid Wasm (`type mismatch`). The import-discovery pass
  that freezes `importCount` before the real pass now runs for all modules (it
  only touches idempotent state, so import-free modules stay byte-identical).
- Fixes `async`/`await` functions that call other functions and `print` between
  awaits, which now run identically on the interpreter and Wasm.

### Wasm: closures capture variables by reference

- Captured variables are now "boxed" into shared heap cells: the closure
  environment holds pointers to the cells (not copied values), so a variable
  mutated after a closure is created — or mutated *by* the closure — is visible
  on both sides, matching the interpreter. Each closure instance still gets its
  own cell (e.g. two counters created from the same factory are independent).

## 0.1.36

### Ternary / conditional expressions

- Parse `condition ? a : b` in Dart, Java, JavaScript and TypeScript, plus the
  native conditional-expression forms `a if condition else b` (Python) and
  `if (condition) a else b` (Kotlin).
- New `ASTExpressionConditional` AST node (only the selected branch is
  evaluated); generated idiomatically per target: `?:` (Dart/Java/JS/TS),
  `a if c else b` (Python), `if (c) a else b` (Kotlin), `c and a or b` (Lua),
  and a value-typed `if`/`else` block in Wasm.

### Anonymous functions / lambdas / closures

- New `ASTExpressionLiteralFunction` AST node that captures the defining scope
  (closure semantics); function values held in variables/parameters are now
  invocable.
- Parse anonymous functions: `(x) => …` / `(x) { … }` (Dart), `(x) => …` /
  `x => …` (JavaScript, TypeScript) and `lambda x: …` (Python).
- Generate anonymous functions for every target: arrow forms (Dart/JS/TS),
  Java `(x) -> …`, Kotlin `{ x -> … }`, Lua `function(x) … end`, Python
  `lambda x: …`.

### Dart function types

- Parse function types `int Function(int n)`, `void Function()` and
  `Function(int n)` (omitted return type → `dynamic`); `ASTTypeFunction` accepts
  any other function type, and function types are generated as
  `int Function(int)` (Dart) / bare `Function` elsewhere.

### Wasm: closures via function table + `call_indirect`

- Added Table and Element sections and the `call_indirect` instruction. A
  function value is an i32 pointer to a heap environment struct
  `[tableSlot, captured…]`; each closure function takes a hidden environment
  pointer and reads its captured variables from it.
- Concrete signatures are inferred for capture-less closures, untyped lambda
  parameters, capturing closures, and closures returned through a concrete
  `Function` return type. Each closure instance gets its own heap environment.
- *Not yet supported in Wasm:* polymorphic dynamic-return function types (a
  `Function(int)` parameter called with both an `int`- and a `double`-returning
  lambda) — these report a clear error and still work on the interpreter.

### Bug fixes

- Python: `self.method()` and `self.field` now round-trip correctly; fixed a
  `self.field` getter parse crash and a stack overflow on self-referential
  bindings (`s = s + i`) during code generation.
- Local function declarations were duplicated in regenerated code after a
  function was executed (`addFunction` is now idempotent and block generation
  no longer emits a statement-level function twice).
- Fixed doubled indentation of nested function declarations.

### Documentation

- Added **Python** to the package description and the README (a `Python`
  language section and updated the TODO list).

## 0.1.35

### Python language support

- Added **Python** language support (parse, run, and code-generation target),
  emitting strict, idiomatic Python 3.
  - Indentation-significant blocks are handled by an INDENT/DEDENT/NEWLINE
    pre-tokenizer (`PythonIndentationPreprocessor`), so the petitparser grammar
    consumes Python suites like braces; implicit (`(`/`[`/`{`) and explicit (`\`)
    line continuations, blank/comment lines, and string literals are handled,
    and the source is dedented by its common minimum indentation (so a
    uniformly-indented embedded block parses like a flush-left one).
  - Strict generation: PEP-484 type hints when the AST type is statically known
    (`def f(x: int) -> int:`, `x: str = ...`, `List[T]`/`Dict[K, V]`), with a
    dynamic/untyped fallback; `==`/`!=`, `and`/`or`/`not`, `//` integer division,
    `True`/`False`/`None`, f-strings for interpolation, and `self`-based methods.
  - Supports functions, variables (Python first-binding-is-declaration scoping),
    arithmetic/comparison/boolean expressions, `if`/`elif`/`else`, `while`,
    `for ... in`, `try`/`except`/`finally` + `raise`, `class` with methods, lists
    & dicts, and `import`/`from ... import`.
  - Registered `python` (`py` / `.py`) across `getParser`, `createRunner`,
    `createCodeGenerator`, and the CLI.

### Wasm: `print` accepts any value (not only `String`)

- `int` / `double` reuse the host number-to-string imports (`env.int_to_str` /
  `env.double_to_str`); `bool` lowers in-module to the interned `"true"` /
  `"false"` literals (via `select`); `print(null)` prints `"null"`. String
  interpolation gained the same parity.
- The interpreter's mapped `print` now accepts `null` (nullable `Object?`), and a
  `bool` argument passed to a public Wasm function is marshalled to its i32 ABI
  value.

### Classes and instantiation (Dart, Java, and Wasm)

- The `new` keyword is now parsed in Dart and Java (`new User()`); `new User()`
  and `User()` resolve to the same constructor (boundary-safe, so identifiers
  like `newValue` are unaffected). Java also gained a generic
  `new ClassName(args)` rule (previously only `new ArrayList<…>()` /
  `new HashMap<…>()` were recognized).
- Classes that declare no constructor get an implicit default (zero-arg)
  constructor — on the interpreter and the Wasm backend; field initializers still
  apply.
- Constructors that set fields: `this.field` parameters, and constructor
  **bodies** that assign fields (`this.field = value` and bare `field = value`,
  with parameters shadowing same-named fields, e.g. `User(int id) { this.id = id; }`).
  Fixed empty-parameter constructors with a body (`User() { … }`), which threw a
  parser cast error.
- A class method can instantiate sibling classes and call top-level functions
  (`ASTClass.getFunction` falls back to the enclosing `ASTRoot`) — essential for
  Java, where all code lives in a class.
- Dart arrow (expression-bodied) functions and methods: `T name(params) => expr;`
  (e.g. `String toString() => '…';`), for top-level functions and instance
  methods, including `void` bodies. Desugars to `{ return expr; }`.
- WebAssembly compilation of classes (first slice): single classes (no
  inheritance) with `int` / `double` / `bool` / `String` / object-reference
  fields, constructors (`this.field` params, field initializers, default and
  body constructors), instance methods, in-code instantiation, and method calls
  (`p.sum()` and implicit-`this` `foo()`). An object is an i32 pointer to a
  bump-allocated struct; methods take `this` as the first parameter; a discovery
  pass registers host imports before the code section so cross-function call
  indices stay correct.

### Object field access on instances (read and write)

- Field assignment `obj.field = value` (and `this.field = value`), including
  compound operators (`+=`, `-=`, `*=`, `/=`, `~/=`), via a new
  `ASTExpressionObjectSetterAssignment` node — added to the Dart, Java, Kotlin,
  JavaScript and TypeScript grammars, the shared source generator (round-trips
  back to `obj.field = value`), and the Wasm backend (stores at `recv + offset`).
- Field read `obj.field` is now supported in Java (which had no object
  getter-access rule); `this.field` reads resolve to the current instance's field
  across all languages (previously routed to a local-getter lookup and failed
  with "Can't find getter").

### `print(obj)` calls the user-defined `toString()`

- Interpreter: `print(instance)` invokes a user-declared `toString()` (a class
  without one still prints the default `Class{…}` representation), and
  `ASTExternalFunction.call` now awaits resolved argument values so an async
  resolver result isn't passed through as a `Future`.
- Wasm: `print(instance)` (and string coercion / interpolation) calls the
  instance's compiled `toString()` and prints the resulting string handle.

This makes programs like the following compile and run on Wasm with
interpreter-parity:

```dart
class User {
  int id;
  String name;
  User(this.id, this.name);
  String toString() => 'User#$id<$name>';
}
void main() {
  var user = new User(123, 'Joe');
  print(user);
  print(user.id * 1000);
}
```

Not included: inheritance / interfaces / abstract / `static` members /
polymorphism.

## 0.1.34

- Wasm `throw` / `try` / `catch` / `finally`: exception handling now compiles to
  WebAssembly (previously deferred / loud-failure), engine-agnostic — no Wasm
  exception-handling proposal required.
  - A function that uses (or transitively calls) exceptions is lowered to a
    `$pc`-dispatched CFG (like the Asyncify transform but without suspension), so
    a `throw` is an absolute jump to the nearest handler — no fragile relative
    `br` bookkeeping. The thrown value + an in-flight flag live in a small fixed
    exception region of linear memory.
  - Supported: `throw` of int/double/bool/`String`/object values; typed
    (`on T catch`), untyped, and multiple catch clauses; type matching that
    mirrors the interpreter (`ASTType.acceptsType`, e.g. `on double` accepts an
    `int`); `finally` on every exit path (normal, caught, propagated, and
    `return`-through-`finally`, with `return`-in-`finally` overriding); `throw`
    inside `if`/`while`/`for`; **cross-function propagation** (a callee sets the
    pending flag + returns, each call site re-checks it); and **catching VM
    traps** — integer division by zero (`1 ~/ 0`) raises a catchable `String`
    instead of trapping the module.
  - Deferred (these fail loudly rather than miscompile): `async`/`await` combined
    with exceptions in the same function, `for-each` containing a `throw`,
    multiple raising operations in a single statement, and `return <throwing
    call>` directly inside a `try`.

## 0.1.33

- Exception handling: **`throw`, `try` / `catch` / `finally`** for Dart, Java,
  Kotlin, JavaScript and TypeScript (parse, run and translate).
  - New AST nodes `ASTStatementThrow`, `ASTStatementTryCatch` and `ASTCatchClause`;
    a thrown value is carried by the new `ApolloVMThrownException`.
  - Catch semantics (faithful to Dart's `catch (e)`): an **untyped** `catch`
    catches both user `throw`n values *and* built-in VM runtime errors (e.g.
    integer division by zero, surfaced as their message `String`); a **typed**
    clause matches user-thrown values by type. The universal supertypes
    (`Object`, `dynamic`, `Exception`, `Throwable`, `Error`) act as catch-all so
    an untyped catch round-trips faithfully across languages.
  - `finally` always runs (on normal completion, after a caught throw, or on a
    `return` inside `try`/`catch`), and a `return` inside `finally` overrides.
  - Per-language catch syntax on both parse and generation: Dart `on T catch (e)`
    / `catch (e)`, Java `catch (T e)` (untyped → `catch (Exception e)`), Kotlin
    `catch (e: T)` (untyped → `catch (e: Throwable)`), JS/TS `catch (e)`.
  - **Wasm** `try`/`catch`/`throw` is deferred: it fails loudly (no silent
    miscompile).

## 0.1.32

- Wasm Asyncify: **awaits inside `for-each`** over a list. `for (T e in it)` is
  desugared in the CFG into an indexed loop (`__i = 0; while (__i < it.length) {
  T e = it[__i]; body; __i++ }`), so awaits in the body really suspend. `it[__i]`
  uses the normal list index-access; the index/length are temp locals
  spilled/restored on the Asyncify frame stack, and the only non-AST bit (the
  length read + index reset) is emitted via a small per-block raw hook. The
  iterable must be a list variable; other iterables fall back to
  synchronous-collapse. Tested end-to-end through `ApolloRunnerWasm`.

## 0.1.31

- TypeScript language support (parse, run, translate):
  - New language at `lib/src/languages/typescript/ts/`: `ApolloParserTypeScript`,
    `TypeScriptGrammarDefinition`, `TypeScriptGrammarLexer`,
    `ApolloCodeGeneratorTypeScript`, `ApolloRunnerTypeScript`.
  - Superset of JavaScript: all JS features plus **type annotations** on
    variables, parameters, return types and class fields
    (`number`/`string`/`boolean`/`any`/`void`, `T[]`/`Array<T>`), **interfaces**,
    **enums**, and access modifiers (`public`/`private`/`protected`/`readonly`/
    `static`/`abstract`).
  - Code generation emits idiomatic TypeScript (type annotations, `interface`,
    `enum`, `abstract class`, member modifiers) and erases types cleanly when
    targeting JavaScript.
  - Registered `'typescript'`/`'ts'` in the parser/runner/generator factories and
    the `.ts` file-extension mapping; CLI `apollovm run`/`translate` support `.ts`.
  - Tests: TypeScript test definitions under `test/tests_definitions/` plus the
    `test/hello_world.ts` fixture and `example/apollovm_example_typescript.dart`.

- Generalized class/member modeling in the shared AST (used by Dart and TypeScript):
  - `ASTModifiers`: added `isAbstract` and `isProtected` (and `modifierAbstract`).
  - `ASTClassNormal`: added `kind` (`ASTClassKind.normalClass` / `abstractClass` /
    `interface`), plus optional `superClassName` and `implementsTypes`.
  - New `ASTClassEnum` (extends `ASTClassNormal`) with `ASTEnumEntry` entries.
  - `ASTClassField`: added a `modifiers` field (e.g. `static`/`private`/`readonly`).
  - Dart now parses and generates `abstract class`, `enum`, `extends`/`implements`,
    abstract (body-less) methods, and `static` fields; these cross-translate
    between Dart, TypeScript and JavaScript.

## 0.1.30

- Wasm Asyncify: **awaits inside control flow** (`if`/`if-else`/`else if`,
  `while`, `for`), plus `return await ...` and `x = await ...`. The generator
  lowers such async functions into a CFG of basic blocks and emits a
  program-counter state machine — a `loop` + `br_table` dispatch over a `$pc`
  local, with `$pc` spilled/restored on the Asyncify frame stack alongside the
  locals. Awaits become block boundaries; leaf (host) and internal (module-
  async) awaits both work inside loops/branches, composing with multi-frame
  unwinding. Functions whose awaits are all top-level keep the linear path.
  Awaits nested inside expressions (`t = t + await f()`, `return await f() + 1`,
  `await f() + await g()`) are hoisted into temp locals automatically. Remaining
  unsupported shapes (`for-each`, awaits in loop/branch conditions) fall back to
  synchronous-collapse. Tested end-to-end through `ApolloRunnerWasm`.

- `async`/`await` support (real asynchrony) — Dart parse/run/translate and
  JavaScript translation:
  - AST: new `ASTModifiers.isAsync`, new `ASTExpressionAwait` expression, and a
    new abstract `generateASTExpressionAwait` generator hook. Reuses the
    existing `ASTTypeFuture`/`ASTValueFuture` (added `ASTTypeFuture.futureValueType`).
  - Runtime: an `async` function returns a first-class future *immediately*
    (a non-awaited call yields an `ASTValueFuture` that can be stored and
    awaited later); `await` suspends on real Dart `Future`s, including those
    returned by external functions declared with a `Future<...>` return type.
    `ASTEntryPointBlock.execute` awaits the entry future before tearing down the
    entry-point context (external mapper, current context).
  - Dart grammar: parses the `async` body keyword (after the parameter list) and
    the `await` prefix expression; `Future<T>` types parse to `ASTTypeFuture`;
    the `await`/`async` contextual keywords no longer shadow identifiers
    (e.g. `awaiter`) or get read as a type name.
  - Code generation: Dart emits `... ) async {` and `await `; JavaScript emits
    `async function` / `async name(` and `await `.
  - Wasm: async/await compiles via **synchronous collapse** — the backend runs
    synchronously, so `Future<T>` collapses to `T` (`effectiveReturnType`) and
    `await` is a value pass-through. Compute-style async Dart compiles to Wasm
    and matches the AST interpreter.
  - Wasm real-suspension **Asyncify prototype**
    (`test/apollovm_wasm_asyncify_prototype_test.dart`): a hand-assembled
    two-frame module proves real suspension against the live `WasmRuntime` — a
    running call unwinds to the host (saving live locals to linear memory), the
    host awaits a real Dart `Future`, then re-invokes the export which rewinds
    and resumes. Demonstrates multi-frame state preservation, exactly-once
    prologue execution, and two concurrent computations interleaving by host
    delay.
  - Wasm **Asyncify code generation**: the generator emits the unwind/rewind
    state machine for an `async` function whose `await`s are statement-level
    calls — a low-memory Asyncify control region (`WasmModuleContext`) with a
    LIFO **frame stack**, live-local spill/restore, `br_table` resume dispatch
    supporting **multiple `await` points** in one function, and **multi-frame
    unwinding**: an `async` function may `await` another module `async` function
    (an *internal* frame) as well as a host import (a *leaf*). The unwind
    propagates up every frame on the call stack to the host and rewinds back
    down (an eligibility fixed-point decides which async functions transform;
    the rest use synchronous-collapse). Validated against the live runtime in
    `test/apollovm_wasm_asyncify_codegen_test.dart` and the multi-frame /
    mixed-await cases in `test/apollovm_wasm_asyncify_runner_test.dart`. Shapes
    that still fall back to synchronous-collapse: awaits nested in control flow,
    multiple awaits in one statement, and async recursion.
  - Wasm Asyncify **runner integration**: `ApolloRunnerWasm.executeFunction`
    now detects real-suspension `async` functions (flagged in `apollovm_sig`)
    and drives their unwind/rewind loop, awaiting a real Dart `Future` from a
    host function registered via the new `ApolloRunnerWasm.mapWasmAsyncFunction`
    API. So real-suspension async/await works end-to-end through the VM
    (`test/apollovm_wasm_asyncify_runner_test.dart`). A `br_table`
    multi-await/multi-frame transform is the remaining follow-up.
  - Kotlin async/await translation: an `async` function maps to a `suspend fun`
    (the declared `Future<T>` collapses to `T`), and `await e` becomes just `e`
    (suspension is implicit when calling a `suspend` function in coroutines).
  - Tests: `test/apollovm_async_test.dart` (parse, real-suspension ordering,
    await chains, top-level async, identifier guard, Dart/JS/Kotlin translation)
    and `test/apollovm_wasm_async_test.dart` (AST-vs-compiled-Wasm parity).

## 0.1.29

- Lua language support (parse, run, and translate):
  - New `lib/src/languages/lua/` module: `ApolloParserLua`,
    `LuaGrammarDefinition`/`LuaGrammarLexer`, `ApolloCodeGeneratorLua` and
    `ApolloRunnerLua`, all built on the shared AST (no AST changes).
  - Grammar covers top-level and `local` functions, `local`/global variables,
    `if/elseif/else`, `while`, numeric and generic `for ... in ipairs(...)`,
    `return`, expressions/operators (`and`/`or`/`not`, `~=`, `..` concatenation),
    table constructors (list and map), and a table-based class convention
    (`Name = {}`, `Name.__index = Name`, `function Name:method(...)`) grouped
    into the shared class AST. Return types are inferred (`void` vs `dynamic`).
  - Generator emits idiomatic Lua: keyword-delimited blocks with `end`, `local`
    variables, `..` string concatenation, `and`/`or`/`not`/`~=`, table literals,
    and `self.`/`self:` prefixing inside methods.
  - Registered in `ApolloVM` (`getParser`/`createRunner`/`createCodeGenerator`).
  - Tests in `test/apollovm_lua_test.dart` cover parse+run, translate+re-execute
    to Dart/Lua/Kotlin, and bidirectional table-based classes.

## 0.1.28

- Kotlin language support (parse, run, and translate), reaching parity with the
  existing Java feature set:
  - New `lib/src/languages/kotlin/` module: `ApolloParserKotlin`,
    `KotlinGrammarDefinition`/`KotlinGrammarLexer`, `ApolloCodeGeneratorKotlin`
    and `ApolloRunnerKotlin`, all built on the shared AST (no AST changes).
  - Grammar covers top-level and class `fun` declarations, `val`/`var`
    declarations (with type inference), `Int`/`Double`/`Boolean`/`String`/
    `Unit`/`Any`/`List`/`Map` types, `if/else`, `for (x in ...)`, `while`,
    expressions/operators, `listOf`/`mapOf` literals, and `"$x"` / `"${expr}"`
    string templates. `println` is normalized to the VM's `print`.
  - Registered in `ApolloVM` (`getParser`/`createRunner`/`createCodeGenerator`);
    `.kt` files already mapped to `kotlin`.
  - Tests in `test/apollovm_kotlin_test.dart` cover parse+run and
    Kotlin→Dart/Java/Kotlin translation round-trips.
- JavaScript (modern ES) language support — fully bidirectional:
  - **Parser** (`ApolloParserJavaScript`, `JavaScriptGrammarDefinition`, `JavaScriptGrammarLexer`): parses `.js`/`javascript` source into the shared ApolloVM AST. Covers classes (fields + methods, `static`, `constructor`), top-level `function` declarations, `let`/`const`/`var`, `for`/`for...of`/`while`, `if`/`else if`/`else`, list literals, `++`/`--`, compound assignment, strict equality (`===`/`!==`), and single/double-quoted strings plus back-tick **template literals** with `${ … }` interpolation. Untyped sites map to `dynamic`; method/function return types are inferred as `void` (no value-return) or `dynamic`.
  - **Code generator** (`ApolloCodeGeneratorJavaScript`): emits idiomatic modern JS from any loaded AST (Dart, Java, or JS) — `let`/`const`, template literals for string interpolation, `for...of`, top-level functions, untyped params/fields, `===`/`!==`, and `Math.trunc(a / b)` for integer division.
  - **Runner** (`ApolloRunnerJavaScript`): executes JS-parsed ASTs in the VM (subject to the VM's existing limitation that arithmetic requires concrete/inferable types — dynamic-typed arithmetic is unsupported, as for Dart `dynamic`).
  - Registered `javascript`/`js` in `ApolloVM.getParser`, `createRunner`, and `createCodeGenerator`.
  - **CLI**: `apollovm run`/`translate` now work on `.js` files (the `.js` extension already mapped to `javascript`); added a `test/hello_world.js` fixture and updated the CLI banner to "Dart, Java and JavaScript".
  - Tests: added `javascript_basic_*` definitions (parse + execute + round-trip + cross-translation to Dart/Java) and a JavaScript generation block to the Dart class-function test.
  - Follow-ups: destructuring, spread, async/await, true `constructor` semantics with `this.x` parameters, and full ESM are not yet supported.
- CLI bug fix: `apollovm translate` printed `Instance of 'Future<StringBuffer>'` instead of the translated source — `writeAllSources()` was stringified without `await`. Fixed for all languages.
- Runtime fix — `for-each` / `for...of` over any iterable: `ASTStatementForEach` only accepted an `ASTValueArray`, so iterating a list bound to a `dynamic`/`Object` variable (which resolves to a plain `ASTValueStatic`) threw at runtime. It now iterates any resolved `Iterable` (and `Map` values), and wraps each element into a concretely-typed `ASTValue` (via `ASTValue.fromValue`) so per-element operations (e.g. arithmetic, string concatenation) work. Affects all languages; enables JavaScript `for...of` over arrays.
- Runtime fix — arithmetic/comparison on dynamically-typed operands: binary operators (`+ - * / % == != > < …`) dispatched on the operand's static `ASTValue.type` and only handled concrete primitives, so two `dynamic`/`var`/`Object` operands (e.g. untyped JavaScript parameters) threw `Can't perform '+' operation with types: dynamic + dynamic` even when the runtime values were real numbers/strings. `ASTExpressionOperation.run` now resolves each "boxed"/untyped operand to its concrete `ASTValue` (via `ASTValue.fromValue`) before dispatching. Affects all languages; enables executing parsed JavaScript arithmetic.
- JavaScript `/` is now floating-point division (`ASTExpressionOperator.divideAsDouble`), matching JS semantics (`7 / 2 === 3.5`) instead of integer division.
- JavaScript arrow functions: a named arrow assignment (`const add = (a, b) => a + b;`, `const square = n => n * n;`, `const greet = () => { … };`) is parsed and desugared to a named function declaration — callable by name (`add(1, 2)`), at top level or as a local statement, with expression or block bodies. Translates to a regular `function`/method on output. Anonymous arrows passed as callbacks (true closures) are a follow-up.
- Code generation fix — logical negation of a complex operand: `!(a > b)` was emitted as `!a > b` (which re-parses as `(!a) > b`). The negated operand is now parenthesized when complex. Affects all languages.
- Tests: broad JavaScript coverage added — parse + execute + translate (to Dart/Java where applicable) + re-execute the generated code: `javascript_basic_vars`, `branches`, `while_loop`, `for_loop`, `comparisons`, `division`, `negation`, `this_method`, plus the earlier `class_function`, `control_flow`, `for_of`, `arithmetic`, and arrow-function definitions.
- Docs/examples: added per-language runnable examples under `example/` — `apollovm_example_java.dart`, `apollovm_example_kotlin.dart` and `apollovm_example_javascript.dart` (each load + run + translate to Dart, with verified output) — and fixed the existing `apollovm_example.dart` to `await writeAllSources()` (was printing `Instance of 'Future<StringBuffer>'`). README updated with a Kotlin section and the CLI banner now reads "Dart, Java, Kotlin and JavaScript".

## 0.1.27

- Wasm collections — compound subscript assignment (P3, part 9):
  - `m[k] += v` (and `-=`, `*=`, `/=`, `~/=`) and the same for list indices `a[i] += v` now compile to Wasm. Lowered by desugaring `c[k] OP= v` into `c[k] = c[k] OP v`, so it reuses the existing get/set codegen and works for maps (`int`/`String` keys) and lists across `int`/`double` values. Matches the interpreter on both `wasm_run` and Chrome (e.g. a frequency counter can now use `m[w] += 1` directly).
- Wasm collections — map parameters & returns (P3, part 8):
  - Functions can now accept and return whole `Map`s across the host boundary. The runner marshals a Dart `Map` into the module's map layout (header + parallel key/value buffers, via the exported `__alloc`) for `Map` parameters, and decodes a returned map-header pointer back into a Dart `Map`. Covers `int`/`String` keys × `int`/`double`/`String`/`bool` values, including round-tripping and returning a map built with `m[k] = v`.
  - The `apollovm_sig` custom section now encodes a map type as `[7, <key tag>, <value tag>]`, so raw-byte modules self-describe their key/value types. Element read/write was factored into shared helpers used by both list and map marshalling.
- Wasm collections — map `.keys` / `.values` + iteration (P3, part 7):
  - `m.keys` and `m.values` now compile to Wasm: each materializes a fresh list by copying the map's parallel key (or value) buffer (which already has the list element layout), so `for (var k in m.keys)` / `for (var v in m.values)` work via the existing list for-each. Matches the interpreter on both `wasm_run` and Chrome.
  - The for-each loop-variable type resolver now derives the element type from the map (`m.keys` → key type, `m.values` → value type) so the loop variable is correctly typed.
- Wasm collections — maps with `String` keys (P3, part 6):
  - `Map<String, V>` now compiles to Wasm (`V` = `int`/`double`/`String`/`bool`): literals, `m[k]` get, `m[k] = v` set, `.length`/`.isEmpty`/`.isNotEmpty`, and `.containsKey(k)`. Matches the interpreter on both `wasm_run` and Chrome.
  - String keys are stored as i32 pointers and compared by content via a synthesized `__streq(a, b)` helper (length check + byte loop), so e.g. `containsKey("app")` correctly returns `false` for a map keyed by `"apple"`, and multi-byte UTF-8 keys work.
- Wasm collections — maps with `int` keys (P3, part 5):
  - `Map<int, V>` now compiles to Wasm (`V` = `int`/`double`/`String`/`bool`). A map value is an i32 pointer to a 16-byte header `[length][capacity][keysPtr][valuesPtr]` with parallel key/value buffers; lookup/set is a linear scan with `i64` key equality. Matches the interpreter on both `wasm_run` and Chrome.
  - Supported: map literals (incl. empty `{}`), `m[k]` get, `m[k] = v` set (in-place update or append, growing both buffers when full), `.length`, `.isEmpty`/`.isNotEmpty`, and `.containsKey(k)`.
  - Also adds Wasm **list index assignment** `a[i] = v` (the subscript-assignment AST node now lowers to Wasm for both maps and lists).
  - Out of scope for this slice: `String` keys (need a string-equality helper), `.keys`/`.values`/iteration, map parameters/returns, and compound subscript assignment (`m[k] += v`) — note `m[k] = m[k] + 1` already works.
- Dart subscript assignment — `m[k] = v` and `a[i] = v` (frontend + interpreter):
  - The grammar now parses container-entry assignment targets (previously the assignment left-hand side was only a bare variable, so `m[k] = v` / `a[i] = v` failed with a `SyntaxError`). Compound operators (`+=`, `-=`, `*=`, `/=`, `~/=`) are supported, e.g. `m["x"] += 1` for building a frequency map.
  - New AST node `ASTExpressionVariableEntryAssignment`; new `ASTValue.writeKey`/`writeIndex` write into the underlying `Map`/`List` in place. A `Map` is always written by key (even a numeric one); a `List` by index. Round-trips through the code generators (parse → regenerate → re-parse).
  - **Empty collection inference fix**: an empty `{}` literal (typed `Map<dynamic,dynamic>`) is now assignable to a typed map such as `Map<String,int>` — `ASTTypeMap.acceptsType` treats a `dynamic` key/value component as a wildcard, matching how lists already ignore their element type for assignment (so `Map<String,int> m = {};` works, like `List<int> a = [];`).
- Dart `Map` support — frontend + interpreter (read/query; prerequisite for Wasm maps):
  - **Grammar fix**: `Map<K,V>` type annotations now parse. `mapTyped()` was missing the value-type parser (it accepted only `Map<K,>` and read the `,` token as the value type), so every `Map<int,int>` declaration failed with a `SyntaxError`. Key/value types also accept `List<...>` (e.g. `Map<String,List<int>>`).
  - Map literals now infer their key/value types from entries (mirroring list literals) instead of being hardcoded to `Map<dynamic,dynamic>`, so `Map<int,int> m = {1:10}` assigns cleanly. `ASTExpressionMapLiteral.resolveType` returns the `Map` type (it previously returned just the *value* type).
  - **Map index by key**: `m[k]` now does a key lookup for any `Map` (the access was incorrectly routed to positional/list indexing whenever the key was numeric, so int-keyed maps failed).
  - New core `Map` class (`CoreClassMap`): getters `.length`/`.isEmpty`/`.isNotEmpty`/`.keys`/`.values` and methods `.containsKey`/`.containsValue`/`.remove`/`.clear`. `.keys`/`.values` resolve to `List<keyType>`/`List<valueType>` so iterating them yields properly-typed elements.
  - Maps work as function parameters.
  - Note: map subscript assignment (`m[k] = v`) is a follow-up (the grammar's assignment target is still a bare variable).
  - Functions can now accept and return whole lists across the host boundary. The runner marshals a Dart `List` into module memory (header + elements buffer, via the exported `__alloc`) for `List` parameters, and decodes a returned list-header pointer back into a Dart `List`. Covers `int`/`double`/`String`/`bool` element lists, including round-tripping (`List<int> echo(List<int> a)`) and building a result with `.add` before returning it.
  - The `apollovm_sig` custom section now carries list types as `[6, <element tag>]` (was a single opaque tag), so modules loaded from raw bytes self-describe their list element types; the runner uses 64-bit element reads/writes via `BigInt` so it works on both the Dart VM and dart2js (Chrome).
  - A `String`/`List` parameter now also forces an exported `__alloc` (previously only String params did), so list-only functions can be fed their arguments.
- Wasm collections — `String` & `bool` element lists (P3, part 3):
  - `List<String>` and `List<bool>` now compile to Wasm: literals, index reads `a[i]`, `for (var e in a)`, `.add`, and the `.first`/`.last`/`.isEmpty`/`.isNotEmpty`/`.length` getters all work (elements stored as i32 — a string pointer or a `0`/`1` boolean). Matches the interpreter on both `wasm_run` and Chrome.
  - Maps remain a later slice.
- Wasm collections — growable lists `.add` + getters (P3, part 2):
  - List values are now an indirect handle: a 12-byte header `[length:i32][capacity:i32][dataPtr:i32]` pointing at a separately-allocated elements buffer. This makes `.add` aliasing-safe — growing reallocates the data buffer (doubling capacity, `memory.copy`ing existing elements) and updates the header in place, so existing references observe the new length/contents.
  - `list.add(x)` now compiles to Wasm for `int`/`double` lists (including starting from an empty `[]` literal), growing linear memory on demand.
  - New list getters compiled to Wasm: `.first`, `.last`, `.isEmpty`, `.isNotEmpty`.
  - `bool`-returning functions loaded from raw Wasm bytes now decode correctly: the `apollovm_sig` custom section is emitted for `bool` returns (not just String signatures), and the runner maps the i32 `0`/`1` back to a Dart `bool`.
- Wasm collections — lists, read + iterate (P3, part 1):
  - `int`/`double` list literals compile to linear-memory blocks; index reads `a[i]`, the `.length` getter, and `for (var e in a)` now compile to Wasm (matching the interpreter, on both `wasm_run` and Chrome).
  - Lists currently stay internal (return scalars); list parameters/returns and maps are later slices.
- Wasm generator — major feature expansion (`ApolloGeneratorWasm`), moving toward full Dart parity:
  - **Loops**: `while` and `for` loops now compile to Wasm (`block`/`loop`/`br_if`/`br`), including `return` from inside a loop. Added the `br` opcode helper and recursion into loop bodies when collecting function locals.
  - **Function calls**: local function invocation (calling other top-level functions, including recursion) via a function-index table threaded through the generator and a `Wasm.call`.
  - **Operators**: integer modulo `%` (`i64.rem_s`), logical `&&`/`||` (`i32.and`/`i32.or`), logical negation `!` (`i32.eqz`), and unary minus `-` (`f64.neg` / `i64` multiply-by-`-1`).
  - **Booleans**: `bool` literals and `bool`-typed locals (represented as Wasm `i32`).
  - **Bug fix**: the `== 0` fast-path (`i64.eqz`) was incorrectly applied to *any* operator with a literal-`0` right operand (e.g. `x > 0` compiled as `x == 0`). It is now restricted to the `equals` operator.
  - **Short-circuit `&&` / `||`**: now compile to an `if/else` so the right operand is only evaluated when needed. The AST interpreter was also made short-circuiting, so interpreted and compiled execution stay consistent (and match Dart).
  - **Full Dart `%` semantics**: integer and double modulo now return the Dart-correct non-negative result in `[0, |b|)` for negative operands (sign-corrected via scratch locals); double `%` is computed as `a - trunc(a / b) * b`.
  - **Fix**: compound assignment (`+=`, `-=`, `*=`, …) emitted its operation to a discarded buffer (missing `out`/`context`), producing broken code; now applied to the real output.
- Tests: added Wasm coverage for every feature above plus a combined integration test (prime counting / sum-of-squares using loops + calls + logic + modulo), all executed against the real compiled-and-run Wasm module.
- Wasm strings — String parameters + `memory.grow` (P2, part 5, completes the strings milestone):
  - Functions taking `String` parameters now work: the runner encodes the Dart string into module memory (via the exported `__alloc`, guided by the `apollovm_sig` param tags) and passes the i32 pointer. Enables `String echo(String s)`, `String greet(String name)`, etc.
  - The allocator (both the exported `__alloc` and the inline concat allocator) now **grows linear memory on demand** (`memory.size`/`memory.grow`), so large strings/concatenations no longer trap.
- Wasm strings — number→string interpolation (P2, part 4):
  - Interpolation of `int`/`double` (`"n=$n"`, `"${a + b}"`) now compiles to Wasm via host imports `env.int_to_str`/`env.double_to_str`; the host formats the number (matching the interpreter; doubles via `ASTTypeDouble.doubleToString`) and writes it into module memory.
  - Adds a synthesized, **exported `__alloc`** bump-allocator function so host imports can allocate strings in the module's memory (reentrant host→module calls), plus value-returning host imports and i64↔BigInt marshalling on the web.
- Wasm strings — String-returning functions (P2, part 3):
  - Functions returning `String` now work: the value is an i32 pointer the runner decodes back into a Dart `String`.
  - Modules are now **self-describing**: a custom `apollovm_sig` section records each public function's high-level return/parameter type tags, so the runner can marshal strings even for modules loaded from raw bytes. Emitted only when a public signature involves a `String` (pure-numeric modules stay byte-identical).
- Wasm strings — concatenation + bump allocator (P2, part 2):
  - A mutable heap-pointer **Global** (`$hp`) bump allocator; runtime string allocation via `__alloc` + `memory.copy`.
  - String `+`, adjacent string literals, and `$var` interpolation of `String` variables now compile to Wasm (left-folded binary concatenation producing a fresh `[len:i32][utf8]` string). Validated on `wasm_run` and Chrome.
  - Note: bump-and-leak (no free yet); number→string interpolation and string returns are later slices.
- Wasm linear-memory foundation + strings (P2, part 1 — `print` of string literals):
  - The generator now emits **Import / Memory / Global / Data** sections and offsets the function-index space past imported functions (a body-first two-pass build). Modules with no strings/imports remain byte-identical.
  - String literals are interned into a static data segment as `[len:i32][utf8]`; a `String` value is an `i32` pointer into the exported linear memory.
  - `print(stringLiteral)` lowers to a host import `env.print(i32)`. The runtime layer (`WasmRuntime`/`WasmModule`) now wires **host imports** at instantiation and exposes **exported memory** reads, on both the native (`wasm_run`) and browser runtimes; the runner decodes the pointer and routes to `externalPrintFunction`.
  - New `wasm.dart` memory opcodes (i32/i64 load/store, load8_u/store8, memory.size/grow/copy/fill) and section-id helpers.
- Test infrastructure — WebAssembly GC validation path:
  - Established a browser (`dart test -p chrome`) parity harness that runs generated Wasm on Chrome's own engine. The native `wasm_run` backend (wasmtime 14 / wasmi 0.31) does not support the WebAssembly GC proposal; Chrome (v119+) does.
  - Added a `wasm-gc` test tag (`dart_test.yaml`) and a WasmGC capability spike; CI's `wasm_run`-based jobs exclude the tag (`--exclude-tags wasm-gc`) while the Chrome job runs it. This gates the planned dual-target (linear-memory + WasmGC) backend work.

- Bug fixes:
  - Loop `return` propagation: a `return` inside a `for`, `while`, or `for-each` loop was ignored (the loop shadowed `runStatus` with a fresh instance and never broke on return). Returns now propagate and stop iteration correctly.
  - `ASTType` equality: `ASTTypeBool`, `ASTTypeString`, `ASTTypeObject`, `ASTTypeConstructorThis`, `ASTTypeVar`, `ASTTypeDynamic`, `ASTTypeNull`, and `ASTTypeVoid` mistakenly checked `other is ASTTypeInt`, so equal instances never compared equal. Each now checks its own type.
  - `ASTTypeMap`: building a map from a flat key/value list read from the (empty) target map instead of the input list, producing an empty map.
  - Java generator (`_escapeString`): backslashes were not escaped, producing invalid Java string literals (e.g. `"a\b"` instead of `"a\\b"`).
  - `ASTExpression.literalNumType` returned `ASTNumType.int` for `double` literals.
  - Corrected the operator symbol shown in `ASTValueString`/`ASTValueNum` comparison/equality error messages.

- Tests:
  - Increased line coverage from ~64.6% to ~70.9%.
  - Added regression tests for all the fixes above and extensive unit/integration tests for `ASTValue`, `ASTType`, `ApolloVM`, expressions, the core library, and the Wasm generator.

- Dependencies:
  - data_serializer: ^1.2.1 -> ^1.2.2
  - test: ^1.31.0 -> ^1.31.1

## 0.1.26

- `DartGrammarDefinition`:
  - Updated `getTypeByName` to treat `'const'` as an unmodifiable variable type alongside `'final'`.
  - Modified `classFieldDeclaration`, `constructorTypedParameterDeclaration`, `statementVariableDeclaration`, and `parameterDeclaration` parsers to accept both `final` and `const` tokens as optional modifiers.
  - Adjusted logic in `statementVariableDeclaration` to recognize `'const'` as unmodifiable and handle it similarly to `'final'`.

## 0.1.25

- `ApolloCodeGeneratorDart`:
  - `generateASTExpression`:
    - Fixed string template merging logic to correctly handle variable accesses and literal strings by swapping checks on `expression1` and `expression2`.
    - Improved merging of adjacent quoted strings with different quote types by adding `_tryMergeQuotedStrings` and related helper methods.
    - Added robust checks for unescaped quotes inside strings to safely convert quote types.
  - Added helper methods:
    - `_isQuotedString`, `_isSingleQuoteString`, `_isDoubleQuoteString`
    - `_canConvertQuote`, `_convertQuote`
    - `_mergeQuotedStrings`, `_tryMergeQuotedStrings`
- `DartGrammarDefinition`:
  - Refactored expression parsing to delegate expression operation precedence and logical operator handling to `computeFinalExpression`.
- `DartGrammarLexer`:
  - Refactored to extend new `BaseGrammarLexer` abstract class.
  - Moved common lexer methods and token handling to `BaseGrammarLexer`.
  - Updated whitespace and comment parsers to static methods for reuse.
- `BaseGrammarLexer` (new):
  - Added as base class for grammar lexers with common token and identifier parsing.
  - Added expression operation precedence handling via `computeFinalExpression` and `reduceExpressionBlock`.
- `Java11GrammarLexer`:
  - Refactored to extend `BaseGrammarLexer`.
  - Removed duplicated token and identifier parsing code.
  - Updated whitespace and comment parsers to static methods.
- `Java11GrammarDefinition`:
  - Refactored expression parsing to use `computeFinalExpression` for operator precedence.
- Tests:
  - Added comprehensive Dart arithmetic and logical expression tests covering operator precedence, mixed numeric types, and complex expressions.
  - Updated multiple Dart and Java11 test definitions to normalize expression grouping from `a + (b + c)` to `(a + b) + c` for consistent operator associativity.
  - Fixed string concatenation tests to correctly merge adjacent string literals and variables.
  - Updated WASM tests to fix generated bytecode for integer operations.
  - Fixed linear regression and forecast tests with corrected arithmetic expressions.
  - Improved test outputs to reflect corrected expression evaluation and string concatenation results.

## 0.1.24

- `ASTExpressionFunctionInvocation` and related classes:
  - Added mixin `WithCallChainFunction` to support chained function invocations.
  - Added field `chainFunctionInvocation` to hold chained calls.
  - Updated function invocation methods to generate chained calls in code generation (`ApolloCodeGenerator`).
  - Updated runtime execution to process chained function calls after the main call.
- `ApolloCodeGenerator`:
  - Refactored function invocation code to use `_generateChainFunctionInvocation` helper for chained calls.
- Dart grammar (`dart_grammar.dart`):
  - Updated `expressionGetterAccess` parser to parse and attach chained function invocations.


- `CoreClassPrimitive`:
  - Removed `_functionToString` field and initialization.

- `CoreClassString`:
  - Added `_functionToString` external class function returning `self.toString()`.

- `CoreClassInt`:
  - Added `_functionToString` external class function returning `self.toString()`.

- `CoreClassDouble`:
  - Added `_functionToString` external class function with custom logic:
    - If the double is an integer value, returns string with `.0` suffix.
    - Otherwise, returns standard `toString()`.

## 0.1.23

- `ASTExpressionVariableEntryAccess`:
  - Replaced `_asyncTry` with `_run2` to improve element access with proper type casting.
  - Added generic `_readElement<V>` method to read elements with type safety.
  - Updated `readIndexASTValue` and `readKeyASTValue` to return typed `ASTValue<V>`.

- `ASTExpressionFunctionInvocation` and subclasses:
  - Added support for chained function invocations via new `chainFunctionInvocation` field.
  - Updated `run` methods to invoke chained functions sequentially after the initial call.
  - Added `_callChainFunction` helper to process chained calls asynchronously.
  - Added `ASTExpressionChainFunctionInvocation` class representing chained function calls.
  - Updated `toString` methods to include chained function calls.
  - Updated constructors and parsing to support chained function invocations.

- `ASTExpressionObjectFunctionInvocation`, `ASTExpressionObjectEntryFunctionInvocation`, `ASTExpressionGroupFunctionInvocation`:
  - Updated constructors and `run` methods to support chained function invocations.
  - Added caching of function class for performance.
  - Improved error handling and function resolution with chained calls.

- `lib/src/apollovm_code_generator.dart`:
  - Updated code generator to output chained function invocations in generated code.

- Grammar updates (`dart_grammar.dart`, `java11_grammar.dart`):
  - Added parsing rules for chained function invocations (`expressionChainFunctionInvocation`).
  - Updated function invocation parsers to parse and attach chained function calls.

- `ASTValue`:
  - Added generic static method `fromValue<V>` to convert dynamic values to typed `ASTValue<V>`.
  - Added `readIndexASTValue<V>` and `readKeyASTValue<V>` methods returning typed `ASTValue<V>`.

- `CoreClassString`:
  - Added new external string functions: `replaceFirst`, `trimLeft`, `trimRight`, `padLeft`, `padRight`, `lastIndexOf`, `codeUnitAt`.
  - Registered new functions in `getFunction` with case-insensitive support.

- `ASTClass`:
  - Added `toString` override for better debug output.

## 0.1.22

- `ASTExpressionVariableEntryAccess`:
  - Refactored `run` method to use nested `resolveMapped` calls for asynchronous handling.
  - Added private helper `_asyncTry` to unify index/key reading logic with async support.
  - Added private helper `__throwReadNPE` to throw detailed `ApolloVMNullPointerException` with stack trace on read failures.
  - Improved error messages for index/key read failures including variable, index/key, size, and value details.

- `ASTExpressionObjectEntryFunctionInvocation`:
  - Added class-level documentation with code examples for usage of object entry function calls like `obj[i].fx(args)` and `obj[key].fx(args)`.

- `ASTValue`:
  - Updated `readKey` method signature to accept nullable `Object? key` parameter for better null safety.

- `ASTValueStatic`:
  - Updated `readKey` method signature to accept nullable `Object? key`.

## 0.1.21

- `CoreClassBase` and `CoreClassPrimitive`:
  - Added `_functionToString` external function returning the string representation of the instance.
- `CoreClassString`, `CoreClassInt`, `CoreClassDouble`, `CoreClassList`:
  - Added support for the `toString` core function, returning the respective `_functionToString`.

## 0.1.20

- `ASTSingleLineStatementBlock`:
  - Added new subclass of `ASTBlock` that allows only a single statement.
  - Overrides `addStatement` to enforce single statement constraint.
  - Overrides `toString` to output the single statement without braces.

- `ApolloCodeGenerator`:
  - Added support for `ASTSingleLineStatementBlock` in `generateASTNode` dispatch.
  - Added `generateASTSingleLineStatementBlock` method to generate single-line statement blocks.
  - Updated `generateASTBlock` to delegate to `generateASTSingleLineStatementBlock` if block is single-line.
  - Updated `generateASTBranchIfBlock` to generate single-line blocks without braces.

- `ApolloGenerator`:
  - Added abstract method `generateASTSingleLineStatementBlock`.
  - Added support for `ASTSingleLineStatementBlock` in `generateASTNode` dispatch.

- `ApolloGeneratorWasm`:
  - Implemented `generateASTSingleLineStatementBlock` to generate the single statement.

- Dart and Java11 grammars:
  - Added `ASTSingleLineStatementBlock` parsing support.
  - Added `codeBlockOrSingleLineBlock` parser to accept either a block or a single-line block.
  - Updated `branchIfBlock` parser to accept single-line blocks as branch bodies.

## 0.1.19

- Added new AST statement classes:
  - `ASTStatementBlock` representing a block of statements.
  - `ASTStatementFunctionDeclaration` representing a function declaration statement.

- `ApolloCodeGenerator`:
  - Added support for generating code for `ASTStatementFunctionDeclaration` and `ASTStatementBlock`.
  - Added methods `generateASTStatementFunctionDeclaration` and `generateASTStatementBlock`.

- `ApolloGenerator` interface:
  - Added abstract methods `generateASTStatementFunctionDeclaration` and `generateASTStatementBlock`.
  - Updated statement dispatch to handle `ASTStatementFunctionDeclaration` and `ASTStatementBlock`.

- `ApolloGeneratorWasm`:
  - Added `generateASTStatementBlock` implementation.
  - Added stub for `generateASTStatementFunctionDeclaration` (throws `UnimplementedError`).

- `apollovm_ast_statement.dart`:
  - Added `ASTStatementBlock` class wrapping an `ASTBlock` with proper context and run behavior.
  - Added `ASTStatementFunctionDeclaration` class wrapping an `ASTFunctionDeclaration` with run behavior registering the function in the context.

- `apollovm_ast_toplevel.dart`:
  - Extended `ASTFunctionDeclaration` with:
    - `toASTValueFunction` method to convert to `ASTValueFunction`.
    - `toFunction` method to convert to a Dart `Function` with limited support for zero or one positional parameter.
    - `resolveFunctionType` and `callFunctionTyped` helpers for function type resolution and invocation.

- `apollovm_ast_type.dart`:
  - Added `ASTTypeFunction` representing function types with optional return type and parameters.
  - Added `callCasted` helper method for generic type casting.

- `apollovm_ast_value.dart`:
  - Added `ASTValueFunction` wrapping a Dart `Function` with proper type and invocation support.
  - Implemented equality, hashCode, and string representation for `ASTValueFunction`.

- `apollovm_utils.dart`:
  - Added `resolveGeneric<T>()` helper function for generic type resolution.

- `dart_grammar.dart`:
  - Extended grammar to parse function declarations as top-level definitions and statements.
  - Added parsing support for `ASTStatementFunctionDeclaration` and `ASTStatementBlock`.
  - Allowed optional return type in function declarations.
  - Updated statement parser to include function declarations and blocks.

## 0.1.18

- `ASTExpressionObjectEntryFunctionInvocation`:
  - Added new AST expression class to represent calls to class object entry functions.
  - Implements function resolution and invocation on class instances or static context.
  - Overrides `run` and `toString` methods for execution and debugging.

- `ApolloCodeGenerator`:
  - Added support for generating code for `ASTExpressionObjectEntryFunctionInvocation`.
  - Updated `generateASTExpression` method to handle `ASTExpressionObjectEntryFunctionInvocation`.

- `ApolloGenerator` interface:
  - Added abstract method `generateASTExpressionObjectEntryFunctionInvocation`.

- `ApolloGeneratorWasm`:
  - Added stub implementation for `generateASTExpressionObjectEntryFunctionInvocation` throwing `UnimplementedError`.

- Dart and Java11 grammars:
  - Added parsing rule `expressionObjectEntryFunctionInvocation` to support syntax for object entry function invocation expressions.

## 0.1.17

- Added `ApolloImportManager` to manage package/library imports and resolve core packages.
- `VMContext`:
  - Made sealed class.
  - Added `importManager` field and `import` method to support import resolution and delegation to parent contexts.
  - Updated function and external function lookup to consider imported functions.
- Added `VMScopeContext` as a final subclass of `VMContext` for scoped runtime contexts.
- Updated `VMClassContext` and other runtime contexts to be final and use `VMScopeContext` for nested scopes.
- `ASTStatementImport`:
  - New AST node to represent import statements.
  - Supports running import in a context, throwing on failure.
- `ASTRoot`:
  - Supports tracking and running import statements.
  - Considers imported functions in function resolution.
- `ApolloRunner`:
  - Added `importManager` field and initialization with default import manager.
  - Supports auto-import of `dart:math` core package.
  - Passes `importManager` to execution and function lookup calls.
- `CorePackageBase` and `CorePackageMath`:
  - Added `path` getter for core package identification.
- Code generators (`dart`, `java11`, `wasm`):
  - Added support for generating import statements (`ASTStatementImport`).
- Dart and Java11 grammar:
  - Added parsing of import statements into `ASTStatementImport`.
- Test framework:
  - Added support for `auto-import-dart-math` attribute in test XML.
  - Tests updated to import `dart:math` and use `pow` function.
- Various runtime and AST classes:
  - Updated to use `VMScopeContext` instead of base `VMContext` for nested scopes.
  - Updated `VMObject` field value methods to use `VMScopeContext`.
- Minor fixes and improvements in import handling, context management, and code generation.

## 0.1.16

- `DartGrammarDefinition`:
  - Changed type of `finalExpressionOp` from `ASTExpressionOperation?` to `ASTExpression?`.
  - Updated cast of `expressionOp` from `ASTExpressionOperation` to `ASTExpression`.

## 0.1.15

- `ApolloCodeGenerator`:
  - `generateASTValueDouble`: replaced manual double string formatting with `ASTTypeDouble.doubleToString` for consistent double string representation.

- `ASTStatementVariableDeclaration`:
  - `_runImpl2`: updated type cast check to allow dynamic type to bypass cast validation.

- `ASTTypeDouble`:
  - Added static method `doubleToString` to format double values consistently, optionally allowing scientific notation.
  - Updated `toString` method of `ASTTypeNum` to return `'num'` instead of `'double'`.

- `ASTValueAsString` and `ASTValuesListAsString`:
  - Updated string conversion to use `valueToString` method that formats doubles using `ASTTypeDouble.doubleToString`.

- `CorePackageMath`:
  - Updated math function external static function wrappers to explicitly type parameters as `num` and return `ASTTypeDouble.instance` for functions returning double values.

- Test framework (`apollovm_languages_test_definition.dart`):
  - Moved output printing before output assertion in `_testCall` for clearer test logs.

## 0.1.14

- Added new `ASTExpression` subclass `ASTExpressionNegative` to represent unary negative expressions.
- Added new `ASTExpression` subclass `ASTExpressionGroupFunctionInvocation` to represent function calls on grouped expressions (e.g., `(-d).toStringAsFixed(4)`).
- `ApolloCodeGenerator`:
  - Updated `generateASTExpression` to handle `ASTExpressionNegative` and `ASTExpressionGroupFunctionInvocation`.
  - Added methods `generateASTExpressionNegative` and `generateASTExpressionGroupFunctionInvocation`.
  - Refactored function invocation code into private `_generateFunctionInvocation` helper.
- `ApolloGenerator` interface:
  - Added abstract methods `generateASTExpressionNegative` and `generateASTExpressionGroupFunctionInvocation`.
  - Updated `generateASTExpression` to support new expression types.
- `apollovm_ast_expression.dart`:
  - Added implementation of `ASTExpressionNegative` with type resolution, runtime evaluation, and string representation.
  - Added implementation of `ASTExpressionGroupFunctionInvocation` with function resolution and invocation logic.
- Dart and Java11 grammars:
  - Added parsing support for unary negative expressions (`-expr`).
  - Added parsing support for group function invocations (e.g., `(expr).func(args)`).
- `ApolloGeneratorWasm`:
  - Added stub implementations for `generateASTExpressionNegative` and `generateASTExpressionGroupFunctionInvocation`.
  - Updated expression generation dispatch to handle new expression types.

## 0.1.13

- `ASTStatementWhileLoop`:
  - Added new AST node class representing a while loop statement.
  - Implemented `run` method to execute the loop with proper context handling.
  - Added type resolution returning `ASTTypeVoid.instance`.
  - Added children and node resolution methods.

- `ApolloCodeGenerator`:
  - Added support for generating code for `ASTStatementWhileLoop` in `generateASTStatement`.
  - Implemented `generateASTStatementWhileLoop` method to generate while loop source code.

- `ApolloGenerator`:
  - Added abstract method `generateASTStatementWhileLoop`.
  - Added dispatch for `ASTStatementWhileLoop` in `generateASTStatement`.

- `DartGrammarDefinition`:
  - Added `statementWhileLoop` parser to parse while loop statements.
  - Integrated `statementWhileLoop` into the main `statement` parser.

- `Java11GrammarDefinition`:
  - Added `statementWhileLoop` parser to parse while loop statements.
  - Integrated `statementWhileLoop` into the main `statement` parser.

- `ApolloGeneratorWasm`:
  - Added stub for `generateASTStatementWhileLoop` method throwing `UnimplementedError`.
  - Added dispatch for `ASTStatementWhileLoop` in `generateASTStatement`.

- Tests:
  - Added new test `dart_basic_printFibonacci.test.xml` demonstrating while loop usage in Dart source and generated code.

## 0.1.12

- `ASTInvocableDeclaration`:
  - Replaced `ASTFunctionDeclaration` with generic `ASTInvocableDeclaration` for function and constructor declarations.
  - Added `ASTClassConstructorDeclaration` for class constructors with support for `this` parameters.
  - Added `resolveRuntimeType` method to support runtime type resolution with context and node.
  - Updated `call` and `run` methods to support async and context-aware execution.
  - Added `initializeVariables` for constructor variable initialization.

- `ASTParametersDeclaration`:
  - Made generic over parameter type `P`.
  - Added `ASTConstructorParametersDeclaration` and `ASTFunctionParametersDeclaration` subclasses.
  - Updated parameter accessors and type checks to use generic parameter type.

- `ASTParameterDeclaration`:
  - Added `ASTConstructorParameterDeclaration` with `thisParameter` flag.
  - Added extensions for filtering `this` parameters.

- `ASTFunctionSet` and `ASTConstructorSet`:
  - Introduced generic base `ASTInvokableSet` with single and multiple implementations.
  - Added `ASTConstructorSet` for constructors, similar to function sets.

- `ASTClassNormal`:
  - Added support for constructors with `ASTConstructorSet`.
  - Added methods to add, get, and check constructors by name and signature.
  - Updated `resolveNode` to resolve constructors.

- `ASTRoot`:
  - Updated `getFunction` to return constructors if matching class name and signature.

- `ASTExpression` and `ASTValue`:
  - Added `resolveRuntimeType` and `getHashcodeValue` methods for runtime type and value hashing.
  - Updated equality and hashCode to use `getHashcodeValue`.

- `ASTExpressionFunctionInvocation` and subclasses:
  - Updated to use `ASTInvocableDeclaration` for function retrieval.
  - Updated `run` method to support async and context-aware invocation.

- `ASTExpressionObjectGetterAccess`:
  - Updated getter retrieval and runtime type resolution to support async and context-aware evaluation.
  - Added `_runGetter` helper for getter invocation.

- `ASTStatementVariableDeclaration`:
  - Added `unmodifiable` flag.
  - Updated type resolution and run implementation to use `resolveRuntimeType`.

- `ASTType`:
  - Added `ASTTypeConstructorThis` singleton for constructor `this` parameter.
  - Added `resolveRuntimeType` method.

- `ASTVariable`:
  - Added `resolveRuntimeType` method.

- `CorePackageBase` and `CoreClassMixin`:
  - Updated external function and class function creation to use `ASTFunctionParametersDeclaration`.

- `CoreClassList`:
  - Added `first` and `last` getters with runtime component type resolution.
  - Added empty constructor list and related methods.

- `DartGrammarDefinition` and `Java11GrammarDefinition`:
  - Added parsing support for class constructors with parameters and optional blocks.
  - Updated function and constructor parameter parsing to use `ASTFunctionParametersDeclaration` and `ASTConstructorParametersDeclaration`.
  - Added parsing for `this` constructor parameters.

- `ApolloCodeGeneratorDart` and `ApolloCodeGeneratorJava11`:
  - Added `generateASTClassConstructorDeclaration` method to generate constructor code.
  - Updated function parameter generation to use generic parameter declaration.

- `ApolloParserWasm`:
  - Updated WASM function parsing to use `ASTFunctionParametersDeclaration`.

- `Test`:
  - Added new test `dart_basic_linearRegression.test.xml` with Dart source for linear regression and forecast.
  - Added new test `dart_basic_calculateShippingCost.test.xml` for shipping cost calculation.
  - Updated test runner to include new tests.

## 0.1.11

- `ASTValueNum`:
  - `from` method:
    - Added optional `asDouble` parameter to control numeric type coercion.
    - Improved parsing logic to preserve numeric intent from strings containing decimal points or exponents by forcing double representation.
    - Added error handling for unsupported input types when `asDouble` is specified.

- Added `ASTExpressionNullValue` class to represent `null` literal expressions.
- `ASTScopeVariable`:
  - Special handling for variable named `'null'` to resolve as `ASTValueNull`.
- `ApolloCodeGenerator`:
  - Added `generateASTExpressionNullValue` method to generate code for `null` expressions.
  - Updated `generateASTExpression` to handle `ASTExpressionNullValue`.
  - `generateASTValueDouble`:
    - Fixed formatting of double values to ensure consistent decimal representation.
    - Added handling to convert scientific notation doubles to fixed decimal format with appropriate fraction digits.
  - Added helper method `fractionDigitsFromScientificNotation` to determine the number of fraction digits needed for doubles in scientific notation.

- `ApolloGenerator` interface:
  - Added `generateASTExpressionNullValue` method.
  - Updated `generateASTExpression` to handle `ASTExpressionNullValue`.
- `ApolloRunner`:
  - Added optional `importCorePackageMath` parameter to constructor and `createRunner` method.
  - When `importCorePackageMath` is true, maps math functions from `CorePackageMath` to external functions.
- `CorePackageMath`:
  - New core package providing Dart `dart:math` functions as external functions for ApolloVM.
  - Includes `pow`, `sqrt`, `sin`, `cos`, `tan`, `asin`, `acos`, `atan`, `atan2`, `log`, `exp`, `abs`, `min`, `max`.
- Language grammars (`dart`, `java11`):
  - Added parsing support for `null` literal expressions producing `ASTExpressionNullValue`.
- Language runners (`dart`, `java11`, `wasm`):
  - Added support for `importCorePackageMath` parameter in constructors.
- `ApolloGeneratorWasm`:
  - Added stub for `generateASTExpressionNullValue` throwing `UnimplementedError`.
  - Updated `generateASTExpression` to handle `ASTExpressionNullValue`.
- Test framework:
  - Added new test `dart_basic_stdv.test.xml` demonstrating usage of math functions (`pow`, `sqrt`) and `null` checks.
  - Updated test runner to create runners with `importCorePackageMath: true` to enable math functions in tests.

## 0.1.10

- `ASTAssignmentOperator`:
  - Added new operator `divideAsInt` with symbol `'~/'`.
  - Updated `asASTExpressionOperator` getter to support `divideAsInt`.
  - Updated `getASTAssignmentOperator` and `getASTAssignmentOperatorText` to handle `divideAsInt` and its assignment form `'~/='`.
- `ASTExpressionVariableAssignment`:
  - Added support for `divideAsInt` operator in evaluation and string representation.
- Dart grammar (`dart_grammar.dart`):
  - Extended `assigmentOperator` parser to recognize `'~/='` operator.
- Java11 grammar (`java11_grammar.dart`):
  - No changes for `divideAsInt` operator (remains unsupported).

## 0.1.9

- `ASTExpressionListLiteral`:
  - `resolveType`: updated to return `ASTTypeArray` of the specified type or deduced common element type.
  - `children`: fixed to include `type` correctly.

- `ASTStatementVariableDeclaration`:
  - Constructor enhanced to handle `ASTExpressionListLiteral` values with type adjustments or cast exceptions.

- `ASTStatementForEach`:
  - Added `variableType` field.
  - Constructor updated to accept `variableType`.

- `ASTType`:
  - Added `commonType` method to find common compatible type between two types.

- `ASTTypeArray`:
  - `toValue`: improved to cast `ASTValueArray` to correct generic type if needed.

- `ASTValueArray`:
  - Added `cast` method to convert to another generic type with optional component type.

- Dart grammar (`dart_grammar.dart`):
  - `statementForEach` parser updated to parse explicit variable type before variable name.
  - `expressionListLiteral` parser updated to infer common element type if not specified.

- Java11 grammar (`java11_grammar.dart`):
  - `statementForEach` parser updated to parse explicit variable type before variable name.

- Tests:
  - Added Dart test for `findMax(List<int> numbers)` function with multiple test cases including empty list handling.

## 0.1.8

- `ASTStatementForEach`:
  - Added new AST statement class representing a for-each loop with a variable name, iterable expression, and loop block.
  - Implements `run` method to iterate over an iterable AST value, declaring the loop variable in a nested context and running the loop block.
  - Resolves type as `void`.

- `ApolloCodeGenerator`:
  - Added support for generating code for `ASTStatementForEach` in `generateASTStatement`.
  - Implemented `generateASTStatementForEach` method to output a for-in loop syntax with variable declaration and loop block.

- `ApolloGenerator`:
  - Added abstract method `generateASTStatementForEach`.
  - Updated `generateASTStatement` to dispatch to `generateASTStatementForEach` for `ASTStatementForEach`.

- Dart language grammar (`dart_grammar.dart`):
  - Added parser `statementForEach` to parse Dart-style for-each loops (`for (var x in iterable) { ... }`).
  - Added helper parser `_forEachVariableDecl` to parse optional `var` or `final` before variable name.

- Java language grammar (`java11_grammar.dart`):
  - Added parser `statementForEach` to parse Java-style for-each loops (`for (Type var : iterable) { ... }`).

## 0.1.7

- CI:
  - `.github/workflows/dart.yml`: updated `actions/checkout` from v3 to v6 and `codecov/codecov-action` from v3 to v5.

- `apollovm.dart`:
  - Exported new utility file `src/apollovm_utils.dart`.

- `apollovm_runner.dart`:
  - `ApolloRunner`:
    - `executeClassMethod`: changed to async, added parameter normalization before execution.
    - Added `normalizeParameters` method to normalize positional and named parameters against AST function declarations.
    - `executeFunction`: added parameter normalization for top-level functions.
    - Improved parameter handling for function execution.

- `apollovm_utils.dart` (new):
  - Added utilities for generic typed list conversion and case-insensitive map key lookup.
  - Extensions on `List` for typed list creation and on `Map` for case-insensitive key lookup.

- `apollovm_ast_toplevel.dart`:
  - `ASTFunctionDeclaration`:
    - Added `normalizeParameters`, `normalizePositionalParameters`, and `normalizeNamedParameters` methods to convert and normalize parameters according to function declarations.
  - Added extension `IterableASTFunctionDeclarationExtension` with `resolveBestMatchBySignature` to select best matching function overload by parameter signature.

- `apollovm_ast_type.dart`:
  - `ASTType`:
    - Added `fromType` factory to create ASTType from Dart `Type`.
    - Added `toASTValue` method to convert native values to ASTValue according to type.
  - Added `toASTValue` overrides in primitive and collection types (`ASTTypeBool`, `ASTTypeNum`, `ASTTypeInt`, `ASTTypeDouble`, `ASTTypeString`, `ASTTypeNull`, `ASTTypeVoid`, `ASTTypeArray`, `ASTTypeArray2D`, `ASTTypeMap`, `ASTTypeFuture`).
  - Added static `fromType` methods for `ASTTypeArray` and `ASTTypeMap` to create instances from Dart generic types.
  - `ASTTypeArray` and `CoreClassList`:
    - Added typed singleton instances for common generic types (e.g., `List<String>`, `List<int>`, etc.).
    - Added factory constructors and `fromType` methods to resolve types generically.
  - `ASTTypeMap`:
    - Added `fromType` method for common map generic types.
  - `ASTTypeFuture`:
    - Added `toASTValue` override to handle conversion from native or future values.

- `apollovm_ast_value.dart`:
  - `ASTValue.from` factory:
    - Added support for `ASTTypeBool` to create `ASTValueBool`.

- `apollovm_core_base.dart`:
  - `ApolloVMCore.getClass`:
    - Added optional `generics` parameter.
    - `List` class resolution now uses `CoreClassList.fromType` with generic type.
  - `CoreClassList`:
    - Converted to generic class `CoreClassList<T>`.
    - Added typed singleton instances for common generic types.
    - Added `fromType` static method to resolve generic list classes.
    - Constructor updated to accept generic type and resolve `ASTTypeArray` accordingly.

- `wasm_runner.dart`:
  - `ApolloRunnerWasm`:
    - Added parameter normalization before calling Wasm functions.

- `wasm_runtime.dart`:
  - Added `ensureBooted()` method and `lastBootError` getter to `WasmRuntime` interface.

- `wasm_runtime_dart_html.dart`, `wasm_runtime_generic.dart`, `wasm_runtime_web.dart`:
  - Implemented `ensureBooted()` as no-op and `lastBootError` as null.

- `wasm_runtime_io.dart`:
  - Added boot logic with error capture.
  - Implemented `ensureBooted()` to call boot.
  - Added `lastBootError` getter.

- Tests (`apollovm_languages_test_definition.dart`):
  - Updated `_parseJsonList` to return untyped `List` without generic type conversion.
  - Removed redundant generic list conversion helpers from test file.
  - Updated tests to call `.toListOfType()` extension for typed list checks.

- Tests (`apollovm_wasm_test.dart`):
  - Added call to `wasmRuntime.ensureBooted()` before checking support.
  - On unsupported runtime, print last boot error for diagnostics.

## 0.1.6

- Added support for external getters in `ApolloVM`:
  - New class `ApolloExternalGetterMapper` to map Dart getters to ApolloVM.
  - Added `getGetter` and `getMappedExternalGetter` methods in `VMContext` for getter resolution.
  - Extended `ASTBlock` with getter management (`addGetter`, `getGetter`, etc.).
  - Added `ASTGetterDeclaration` and related classes (`ASTClassGetterDeclaration`, `ASTExternalGetter`, `ASTExternalClassGetter`) to represent getters in the AST.
  - Added `ASTExpressionGetterAccess` base class and subclasses `ASTExpressionLocalGetterAccess` and `ASTExpressionObjectGetterAccess` for getter expressions.
  - Updated `DartGrammarDefinition` to parse getter access expressions.
  - Updated `ApolloCodeGenerator` and `ApolloGenerator` interfaces and implementations to generate code for getter access expressions.
  - Added `externalGetterMapper` field to `VMContext` to support external getter mapping.

- Core library updates:
  - Added `CoreClassList` class implementing core `List` type support with external class functions and getters for common list operations (`add`, `remove`, `length`, `isEmpty`, `sublist`, etc.).
  - Refactored core class base and primitive classes to use `CoreClassMixin` for external function and getter creation.

## 0.1.5

- `ASTExpressionOperator`:
  - Added new operators: `remainder`, `and`, `or`.
  - Updated `getASTExpressionOperator` and `getASTExpressionOperatorText` to support `%`, `&&`, and `||`.

- `ASTExpressionOperation`:
  - Updated `resolveType` to handle `remainder`, `and`, and `or` operators.
  - Added evaluation methods:
    - `operatorRemainder` for `%` operator supporting int and double operands.
    - `operatorAnd` and `operatorOr` for logical `&&` and `||` with boolean coercion.
  - Added private helper `_toBoolean` to convert various `ASTValue` types to boolean.
  - Updated `throwOperationError` to handle new operators.

- `ASTValue` and subclasses:
  - Added `%` operator support in `ASTValueNum`, `ASTValueInt`, and `ASTValueDouble`.
  - Fixed incorrect error messages in base `ASTValue` operator overrides.
  - Added `operator ~/(ASTValue other)` implementations in `ASTValueInt` and `ASTValueDouble`.
  - Updated operator return types for numeric operations to be more specific (`ASTValueNum`).

- `DartGrammarDefinition`:
  - Extended `expressionOperator` parser to recognize `%`, `&&`, and `||`.
  - Updated expression parsing logic to:
    - Split expressions into blocks separated by logical operators `&&` and `||`.
    - Resolve `%` operator with higher precedence within blocks.
    - Correctly build AST for logical expressions combining blocks with `&&` and `||`.

- `WasmGenerator`:
  - Added default case throwing `UnsupportedError` for unsupported operators in WASM code generation.

## 0.1.4

- `ASTTypeVar`:
  - Added `unmodifiable` field to distinguish `var` and `final` types.
  - Added static instance `instanceUnmodifiable` for `final`.
  - Updated constructor to accept `unmodifiable` flag and set name accordingly.
  - Updated `toString` and equality to reflect `unmodifiable` state.

- `ApolloVMCore`:
  - Added support for `double` and `Double` core classes returning `CoreClassDouble`.

- `CoreClassPrimitive`:
  - Added helper `_externalClassFunctionArgs2` for external class functions with two parameters.

- `CoreClassString`:
  - Added many new external class functions:
    - `length`, `isEmpty`, `isNotEmpty`
    - `substring`, `indexOf`, `startsWith`, `endsWith`
    - `trim`, `split`, `replaceAll`
  - Updated `getFunction` to support these new string functions.

- `CoreClassInt`:
  - Added external static function `tryParse`.
  - Added external class functions:
    - `compareTo`, `abs`, `sign`, `clamp`, `remainder`, `toRadixString`, `toDouble`
  - Updated `getFunction` to support new int functions.

- Added new class `CoreClassDouble`:
  - External static functions: `parseDouble` (alias `parse`), `tryParse`, `valueOf`.
  - External class functions: `compareTo`, `abs`, `sign`, `clamp`, `remainder`,
    `toStringAsFixed`, `toStringAsExponential`, `toStringAsPrecision`,
    `toInt`, `round`, `floor`, `ceil`, `truncate`.
  - Implements `getFunction` to provide these functions.

- `ApolloCodeGeneratorDart`:
  - Improved string literal concatenation handling:
    - Added support for concatenating multiple string literals including raw and multiline strings.
    - Added helper `writeAllStrings` to write concatenated string parts correctly.
    - Improved splitting and merging of string literal blocks to avoid unnecessary concatenations.
    - Preserves multiline string formatting and raw string prefixes.

- `DartGrammarDefinition`:
  - Added support for `final` keyword returning `ASTTypeVar(unmodifiable: true)`.
  - Updated `literalString` parser to support concatenation of multiple string literals into `ASTValueStringConcatenation`.

- `Java11GrammarDefinition`:
  - Added support for `final` keyword returning `ASTTypeVar(unmodifiable: true)`.

## 0.1.3

- `DartGrammarDefinition`:
  - `getTypeByName`: added support for Dart types `void` and `bool`.

- `DartGrammarLexer`:
  - `stringContentQuotedLexicalTokenEscaped`: added handling of unnecessary escape sequences for characters `(`, `)`, `{`, `}`, and space in string literals.

- Tests:
  - Added `dart_basic_sumOrDouble.test.xml` with a test for a Dart function `sumOrDouble`.
  - Added `dart_basic_main_print_multi_line.test.xml` testing multi-line string printing.
  - Added `dart_basic_main_print_unnecessary_escape.test.xml` testing string literals with unnecessary escape sequences and ASCII art printing.

## 0.1.2

- `ApolloCodeGenerator` and `ApolloCodeGeneratorDart`:
  - `generateASTExpressionOperation`: updated to conditionally group complex expressions with parentheses based on operator and presence of literal strings to improve expression formatting and string interpolation merging.
  - Improved string concatenation merging for `add` operator when involving variables and literal strings.

- `ASTExpression` and subclasses (`ASTExpressionOperation`, `ASTExpressionVariableAssignment`, `ASTExpressionVariableDirectOperation`, `ASTExpressionNegation`, `ASTExpressionFunctionInvocation`, etc.):
  - Added `isComplex` getter to distinguish complex expressions.
  - Added `hasLiteralString` and `hasDescendantLiteralString` to detect literal strings in expression trees.
  - Updated `toString` methods to support optional grouping with parentheses for clarity.
  - Updated `ASTExpressionOperation.toString` to optionally wrap expressions in parentheses.
  - Updated `ASTExpressionVariableAssignment` and `ASTExpressionVariableDirectOperation` to provide detailed `toString` implementations reflecting operators.
  - Added `childrenOperations` and `descendantChildrenOperations` helpers for expression traversal.

- `ASTAssignmentOperator` enum:
  - Added `symbol` field for operator symbol representation.

## 0.1.1

- `lib/apollovm.dart`:
  - Added library-level documentation describing ApolloVM as a portable VM supporting Dart, Java, and WebAssembly compilation.
  - Changed `library apollovm;` to a library directive without a name.

- AST classes (`lib/src/ast/`):
  - Updated `children` getters to use null-aware spread operators (`...?` and `?`) for optional fields in:
    - `ASTExpressionListLiteral`
    - `ASTExpressionMapLiteral`
    - `ASTStatementVariableDeclaration`
    - `ASTBranchIfElseBlock`
    - `ASTBranchIfElseIfsElseBlock`
    - `ASTType`
    - `ASTTypeGenericVariable`

- `pubspec.yaml`:
  - Updated dependencies:
    - `petitparser` from `^6.1.0` to `^7.0.2`
    - `lints` from `^3.0.0` to `^6.1.0`
    - `dependency_validator` from `^3.2.3` to `^5.0.5`
    - `xml` from `^6.5.0` to `^6.6.1`

- Tests (`test/apollovm_languages_extended_test.dart`, `test/apollovm_version_test.dart`):
  - Added `library;` directive at the top of test files for consistency.

## 0.1.0

- `WasmRuntime`:
  - Added `WasmModuleFunction` typedef to represent a WebAssembly-exported function with metadata including the Dart function and a `varArgs` flag.
  - Updated `WasmModule.getFunction` signature to return `WasmModuleFunction<F>?` instead of just `F?`.

- `WasmRunnerWasm`:
  - Updated function invocation logic in `ApolloRunnerWasm` to handle `WasmModuleFunction` with `varArgs` flag.
  - Added special handling for functions with no arguments and functions expecting a single `List` argument.

- `wasm_runtime_generic.dart`:
  - Updated `WasmModuleGeneric.getFunction` to return `null` as `WasmModuleFunction<F>?`.

- `wasm_runtime_io.dart`:
  - Updated `WasmModuleIO.getFunction` to return a `WasmModuleFunction` with `varArgs: true`.

- `wasm_runtime_dart_html.dart`:
  - Deprecated `WasmRuntimeDartHTML` in favor of `WasmRuntimeWeb`.
  - Updated `WasmModuleBrowser.getFunction` to return a `WasmModuleFunction` with `varArgs: true`.
  - Updated `createWasmRuntime` to return `WasmRuntimeDartHTML` with deprecation warning.

- `wasm_runtime_web.dart`:
  - New `WasmRuntimeWeb` implementation using `dart:js_interop` and `web` package.
  - Added JS interop bindings for WebAssembly APIs using extension types.
  - Implemented `WasmModuleBrowser` wrapping `_WasmInstance` with proper JS interop.
  - `getFunction` returns a Dart function wrapping JS function calls with argument conversion and `varArgs: false`.
  - Added utilities to convert JS BigInt to Dart `num` or `BigInt`.
  - Updated `createWasmRuntime` to return `WasmRuntimeWeb`.
  - Added extensions for JS function invocation and JSAny type checks and casts.

- `pubspec.yaml`:
  - Added dependency on `web: ^1.1.1`.

- Tests:
  - Added new tests `operation3` and `operation4` verifying multi-parameter Dart functions compiled to Wasm and executed correctly.

## 0.0.54

- Updated minimum Dart SDK constraint to `>=3.10.0 <4.0.0`.
- Dependency updates:
  - `swiss_knife`: ^3.3.14
  - `async_extension`: ^1.2.22
  - `data_serializer`: ^1.2.1
  - `petitparser`: ^6.1.0
  - `collection`: ^1.19.1
  - `args`: ^2.7.0
  - `wasm_run`: ^0.1.0+2
  - `crypto`: ^3.0.7
  - `path`: ^1.9.1
  - `test`: ^1.31.0


- Reformatted code for Dart 3.10+

- `lib/src/languages/wasm/wasm_runtime_browser.dart`
  - Suppress deprecated `dart:html` usage warning with
    `// ignore: deprecated_member_use` import directive

## 0.0.53

- wasm_run: ^0.1.0+1

## 0.0.52

- New `ASTExpressionVariableDirectOperation` (`++` and `--` operators).

- New `StrictType` interface for `equalsStrict` over `ASTTypeInt` and `ASTTypeDouble`.

- `ApolloGeneratorWasm`:
  - Improve auto casting to int32/int64 and float32/float64.
  - Implemented `generateASTExpressionVariableDirectOperation`.

## 0.0.51

- sdk: '>=3.3.0 <4.0.0'

- swiss_knife: ^3.2.0
- data_serializer: ^1.1.0
- petitparser: ^6.0.2
- path: ^1.9.0

- lints: ^3.0.0
- dependency_validator: ^3.2.3
- test: ^1.25.2
- xml: ^6.5.0

## 0.0.50

- `WasmRuntime`: new VM implementation.
- `wasm_runtime_io.dart`:
- Dart CI: wasm_run:setup (install dynamic library)
- wasm_run: ^0.0.1+3

## 0.0.49

- `ASTTypeDouble`:
  - `acceptsType`: now also accepts an `ASTTypeInt`.
- `wasm_generator.dart`:
  - Fix `isBits64`.
- Improve Wasm test coverage.

## 0.0.48

- `ASTNode`: 
  - Now is a mixin.
  - `getNodeIdentifier`: added optional parameter `requester`.
  - Added `children` and `descendantChildren`.
- `ASTFunctionDeclaration`:
  - `getNodeIdentifier`: now can also resolve identifiers inside statements.
 
- Wasm:
  - Encode function names with UTF-8.
  - `Wasm64`: added `i64WrapToi32`.
- `WasmContext`:
  - Added `returns` state. 
- `ApolloGeneratorWasm`:
  - Added `_autoConvertStackTypes`.
  - `generateASTStatementReturnValue` and `generateASTStatementReturnVariable`:
    - Auto cast returning types. 

- Dart CI: added job `test_exe`.

## 0.0.47

- Improve variable type resolution while compiling to Wasm.

## 0.0.46

- Improve type resolution of `ASTTypeVar`.
- Optimize some `async` methods.

## 0.0.45

- `ASTBranchIfElseBlock` and `ASTBranchIfElseIfsElseBlock`:
  - `blockElse`: optional.
- `ASTParametersDeclaration`:
  - Added `allParameters`.
- `ASTTypeInt` and `ASTTypeDouble`:
  - Added `bits`
  - Added `ASTTypeInt.instance32` and `ASTTypeInt.instance64`.
  - Added `ASTTypeDouble.instance32` and `ASTTypeDouble.instance64`.
- `ASTValueNum`:
  - Added field `negative`.

- `ApolloGeneratorWasm`:
  - Changed to 64 bits.
  - `Wasm`: split in `Wasm32` and `Wasm64` with improved opcodes.
  - Allow operations with different types (auto casting).
  - Handle `unreachable` end of function cases.
  - Implemented:
    - `generateASTValue`, `generateASTValueDouble`, `generateASTValueInt`.
    - `generateASTExpressionVariableAssignment`, `generateASTStatementExpression`
    - `generateASTBranchIfBlock`, `generateASTBranchIfElseBlock`, `generateASTBranchIfElseIfsElseBlock`.
    - `generateASTStatementReturnWithExpression`, `generateASTStatementReturn`, `generateASTStatementReturnValue`.

- `ApolloParserWasm`:
  - Identify if an `ASTTypeInt` or `ASTTypeDouble` type is a `32` or `64` bits. 

- `ApolloRunnerWasm`:
  - Use the parsed Wasm functions (AST) to normalize the parameters before calling the Wasm function.  

- `WasmModule`:
  - Added `resolveReturnedValue`.
    - Browser implementation: when the function returns a `f64`, the JS `bigint` needs to be converted to a Dart `BigInt`.
- New `WasmModuleExecutionError`.

## 0.0.44

- `pubspec.yaml`: update description.

## 0.0.43

- `ApolloRunner`:
  - `getFunctionCodeUnit`: fix returned codeUnit when `allowClassMethod = true`.

## 0.0.42

- New `SourceCodeUnit` and `BinaryCodeUnit`.
  - `CodeUnit` now is `abstract`:
    - Renamed field `source` to `code`.
- Using `SourceCodeUnit` instead of `CodeUnit` when necessary.
- `ApolloParser` renamed to `ApolloCodeParser`:
  - Allows binary code parsing (not only strings).
  - New `ApolloSourceCodeParser`.
- `ApolloRunner`:
  - Added `getFunctionCodeUnit`.
- Using `Leb128` from package `data_serializer`.
- `BytesOutput` now extends `BytesEmitter` (from `data_serializer`).
- `ApolloGeneratorWasm`:
  - `generateASTExpressionOperation`: allow operations with different types (auto casting from `int` to `double`).
- New `WasmRuntime` and `WasmModule`.
  - Implementation: `WasmRuntimeBrowser`.
- New `WasmModuleLoadError`.
- `WasmContext`:
  - Added stack status to help code generation. 

- data_serializer: ^1.0.11
- wasm_interop: ^2.0.1
- crypto: ^3.0.3
- path: ^1.8.3

## 0.0.42+alpha

- Renamed `ApolloLanguageRunner` to `ApolloRunner`.
- Organize runners implementation files.

## 0.0.41

- `README.md`: added Wasm example.
- Minor fixes.

## 0.0.40

- New `ApolloGeneratorWasm`.
  - Basic support to compile the AST tree to Wasm.
- New `BytesOutput` for binary code generation.

- data_serializer: ^1.0.10

## 0.0.39

- `ApolloVMNullPointerException` and `ApolloVMCastException` now extends `ApolloVMRuntimeError`.
- AST implementation:
  - Changes some `StateError` while executing to `ApolloVMRuntimeError`.
- New abstract `ApolloCodeUnitStorage`:
  - Implementations:
    - `ApolloSourceCodeStorage`, `ApolloSourceCodeStorageMemory`.
    - `ApolloBinaryCodeStorage`, `ApolloBinaryCodeStorageMemory`.
    - `ApolloGenericCodeStorageMemory`.
- `ApolloGenerator` now defines the output type.
- New `GeneratedOutput`.

## 0.0.38

- `pubspec.yaml`:
  - Added issue_tracker
  - Added topics.
  - Added screenshots.
- `README.md`:
  - Added `Codecov` badge and link.

## 0.0.37

- Update `pubspec.yaml` description.
- `README.md`: added TODO list.

## 0.0.36

- `ApolloCodeGenerator`:
  - `generateASTValueStringExpression`: try to preserve single quotes in concatenations sequence.
- Java 11:
  - Added support for `ArrayList` and `HashMap` literals. 

## 0.0.35

- `ASTRoot`:
  - Added `getClassWithMethod`.
- `CodeNamespace`:
  - Added `getCodeUnitWithClassMethod`.
- `ApolloLanguageRunner`:
  - `executeFunction`: added parameter `allowClassMethod`.
- Added `ASTExpressionListLiteral` and `ASTExpressionMapLiteral`:
  - Support in `dart` and `java` grammar.

## 0.0.34

- `ApolloVM`:
  - `loadCodeUnit` now throws a `SyntaxError` with extended details.
- `ParseResult`:
  - Added fields `codeUnit`, `errorPosition` and `errorLineAndColumn`.
  - Added getters `errorLine` and `errorMessageExtended`
- Added `ASTExpressionNegation`:
  - Added support for `dart` and `java11`. 

## 0.0.33

- `ASTNode` implementations:
  - Implement `toString` with a pseudo-code version of the node to facilitate debugging. 
- Fixed parsing of comments in Dart and Java 11.

## 0.0.32

- Dart CI: update and optimize jobs.

- sdk: '>=3.0.0 <4.0.0'

- swiss_knife: ^3.1.5
- async_extension: ^1.2.5
- petitparser: ^6.0.1
- collection: ^1.18.0
- args: ^2.4.2
- lints: ^2.1.1
- test: ^1.24.6
- xml: ^6.4.2
- path: ^1.8.3

## 0.0.31

- Improved GitHub CI:
  - Added browser tests. 
- Optimize imports.
- Clean code and new lints adjusts.
- sdk: '>=2.15.0 <3.0.0'
- swiss_knife: ^3.1.1
- async_extension: ^1.0.9
- petitparser: ^5.0.0
- collection: ^1.16.0
- args: ^2.3.1
- lints: ^2.0.0
- dependency_validator: ^3.2.2
- test: ^1.21.4
- pubspec: ^2.3.0
- xml: ^6.1.0
- path: ^1.8.2

## 0.0.30

- Using `async_extension` to optimize async calls.
  - Removed internal extensions with similar functionality.
- Migrated from `pedantic` to `lints`.
- Fixed missing await in `ASTExpressionVariableAssignment`.
- lints: ^1.0.1
- swiss_knife: ^3.0.8
- async_extension: ^1.0.6
- petitparser: ^4.2.0

## 0.0.29

- Improve `ApolloVMCore`:
  - Implementing portable `int` class for `dart` and `java11`:
    - `parse`, `parseInt`.
- Code generation:
  - Correctly normalize `int` and `Integer` for `dart` and `java11`.
- Improve `async` optimization.

## 0.0.28

- Implement static class accessor, to allow calls to static functions.
- Initial version of `ApolloVMCore`:
  - Implementing portable `String` class for `dart` and `java11`:
    - Mapping: `contains`, `toUpperCase`, `toLowerCase`, `valueOf`.
- Fixed class field code generation for `dart` and `java11`.
- `async` optimization:
  - Avoid instantiation of `Future`, using `FutureOrExtension` and
    `ListFutureOrExtension`:
    - `resolve`, `resolveMapped` and `resolveAllMapped`.
- Improved languages tests, to also executed regenerated code.

## 0.0.27

- Runner:
  - Strong types.
    - `var` types can be resolved.
    - `ASTTypedNode`: nodes can be typed,
      and resolution is performed and cached while running.
  - Optimize resolution of functions.
- Grammar:
  - Dart & Java:
    - `var` types to be resolved at runtime.

## 0.0.26

- Generator:
  - Dart & Java:
    - Improve String concatenation with variables. 

## 0.0.25

- Grammar:
  - Dart & Java:
    - Added `for` loop statement: `ASTStatementForLoop`.
- Adjust `README.md`.

## 0.0.24

- `ApolloVM`:
  - `parseLanguageFromFilePathExtension`
- `ApolloLanguageRunner`:
  - `tryExecuteFunction`
  - `tryExecuteClassFunction`
- Executable:
    - `apollovm`
- args: ^2.0.0
- pubspec: ^2.0.1
- path: ^1.8.0

## 0.0.23

- Improve tests, to tests definitions directory of XML files.

## 0.0.22

- `caseInsensitive` option for:
  - setField, getField, getFunctionWithName, getFunction,getClass 

## 0.0.21

- Better handling of function signature and how to pass positional and named parameters.

## 0.0.20

- Added `ASTClass.getFieldsMap`.
- `ASTEntryPointBlock.execute` with extra parameters `classInstanceObject` and `classInstanceFields`.
- Change signature of`dartRunner.executeFunction` and `javaRunner.executeClassMethod`.
  - Now they use named parameters for `positionalParameters` and `namedParameters`.

## 0.0.19

- Grammar:
  - Java & Dart:
    - Parse boolean literal.
- Improve API documentation.

## 0.0.18

- API Documentation.

## 0.0.17

- Fix call of function using `dynamic` type in parameter value.
- Code Generator:
  - Better formatting for classes and methods. 
- Grammar:
  - Dart:
    - Fix parsing of function with multiple parameters.
  - Java:
    - Class fields.
    - Fix parsing of function with multiple parameters.
    - Return statements ;

## 0.0.16

- Grammars:
  - Dart & Java11:
    - Fix parsing of multiple parameters.
- Runner:
  - Fix division with double and int.
- Code Generator:
  - Dart & Java11:
    - Fix variable assigment duplicated ';'.
  - Dart:
    - Improve string template regeneration, specially when
    parsed code comes from Java.
- Improved example.

## 0.0.15

- `ASTBlock`: added `functionsNames`.
- `ASTClass`: added `fields` and `fieldsNames`.
- `ApolloLanguageRunner`: added `getClass`.

## 0.0.14

- AST:
  - `ASTClassFunctionDeclaration`:
    To ensure that any class function is parsed from a class block
    and also ensure that is running from a class block.
- Generator:
  - Dart:
    - Fix non class function: due static modifier.
  - Java:
    - Will throw an exception if the generation of a function without
      a class is attempted.
- Runner:
  - Fix class object instance context.

## 0.0.13

- Grammar & Runner:
  - Dart & Java: 
    - Class fields.
    - Class object instance fields at runtime.
- Code Generator:
  - Dart & Java: 
    - Fix return statement with value/expression ;
  - Java:
    - Better/shorter code for String concatenation.

## 0.0.12

- Grammars & Code Generators & Runner:
  - Dart & Java11:
    - Better definition of static methods.
    - Class object instance.

## 0.0.11

- Renamed:
  - `ASTCodeBlock` -> `ASTBlock`. 
  - `ASTCodeRoot` -> `ASTRoot`.
  - `ASTCodeClass` -> `ASTClass`.
- Added support to `async` calls in `ASTNode` execution.
  - Any part of an `ASTNode` can have an `async` resolution.
    This allows the mapping of external functions that
    returns a `Future` or other languages that accepts
    `async` at any point.
- Better mapping of external functions:
  - Better Identification of number of parameters of mapped
    functions.
- Now an `ASTRoot` or an `ASTClass` are initialized:
  - Class/Root statements are executed once, and a context for
    each Class/Root is held during VM execution.

## 0.0.10

- Refactor:
  - Split `apollovm_ast.dart` into multiple `ast/apollovm_ast_*.dart` files.

## 0.0.9

- Code Generators:
  - Fix `else` branch indentation.

## 0.0.8

- Fix package description.
- Renamed Java8 to Java11:
  - Java 11 is closer to Dart 2 than Java 8.
- Grammars & Code Generators:
  - Dart & Java11:
    - Support `if`, `else if` and `else` branches. 

## 0.0.7

- Added type `ASTTypeBool` and value `ASTValueBool`.
- Added `ApolloVMNullPointerException`.
- Grammars & Code Generators:
  - Dart & Java8:
    - Support to expression comparison operators `==`, `!=`, `>`, `<`, `>=`, `<=`.
- Upgrade: petitparser: ^4.1.0

## 0.0.6

- Grammars:
  - Dart:
    - Added support for string templates:
      - including variable access: `$x`.
      - including expressions: `${ x * 2 }`.
      - Not implemented for multiline string yet.
  - Java8:
    - Support for string concatenation.
- Code Generators:
  - Java8:
    - Translate string templates to Java String concatenations.

## 0.0.5

- Grammars:
  - Dart:
    - Raw single line and raw multiline line strings.
    - Improved parser tests for literal String.

## 0.0.4

- Added type check:
  - `ASTType.isInstance`.
  - Function call now checks type signature and type inheritance.
- Grammars:
  - Dart:
    - Single line and multiline line strings with escaped chars.
  - Java8:
    - Single line strings with escaped chars.

## 0.0.3

- Removed `ASTCodeGenerator`, that is language specific now: `ApolloCodeGenerator`.
- Better external function mapping.
- Grammars:
  - Dart:
    - Expression operations: `+`, `-`, `*`, `/`, `~/`.
  - Java8:
    - Expression operations: `+`, `-`, `*`, `/`.
- Improved tests.

## 0.0.2

- Improved execution:
  - Now can call a class method or a function.
- Improved code generation:
  - Now supporting Java8 and Dart.
- Grammars:
  - Dart:
    - Basic class definition.
  - Java8:
    - Basic class definition.

## 0.0.1

- Basic Dart and Java8 support.
- Initial version, created by Stagehand
