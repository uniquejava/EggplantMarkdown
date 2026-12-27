import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../domain/document_tree_builder.dart';
import 'workspace_fs.dart';

class LocalAssetServer {
  LocalAssetServer(this.workspace, {AssetBundle? assets})
    : _assets = assets ?? rootBundle;
  final WorkspaceFs? Function() workspace;
  final AssetBundle _assets;
  HttpServer? _server;
  late String _token;
  Uri get origin => Uri.http('127.0.0.1:${_server!.port}', '/');
  Uri get readerUrl => origin.resolve('reader.html');
  Uri mediaBase(String relPath) => origin
      .replace(pathSegments: ['local', _token, ...relPath.split('/')])
      .resolve('.');

  Future<void> start() async {
    final random = Random.secure();
    _token = base64Url.encode(List.generate(24, (_) => random.nextInt(256)));
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server!.listen(_handle);
  }

  Future<void> close() async => _server?.close(force: true);

  static const _bundled = {
    '/reader.html': 'text/html; charset=utf-8',
    '/markdown-preview.css': 'text/css; charset=utf-8',
    '/markdown-preview.js': 'application/javascript; charset=utf-8',
  };
  static const _images = {
    '.png': 'image/png',
    '.jpg': 'image/jpeg',
    '.jpeg': 'image/jpeg',
    '.gif': 'image/gif',
    '.webp': 'image/webp',
    '.svg': 'image/svg+xml',
    '.bmp': 'image/bmp',
    '.ico': 'image/x-icon',
    '.avif': 'image/avif',
    '.tif': 'image/tiff',
    '.tiff': 'image/tiff',
    '.heic': 'image/heic',
  };

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    void serve(List<int> bytes) {
      response.contentLength = bytes.length;
      if (request.method == 'GET') response.add(bytes);
    }

    try {
      if (!const {'GET', 'HEAD'}.contains(request.method) ||
          request.headers.host != '127.0.0.1') {
        response.statusCode = HttpStatus.forbidden;
        return;
      }
      final uri = request.uri;
      response.headers.set('X-Content-Type-Options', 'nosniff');
      response.headers.set('Cross-Origin-Resource-Policy', 'same-origin');
      response.headers.set('Cache-Control', 'no-store');
      final mime = _bundled[uri.path];
      if (mime != null) {
        response.headers.set(HttpHeaders.contentTypeHeader, mime);
        if (uri.path == '/reader.html') {
          response.headers.set(
            'Content-Security-Policy',
            "frame-src 'none'; object-src 'none'; base-uri 'none'; form-action 'none'; script-src 'self' 'unsafe-inline'; script-src-attr 'none'",
          );
        }
        serve(Uint8List.sublistView(await _assets.load('assets${uri.path}')));
        return;
      }

      final segments = uri.pathSegments;
      if (segments.length < 3 ||
          segments[0] != 'local' ||
          segments[1] != _token) {
        response.statusCode = HttpStatus.notFound;
        return;
      }
      final fs = workspace();
      final path = segments.skip(2).join('/');
      final type = _images[p.posix.extension(path).toLowerCase()];
      if (type == null ||
          !isSafeRelativePath(path) ||
          fs == null ||
          !fs.record.isFolder) {
        response.statusCode = HttpStatus.notFound;
        return;
      }
      final bytes = await fs.readBytes(path);
      response.headers.set(HttpHeaders.contentTypeHeader, type);
      serve(bytes);
    } catch (_) {
      response.statusCode = HttpStatus.notFound;
    } finally {
      await response.close();
    }
  }
}
