import 'dart:js_interop';

@JS('navigator.onLine')
external bool get _online;

Future<bool> disconnected() async => !_online;
