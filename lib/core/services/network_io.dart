import 'dart:io';

Future<bool> disconnected() async =>
    (await NetworkInterface.list(includeLoopback: false)).isEmpty;
