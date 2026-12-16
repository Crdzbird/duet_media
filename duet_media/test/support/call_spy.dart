/// Keeps the named arguments of the last call, as a mock would see them.
base class CallSpy {
  /// The named arguments of the last call.
  Map<Symbol, Object?> arguments = const {};

  @override
  dynamic noSuchMethod(Invocation invocation) {
    arguments = invocation.namedArguments;
    return Future<String>.syncValue('');
  }
}
