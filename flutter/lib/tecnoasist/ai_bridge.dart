// TecnoAsist (TecnoPC-CS) - Puente local para el asistente IA del tecnico.
//
// Cuando el tecnico abre la TERMINAL REMOTA de un equipo, este puente permite que
// una herramienta local (Claude Code, via el script `tecnoasist-ia`) ejecute
// comandos en esa terminal:
//
//  * Solo escucha en 127.0.0.1 (nunca en la red) y exige un token aleatorio que
//    se guarda en un archivo legible solo por el usuario.
//  * Los comandos se escriben en la terminal abierta, asi que el tecnico ve en
//    pantalla todo lo que se ejecuta.
//  * Cada comando queda en un registro de auditoria local (JSON por linea).
//  * Solo existe mientras haya al menos una terminal remota abierta.
//
// Endpoints (cabecera `Authorization: Bearer <token>`):
//   GET  /sesiones                       -> terminales abiertas
//   POST /ejecutar {"cmd","peer"?,"timeout"?} -> {"salida","ok","exit","peer"}

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

/// Lo que el puente necesita de una terminal abierta (lo implementa TerminalModel).
abstract class AiTerminal {
  String get aiPeerId;
  int get aiTerminalId;
  bool get aiPeerIsWindows;
  Future<void> aiSendInput(String data);
}

class _PendingExec {
  final String marker;
  final StringBuffer buffer = StringBuffer();
  final Completer<String> done = Completer<String>();
  _PendingExec(this.marker);
}

class TecnoAsistAiBridge {
  TecnoAsistAiBridge._();
  static final TecnoAsistAiBridge instance = TecnoAsistAiBridge._();

  final List<AiTerminal> _terminals = [];
  final Map<AiTerminal, _PendingExec> _pending = {};
  HttpServer? _server;
  String _token = '';
  final _rand = Random.secure();

  static String get _baseDir {
    if (Platform.isWindows) {
      final appData = Platform.environment['APPDATA'] ?? '.';
      return '$appData\\TecnoAsist\\ia';
    }
    final home = Platform.environment['HOME'] ?? '.';
    if (Platform.isMacOS) {
      return '$home/Library/Application Support/TecnoAsist/ia';
    }
    return '$home/.local/share/tecnoasist/ia';
  }

  static String get infoFile =>
      '$_baseDir${Platform.pathSeparator}puente.json';

  bool get _desktop =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  // ---------------------------------------------------------------- registro

  void register(AiTerminal t) {
    if (!_desktop) return;
    if (!_terminals.contains(t)) _terminals.add(t);
    _ensureStarted();
  }

  void unregister(AiTerminal t) {
    _terminals.remove(t);
    final p = _pending.remove(t);
    if (p != null && !p.done.isCompleted) {
      p.done.completeError(StateError('La terminal se cerro'));
    }
    if (_terminals.isEmpty) _stop();
  }

  /// Salida recibida de una terminal (texto ya decodificado).
  void onOutput(AiTerminal t, String text) {
    final p = _pending[t];
    if (p == null || p.done.isCompleted) return;
    p.buffer.write(text);
    final clean = _stripAnsi(p.buffer.toString());
    final end = clean.indexOf('__TAE${p.marker}__');
    if (end >= 0) p.done.complete(clean);
  }

  // ------------------------------------------------------------------ servidor

  Future<void> _ensureStarted() async {
    if (_server != null) return;
    try {
      final bytes = List<int>.generate(32, (_) => _rand.nextInt(256));
      _token = base64Url.encode(bytes).replaceAll('=', '');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      _server = server;
      await _writeInfo(server.port);
      server.listen(_handle, onError: (e) => debugPrint('[IA] $e'));
      debugPrint('[IA] puente activo en 127.0.0.1:${server.port}');
    } catch (e) {
      debugPrint('[IA] no se pudo iniciar el puente: $e');
      _server = null;
    }
  }

