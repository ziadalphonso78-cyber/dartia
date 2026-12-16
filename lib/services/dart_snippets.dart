/// A ready-made piece of Dart, inserted where the caret is.
///
/// [body] uses `$0` for where the caret should land, and `${1:name}` for a
/// piece of text that is selected after insertion so it can be typed over.
class DartSnippet {
  const DartSnippet({required this.label, required this.body});

  final String label;
  final String body;
}

/// The snippets the editor offers, in the order it lists them.
///
/// They are deliberately short and Dart-specific: the point is not to write the
/// program, it is to stop typing `for (var i = 0; i < n; i++) {` on a phone
/// keyboard.
const List<DartSnippet> dartSnippets = [
  DartSnippet(
    label: 'var',
    body: r'''var ${1:name} = ${2:'Ziad'};
$0
''',
  ),
  DartSnippet(
    label: 'final const',
    body: r'''final ${1:name} = ${2:'Ziad'};
const ${3:pi} = ${4:3.14};
$0
''',
  ),
  DartSnippet(
    label: 'late',
    body: r'''late ${1:String} ${2:value};
${2:value} = ${3:'set later'};
$0
''',
  ),
  DartSnippet(
    label: 'nullable',
    body: r'''String? ${1:nickname};
final ${2:shown} = ${1:nickname} ?? ${3:'no nickname'};
$0
''',
  ),
  DartSnippet(
    label: 'convert',
    body: r'''final ${1:number} = int.parse(${2:'42'});
final ${3:text} = ${1:number}.toString();
final ${4:decimal} = double.parse(${5:'2.5'});
$0
''',
  ),
  DartSnippet(
    label: 'record',
    body: r'''final ${1:point} = (x: ${2:1}, y: ${3:2});
final (${4:left}, ${5:right}) = (${6:10}, ${7:20});
$0
''',
  ),
  DartSnippet(
    label: 'if',
    body: r'''if (${1:true}) {
  $0
} else if (${2:false}) {
  ${3:print('second');}
} else {
  ${4:print('neither');}
}
''',
  ),
  DartSnippet(
    label: 'switch expression',
    body: r'''final ${1:label} = switch (${2:2}) {
  ${3:1} => ${4:'one'},
  ${5:2} => ${6:'two'},
  _ => ${7:'other'},
};
$0
''',
  ),
  DartSnippet(
    label: 'switch patterns',
    body: r'''switch (${1:5}) {
  case ${2:0}:
    ${3:print('zero');}
  case > ${4:0}:
    $0
  default:
    ${5:print('negative');}
}
''',
  ),
  DartSnippet(
    label: 'ternary',
    body: r'''final ${1:size} = ${2:12} > ${3:10} ? ${4:'big'} : ${5:'small'};
$0
''',
  ),
  DartSnippet(
    label: 'early return',
    body: r'''String ${1:describe}(int ${2:score}) {
  if (${2:score} < 0) return ${3:'invalid'};
  if (${2:score} >= 90) return ${4:'excellent'};
  return ${5:'ok'};
}
$0
''',
  ),
  DartSnippet(
    label: 'for',
    body: r'''for (var ${1:i} = 0; ${1:i} < ${2:5}; ${1:i}++) {
  $0
}
''',
  ),
  DartSnippet(
    label: 'for in',
    body: r'''for (final ${1:item} in ${2:<int>[1, 2, 3]}) {
  $0
}
''',
  ),
  DartSnippet(
    label: 'while',
    body: r'''var ${1:i} = 0;
while (${1:i} < ${2:3}) {
  ${1:i}++;
  $0
}
''',
  ),
  DartSnippet(
    label: 'do while',
    body: r'''var ${1:i} = 0;
do {
  ${1:i}++;
  $0
} while (${1:i} < ${2:3});
''',
  ),
  DartSnippet(
    label: 'break continue',
    body: r'''outer:
for (var ${1:i} = 0; ${1:i} < ${2:3}; ${1:i}++) {
  for (final ${3:item} in ${4:<int>[1, 2, 3]}) {
    if (${3:item} == ${5:2}) continue;
    if (${1:i} > ${6:1}) break outer;
    $0
  }
}
''',
  ),
  DartSnippet(
    label: 'function',
    body: r'''void ${1:greet}() {
  $0
}
''',
  ),
  DartSnippet(
    label: 'optional positional',
    body: r'''String ${1:greet}(String ${2:name}, [String ${3:greeting} = ${4:'Hello'}]) {
  return ${3:greeting} + ', ' + ${2:name} + '!';
}
$0
''',
  ),
  DartSnippet(
    label: 'named params',
    body: r'''void ${1:log}(String ${2:message}, {bool ${3:loud} = false}) {
  print(${3:loud} ? ${2:message}.toUpperCase() : ${2:message});
}
$0
''',
  ),
  DartSnippet(
    label: 'arrow',
    body: r'''int ${1:twice}(int ${2:value}) => ${2:value} * 2;
$0
''',
  ),
  DartSnippet(
    label: 'function as parameter',
    body: r'''final ${1:numbers} = <int>[${2:1}, ${3:2}, ${4:3}];
final ${5:doubled} = ${1:numbers}.map((${6:n}) => ${6:n} * 2).toList();
print(${5:doubled});
$0
''',
  ),
  DartSnippet(
    label: 'recursion',
    body: r'''int ${1:factorial}(int ${2:n}) {
  if (${2:n} <= 1) return 1;
  return ${2:n} * ${1:factorial}(${2:n} - 1);
}
$0
''',
  ),
  DartSnippet(
    label: 'class constructor',
    body: r'''class ${1:Point} {
  ${1:Point}(this.${2:x}, this.${3:y});

  final double ${2:x};
  final double ${3:y};

  double ${4:sum}() => ${2:x} + ${3:y};
}
$0
''',
  ),
  DartSnippet(
    label: 'named constructor',
    body: r'''class ${1:User} {
  ${1:User}(this.${2:name});

  ${1:User}.${3:guest}() : ${2:name} = ${4:'guest'};

  final String ${2:name};
}
$0
''',
  ),
  DartSnippet(
    label: 'factory constructor',
    body: r'''class ${1:Shape} {
  const ${1:Shape}(this.${2:area});

  factory ${1:Shape}.${3:square}(double ${4:side}) => ${1:Shape}(${4:side} * ${4:side});

  final double ${2:area};
}
$0
''',
  ),
  DartSnippet(
    label: 'getter setter',
    body: r'''class ${1:Counter} {
  int _${2:value} = 0;

  int get ${2:value} => _${2:value};

  set ${2:value}(int ${3:next}) {
    if (${3:next} < 0) return;
    _${2:value} = ${3:next};
  }
}
$0
''',
  ),
  DartSnippet(
    label: 'inheritance',
    body: r'''class ${1:Animal} {
  ${1:Animal}(this.${2:name});

  final String ${2:name};

  String ${3:speak}() => '...';
}

class ${4:Dog} extends ${1:Animal} {
  ${4:Dog}(super.${2:name});

  @override
  String ${3:speak}() => 'woof';
}
$0
''',
  ),
  DartSnippet(
    label: 'abstract implements',
    body: r'''abstract class ${1:Shape} {
  double ${2:area}();
}

class ${3:Circle} implements ${1:Shape} {
  ${3:Circle}(this.${4:radius});

  final double ${4:radius};

  @override
  double ${2:area}() => 3.14 * ${4:radius} * ${4:radius};
}
$0
''',
  ),
  DartSnippet(
    label: 'mixin',
    body: r'''mixin ${1:Greet} {
  String ${2:greet}() => 'hello';
}

class ${3:Person} with ${1:Greet} {
  ${3:Person}(this.${4:name});

  final String ${4:name};
}
$0
''',
  ),
  DartSnippet(
    label: 'toString equality',
    body: r'''class ${1:Money} {
  const ${1:Money}(this.${2:amount});

  final int ${2:amount};

  @override
  String toString() => ${2:amount}.toString() + ' EGP';

  @override
  bool operator ==(Object ${3:other}) =>
      ${3:other} is ${1:Money} && ${3:other}.${2:amount} == ${2:amount};

  @override
  int get hashCode => ${2:amount}.hashCode;
}
$0
''',
  ),
  DartSnippet(
    label: 'list methods',
    body: r'''final ${1:numbers} = <int>[${2:1}, ${3:2}, ${4:3}, ${5:4}];
final ${6:even} = ${1:numbers}.where((${7:n}) => ${7:n}.isEven).toList();
final ${8:doubled} = ${1:numbers}.map((${7:n}) => ${7:n} * 2).toList();
print(${6:even});
print(${8:doubled});
$0
''',
  ),
  DartSnippet(
    label: 'set',
    body: r'''final ${1:tags} = <String>{${2:'dart'}, ${3:'flutter'}};
${1:tags}.add(${2:'dart'});
${1:tags}.add(${4:'mobile'});
print(${1:tags}.length);
$0
''',
  ),
  DartSnippet(
    label: 'map',
    body: r'''final ${1:ages} = <String, int>{${2:'Ziad'}: ${3:26}, ${4:'Mona'}: ${5:30}};
for (final ${6:entry} in ${1:ages}.entries) {
  print(${6:entry}.key + ' is ' + ${6:entry}.value.toString());
}
$0
''',
  ),
  DartSnippet(
    label: 'spread collection if',
    body: r'''final ${1:base} = <int>[${2:1}, ${3:2}];
final ${4:extra} = <int>[${5:3}];
final ${6:all} = <int>[...${1:base}, ...${4:extra}, if (${7:true}) ${8:99}];
print(${6:all});
$0
''',
  ),
  DartSnippet(
    label: 'sort',
    body: r'''final ${1:names} = <String>[${2:'Omar'}, ${3:'Ali'}, ${4:'Basma'}];
${1:names}.sort();
final ${5:byLength} = <String>[${2:'Omar'}, ${3:'Ali'}, ${4:'Basma'}]
  ..sort((${6:a}, ${7:b}) => ${6:a}.length.compareTo(${7:b}.length));
print(${1:names});
print(${5:byLength});
$0
''',
  ),
  DartSnippet(
    label: 'records in a list',
    body: r'''final ${1:people} = <({String ${2:name}, int ${3:age}})>[
  (${2:name}: ${4:'Ziad'}, ${3:age}: ${5:26}),
  (${2:name}: ${6:'Mona'}, ${3:age}: ${7:30}),
];
final ${8:names} = ${1:people}.map((${9:person}) => ${9:person}.${2:name}).toList();
print(${8:names});
$0
''',
  ),
  DartSnippet(
    label: 'destructuring for in',
    body: r'''final ${1:pairs} = <(String, int)>[(${2:'a'}, ${3:1}), (${4:'b'}, ${5:2})];
for (final (${6:key}, ${7:value}) in ${1:pairs}) {
  print(${6:key} + ' = ' + ${7:value}.toString());
}
$0
''',
  ),
  DartSnippet(
    label: 'future await',
    body: r'''Future<void> ${1:load}() async {
  final ${2:value} = await Future<int>.value(${3:42});
  print(${2:value});
}
$0
''',
  ),
  DartSnippet(
    label: 'future delayed',
    body: r'''Future<void> ${1:wait}() async {
  await Future<void>.delayed(const Duration(milliseconds: ${2:200}));
  print(${3:'done'});
}
$0
''',
  ),
  DartSnippet(
    label: 'future wait',
    body: r'''Future<void> ${1:all}() async {
  final ${2:results} = await Future.wait(<Future<int>>[
    Future<int>.value(${3:1}),
    Future<int>.value(${4:2}),
  ]);
  print(${2:results});
}
$0
''',
  ),
  DartSnippet(
    label: 'stream listen',
    body: r'''void ${1:watch}() {
  final ${2:ticks} = Stream<int>.periodic(
    const Duration(milliseconds: ${3:100}),
    (${4:i}) => ${4:i},
  ).take(${5:3});
  ${2:ticks}.listen((${6:tick}) => print(${6:tick}));
}
$0
''',
  ),
  DartSnippet(
    label: 'stream generator',
    body: r'''Stream<int> ${1:countdown}(int ${2:from}) async* {
  for (var ${3:i} = ${2:from}; ${3:i} > 0; ${3:i}--) {
    yield ${3:i};
  }
}
$0
''',
  ),
  DartSnippet(
    label: 'async try catch',
    body: r'''Future<void> ${1:risky}() async {
  try {
    await Future<void>.delayed(const Duration(milliseconds: ${2:10}));
    throw ${3:StateError('failed')};
  } on ${4:StateError} catch (${5:error}) {
    print(${5:error});
  } finally {
    print(${6:'cleanup'});
  }
}
$0
''',
  ),
  DartSnippet(
    label: 'read file',
    body: r'''final ${1:file} = File(${2:'notes.txt'});
if (${1:file}.existsSync()) {
  print(${1:file}.readAsStringSync());
}
$0
''',
  ),
  DartSnippet(
    label: 'write file',
    body: r'''final ${1:file} = File(${2:'notes.txt'});
${1:file}.writeAsStringSync(${3:'hello'});
print(${1:file}.lengthSync());
$0
''',
  ),
  DartSnippet(
    label: 'append line',
    body: r'''final ${1:file} = File(${2:'log.txt'});
${1:file}.writeAsStringSync(${3:'line one\n'}, mode: FileMode.append);
print(${1:file}.readAsLinesSync());
$0
''',
  ),
  DartSnippet(
    label: 'list folder',
    body: r'''final ${1:folder} = Directory(${2:'.'});
for (final ${3:entity} in ${1:folder}.listSync()) {
  print(${3:entity}.path);
}
$0
''',
  ),
  DartSnippet(
    label: 'interpolation',
    body: r"""final ${1:name} = ${2:'Ziad'};
final ${3:message} = 'Hello $${1:name}, you have ${4:3} messages';
final ${5:block} = '''
line one
line two
''';
print(${3:message});
print(${5:block});
$0
""",
  ),
  DartSnippet(
    label: 'split join trim',
    body: r'''final ${1:line} = ${2:'  dart, flutter, mobile  '};
final ${3:parts} = ${1:line}.trim().split(${4:','});
print(${3:parts});
print(${3:parts}.map((${5:part}) => ${5:part}.trim()).join(' | '));
$0
''',
  ),
  DartSnippet(
    label: 'number formatting',
    body: r'''final ${1:price} = ${2:1234.5678};
print(${1:price}.toStringAsFixed(${3:2}));
print(${1:price}.round());
print(${4:255}.toRadixString(${5:16}));
$0
''',
  ),
  DartSnippet(
    label: 'regexp',
    body: r'''final ${1:text} = ${2:'order 42 and 7'};
final ${3:numbers} = RegExp(r'[0-9]+')
    .allMatches(${1:text})
    .map((${4:m}) => ${4:m}.group(0)!)
    .toList();
print(${3:numbers});
print(RegExp(r'^\w+').hasMatch(${1:text}));
$0
''',
  ),
  DartSnippet(
    label: 'try catch',
    body: r'''try {
  final ${1:value} = int.parse(${2:'abc'});
  print(${1:value});
} on FormatException catch (${3:error}) {
  print('bad number: ' + ${3:error}.message);
}
$0
''',
  ),
  DartSnippet(
    label: 'custom exception',
    body: r'''class ${1:ValidationError} implements Exception {
  ${1:ValidationError}(this.${2:message});

  final String ${2:message};

  @override
  String toString() => 'ValidationError: ' + ${2:message};
}

void ${3:check}(int ${4:age}) {
  if (${4:age} < 0) throw ${1:ValidationError}('age must be positive');
}
$0
''',
  ),
  DartSnippet(
    label: 'finally rethrow',
    body: r'''void ${1:read}(String ${2:path}) {
  try {
    throw ${3:StateError('missing')};
  } on ${4:StateError} {
    print(${5:'logged'});
    rethrow;
  } finally {
    print(${6:'cleanup'});
  }
}
$0
''',
  ),
  DartSnippet(
    label: 'json encode',
    body: r'''final ${1:user} = <String, Object?>{${2:'name'}: ${3:'Ziad'}, ${4:'age'}: ${5:26}};
final ${6:json} = jsonEncode(${1:user});
print(${6:json});
$0
''',
  ),
  DartSnippet(
    label: 'json decode map',
    body: r'''const ${1:raw} = '{"name": "Ziad", "age": 26}';
final ${2:decoded} = jsonDecode(${1:raw}) as Map<String, Object?>;
print(${2:decoded}[${3:'name'}]);
print(${2:decoded}[${4:'age'}]);
$0
''',
  ),
  DartSnippet(
    label: 'json decode list',
    body: r'''const ${1:raw} = '[{"name": "Ziad"}, {"name": "Mona"}]';
final ${2:items} = (jsonDecode(${1:raw}) as List).cast<Map<String, Object?>>();
for (final ${3:item} in ${2:items}) {
  print(${3:item}[${4:'name'}]);
}
$0
''',
  ),
  DartSnippet(
    label: 'date time',
    body: r'''final ${1:now} = DateTime.now();
print(${1:now}.toIso8601String());
final ${2:later} = ${1:now}.add(const Duration(days: ${3:7}));
print(${2:later}.isAfter(${1:now}));
print(${1:now}.day.toString().padLeft(2, '0') + '/' + ${1:now}.month.toString().padLeft(2, '0'));
$0
''',
  ),
  DartSnippet(
    label: 'random',
    body: r'''final ${1:random} = Random();
final ${2:dice} = ${1:random}.nextInt(${3:6}) + 1;
final ${4:colors} = <String>[${5:'red'}, ${6:'green'}, ${7:'blue'}];
print(${2:dice});
print(${4:colors}[${1:random}.nextInt(${4:colors}.length)]);
$0
''',
  ),
  DartSnippet(
    label: 'enum extension',
    body: r'''enum ${1:Status} { ${2:idle}, ${3:running}, ${4:done} }

extension ${1:Status}${5:Label} on ${1:Status} {
  String get ${6:label} => switch (this) {
    ${1:Status}.${2:idle} => 'idle',
    ${1:Status}.${3:running} => 'running',
    ${1:Status}.${4:done} => 'done',
  };
}

void ${7:show}() {
  print(${1:Status}.${3:running}.${6:label});
}
$0
''',
  ),
];

