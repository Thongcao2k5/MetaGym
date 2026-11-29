import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:meta_gym_app/core/network/api_client.dart';
import 'package:meta_gym_app/core/theme/app_theme.dart';
import 'package:meta_gym_app/features/membership/domain/membership_models.dart';
import 'package:meta_gym_app/features/membership/presentation/widgets/membership_tier_widgets.dart';
import 'package:provider/provider.dart';

import 'plan_card_disk_cache_stub.dart'
    if (dart.library.io) 'plan_card_disk_cache_io.dart';

/// Bộ đệm ảnh thẻ gói tập 2 tầng (RAM LRU + ổ đĩa) theo URL bất biến (`?v=<mediaId>`).
class PlanCardImageCache {
  PlanCardImageCache._();

  static const int _maxMemoryEntries = 24;
  static const int _maxCacheableBytes = 4 * 1024 * 1024;
  static final Map<String, Uint8List> _memory = <String, Uint8List>{};
  static final Map<String, Future<Uint8List?>> _inFlight =
      <String, Future<Uint8List?>>{};

  static final BigInt _fnvOffsetBasis = BigInt.parse(
    'cbf29ce484222325',
    radix: 16,
  );
  static final BigInt _fnvPrime = BigInt.parse('100000001b3', radix: 16);
  static final BigInt _mask64 = (BigInt.one << 64) - BigInt.one;

  static String _cacheFileName(String url) {
    var hash = _fnvOffsetBasis;
    for (final byte in utf8.encode(url)) {
      hash = ((hash ^ BigInt.from(byte)) * _fnvPrime) & _mask64;
    }
    return '${hash.toRadixString(16).padLeft(16, '0')}.bin';
  }

  static void _putMemory(String url, Uint8List bytes) {
    _memory.remove(url);
    _memory[url] = bytes;
    while (_memory.length > _maxMemoryEntries) {
      _memory.remove(_memory.keys.first);
    }
  }

  static Uint8List? getMemory(String url) {
    final existing = _memory.remove(url);
    if (existing == null) return null;
    _memory[url] = existing;
    return existing;
  }

  static Future<Uint8List?> load(
    String url, {
    required Future<List<int>?> Function() fetcher,
  }) {
    final memHit = getMemory(url);
    if (memHit != null) return Future<Uint8List?>.value(memHit);

    final existing = _inFlight[url];
    if (existing != null) return existing;

    final future = _loadInternal(url, fetcher);
    _inFlight[url] = future;
    return future;
  }

  static Future<Uint8List?> _loadInternal(
    String url,
    Future<List<int>?> Function() fetcher,
  ) async {
    try {
      final allowDisk = !kIsWeb && !MetaGymTheme.isFlutterTestEnvironment;
      final fileName = _cacheFileName(url);
      if (allowDisk) {
        final diskBytes = await readPlanCardCacheFile(fileName);
        if (diskBytes != null &&
            diskBytes.isNotEmpty &&
            diskBytes.length <= _maxCacheableBytes) {
          _putMemory(url, diskBytes);
          return diskBytes;
        }
      }

      final fetched = await fetcher();
      if (fetched == null ||
          fetched.isEmpty ||
          fetched.length > _maxCacheableBytes) {
        return null;
      }
      final data = fetched is Uint8List ? fetched : Uint8List.fromList(fetched);
      _putMemory(url, data);
      if (allowDisk) {
        unawaited(writePlanCardCacheFile(fileName, data));
      }
      return data;
    } catch (_) {
      return null;
    } finally {
      _inFlight.remove(url);
    }
  }

  static String? _resolveWithClient(ApiClient client, String? rawUrl) {
    final trimmed = rawUrl?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    if (!trimmed.startsWith('/')) return null;
    return client.resolveServerPath(trimmed).toString();
  }

  /// Tải sẵn ảnh thẻ vào RAM/đĩa và giải mã bitmap vào Flutter ImageCache ngay từ lúc Splash.
  static Future<void> prewarmWithClient(
    ApiClient client,
    List<MembershipPlan> plans, {
    BuildContext? context,
  }) async {
    if (MetaGymTheme.isFlutterTestEnvironment || plans.isEmpty) return;

    final sorted = sortMembershipPlansForDeck(plans);
    if (sorted.isEmpty) return;
    final defaultIdx = defaultMembershipDeckIndex(sorted);

    final urlsToWarm = <String>{};
    for (var i = 0; i < sorted.length && i < 6; i++) {
      final front = _resolveWithClient(client, sorted[i].frontImageUrl);
      if (front != null) urlsToWarm.add(front);
    }
    final defaultBack = _resolveWithClient(
      client,
      sorted[defaultIdx].backImageUrl,
    );
    if (defaultBack != null) urlsToWarm.add(defaultBack);
    if (urlsToWarm.isEmpty) return;

    final loadedList = await Future.wait<Uint8List?>([
      for (final url in urlsToWarm)
        load(url, fetcher: () => client.getBytes(url)),
    ]);

    if (context == null || !context.mounted) return;
    for (final bytes in loadedList) {
      if (bytes == null || bytes.isEmpty || !context.mounted) continue;
      unawaited(
        precacheImage(
          ResizeImage.resizeIfNeeded(640, null, MemoryImage(bytes)),
          context,
        ).catchError((_) {}),
      );
    }
  }

  static void prewarm(BuildContext context, List<MembershipPlan> plans) {
    if (MetaGymTheme.isFlutterTestEnvironment || plans.isEmpty) return;
    ApiClient? client;
    try {
      client = Provider.of<ApiClient>(context, listen: false);
    } catch (_) {
      client = null;
    }
    if (client == null) return;
    unawaited(prewarmWithClient(client, plans, context: context));
  }

  @visibleForTesting
  static void clearForTest() {
    _memory.clear();
    _inFlight.clear();
  }
}