  Future<void> _stop() async {
    final s = _server;
    _server = null;
    _token = '';
    try {
      await s?.close(force: true);
    } catch (_) {}
    try {
      final f = File(infoFile);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  Future<void> _writeInfo(int port) async {
    final dir = Directory(_baseDir);
    await dir.create(recursive: true);
    final f = File(infoFile);
    await f.writeAsString(jsonEncode({'puerto': port, 'token': _token}));
    if (!Platform.isWindows) {
      // Solo el usuario puede leer el token.
      await Process.run('chmod', ['600', f.path]);
      await Process.run('chmod', ['700', dir.path]);
    }
  }

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    res.headers.contentType = ContentType.json;
    try {
      final auth = req.headers.value('authorization') ?? '';
      if (_token.isEmpty || auth != 'Bearer $_token') {
        res.statusCode = HttpStatus.unauthorized;
        res.write(jsonEncode({'error': 'no autorizado'}));
        return;
      }
      if (req.method == 'GET' && req.uri.path == '/sesiones') {
        res.write(jsonEncode({
          'sesiones': _terminals
              .map((t) => {
                    'peer': t.aiPeerId,
                    'terminal': t.aiTerminalId,
                    'windows': t.aiPeerIsWindows,
                    'ocupada': _pending.containsKey(t),
                  })
              .toList()
        }));
        return;
      }
      if (req.method == 'POST' && req.uri.path == '/ejecutar') {
        final body = jsonDecode(await utf8.decoder.bind(req).join())
            as Map<String, dynamic>;
        res.write(jsonEncode(await _exec(body)));
        return;
      }
      res.statusCode = HttpStatus.notFound;
      res.write(jsonEncode({'error': 'ruta desconocida'}));
    } catch (e) {
      res.statusCode = HttpStatus.badRequest;
      res.write(jsonEncode({'error': e.toString()}));
    } finally {
      await res.close();
    }
  }

  // ------------------------------------------------------------------ ejecucion

  Future<Map<String, dynamic>> _exec(Map<String, dynamic> body) async {
    final cmd = (body['cmd'] ?? '').toString();
    if (cmd.trim().isEmpty) return {'error': 'falta "cmd"'};
    final peer = body['peer']?.toString();
    final timeout = Duration(
        seconds: ((body['timeout'] ?? 120) as num).clamp(1, 1800).toInt());

    final candidates = peer == null
        ? _terminals
        : _terminals.where((t) => t.aiPeerId == peer).toList();
    if (candidates.isEmpty) {
      return {'error': 'no hay una terminal remota abierta para ese equipo'};
    }
    if (candidates.length > 1 && peer == null) {
      return {
        'error': 'hay varias terminales abiertas; indique "peer"',
        'sesiones': candidates.map((t) => t.aiPeerId).toList()
      };
    }
    final t = candidates.first;
    if (_pending.containsKey(t)) {
      return {'error': 'la terminal esta ocupada con otro comando'};
    }

    final marker = List.generate(12, (_) => _rand.nextInt(36).toRadixString(36))
        .join();
    final p = _PendingExec(marker);
    _pending[t] = p;
    final started = DateTime.now();
    try {
      await t.aiSendInput(_wrap(cmd, marker, t.aiPeerIsWindows));
      String raw;
      try {
        raw = await p.done.future.timeout(timeout);
      } on TimeoutException {
        await _audit(t, cmd, started, null, 'tiempo agotado');
        return {
          'peer': t.aiPeerId,
          'error': 'tiempo agotado (${timeout.inSeconds}s); el comando puede '
              'seguir corriendo en la terminal',
          'salida': _extract(_stripAnsi(p.buffer.toString()), marker).$1,
        };
      }
      final (out, ok) = _extract(raw, marker);
      await _audit(t, cmd, started, ok, null);
      return {'peer': t.aiPeerId, 'ok': ok, 'salida': out};
    } finally {
      _pending.remove(t);
    }
  }

  /// Envuelve el comando con marcadores de inicio/fin. Los marcadores se arman
  /// con una subexpresion para que el eco de la linea escrita no los contenga.
  String _wrap(String cmd, String m, bool windows) {
    if (windows) {
      // PowerShell: el script va en base64 (soporta varias lineas y comillas).
      final b64 = base64.encode(utf8.encode(cmd));
      return "\"__TAS\$('')${m}__\"; "
          "\$__tac=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('$b64')); "
          "\$global:LASTEXITCODE=0; \$__tao=\$true; "
          "try { Invoke-Expression \$__tac 2>&1 | Out-String -Width 4096; "
          "if (\$global:LASTEXITCODE -ne 0) { \$__tao=\$false } } "
          "catch { Write-Output (\$_ | Out-String); \$__tao=\$false }; "
          "\"__TAE\$('')${m}__\$__tao\"\r";
    }
    final b64 = base64.encode(utf8.encode(cmd));
    return "echo __TAS\"\"${m}__; "
        "echo '$b64' | base64 -d | bash 2>&1; __tao=\$?; "
        "echo __TAE\"\"${m}__\$__tao\n";
  }

  (String, bool?) _extract(String clean, String m) {
    final s = clean.indexOf('__TAS${m}__');
    final e = clean.indexOf('__TAE${m}__');
    var body = clean;
    if (s >= 0) body = body.substring(s + '__TAS${m}__'.length);
    bool? ok;
    if (e >= 0) {
      final rel = body.indexOf('__TAE${m}__');
      final tail = body.substring(rel + '__TAE${m}__'.length).trimLeft();
      if (tail.startsWith('True') || tail.startsWith('0')) ok = true;
      if (tail.startsWith('False') ||
          RegExp(r'^[1-9]').hasMatch(tail)) ok = false;
      body = body.substring(0, rel);
    }
    return (body.replaceAll('\r', '').trim(), ok);
  }

  static final _ansi = RegExp(
      r'\x1B\[[0-?]*[ -/]*[@-~]|\x1B\][^\x07\x1B]*(?:\x07|\x1B\\)|\x1B[@-Z\\-_]');
  String _stripAnsi(String s) => s.replaceAll(_ansi, '');

  // ------------------------------------------------------------------ auditoria

  Future<void> _audit(AiTerminal t, String cmd, DateTime started, bool? ok,
      String? error) async {
    try {
      final now = DateTime.now();
      final day =
          '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      final f = File(
          '$_baseDir${Platform.pathSeparator}auditoria-$day.jsonl');
      await f.parent.create(recursive: true);
      await f.writeAsString(
          '${jsonEncode({
                'fecha': now.toIso8601String(),
                'equipo': t.aiPeerId,
                'comando': cmd,
                'ok': ok,
                'error': error,
                'segundos': now.difference(started).inMilliseconds / 1000,
              })}\n',
          mode: FileMode.append);
    } catch (e) {
      debugPrint('[IA] auditoria: $e');
    }
  }
}
