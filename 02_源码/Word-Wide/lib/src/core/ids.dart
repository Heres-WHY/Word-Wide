import 'dart:math';

/// 生成稳定唯一 ID（UUID v4，无第三方依赖）。
String newId() {
  final rng = Random.secure();
  final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40; // version 4
  bytes[8] = (bytes[8] & 0x3f) | 0x80; // variant
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

/// 将 headword 归一化：小写、去首尾空白。用于字典序排序与查重。
String normalizeHeadword(String headword) => headword.trim().toLowerCase();
