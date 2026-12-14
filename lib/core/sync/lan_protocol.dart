import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Кадровое соединение поверх TCP.
///
/// До рукопожатия используется построчный JSON, после — кадры
/// «длина (4 байта, BE) + зашифрованные данные».
class LanConnection {
  LanConnection(this.socket) : _iterator = StreamIterator<List<int>>(socket);

  static const int maxFrameBytes = 8 * 1024 * 1024;
  static const int maxHandshakeBytes = 64 * 1024;

  final Socket socket;
  final StreamIterator<List<int>> _iterator;
  final List<int> _buffer = [];
  bool _closed = false;

  Future<Map<String, dynamic>> readJson() async {
    while (true) {
      final index = _buffer.indexOf(10);
      if (index >= 0) {
        if (index > maxHandshakeBytes) {
          throw const FormatException('Слишком большое рукопожатие');
        }
        final line = _buffer.sublist(0, index);
        _buffer.removeRange(0, index + 1);
        if (line.isEmpty) continue;
        final decoded = jsonDecode(utf8.decode(line));
        if (decoded is! Map) {
          throw const FormatException('Ожидался JSON-объект');
        }
        return decoded.cast<String, dynamic>();
      }
      if (_buffer.length > maxHandshakeBytes) {
        throw const FormatException('Слишком большое рукопожатие');
      }
      if (!await _fill()) {
        throw const SocketException('Соединение закрыто');
      }
      // Даже если один TCP-чанк принёс строку с \n длиннее лимита,
      // следующая итерация проверит index > maxHandshakeBytes до decode.
    }
  }

  Future<void> writeJson(Map<String, dynamic> message) async {
    socket.add([...utf8.encode(jsonEncode(message)), 10]);
    await socket.flush();
  }

  Future<Uint8List> readFrame() async {
    final header = await _readExact(4);
    final length = ByteData.sublistView(header).getUint32(0, Endian.big);
    if (length == 0 || length > maxFrameBytes) {
      throw const FormatException('Некорректная длина кадра');
    }
    return _readExact(length);
  }

  Future<void> writeFrame(List<int> frame) async {
    if (frame.isEmpty || frame.length > maxFrameBytes) {
      throw const FormatException('Некорректная длина кадра');
    }
    final header = ByteData(4)..setUint32(0, frame.length, Endian.big);
    socket.add(header.buffer.asUint8List());
    socket.add(frame);
    await socket.flush();
  }

  Future<bool> _fill() async {
    if (_closed) return false;
    if (!await _iterator.moveNext()) {
      _closed = true;
      return false;
    }
    _buffer.addAll(_iterator.current);
    return true;
  }

  Future<Uint8List> _readExact(int length) async {
    while (_buffer.length < length) {
      if (!await _fill()) {
        throw const SocketException('Соединение закрыто');
      }
    }
    final out = Uint8List.fromList(_buffer.sublist(0, length));
    _buffer.removeRange(0, length);
    return out;
  }

  Future<void> close() async {
    _closed = true;
    try {
      await socket.close();
    } catch (_) {
      // Сокет мог уже закрыться.
    }
  }
}

/// Декодирует контрольный кадр: первый байт 0 — JSON, 1 — данные.
class LanFrame {
  const LanFrame({required this.isData, this.json, this.data});

  final bool isData;
  final Map<String, dynamic>? json;
  final Uint8List? data;

  static Uint8List control(Map<String, dynamic> message) {
    return Uint8List.fromList([0, ...utf8.encode(jsonEncode(message))]);
  }

  static Uint8List chunk(List<int> data) {
    return Uint8List.fromList([1, ...data]);
  }

  static LanFrame decode(Uint8List frame) {
    if (frame.isEmpty) throw const FormatException('Пустой кадр');
    final payload = frame.sublist(1);
    if (frame[0] == 0) {
      final decoded = jsonDecode(utf8.decode(payload));
      if (decoded is! Map) throw const FormatException('Ожидался JSON');
      return LanFrame(isData: false, json: decoded.cast<String, dynamic>());
    }
    if (frame[0] == 1) {
      return LanFrame(isData: true, data: Uint8List.fromList(payload));
    }
    throw const FormatException('Неизвестный тип кадра');
  }
}