/// What one snippet becomes when it is inserted.
class ExpandedSnippet {
  const ExpandedSnippet({
    required this.text,
    required this.caretOffset,
    this.selectionLength = 0,
  });

  final String text;

  /// Where the caret goes, counted from the start of [text].
  final int caretOffset;

  /// How much text after the caret is selected (the first placeholder), so the
  /// user can type over it.
  final int selectionLength;
}

/// Turns a snippet body into the text to insert and where to put the caret.
///
/// `$0` marks the caret; `${1:name}` marks a placeholder, which is selected so
/// typing replaces it. Anything else is inserted as it stands.
ExpandedSnippet expandSnippet(String body) {
  final buffer = StringBuffer();
  var caret = -1;
  var selectionLength = 0;
  var selectedFirst = false;
  var i = 0;
  while (i < body.length) {
    if (body.startsWith(r'$0', i)) {
      if (caret < 0 && !selectedFirst) caret = buffer.length;
      i += 2;
      continue;
    }
    if (body.startsWith(r'${', i)) {
      final close = body.indexOf('}', i);
      if (close > i) {
        final inner = body.substring(i + 2, close);
        final colon = inner.indexOf(':');
        if (colon > 0) {
          final placeholderIndex = inner.substring(0, colon);
          final content = inner.substring(colon + 1);
          if (placeholderIndex == '1' && !selectedFirst) {
            caret = buffer.length;
            selectionLength = content.length;
            selectedFirst = true;
          }
          buffer.write(content);
          i = close + 1;
          continue;
        }
      }
    }
    buffer.write(body[i]);
    i++;
  }
  final text = buffer.toString();
  return ExpandedSnippet(
    text: text,
    caretOffset: caret < 0 ? text.length : caret,
    selectionLength: selectionLength,
  );
}
